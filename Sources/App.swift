import SwiftUI

@main
final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let state = Dictation()
    private var panel: Overlay!
    private var window: NSWindow?
    private var item: NSStatusItem!
    private var permissions: Timer?

    static func main() {
        let app = NSApplication.shared
        let delegate = App()
        app.setActivationPolicy(.accessory)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupCommands()
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.menu = NSMenu()
        item.menu?.delegate = self
        updateIcon(false)
        panel = Overlay(state)
        state.updateIcon = { [weak self] in self?.updateIcon($0) }
        state.showOverlay = { [weak self] in
            if let self { self.panel.show(self.state) }
        }
        state.hideOverlay = { [weak self] in self?.panel.hide() }
        state.openWindow = { [weak self] in self?.showWindow() }
        state.registerShortcut()
        // A user can close the window before finishing setup in System Settings.
        let timer = Timer(timeInterval: 1.5, repeats: true) { [weak self] _ in
            guard let self else { return }
            if self.window?.isVisible == true { self.state.refreshPermissions() }
            else if self.state.waitingForFunctionKey { self.state.refreshFunctionKey() }
        }
        timer.tolerance = 0.3
        RunLoop.main.add(timer, forMode: .common)
        permissions = timer
        let center = NSWorkspace.shared.notificationCenter
        for event in [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification,
                      NSWorkspace.screensDidSleepNotification] {
            center.addObserver(self, selector: #selector(sleepNow), name: event, object: nil)
        }
        if !UserDefaults.standard.bool(forKey: "welcomed") || !state.keyWorks || !state.microphoneOK || state.needsFnAccess {
            showWindow()
            UserDefaults.standard.set(true, forKey: "welcomed")
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        permissions?.invalidate()
        PasteTransaction.restoreOnExit()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWindow()
        return true
    }

    @objc private func sleepNow() { state.sleep() }

    private func setupCommands() {
        let menuBar = NSMenu()
        let application = NSMenu()
        application.addItem(withTitle: "Quit TinyScribe", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menuBar.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = application
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        menuBar.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = edit
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        menuBar.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = windowMenu
        NSApp.mainMenu = menuBar
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func add(_ title: String, _ action: Selector?, _ symbol: String = "") {
            let entry = NSMenuItem(title: title, action: action, keyEquivalent: "")
            entry.target = self
            if !symbol.isEmpty { entry.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
            menu.addItem(entry)
        }
        add("TinyScribe   ·   \(state.language.name)   ·   On device", nil)
        menu.addItem(.separator())
        if state.active {
            add("Finish Dictation", #selector(finish), "checkmark.circle")
            add("Cancel Dictation", #selector(cancel), "xmark.circle")
        } else if !state.busy && state.downloading == nil {
            add("Start Dictation    " + (state.keyWorks ? state.shortcut.rawValue : ""), #selector(record), "mic")
            if !state.notes.isEmpty { add("Copy Last Dictation", #selector(copyLast), "doc.on.doc") }
        }
        menu.addItem(.separator())
        add("Open TinyScribe", #selector(home), "waveform")
        if !state.busy {
            add("Dictation Language", nil, "globe")
            let languages = NSMenu()
            menu.items.last?.submenu = languages
            if state.downloading == nil {
                for option in SpeechLanguage.all where state.installedPacks.contains(option.pack) {
                    let item = languages.addItem(withTitle: option.name, action: #selector(selectLanguage(_:)), keyEquivalent: "")
                    item.target = self
                    item.representedObject = option.id
                    item.state = option == state.language ? .on : .off
                }
                languages.addItem(.separator())
            }
            languages.addItem(withTitle: state.downloading == nil ? "Manage Languages…" : "View Download…",
                              action: #selector(manageLanguages), keyEquivalent: "").target = self
        }
        add("Dictionary", #selector(dictionary), "character.book.closed")
        add("Settings…", #selector(settings), "gearshape")
        menu.addItem(.separator())
        add("Quit TinyScribe", #selector(quit))
    }

    @objc private func selectLanguage(_ sender: NSMenuItem) {
        guard let code = sender.representedObject as? String,
              let choice = SpeechLanguage.all.first(where: { $0.id == code }) else { return }
        state.chooseLanguage(choice)
    }

    @objc private func manageLanguages() { state.showLanguages = true; showWindow() }
    @objc private func home() { state.showLanguages = state.downloading != nil; state.page = .dictate; showWindow() }
    @objc private func dictionary() { state.showLanguages = state.downloading != nil; state.page = .dictionary; showWindow() }
    @objc private func settings() { state.showLanguages = state.downloading != nil; state.page = .settings; showWindow() }
    @objc private func record() { state.start(mode: .toggle) }
    @objc private func finish() { state.stop() }
    @objc private func cancel() { state.stop(cancel: true) }
    @objc private func copyLast() { if let note = state.notes.first { state.copy(note) } }
    @objc private func quit() { NSApp.terminate(nil) }

    private func updateIcon(_ active: Bool) {
        let image = NSImage(systemSymbolName: active ? "record.circle.fill" : "waveform", accessibilityDescription: "TinyScribe")
        item.button?.image = image
        item.button?.contentTintColor = active ? .systemRed : nil
        item.button?.toolTip = active ? "TinyScribe is listening" : "TinyScribe · \(state.language.name) dictation"
    }

    private func showWindow() {
        state.refreshPermissions()
        if window == nil {
            let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 594, height: 552),
                               styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                               backing: .buffered, defer: false)
            win.title = "TinyScribe"
            win.titlebarAppearsTransparent = true
            win.titleVisibility = .hidden
            win.isReleasedWhenClosed = false
            win.isMovableByWindowBackground = true
            win.contentView = NSHostingView(rootView: MainView(app: state))
            win.center()
            window = win
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
