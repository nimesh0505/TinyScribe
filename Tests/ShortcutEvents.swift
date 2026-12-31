import AppKit
import Carbon.HIToolbox

@main
struct ShortcutEvents {
    static func exerciseFn() {
        let fn = UInt16(kVK_Function)
        var press = FunctionPress()
        func send(_ time: Double, _ flags: NSEvent.ModifierFlags, code: UInt16 = UInt16(kVK_Function),
                  count: UInt32 = 12, active: Bool = false) -> FunctionPress.Action? {
            press.change(code: code, flags: flags, time: time, keyCount: count, active: active)
        }
        precondition(send(0, .function, code: UInt16(kVK_F1)) == nil && press.downAt == nil)
        precondition(send(0, [.function,.command]) == nil && press.downAt == nil)
        precondition(send(1, .function) == nil)
        precondition(send(1.06, []) == .toggle)
        precondition(press.beginIfHeld(start: 1, keyCount: 12) == nil)
        precondition(send(2, .function, active: true) == nil)
        precondition(send(2.13, [], active: true) == .finish)
        precondition(send(3, .function) == nil)
        precondition(press.beginIfHeld(start: 3, keyCount: 12) == .begin)
        precondition(send(3.2, [], active: true) == .lock)
        precondition(send(4, [.function,.capsLock]) == nil)
        precondition(press.beginIfHeld(start: 4, keyCount: 12) == .begin)
        precondition(send(5.5, .capsLock, active: true) == .finish)
        precondition(send(6, .function) == nil)
        precondition(press.beginIfHeld(start: 6, keyCount: 13) == nil)
        precondition(send(6.2, [], count: 13) == nil)
        precondition(send(7, .function) == nil)
        precondition(press.beginIfHeld(start: 7, keyCount: 12) == .begin)
        precondition(send(7.2, [], count: 13, active: true) == .cancel)
        precondition(send(8, .function, active: true) == nil)
        precondition(send(8.1, [.function, .shift], code: UInt16(kVK_Shift), active: true) == nil)
        precondition(send(8.3, [], active: true) == nil)
        precondition(send(9, .function, code: fn) == nil)
        precondition(send(9.05, [], count: 13) == nil)
        print("Fn gesture tests passed for taps, holds, modifier combinations, and key chords.")
    }

    static func main() {
        NSApplication.shared.setActivationPolicy(.accessory)
        exerciseFn()
        let keys = Shortcuts()
        var actions: [FunctionPress.Action] = []
        keys.function.onAction = { actions.append($0) }
        func sendFn(_ down: Bool, _ time: Double) {
            let event = NSEvent.keyEvent(with: .flagsChanged, location: .zero, modifierFlags: down ? .function : [],
                timestamp: time, windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "",
                isARepeat: false, keyCode: UInt16(kVK_Function))!
            NSApp.sendEvent(event)
        }
        precondition(keys.register(.function))
        sendFn(true, 1)
        sendFn(false, 1.05)
        sendFn(true, 2)
        RunLoop.main.run(until: Date().addingTimeInterval(0.20))
        sendFn(false, 2.65)
        precondition(actions == [.toggle, .begin, .finish], "Fn events: \(actions)")
        print("AppKit Fn modifier monitor received tap and hold events.")

        var messages: [String] = []
        keys.onEvent = { pressed, cancel in messages.append(cancel ? "cancel" : pressed ? "down" : "up") }
        precondition(keys.register(.controlOption))
        sendFn(true, 3)
        sendFn(false, 3.05)
        precondition(actions.count == 3, "Fn must be unregistered after selecting a different shortcut.")
        keys.setCancelKey(true)
        for (kind, key) in [(kEventHotKeyPressed, 1), (kEventHotKeyReleased, 1), (kEventHotKeyPressed, 2)] {
            var event: EventRef?
            var id = EventHotKeyID(signature: 0x54534352, id: UInt32(key))
            precondition(CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kind), GetCurrentEventTime(), 0, &event) == noErr)
            precondition(SetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                           MemoryLayout<EventHotKeyID>.size, &id) == noErr)
            precondition(SendEventToEventTarget(event, GetApplicationEventTarget()) == noErr)
            ReleaseEvent(event)
        }
        keys.setCancelKey(false)
        precondition(messages == ["down", "up", "cancel"])
        print("Carbon registration and local press, release and cancel events passed.")
    }
}
