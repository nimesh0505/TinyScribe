import SwiftUI
import AVFoundation

enum Palette {
    private static func adaptive(_ light: Int, _ dark: Int) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat((hex >> 8) & 255) / 255,
                           blue: CGFloat(hex & 255) / 255, alpha: 1)
        })
    }

    static let canvas = adaptive(0xf5f6fc, 0x111426)
    static let card = adaptive(0xffffff, 0x1c2138)
    static let accent = adaptive(0x5043c8, 0xb7b6ff)
    static let soft = adaptive(0xe8e9ff, 0x303456)
    static let button = adaptive(0x5747d6, 0x6556da)
    static let ready = adaptive(0x0c8968, 0x5cdcbc)
    static let midnight = Color(red: 0.075, green: 0.086, blue: 0.18)
    static let wave = Color(red: 0.72, green: 0.73, blue: 1)
}

private struct ActionButton: ButtonStyle {
    @Environment(\.isEnabled) var enabled
    var primary = true
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 13, weight: .semibold))
            .padding(.horizontal, 15).frame(height: 33)
            .foregroundStyle(primary ? Color.white : Color.primary)
            .background(primary ? Palette.button : Palette.soft, in: Capsule())
            .opacity(!enabled ? 0.5 : configuration.isPressed ? 0.65 : 1)
            .contentShape(Capsule())
    }
}

private struct Card<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View {
        VStack(spacing: 0, content: content)
            .padding(.horizontal, 17)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(.primary.opacity(0.07)))
    }
}

private struct Row<Content: View>: View {
    let icon: String
    let title: String
    let detail: String
    @ViewBuilder var content: () -> Content
    var body: some View {
        HStack(spacing: 13) {
            Image(systemName: icon).font(.system(size: 16, weight: .medium)).frame(width: 22)
                .foregroundStyle(Palette.accent)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 14, weight: .medium))
                Text(detail).font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            content()
        }.frame(minHeight: 58)
    }
}

private struct Keycaps: View {
    let keys: String
    var body: some View {
        HStack(spacing: 4) {
            ForEach(keys.split(separator: " "), id: \.self) { key in
                HStack(spacing: 4) {
                    if key == "Fn" { Image(systemName: "globe").font(.system(size: 11)) }
                    Text(String(key))
                }
                .font(.system(size: 12, weight: .medium))
                .padding(.horizontal, 8).frame(minWidth: 25, minHeight: 25)
                .foregroundStyle(Palette.accent)
                .background(Palette.soft, in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Palette.accent.opacity(0.15), lineWidth: 0.7))
            }
        }.fixedSize()
    }
}

struct MainView: View {
    @ObservedObject var app: Dictation
    var body: some View {
        Group {
            if app.showLanguages {
                LanguagePicker(app: app)
            } else {
                dashboard
            }
        }
        .padding(.horizontal, 22).padding(.top, 34).padding(.bottom, 20)
        .frame(width: 594, height: 552, alignment: .top)
        .background(Palette.canvas)
        .tint(Palette.accent)
        .ignoresSafeArea()
    }

    private var dashboard: some View {
        VStack(spacing: 16) {
            HStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 34, height: 34)
                Text("TinyScribe").font(.system(size: 19, weight: .semibold, design: .rounded))
                Spacer()
                HStack(spacing: 2) {
                    ForEach(Page.allCases, id: \.self) { page in
                        Button {
                            app.page = page
                        } label: {
                            Text(page.rawValue).font(.system(size: 13, weight: .medium))
                                .padding(.horizontal, 13).frame(height: 29)
                                .foregroundStyle(app.page == page ? Palette.accent : Color.secondary)
                                .background(app.page == page ? Palette.card : .clear, in: Capsule())
                                .contentShape(Capsule())
                        }.buttonStyle(.plain)
                    }
                }.padding(3).background(Palette.soft, in: Capsule())
            }
            switch app.page {
            case .dictate: Home(app: app)
            case .dictionary: DictionaryView(app: app)
            case .settings: SettingsView(app: app); Spacer(minLength: 0)
            }
        }
    }
}

private struct LanguageButton: View {
    @ObservedObject var app: Dictation
    var body: some View {
        Button {
            app.languageError = ""
            app.showLanguages = true
        } label: {
            HStack(spacing: 7) {
                Image(systemName: "globe")
                Text(app.language.name).lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold))
            }
            .font(.system(size: 13, weight: .semibold))
            .padding(.horizontal, 12).frame(height: 29)
            .foregroundStyle(Palette.accent).background(Palette.soft, in: Capsule())
            .contentShape(Capsule())
        }.buttonStyle(.plain).disabled(app.busy).help("Change dictation language")
    }
}

private struct Home: View {
    @ObservedObject var app: Dictation

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 7) {
                Circle().fill(app.showSetup ? Color.orange : Palette.ready).frame(width: 7, height: 7)
                Text(app.showSetup ? "Finish setup" : (app.active ? "Listening" : (app.automatic ? "Ready to type" : "Ready to copy")))
                    .fontWeight(.medium)
                Spacer()
                LanguageButton(app: app)
            }.font(.system(size: 12)).foregroundStyle(.secondary).padding(.horizontal, 3)
            Card {
                Row(icon: "mic", title: "Hold to talk",
                    detail: app.automatic ? "Release to insert at the cursor." : "Release to copy, then press ⌘V.") {
                    Keycaps(keys: app.shortcut.rawValue)
                }
                Divider()
                Row(icon: "lock.open", title: "Hands-free",
                    detail: app.shortcut == .function ? "Press once, then click ✓ to finish." : "Tap to start. Tap again or click ✓ to finish.") {
                    Keycaps(keys: app.shortcut == .function ? "Fn Space" : app.shortcut.rawValue)
                }
            }
            if app.spaceUnavailable {
                Button("Fn + Space is unavailable. Check Accessibility or use tap-to-toggle.") {
                    app.pastePermission()
                }.buttonStyle(.plain).foregroundStyle(.orange)
            } else if !app.keyWorks {
                Button("Shortcut unavailable. Choose another in Settings.") { app.page = .settings }
                    .buttonStyle(.plain).foregroundStyle(.orange)
            }
            if app.showSetup {
                Card {
                    Row(icon: "mic", title: "Microphone", detail: app.microphoneOK ? "Ready when you press the shortcut." : "Allow TinyScribe to hear you while you dictate.") {
                        if app.microphoneOK {
                            Label("Allowed", systemImage: "checkmark.circle.fill").foregroundStyle(Palette.accent)
                        } else {
                            Button(app.micStatus == .notDetermined ? "Allow microphone" : "Open Settings") {
                                app.microphonePermission()
                            }.buttonStyle(ActionButton())
                        }
                    }
                    Divider()
                    Row(icon: app.needsFnAccess ? "globe" : "text.cursor",
                        title: app.needsFnAccess ? "Use Fn in other apps" : "Insert at the cursor",
                        detail: app.needsFnAccess ? "Enable TinyScribe in Accessibility." :
                            (app.trusted && app.automatic ? "Automatic insertion is ready." : "Allow Accessibility, or use ⌘V to paste manually.")) {
                        if app.trusted && app.automatic {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.accent)
                        } else if !app.automatic && !app.needsFnAccess {
                            Text("Copy only").foregroundStyle(.secondary)
                        } else {
                            Button(app.needsFnAccess ? "Allow Accessibility" : "Set up auto-paste") { app.pastePermission() }.buttonStyle(ActionButton(primary: false))
                        }
                    }
                }
            }
            HStack(spacing: 12) {
                Text("Recents").font(.system(size: 15, weight: .semibold))
                if !app.notes.isEmpty {
                    Button("Clear") { app.notes.removeAll() }.buttonStyle(.plain).foregroundStyle(.secondary)
                }
                Spacer()
                if app.microphoneOK {
                    Button {
                        if app.active { app.stop() } else { app.start(mode: .toggle, note: true) }
                    } label: {
                        Label(app.busy ? "Finish" : "Dictate a note", systemImage: app.busy ? "stop.fill" : "mic.fill")
                    }.buttonStyle(ActionButton()).disabled(app.phase == .finishing)
                }
            }.frame(height: 33)
            if app.notes.isEmpty {
                VStack(spacing: 9) {
                    Image(systemName: "text.alignleft").font(.system(size: 19)).foregroundStyle(.secondary)
                    Text("Your last five dictations stay here until you quit.")
                        .font(.system(size: 13)).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 15))
            } else {
                ScrollView {
                    Card {
                        ForEach(app.notes) { note in
                            if note.id != app.notes.first?.id { Divider() }
                            HStack(alignment: .top, spacing: 12) {
                                Text(note.date, style: .time).font(.caption).foregroundStyle(.secondary)
                                Text(note.text).textSelection(.enabled).lineSpacing(2).frame(maxWidth: .infinity, alignment: .leading)
                                Button { app.copy(note) } label: { Image(systemName: "doc.on.doc") }
                                    .help("Copy dictation").buttonStyle(.plain).disabled(app.busy)
                            }.padding(.vertical, 14)
                        }
                    }.padding(1)
                }
            }
        }
    }
}

private struct SettingsView: View {
    @ObservedObject var app: Dictation
    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Card {
                Row(icon: "keyboard", title: "Dictation shortcut",
                    detail: app.needsFnAccess ? "Allow Accessibility for Fn outside TinyScribe." :
                        (app.keyWorks ? (app.shortcut == .function ? "Fn + Space for hands-free  ·  Esc cancels" : app.shortcut.label + "  ·  Esc cancels") : "In use by another app. Try a different shortcut.")) {
                    if app.needsFnAccess { Button("Allow") { app.pastePermission() } }
                    Picker("Shortcut", selection: $app.shortcut) {
                        ForEach(Shortcut.allCases) { Text($0.rawValue).tag($0) }
                    }.labelsHidden().frame(width: 141)
                }
                Divider()
                Row(icon: "text.cursor", title: "Auto-paste", detail: app.trusted || !app.automatic ? "When off, press ⌘V to paste the copied text." : "Needs Accessibility. Until then, press ⌘V to paste.") {
                    if !app.trusted && app.automatic { Button("Allow") { app.pastePermission() } }
                    Toggle("Auto-paste", isOn: $app.automatic).labelsHidden()
                }
                Divider()
                Row(icon: "captions.bubble", title: "Live preview", detail: "Show words above the recording bar as you speak.") {
                    Toggle("Live preview", isOn: $app.preview).labelsHidden()
                }
            }
            Card {
                Row(icon: "wand.and.stars", title: "Remove fillers", detail: app.language.isEnglish ? "Clean up “um”, “uh” and “erm” before inserting text." : "Available for English dictation.") {
                    Toggle("Remove fillers", isOn: app.language.isEnglish ? $app.format.removeFillers : .constant(false))
                        .labelsHidden().disabled(!app.language.isEnglish)
                }
                Divider()
                Row(icon: "return", title: "Spoken line breaks", detail: app.language.isEnglish ? "Say “new line” or “new paragraph” to format text." : "Available for English dictation.") {
                    Toggle("Spoken line breaks", isOn: app.language.isEnglish ? $app.format.voiceBreaks : .constant(false))
                        .labelsHidden().disabled(!app.language.isEnglish)
                }
                Divider()
                Row(icon: "power", title: "Open at login", detail: app.loginMessage.isEmpty ? "Keep the shortcut ready in the menu bar." : app.loginMessage) {
                    Toggle("Open at login", isOn: Binding(get: { app.login }, set: app.setLogin)).labelsHidden()
                }
            }
            HStack {
                Label("TinyASR  ·  On-device dictation", systemImage: "lock.fill")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
                Spacer()
                LanguageButton(app: app)
            }.padding(.horizontal, 3)
        }.toggleStyle(.switch).controlSize(.small).disabled(app.busy)
    }
}

private struct DictionaryView: View {
    @ObservedObject var app: Dictation
    @State private var spoken = ""
    @State private var written = ""
    var phrase: String { spoken.trimmingCharacters(in: .whitespacesAndNewlines) }
    var spelling: String { written.trimmingCharacters(in: .whitespacesAndNewlines) }
    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text("Personal dictionary").font(.system(size: 20, weight: .semibold))
            Text("Enter what you hear and how it should be written. Saved on this Mac.")
                .font(.system(size: 13)).lineSpacing(3).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                TextField("Spoken phrase, e.g. tiny scribe", text: $spoken)
                Image(systemName: "arrow.right").foregroundStyle(.secondary)
                TextField("Write as, e.g. TinyScribe", text: $written)
                Button("Save") {
                    app.format.entries.removeAll { $0.spoken.caseInsensitiveCompare(phrase) == .orderedSame }
                    app.format.entries.insert(DictionaryEntry(spoken: phrase, written: spelling), at: 0)
                    spoken = ""
                    written = ""
                }.buttonStyle(ActionButton()).disabled(phrase.isEmpty || spelling.isEmpty || phrase.count > 120 || spelling.count > 300)
            }.textFieldStyle(.roundedBorder).controlSize(.large).disabled(app.busy)
            Divider()
            if app.format.entries.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "character.book.closed").font(.system(size: 26)).foregroundStyle(Palette.accent)
                    Text("Saved phrases will appear here.").foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    ForEach(app.format.entries) { entry in
                        HStack {
                            Text(entry.spoken).frame(maxWidth: .infinity, alignment: .leading)
                            Image(systemName: "arrow.right").foregroundStyle(.secondary)
                            Text(entry.written).fontWeight(.medium).frame(maxWidth: .infinity, alignment: .leading)
                            Button { app.format.entries.removeAll { $0.id == entry.id } } label: { Image(systemName: "trash") }
                                .buttonStyle(.plain).help("Remove phrase").disabled(app.busy)
                        }.padding(10)
                        Divider()
                    }
                }
            }
        }
    }
}
