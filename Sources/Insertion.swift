import AppKit
import ApplicationServices
import Carbon.HIToolbox

struct Destination {
    let pid: pid_t?
    private let element: AXUIElement?
    private let window: AXUIElement?

    init() {
        let process = NSWorkspace.shared.frontmostApplication?.processIdentifier
        pid = process
        element = Self.focused(kAXFocusedUIElementAttribute, pid: process)
        window = Self.focused(kAXFocusedWindowAttribute, pid: process)
    }

    private static func focused(_ name: String, pid: pid_t?) -> AXUIElement? {
        guard AXIsProcessTrusted(), let pid else { return nil }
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

    private func matches(_ other: Destination) -> Bool {
        guard let pid, !isSelf, pid == other.pid else { return false }
        if let window, (other.window.map { CFEqual(window, $0) } != true) { return false }
        if let element, (other.element.map { CFEqual(element, $0) } != true) { return false }
        return true
    }

    func deliver(_ text: String, automatic: Bool, wordSpacing: Bool = true, completion: @escaping (String?) -> Void) {
        let current = Destination()
        guard !current.secure else { completion("Protected field · Nothing pasted"); return }
        guard automatic, AXIsProcessTrusted(), CGPreflightPostEventAccess(), matches(current) else {
            let hint = !automatic ? "Copied · Press ⌘V to paste" :
                (!AXIsProcessTrusted() || !CGPreflightPostEventAccess() ?
                 "Allow Accessibility · Press ⌘V to paste" : "Focus changed · Press ⌘V to paste")
            completion(Self.copy(text) ? hint : "Clipboard unavailable")
            return
        }

        // A successful AXSelectedText write can leave a web editor's document unchanged.
        // Use the editor's real Paste command once, including for nested Electron webviews.
        PasteTransaction.send(wordSpacing ? current.spaced(text) : text, stillFocused: {
            let latest = Destination()
            return !latest.secure && current.matches(latest) && AXIsProcessTrusted()
                && NSWorkspace.shared.frontmostApplication?.processIdentifier == current.pid
        }, post: Self.postPaste, completion: completion)
    }

    private static func postPaste() -> Bool {
        guard CGPreflightPostEventAccess(),
              let source = CGEventSource(stateID: .combinedSessionState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: false)
        else { return false }
        for event in [down, up] {
            event.flags = .maskCommand
            event.post(tap: .cghidEventTap)
        }
        return true
    }
}

// Supply text on demand. If nobody requests it, report that instead of claiming insertion.
// A clipboard manager may also request text, so a read is not proof that the editor accepted it.
final class PasteTransaction: NSObject, NSPasteboardItemDataProvider {
    private let text: String
    private let board: NSPasteboard
    private let saved: [NSPasteboardItem]
    private var written = -1
    private var sent = false
    private var requested = false
    private var completion: ((String?) -> Void)?
    private static var pending: PasteTransaction?

    private init(text: String, board: NSPasteboard, saved: [NSPasteboardItem],
                 completion: @escaping (String?) -> Void) {
        self.text = text
        self.board = board
        self.saved = saved
        self.completion = completion
    }

    static func send(_ text: String, board: NSPasteboard = .general,
                     stillFocused: @escaping () -> Bool, post: @escaping () -> Bool,
                     completion: @escaping (String?) -> Void) {
        if let previous = pending {
            previous.restore()
            previous.finish("Paste interrupted · Check Recents")
        }
        let before = board.changeCount
        guard let saved = snapshot(board), before == board.changeCount else {
            completion("Clipboard in use · Check Recents")
            return
        }
        guard stillFocused() else { completion("Focus changed · Check Recents"); return }
        let task = PasteTransaction(text: text, board: board, saved: saved, completion: completion)
        let item = NSPasteboardItem()
        guard item.setDataProvider(task, forTypes: [.string]), before == board.changeCount else {
            completion("Clipboard unavailable · Check Recents")
            return
        }
        pending = task
        board.clearContents()
        let ok = board.writeObjects([item])
        task.written = board.changeCount
        guard ok else {
            task.restore()
            task.finish("Clipboard unavailable · Check Recents")
            return
        }

        // Allow the Fn release and the pasteboard change to reach the foreground app first.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.09) {
            guard pending === task else { return }
            guard stillFocused(), task.written == board.changeCount else {
                task.restore()
                task.finish("Focus or clipboard changed · Check Recents")
                return
            }
            task.sent = true
            guard post() else {
                task.restore()
                task.finish("Paste unavailable · Check Recents")
                return
            }
            if task.requested { task.finish(nil) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                guard pending === task else { return }
                task.restore()
                task.finish("No paste detected · Copy from Recents")
            }
        }
    }

    func pasteboard(_ pasteboard: NSPasteboard?, item: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType) {
        guard type == .string, item.setString(text, forType: type) else { return }
        DispatchQueue.main.async { [self] in
            requested = true
            if sent { finish(nil) }
        }
    }

    private func finish(_ message: String?) {
        let callback = completion
        completion = nil
        callback?(message)
    }

    static func restoreOnExit() { pending?.restore() }

    private func restore() {
        guard Self.pending === self else { return }
        Self.pending = nil
        guard board.changeCount == written else { return }
        board.clearContents()
        if !saved.isEmpty { board.writeObjects(saved) }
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
