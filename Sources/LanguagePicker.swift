import SwiftUI

struct LanguagePicker: View {
    @ObservedObject var app: Dictation
    @State private var search = ""
    @State private var pendingRemoval: ModelPack?
    @FocusState private var focused: Bool

    var body: some View {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = SpeechLanguage.all.filter { $0.matches(query) }
        let local = matches.filter { app.installedPacks.contains($0.pack) }
        let remote = matches.filter { !app.installedPacks.contains($0.pack) }
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Text("Dictation language").font(.system(size: 21, weight: .semibold, design: .rounded))
                Spacer()
                Button("Done") { app.showLanguages = false }
                    .keyboardShortcut(.cancelAction).disabled(app.downloading != nil)
            }
            Text("Choose a language to dictate offline. Some languages share a download.")
                .font(.system(size: 13)).foregroundStyle(.secondary)
            HStack(spacing: 9) {
                Image(systemName: "magnifyingglass").foregroundStyle(Palette.accent)
                TextField("Search by language or script", text: $search)
                    .textFieldStyle(.plain).focused($focused)
                if !search.isEmpty {
                    Button { search = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Clear search")
                }
            }
            .padding(.horizontal, 13).frame(height: 38)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: 11))
            .overlay(RoundedRectangle(cornerRadius: 11).stroke(Palette.accent.opacity(focused ? 0.6 : 0.15)))
            if let choice = app.downloading {
                HStack {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(app.packProgress >= 1 ? "Checking \(choice.name)…" :
                             "Downloading \(choice.name)  ·  \(Int(app.packProgress * 100))%")
                        ProgressView(value: app.packProgress)
                    }
                    Button("Cancel") { app.cancelDownload() }
                }
            } else if !app.languageError.isEmpty {
                Text(app.languageError).foregroundStyle(.red).lineLimit(2).help(app.languageError)
            }
            if matches.isEmpty {
                ContentUnavailableView.search(text: query)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        section("On this Mac", choices: local, installed: true)
                        section("Download", choices: remote, installed: false)
                    }.padding(.horizontal, 9).padding(.bottom, 9)
                }
                .id(query)
                .background(Palette.card, in: RoundedRectangle(cornerRadius: 16))
                .clipShape(RoundedRectangle(cornerRadius: 16))
            }
        }
        .onAppear { focused = true }
        .alert("Remove downloaded pack?", isPresented: Binding(get: { pendingRemoval != nil },
                                                               set: { if !$0 { pendingRemoval = nil } }),
               presenting: pendingRemoval) { pack in
            Button("Remove", role: .destructive) { app.removePack(pack) }
            Button("Cancel", role: .cancel) {}
        } message: { pack in
            let names = SpeechLanguage.all.filter { $0.pack == pack }.map(\.name).joined(separator: ", ")
            Text("These options will need to be downloaded again: \(names).")
        }
    }

    @ViewBuilder private func section(_ title: String, choices: [SpeechLanguage], installed: Bool) -> some View {
        if !choices.isEmpty {
            Text(title.uppercased() + "  ·  " + String(choices.count))
                .font(.system(size: 11, weight: .semibold)).tracking(0.6).foregroundStyle(.secondary)
                .padding(.leading, 12).padding(.top, 14).padding(.bottom, 6)
            ForEach(choices) { choice in
                LanguageRow(app: app, choice: choice, installed: installed) { pendingRemoval = choice.pack }
            }
        }
    }
}

private struct LanguageRow: View {
    @ObservedObject var app: Dictation
    let choice: SpeechLanguage
    let installed: Bool
    let remove: () -> Void
    @State private var hovered = false

    var body: some View {
        let selected = app.language == choice
        HStack(spacing: 10) {
            Button {
                app.chooseLanguage(choice)
            } label: {
                HStack(spacing: 10) {
                    Text(choice.name).font(.system(size: 14, weight: .medium)).layoutPriority(1)
                        .foregroundStyle(selected ? Palette.accent : Color.primary)
                    if choice.nativeName.localizedCaseInsensitiveCompare(choice.name) != .orderedSame {
                        Text(choice.nativeName).font(.system(size: 13)).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 6)
                    if selected {
                        Image(systemName: "checkmark.circle.fill").font(.system(size: 17))
                            .foregroundStyle(Palette.accent).accessibilityLabel("Selected")
                    } else if installed {
                        Text(choice.pack.bundled ? "Built in" : "Installed").foregroundStyle(.secondary)
                    } else {
                        Label(choice.pack.size, systemImage: "icloud.and.arrow.down").foregroundStyle(Palette.accent)
                    }
                }
                .lineLimit(1).font(.system(size: 12, weight: .medium))
                .padding(.leading, 12).frame(height: 40).contentShape(Rectangle())
            }.buttonStyle(.plain)
            if installed && !choice.pack.bundled && choice.pack != app.language.pack {
                Button(action: remove) { Image(systemName: "trash") }
                    .buttonStyle(.plain).foregroundStyle(.secondary).help("Remove shared language pack")
            }
        }
        .padding(.trailing, 12)
        .background(selected ? Palette.soft : Palette.accent.opacity(hovered ? 0.07 : 0), in: RoundedRectangle(cornerRadius: 10))
        .onHover { hovered = $0 }
        .disabled(app.downloading != nil || app.busy)
    }
}
