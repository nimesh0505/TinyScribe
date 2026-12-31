import AppKit
import Carbon.HIToolbox

// A tap toggles hands-free mode. A hold records only while the physical Fn key is down.
// Compare the system key-down count to ignore chords without reading any typed keys.
struct FunctionPress {
    enum Action: Equatable { case begin, lock, finish, cancel, toggle }
    private(set) var downAt: TimeInterval?
    private var initialKeys: UInt32 = 0
    private var began = false
    private var alreadyRecording = false
    static let chordDelay: TimeInterval = 0.10

    mutating func change(code: UInt16, flags: NSEvent.ModifierFlags, time: TimeInterval,
                         keyCount: UInt32, active: Bool) -> Action? {
        let otherModifiers = !flags.intersection([.option, .command, .control, .shift]).isEmpty
        let function = code == kVK_Function
        if let start = downAt {
            if otherModifiers || keyCount != initialKeys {
                let action: Action? = began ? .cancel : nil
                self = Self()
                return action
            }
            guard function && !flags.contains(.function) else { return nil }
            defer { self = Self() }
            if alreadyRecording { return active ? .finish : nil }
            if !began { return time - start < PressGesture.holdThreshold ? .toggle : nil }
            return time - start < PressGesture.holdThreshold ? .lock : .finish
        }
        guard function, flags.contains(.function), !otherModifiers else { return nil }
        downAt = time
        initialKeys = keyCount
        alreadyRecording = active
        return nil
    }

    mutating func beginIfHeld(start: TimeInterval, keyCount: UInt32) -> Action? {
        guard downAt == start, !began, !alreadyRecording else { return nil }
        guard initialKeys == keyCount else { self = Self(); return nil }
        began = true
        return .begin
    }
}

final class FunctionKey {
    private var global: Any?
    private var local: Any?
    private var press = FunctionPress()
    var active: () -> Bool = { false }
    var onAction: (FunctionPress.Action) -> Void = { _ in }

    private var keyCount: UInt32 {
        CGEventSource.counterForEventType(.combinedSessionState, eventType: .keyDown)
    }

    func install() -> Bool {
        uninstall()
        local = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            self?.received(event)
            return event
        }
        global = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            self?.received(event)
        }
        return local != nil && global != nil
    }

    func uninstall() {
        if let local { NSEvent.removeMonitor(local) }
        if let global { NSEvent.removeMonitor(global) }
        local = nil
        global = nil
        reset()
    }

    func reset() { press = FunctionPress() }

    private func received(_ event: NSEvent) {
        let previous = press.downAt
        if let action = press.change(code: event.keyCode, flags: event.modifierFlags, time: event.timestamp,
                                     keyCount: keyCount, active: active()) {
            onAction(action)
        }
        guard previous == nil, let start = press.downAt else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + FunctionPress.chordDelay) { [weak self] in
            guard let self, let action = self.press.beginIfHeld(start: start, keyCount: self.keyCount) else { return }
            self.onAction(action)
        }
    }

    deinit { uninstall() }
}
