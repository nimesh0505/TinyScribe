import AppKit
import AVFoundation
import ServiceManagement
import SwiftUI

enum Page: String, CaseIterable { case dictate = "Dictate", dictionary = "Dictionary", settings = "Settings" }
enum Phase { case idle, starting, recording, finishing }
struct Note: Identifiable {
    let id = UUID()
    let text: String
    let date = Date()
}

final class Dictation: ObservableObject {
    @Published var page = Page.dictate
    @Published var phase = Phase.idle
    @Published var handsFree = false
    @Published var levels = [Float](repeating: 0, count: 19)
    @Published var elapsed = 0
    @Published var partial = ""
    @Published var message = ""
    @Published var notes: [Note] = []
    @Published var micStatus = AVCaptureDevice.authorizationStatus(for: .audio)
    @Published var trusted = AXIsProcessTrusted()
    @Published var keyWorks = true
    @Published var login = SMAppService.mainApp.status == .enabled
    @Published var loginMessage = ""
    @Published var shortcut: Shortcut {
        didSet {
            press = PressGesture()
            defaults.set(shortcut.rawValue, forKey: "shortcut")
            keyWorks = keys.register(shortcut)
        }
    }
    @Published var automatic: Bool { didSet { defaults.set(automatic, forKey: "automatic") } }
    @Published var preview: Bool { didSet { defaults.set(preview, forKey: "preview") } }
    @Published var format: Formatting {
        didSet {
            defaults.set(format.removeFillers, forKey: "removeFillers")
            defaults.set(format.voiceBreaks, forKey: "voiceBreaks")
            if let data = try? JSONEncoder().encode(format.entries) { defaults.set(data, forKey: "dictionary") }
        }
    }
    var openWindow: () -> Void = {}
    var showOverlay: () -> Void = {}
    var hideOverlay: () -> Void = {}
    var updateIcon: (Bool) -> Void = { _ in }

    private let defaults = UserDefaults.standard
    private let keys = Shortcuts()
    private let mic = Microphone()
    private let transcriber = Transcriber()
    private var press = PressGesture()
    private var recordingID = UUID()
    private var started = Date()
    private var lastBuffer = Date()
    private var timer: Timer?
    private var hideWork: DispatchWorkItem?
    private var destination: Destination?
    private var problem: String?
    private var cancelled = false
    private var localNote = false
    private var capturedFormat = Formatting()

    init() {
        defaults.register(defaults: ["automatic": true, "preview": true, "removeFillers": true, "voiceBreaks": true])
        shortcut = Shortcut(rawValue: defaults.string(forKey: "shortcut") ?? "") ?? .function
        automatic = defaults.bool(forKey: "automatic")
        preview = defaults.bool(forKey: "preview")
        let entries = defaults.data(forKey: "dictionary").flatMap {
            try? JSONDecoder().decode([DictionaryEntry].self, from: $0)
        } ?? []
        format = Formatting(removeFillers: defaults.bool(forKey: "removeFillers"),
                            voiceBreaks: defaults.bool(forKey: "voiceBreaks"), entries: entries)
    }

    var active: Bool { phase == .recording || phase == .starting }
    var busy: Bool { phase != .idle }
    var microphoneOK: Bool { micStatus == .authorized }
    var needsFnAccess: Bool { shortcut == .function && !trusted }
    var showSetup: Bool { !microphoneOK || (automatic && !trusted) || needsFnAccess }
    var duration: String { String(format: "%d:%02d", elapsed / 60, elapsed % 60) }

    func registerShortcut() {
        keys.function.active = { [weak self] in self?.active ?? false }
        keys.function.onAction = { [weak self] action in
            guard let self else { return }
            switch action {
            case .begin: self.start(handsFree: false)
            case .lock: if self.active { self.handsFree = true }
            case .toggle: if !self.busy { self.start(handsFree: true) }
            case .finish: if self.active { self.stop() }
            case .cancel: if self.active && !self.handsFree { self.stop(cancel: true) }
            }
        }
        keys.onEvent = { [weak self] pressed, escape in
            guard let self else { return }
            if escape {
                if pressed { self.stop(cancel: true) }
                return
            }
            let now = ProcessInfo.processInfo.systemUptime
            let action = pressed ? self.press.down(active: self.active, now: now)
                                 : self.press.up(active: self.active, now: now)
            switch action {
            case .start: self.start(handsFree: false)
            case .stop: self.stop()
            case .lock: self.handsFree = true
            case .ignore: break
            }
        }
        keyWorks = keys.register(shortcut)
    }

    func refreshPermissions() {
        let status = AVCaptureDevice.authorizationStatus(for: .audio)
        if micStatus != status { micStatus = status }
        let access = AXIsProcessTrusted()
        if trusted != access {
            trusted = access
            if shortcut == .function && !busy { keyWorks = keys.register(shortcut) }
        }
        let enabled = SMAppService.mainApp.status == .enabled
        if enabled != login { login = enabled }
    }

    func microphonePermission() {
        if micStatus == .notDetermined {
            AVCaptureDevice.requestAccess(for: .audio) { [weak self] _ in
                DispatchQueue.main.async { self?.refreshPermissions() }
            }
        } else {
            openPrivacy("Microphone")
        }
    }

    func pastePermission() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
        openPrivacy("Accessibility")
    }

    private func openPrivacy(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_" + pane) {
            NSWorkspace.shared.open(url)
        }
    }

    func setLogin(_ value: Bool) {
        do {
            if value { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
            loginMessage = SMAppService.mainApp.status == .requiresApproval ? "Approve TinyScribe in Login Items." : ""
        } catch { loginMessage = error.localizedDescription }
        refreshPermissions()
    }

    func start(handsFree: Bool, note: Bool = false) {
        guard !busy else { return }
        refreshPermissions()
        guard microphoneOK else {
            page = .dictate
            openWindow()
            microphonePermission()
            return
        }
        let target = Destination()
        guard !target.secure else { toast("Protected field · Dictation paused"); return }
        let token = UUID()
        recordingID = token
        capturedFormat = format
        destination = target
        localNote = note || target.isSelf
        self.handsFree = handsFree
        partial = ""
        problem = nil
        message = ""
        cancelled = false
        elapsed = 0
        levels = [Float](repeating: 0, count: 19)
        phase = .starting
        updateIcon(true)
        keys.setCancelKey(true)
        hideWork?.cancel()
        showOverlay()
        let fail: (String) -> Void = { [weak self] reason in
            DispatchQueue.main.async {
                guard let self, self.recordingID == token, self.busy else { return }
                self.problem = reason
                self.stop()
            }
        }
        transcriber.begin(format: capturedFormat, preview: preview, update: { [weak self] level, preview in
            DispatchQueue.main.async {
                guard let self, self.recordingID == token, self.active else { return }
                self.lastBuffer = Date()
                if self.phase == .starting {
                    self.started = Date()
                    self.phase = .recording
                }
                self.levels = Array(self.levels.dropFirst()) + [level]
                if let preview { self.partial = String(preview.suffix(160)) }
            }
        }, failure: fail)
        mic.start(samples: { [transcriber] in transcriber.feed($0) }, failure: fail)
        lastBuffer = Date()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self, self.active else { return }
            if -self.lastBuffer.timeIntervalSinceNow > 5 {
                self.problem = "Microphone stopped. Check your input device."
                self.stop()
            } else if self.phase == .recording {
                self.elapsed = Int(-self.started.timeIntervalSinceNow)
                if self.elapsed >= 300 { self.stop() }
            }
        }
        if let timer { RunLoop.main.add(timer, forMode: .common) }
    }

    func stop(cancel: Bool = false) {
        if cancel && busy { cancelled = true }
        guard active else { return }
        phase = .finishing
        timer?.invalidate()
        timer = nil
        let token = recordingID
        // Give the microphone one final buffer after the user's last syllable.
        DispatchQueue.main.asyncAfter(deadline: .now() + (cancel || problem != nil ? 0 : 0.14)) { [self] in
            mic.stop { [self] in
                transcriber.end(cancel: cancel) { [self] result in
                    DispatchQueue.main.async {
                        if self.recordingID == token { self.complete(result) }
                    }
                }
            }
        }
    }

    private func complete(_ result: Result<String, Error>) {
        keys.setCancelKey(false)
        updateIcon(false)
        phase = .idle
        partial = ""
        let target = destination
        destination = nil
        if cancelled { toast("Cancelled"); return }
        if let problem { toast(problem, delay: 4); return }
        do {
            let text = capturedFormat.apply(try result.get())
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                toast("No speech detected"); return
            }
            notes = Array(([Note(text: text)] + notes).prefix(5))
            if localNote {
                page = .dictate
                toast("Added to Recents")
            } else if let target {
                phase = .finishing
                target.deliver(text, automatic: automatic) { [weak self] message in
                    guard let self else { return }
                    self.phase = .idle
                    if let message { self.toast(message, delay: 3) }
                    else { self.hideOverlay() }
                }
            }
        } catch { toast(error.localizedDescription, delay: 4) }
    }

    func copy(_ note: Note) {
        if !busy { toast(Destination.copy(note.text) ? "Copied" : "Clipboard unavailable") }
    }

    func toast(_ text: String, delay: TimeInterval = 1.6) {
        hideWork?.cancel()
        message = text
        showOverlay()
        let hide = DispatchWorkItem { [weak self] in
            self?.hideOverlay()
            self?.message = ""
        }
        hideWork = hide
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: hide)
    }

    func sleep() {
        press = PressGesture()
        keys.function.reset()
        stop(cancel: true)
    }
}
