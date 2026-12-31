import AppKit
import Carbon.HIToolbox

enum RecordingMode {
    case hold, toggle, untilCheckmark

    func reachedLimit(seconds: Int) -> Bool {
        self != .untilCheckmark && seconds >= 300
    }
}

// A tap toggles hands-free mode. A hold records only while the physical Fn key is down.
// Compare the system key-down count to ignore chords without reading any typed keys.
struct FunctionPress {
    enum Action: Equatable { case begin, lock, finish, cancel, toggle, handsFree }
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

// Only Fn + Space is consumed. Pass other keys through without reading their text.
struct FunctionSpace {
    private(set) var consuming = false

    mutating func handle(down: Bool, repeated: Bool, flags: NSEvent.ModifierFlags,
                         fnHeld: Bool) -> (consume: Bool, start: Bool) {
        if !down {
            defer { consuming = false }
            return (consuming, false)
        }
        if repeated { return (consuming, false) }
        consuming = (fnHeld || flags.contains(.function))
            && flags.intersection([.command, .option, .control, .shift]).isEmpty
        return (consuming, consuming)
    }
}

final class FunctionKey {
    private let localOnly: Bool
    init(localOnly: Bool = false) { self.localOnly = localOnly }

    private var global: Any?
    private var local: Any?
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var press = FunctionPress()
    private var space = FunctionSpace()
    var active: () -> Bool = { false }
    var onAction: (FunctionPress.Action) -> Void = { _ in }
    var supportsGlobalSpace: Bool {
        guard let tap else { return false }
        return CFMachPortIsValid(tap) && CGEvent.tapIsEnabled(tap: tap)
    }

    // Check the actual listener each time. Permission can change during a recording or
    // before macOS is ready to create a tap. Reinstalling mid-gesture loses Fn-up.
    func needsRegistration(trusted: Bool, busy: Bool) -> Bool {
        guard !busy, press.downAt == nil, !space.consuming else { return false }
        return trusted ? !supportsGlobalSpace : tap != nil
    }

    private var keyCount: UInt32 {
        localOnly ? 0 : CGEventSource.counterForEventType(.combinedSessionState, eventType: .keyDown)
    }

    func install() -> Bool {
        uninstall()
        if !localOnly, AXIsProcessTrusted(), installTap() { return true }
        // Keep Fn available in the app while macOS is waiting for Accessibility approval.
        local = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .keyDown, .keyUp]) { [weak self] event in
            guard let self else { return event }
            if event.type == .flagsChanged {
                self.modifier(code: event.keyCode, flags: event.modifierFlags, time: event.timestamp)
            } else if event.keyCode == kVK_Space,
                      self.spaceEvent(down: event.type == .keyDown, repeated: event.isARepeat, flags: event.modifierFlags) {
                return nil
            }
            return event
        }
        if localOnly { return local != nil }
        global = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            self?.modifier(code: event.keyCode, flags: event.modifierFlags, time: event.timestamp)
        }
        return local != nil && global != nil
    }

    private func installTap() -> Bool {
        let mask = [CGEventType.flagsChanged, .keyDown, .keyUp].reduce(CGEventMask(0)) {
            $0 | (CGEventMask(1) << $1.rawValue)
        }
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
            options: .defaultTap, eventsOfInterest: mask, callback: { _, type, event, context in
                let original = Unmanaged.passUnretained(event)
                guard let context else { return original }
                let owner = Unmanaged<FunctionKey>.fromOpaque(context).takeUnretainedValue()
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    owner.reset()
                    if let port = owner.tap { CGEvent.tapEnable(tap: port, enable: true) }
                    owner.emit(.cancel)
                    return original
                }
                return owner.handle(type, event) ? nil : original
            }, userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return false }
        guard let source = CFMachPortCreateRunLoopSource(nil, tap, 0) else {
            CFMachPortInvalidate(tap)
            return false
        }
        self.tap = tap
        self.source = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        let code = UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode))
        if type != .flagsChanged && code != kVK_Space { return false }
        let flags = NSEvent.ModifierFlags(rawValue: UInt(event.flags.rawValue))
        if type == .flagsChanged {
            modifier(code: code, flags: flags, time: TimeInterval(event.timestamp) / 1_000_000_000)
            return false
        }
        return spaceEvent(down: type == .keyDown,
                          repeated: event.getIntegerValueField(.keyboardEventAutorepeat) != 0, flags: flags)
    }

    private func spaceEvent(down: Bool, repeated: Bool, flags: NSEvent.ModifierFlags) -> Bool {
        // Trust event order. On a fast chord macOS may already report Fn released by
        // the time we receive Space-down, even though Fn-up is still queued.
        let held = press.downAt != nil
        let result = space.handle(down: down, repeated: repeated, flags: flags, fnHeld: held)
        if result.start {
            // Invalidate the delayed hold and ignore the matching Fn release in either release order.
            press = FunctionPress()
            emit(.handsFree)
        }
        return result.consume
    }

    private func emit(_ action: FunctionPress.Action) {
        // Do not start the microphone or perform accessibility lookups inside the system event callback.
        DispatchQueue.main.async { [weak self] in self?.onAction(action) }
    }

    private func modifier(code: UInt16, flags: NSEvent.ModifierFlags, time: TimeInterval) {
        let previous = press.downAt
        if let action = press.change(code: code, flags: flags, time: time, keyCount: keyCount, active: active()) {
            emit(action)
        }
        guard previous == nil, let start = press.downAt else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + FunctionPress.chordDelay) { [weak self] in
            guard let self, let action = self.press.beginIfHeld(start: start, keyCount: self.keyCount) else { return }
            self.onAction(action)
        }
    }

    func uninstall() {
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        tap = nil
        source = nil
        if let local { NSEvent.removeMonitor(local) }
        if let global { NSEvent.removeMonitor(global) }
        local = nil
        global = nil
        reset()
    }

    func reset() {
        press = FunctionPress()
        space = FunctionSpace()
    }

    deinit { uninstall() }
}
