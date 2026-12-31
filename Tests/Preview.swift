import SwiftUI

@main
struct PreviewTests {
    @MainActor static func capture<V: View>(_ view: V, name: String, width: CGFloat, height: CGFloat, dark: Bool = false) throws {
        let frame = NSRect(x: 0, y: 0, width: width, height: height)
        let win = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        win.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        win.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: view.environment(\.controlActiveState, .key))
        win.contentView = host
        host.frame = frame
        host.layoutSubtreeIfNeeded()
        win.displayIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.12))
        let rep = host.bitmapImageRepForCachingDisplay(in: frame)!
        host.cacheDisplay(in: frame, to: rep)
        try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: ".build/\(name).png"))
        win.close()
    }
    @MainActor static func main() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.applicationIconImage = NSImage(contentsOfFile: ".build/AppIcon.iconset/icon_128x128.png")
        let state = Dictation()
        state.trusted = false
        state.micStatus = .notDetermined
        try capture(MainView(app: state), name: "setup", width: 594, height: 552)
        state.trusted = true
        state.micStatus = .authorized
        state.notes = [
            Note(text: "Could we move the design review to Thursday? I'll send the updated mockups this afternoon."),
            Note(text: "The TinyScribe notes are in GitHub.\n\nPlease check the setup steps before the demo.")
        ]
        try capture(MainView(app: state), name: "ready", width: 594, height: 552, dark: true)
        state.showLanguages = true
        try capture(MainView(app: state), name: "languages", width: 594, height: 552)
        try capture(MainView(app: state), name: "languages-dark", width: 594, height: 552, dark: true)
        state.showLanguages = false
        state.page = .settings
        try capture(MainView(app: state), name: "settings", width: 594, height: 552)
        state.format.entries = [
            DictionaryEntry(spoken: "tiny scribe", written: "TinyScribe"),
            DictionaryEntry(spoken: "git hub", written: "GitHub"),
            DictionaryEntry(spoken: "swift you eye", written: "SwiftUI")
        ]
        state.page = .dictionary
        try capture(MainView(app: state), name: "dictionary", width: 594, height: 552)
        state.phase = .recording
        state.mode = .untilCheckmark
        state.elapsed = 14
        state.partial = "Could we move the design review to Thursday?"
        state.levels = (0..<13).map { abs(sin(Float($0) * 0.77) * cos(Float($0) * 0.18)) }
        try capture(VStack(spacing: 5) { Caption(app: state); RecordingBar(app: state) }, name: "hud", width: 368, height: 80)
    }
}
