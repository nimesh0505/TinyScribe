import SwiftUI
import AVFoundation

private let teal = Color(red: 0.02, green: 0.51, blue: 0.45)
private let mint = Color(red: 0.42, green: 0.97, blue: 0.79)
private let ink = Color(red: 0.035, green: 0.15, blue: 0.16)

private struct ActionButton: ButtonStyle {
    @Environment(\.isEnabled) var enabled
    var primary = true
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 13, weight: .semibold))
            .padding(.horizontal, 15).frame(height: 33)
            .foregroundStyle(primary ? Color.white : Color.primary)
            .background(primary ? teal : Color.primary.opacity(0.065), in: Capsule())
            .opacity(!enabled ? 0.5 : configuration.isPressed ? 0.65 : 1)
            .contentShape(Capsule())
    }
}

private struct Card<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View {
        VStack(spacing: 0, content: content)
            .padding(.horizontal, 17)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 16))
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
                .foregroundStyle(teal)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 14, weight: .medium))
                Text(detail).font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            content()
        }.frame(minHeight: 62)
    }
}

private struct SoundArt: View {
    var body: some View {
        Canvas { ctx, size in
            for i in 0..<68 {
                let t = Double(i) / 67
                let envelope = sin(t * .pi)
                let height = 3 + (12 + 84 * pow(abs(cos(10 * t)), 2.6)) * envelope * (0.5 + 0.5 * abs(sin(t * 56)))
                let x = size.width * t
                let y = size.height * 0.5 + 11 * sin(8 * t) - height / 2
                let bar = Path(roundedRect: CGRect(x: x, y: y, width: 2.7, height: height), cornerRadius: 1.35)
                ctx.fill(bar, with: .color(mint.opacity(0.15 + 0.77 * envelope)))
            }
        }.accessibilityHidden(true)
    }
}

struct MainView: View {
    @ObservedObject var app: Dictation
    @Environment(\.colorScheme) var scheme
    var body: some View {
        VStack(spacing: 20) {
            HStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 39, height: 39)
                Text("TinyScribe").font(.system(size: 21, weight: .semibold, design: .rounded))
                Spacer()
                HStack(spacing: 2) {
                    ForEach(Page.allCases, id: \.self) { page in
                        Button {
                            app.page = page
                        } label: {
                            Text(page.rawValue).font(.system(size: 13, weight: .medium))
                                .padding(.horizontal, 13).frame(height: 29)
                                .foregroundStyle(app.page == page ? .primary : .secondary)
                                .background(app.page == page ? Color(nsColor: .controlBackgroundColor) : .clear, in: Capsule())
                                .contentShape(Capsule())
                        }.buttonStyle(.plain)
                    }
                }.padding(3).background(.primary.opacity(0.06), in: Capsule())
            }
            switch app.page {
            case .dictate: Home(app: app)
            case .dictionary: DictionaryView(app: app)
            case .settings: SettingsView(app: app)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 26).padding(.top, 34).padding(.bottom, 16)
        .frame(width: 642, height: 586, alignment: .top)
        .background(scheme == .light ? Color(red: 0.965, green: 0.97, blue: 0.967) : Color(nsColor: .windowBackgroundColor))
        .tint(teal)
        .ignoresSafeArea()
    }
}

private struct Home: View {
    @ObservedObject var app: Dictation

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 13) {
                HStack(spacing: 6) {
                    Image(systemName: "lock.fill")
                    Text("ON THIS MAC").tracking(1.15)
                    Text("·   ENGLISH").tracking(1.15)
                }.font(.system(size: 10.5, weight: .bold)).foregroundStyle(mint)
                HStack(spacing: 6) {
                    Text("Hold").padding(.trailing, 3)
                    ForEach(app.shortcut.rawValue.split(separator: " "), id: \.self) { key in
                        HStack(spacing: 6) {
                            if key == "Fn" { Image(systemName: "globe") }
                            Text(String(key))
                        }.font(.system(size: 17, weight: .semibold))
                            .padding(.horizontal, 9).frame(minWidth: 34, minHeight: 34)
                            .background(.white.opacity(0.13), in: RoundedRectangle(cornerRadius: 8))
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(.white.opacity(0.27)))
                    }
                    Text("to talk").padding(.leading, 3)
                }.font(.system(size: 23, weight: .medium, design: .rounded)).accessibilityElement(children: .ignore)
                    .accessibilityLabel("Hold " + app.shortcut.label + " to talk").help(app.shortcut.label)
                Text("For hands-free dictation, tap once to start and again to finish.")
                    .font(.system(size: 13)).foregroundStyle(.white.opacity(0.82))
            }
            .padding(.horizontal, 23).frame(maxWidth: .infinity, minHeight: 139, alignment: .leading)
            .foregroundStyle(.white)
            .background(alignment: .trailing) { SoundArt().frame(width: 184, height: 105).padding(.trailing, 15).offset(y: -9) }
            .background(LinearGradient(colors: [ink, Color(red: 0.04, green: 0.24, blue: 0.24)], startPoint: .leading, endPoint: .trailing),
                        in: RoundedRectangle(cornerRadius: 19))
            if !app.keyWorks {
                Button("Shortcut unavailable. Choose another in Settings.") { app.page = .settings }
                    .buttonStyle(.plain).foregroundStyle(.orange)
            }
            if app.showSetup {
                Card {
                    Row(icon: "mic", title: "Microphone", detail: app.microphoneOK ? "Ready when you press the shortcut." : "Allow TinyScribe to hear you while you dictate.") {
                        if app.microphoneOK {
                            Label("Allowed", systemImage: "checkmark.circle.fill").foregroundStyle(teal)
                        } else {
                            Button(app.micStatus == .notDetermined ? "Allow microphone" : "Open Settings") {
                                app.microphonePermission()
                            }.buttonStyle(ActionButton())
                        }
                    }
                    Divider()
                    Row(icon: app.needsFnAccess ? "globe" : "text.cursor",
                        title: app.needsFnAccess ? "Use Fn in other apps" : "Insert at the cursor",
                        detail: app.needsFnAccess ? "Enable TinyScribe in Accessibility for global Fn access." :
                            (app.trusted && app.automatic ? "Automatic insertion is ready." : "Allow Accessibility, or use ⌘V to paste manually.")) {
                        if app.trusted && app.automatic {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(teal)
                        } else if !app.automatic && !app.needsFnAccess {
                            Text("Copy only").foregroundStyle(.secondary)
                        } else {
                            Button(app.needsFnAccess ? "Allow Accessibility" : "Set up auto-paste") { app.pastePermission() }.buttonStyle(ActionButton(primary: false))
                        }
                    }
                }
            } else {
                Card {
                    Row(icon: app.automatic ? "text.cursor" : "doc.on.clipboard",
                        title: app.automatic ? "Ready to type" : "Ready to copy",
                        detail: app.automatic ? "Click a text field in another app, then hold and release to insert." : "Dictate in another app, then press ⌘V to paste.") {
                        Circle().fill(teal).frame(width: 9, height: 9)
                    }
                }
            }
            HStack(spacing: 12) {
                Text("Recents").font(.system(size: 17, weight: .semibold))
                if !app.notes.isEmpty {
                    Button("Clear") { app.notes.removeAll() }.buttonStyle(.plain).foregroundStyle(.secondary)
                }
                Spacer()
                if app.microphoneOK {
                    Button {
                        if app.active { app.stop() } else { app.start(handsFree: true, note: true) }
                    } label: {
                        Label(app.busy ? "Finish" : "Dictate a note", systemImage: app.busy ? "stop.fill" : "mic.fill")
                    }.buttonStyle(ActionButton()).disabled(app.phase == .finishing)
                }
            }.frame(height: 33)
            if app.notes.isEmpty {
                VStack(spacing: 9) {
                    Image(systemName: "waveform").font(.system(size: 24)).foregroundStyle(teal)
                    Text("Your last five dictations appear here until you quit.")
                        .font(.system(size: 13)).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 15))
            } else {
                ScrollView {
                    VStack(spacing: 9) {
                        ForEach(app.notes) { note in
                            Card {
                                HStack(alignment: .top, spacing: 12) {
                                    Text(note.date, style: .time).font(.caption).foregroundStyle(.secondary)
                                    Text(note.text).textSelection(.enabled).lineSpacing(2).frame(maxWidth: .infinity, alignment: .leading)
                                    Button { app.copy(note) } label: { Image(systemName: "doc.on.doc") }
                                        .help("Copy dictation").buttonStyle(.plain).disabled(app.busy)
                                }.padding(.vertical, 14)
                            }
                        }
                    }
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
                        (app.keyWorks ? app.shortcut.label + "  ·  Esc cancels" : "In use by another app. Try a different shortcut.")) {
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
                Row(icon: "wand.and.stars", title: "Remove fillers", detail: "Clean up “um”, “uh” and “erm” before inserting text.") {
                    Toggle("Remove fillers", isOn: $app.format.removeFillers).labelsHidden()
                }
                Divider()
                Row(icon: "return", title: "Spoken line breaks", detail: "Say “new line” or “new paragraph” to format text.") {
                    Toggle("Spoken line breaks", isOn: $app.format.voiceBreaks).labelsHidden()
                }
                Divider()
                Row(icon: "power", title: "Open at login", detail: app.loginMessage.isEmpty ? "Keep the shortcut ready in the menu bar." : app.loginMessage) {
                    Toggle("Open at login", isOn: Binding(get: { app.login }, set: app.setLogin)).labelsHidden()
                }
            }
            Label("TinyASR  ·  English  ·  Runs offline  ·  Audio is never saved", systemImage: "lock.fill")
                .font(.system(size: 12)).foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.top, 8)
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
            Text("Teach TinyScribe names and terms. Enter what you usually get and how it should look. Your dictionary stays on this Mac.")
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
                    Image(systemName: "character.book.closed").font(.system(size: 26)).foregroundStyle(teal)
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
