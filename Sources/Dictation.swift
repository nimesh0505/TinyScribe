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
    @Published var showLanguages = false
    @Published private(set) var language = ModelLibrary.standard.preferred(UserDefaults.standard.string(forKey: "dictationLanguage"))
    @Published private(set) var installedPacks = ModelLibrary.standard.installed.union([SpeechLanguage.english.pack])
    @Published private(set) var downloading: SpeechLanguage?
    @Published private(set) var packProgress: Double = 0
    @Published var languageError = ""
    private var downloadTask: Task<Void, Never>?
    @Published var phase = Phase.idle {
        didSet {
            if phase == .idle && oldValue != .idle { refreshFunctionKey() }
        }
    }
    @Published var mode = RecordingMode.hold
    var handsFree: Bool { mode != .hold }
    @Published private(set) var spaceUnavailable = false
    @Published var levels = [Float](repeating: 0, count: 13)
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
            installShortcut()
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

    func chooseLanguage(_ choice: SpeechLanguage) {
        guard !busy, downloading == nil else { return }
        languageError = ""
        let library = ModelLibrary.standard
        if library.available(choice.pack) {
            activate(choice)
            return
        }
        guard !choice.pack.bundled else {
            languageError = "Built-in model missing. Reinstall TinyScribe."
            return
        }
        downloading = choice
        packProgress = 0
        downloadTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                self.installedPacks = library.installed
                self.downloading = nil
                self.downloadTask = nil
            }
            do {
                try await library.download(choice) { [weak self] fraction in
                    Task { @MainActor in
                        if self?.downloading == choice { self?.packProgress = fraction }
                    }
                }
                try Task.checkCancellation()
                self.activate(choice)
            } catch {
                if !Task.isCancelled { self.languageError = error.localizedDescription }
            }
        }
    }

    private func activate(_ choice: SpeechLanguage) {
        language = choice
        defaults.set(choice.id, forKey: "dictationLanguage")
        showLanguages = false
        updateIcon(false)
    }

    func cancelDownload() { downloadTask?.cancel() }

    func removePack(_ pack: ModelPack) {
        guard !busy, downloading == nil, language.pack != pack else { return }
        languageError = ""
        do { try ModelLibrary.standard.remove(pack) }
        catch { languageError = error.localizedDescription }
        installedPacks = ModelLibrary.standard.installed
    }

    private func installShortcut() {
        keyWorks = keys.register(shortcut)
        spaceUnavailable = shortcut == .function && trusted && !keys.function.supportsGlobalSpace
    }

    func registerShortcut() {
        keys.function.active = { [weak self] in self?.active ?? false }
        keys.function.onAction = { [weak self] action in
            guard let self else { return }
            if self.active && self.mode == .untilCheckmark { return }
            switch action {
            case .handsFree:
                if self.active { self.mode = .untilCheckmark }
                else if !self.busy { self.start(mode: .untilCheckmark) }
            case .begin: self.start(mode: .hold)
            case .lock: if self.active { self.mode = .toggle }
            case .toggle: if !self.busy { self.start(mode: .toggle) }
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
            case .start: self.start(mode: .hold)
            case .stop: self.stop()
            case .lock: self.mode = .toggle
            case .ignore: break
            }
        }
        installShortcut()
    }

    var waitingForFunctionKey: Bool {
        shortcut == .function && (!trusted || !keys.function.supportsGlobalSpace)
    }

    func refreshFunctionKey() {
        let access = AXIsProcessTrusted()
        if trusted != access { trusted = access }
        guard shortcut == .function else { return }
        if keys.function.needsRegistration(trusted: access, busy: busy) {
            installShortcut()
        }
        let missing = access && !keys.function.supportsGlobalSpace
        if spaceUnavailable != missing { spaceUnavailable = missing }
    }

    func refreshPermissions() {
        let status = AVCaptureDevice.authorizationStatus(for: .audio)
        if micStatus != status { micStatus = status }
        refreshFunctionKey()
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

    func start(mode: RecordingMode, note: Bool = false) {
        guard !busy, downloading == nil else { return }
        showLanguages = false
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
        capturedFormat = format.forLanguage(language)
        destination = target
        localNote = note || target.isSelf
        self.mode = mode
        partial = ""
        problem = nil
        message = ""
        cancelled = false
        elapsed = 0
        levels = [Float](repeating: 0, count: 13)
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
        transcriber.begin(language: language, format: capturedFormat, preview: preview, update: { [weak self] level, preview in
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
                if self.mode.reachedLimit(seconds: self.elapsed) { self.stop() }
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
                target.deliver(text, automatic: automatic, wordSpacing: language.usesWordSpaces) { [weak self] message in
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
