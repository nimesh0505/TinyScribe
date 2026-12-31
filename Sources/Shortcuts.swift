import AppKit
import Carbon.HIToolbox

enum Shortcut: String, CaseIterable, Identifiable {
    case function = "Fn"
    case controlOption = "⌃ ⌥ Space"
    case controlShift = "⌃ ⇧ Space"
    case optionShift = "⌥ ⇧ Space"
    case commandShiftD = "⇧ ⌘ D"
    case f6 = "F6"
    var id: String { rawValue }

    var keys: (Int, Int)? {
        switch self {
        case .function: nil
        case .controlOption: (kVK_Space, controlKey | optionKey)
        case .controlShift: (kVK_Space, controlKey | shiftKey)
        case .optionShift: (kVK_Space, optionKey | shiftKey)
        case .commandShiftD: (kVK_ANSI_D, cmdKey | shiftKey)
        case .f6: (kVK_F6, 0)
        }
    }

    var label: String {
        switch self {
        case .function: "Fn / Globe"
        case .controlOption: "Control + Option + Space"
        case .controlShift: "Control + Shift + Space"
        case .optionShift: "Option + Shift + Space"
        case .commandShiftD: "Shift + Command + D"
        case .f6: "F6"
        }
    }
}

struct PressGesture {
    static let holdThreshold: TimeInterval = 0.38
    enum Action { case start, stop, lock, ignore }
    private var downAt: TimeInterval?
    private var stopping = false

    mutating func down(active: Bool, now: TimeInterval) -> Action {
        guard downAt == nil else { return .ignore }
        downAt = now
        stopping = active
        return active ? .stop : .start
    }

    mutating func up(active: Bool, now: TimeInterval) -> Action {
        defer { downAt = nil }
        guard let downAt, active, !stopping else { return .ignore }
        return now - downAt < Self.holdThreshold ? .lock : .stop
    }
}

// Carbon shortcuts handle combinations and Escape. Fn alone arrives as a modifier change.
final class Shortcuts {
    let function: FunctionKey
    private var handler: EventHandlerRef?
    private var key: EventHotKeyRef?
    private var escape: EventHotKeyRef?
    private static let signature: OSType = 0x54534352
    var onEvent: ((Bool, Bool) -> Void)?

    init(function: FunctionKey = FunctionKey()) {
        self.function = function
        var types = [kEventHotKeyPressed, kEventHotKeyReleased].map {
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0))
        }
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID), nil,
                                           MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard status == noErr, id.signature == Shortcuts.signature else { return OSStatus(eventNotHandledErr) }
            let owner = Unmanaged<Shortcuts>.fromOpaque(context).takeUnretainedValue()
            owner.onEvent?(GetEventKind(event) == kEventHotKeyPressed, id.id == 2)
            return noErr
        }, 2, &types, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    func register(_ shortcut: Shortcut) -> Bool {
        if let key { UnregisterEventHotKey(key) }
        key = nil
        function.uninstall()
        guard let (code, modifiers) = shortcut.keys else { return function.install() }
        return handler != nil && RegisterEventHotKey(UInt32(code), UInt32(modifiers),
            EventHotKeyID(signature: Self.signature, id: 1), GetApplicationEventTarget(), 0, &key) == noErr
    }

    func setCancelKey(_ enabled: Bool) {
        if let escape { UnregisterEventHotKey(escape) }
        escape = nil
        if enabled {
            RegisterEventHotKey(UInt32(kVK_Escape), 0, EventHotKeyID(signature: Self.signature, id: 2),
                                GetApplicationEventTarget(), 0, &escape)
        }
    }

    deinit {
        if let key { UnregisterEventHotKey(key) }
        if let escape { UnregisterEventHotKey(escape) }
        if let handler { RemoveEventHandler(handler) }
    }
}
