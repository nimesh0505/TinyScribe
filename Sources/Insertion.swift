import AppKit
import ApplicationServices
import Carbon.HIToolbox

struct Destination {
    let pid: pid_t?
    private let element: AXUIElement?
    private let window: AXUIElement?

    init() {
        pid = NSWorkspace.shared.frontmostApplication?.processIdentifier
        element = Self.focused(kAXFocusedUIElementAttribute)
        window = Self.focused(kAXFocusedWindowAttribute)
    }

    private static func focused(_ name: String) -> AXUIElement? {
        guard AXIsProcessTrusted(), let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return nil }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.12)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, name as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    var secure: Bool {
        if IsSecureEventInputEnabled() { return true }
        guard let element else { return false }
        var attribute: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &attribute)
        return (attribute as? String) == kAXSecureTextFieldSubrole
    }

    var isSelf: Bool { pid == ProcessInfo.processInfo.processIdentifier }

    static func copy(_ text: String) -> Bool {
        let board = NSPasteboard.general
        board.clearContents()
        return board.setString(text, forType: .string)
    }

    // If the editor supports range queries, look at only the character just before the caret.
    private func spaced(_ text: String) -> String {
        guard let field = element, let first = text.first, first.isLetter || first.isNumber else { return text }
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(field, kAXSelectedTextRangeAttribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXValueGetTypeID() else { return text }
        var caret = CFRange()
        guard AXValueGetValue(value as! AXValue, .cfRange, &caret), caret.location > 0, caret.length == 0 else {
            return text
        }
        var index = CFRange(location: caret.location - 1, length: 1)
        var previous: CFTypeRef?
        guard let parameter = AXValueCreate(.cfRange, &index),
              AXUIElementCopyParameterizedAttributeValue(field, kAXStringForRangeParameterizedAttribute as CFString,
                                                         parameter, &previous) == .success,
              let character = (previous as? String)?.last else { return text }
        return character.isLetter || character.isNumber || ".,!?:;)".contains(character) ? " " + text : text
    }

    func deliver(_ text: String, automatic: Bool) -> String {
        let current = Destination()
        guard !current.secure else { return "Protected field · Nothing pasted" }
        guard automatic, AXIsProcessTrusted(), let pid, !isSelf, pid == current.pid,
              (window == nil || window == current.window), (element == nil || element == current.element) else {
            return Self.copy(text) ? "Copied · Press ⌘V to paste" : "Clipboard unavailable"
        }

        let insertion = current.spaced(text)
        // Prefer direct insertion in native editors. Never replace a field's whole value.
        if let field = current.element {
            var canSet = DarwinBoolean(false)
            let selectedText = kAXSelectedTextAttribute as CFString
            if AXUIElementIsAttributeSettable(field, selectedText, &canSet) == .success, canSet.boolValue {
                let result = AXUIElementSetAttributeValue(field, selectedText, insertion as CFString)
                if result == .success { return "Inserted" }
                if result == .cannotComplete { return "Check your text field" }
            }
        }

        // Web editors and terminals generally need a regular Paste event.
        let board = NSPasteboard.general
        let before = board.changeCount
        guard let saved = Self.snapshot(board), before == board.changeCount else {
            return "Clipboard in use · Check Recents"
        }
        guard let source = CGEventSource(stateID: .privateState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: false) else {
            return Self.copy(text) ? "Copied · Press ⌘V to paste" : "Clipboard unavailable"
        }
        guard pid == NSWorkspace.shared.frontmostApplication?.processIdentifier, Self.copy(insertion) else {
            return "Focus changed · Check Recents"
        }
        let written = board.changeCount
        for event in [down, up] {
            event.flags = .maskCommand
            event.postToPid(pid)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            guard board.changeCount == written else { return }
            board.clearContents()
            if !saved.isEmpty { board.writeObjects(saved) }
        }
        return "Paste sent"
    }

    private static func snapshot(_ board: NSPasteboard) -> [NSPasteboardItem]? {
        var result: [NSPasteboardItem] = []
        var remaining = 8 * 1024 * 1024
        for item in board.pasteboardItems ?? [] {
            let sensitive = ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType"]
            guard !item.types.contains(where: { sensitive.contains($0.rawValue) }) else { return nil }
            let copy = NSPasteboardItem()
            for type in item.types {
                guard let data = item.data(forType: type), data.count <= remaining,
                      copy.setData(data, forType: type) else { return nil }
                remaining -= data.count
            }
            result.append(copy)
        }
        return result
    }
}
