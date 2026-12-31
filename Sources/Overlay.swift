import SwiftUI

struct Caption: View {
    @ObservedObject var app: Dictation
    var body: some View {
        VStack {
            Spacer(minLength: 0)
            if app.busy && !app.partial.isEmpty {
                Text(app.partial)
                    .font(.system(size: 14, weight: .medium)).lineSpacing(2)
                    .foregroundStyle(.white).lineLimit(3).truncationMode(.head)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 15).padding(.vertical, 10)
                    .background(Color.black.opacity(0.87), in: RoundedRectangle(cornerRadius: 16))
            }
        }.frame(width: 460, height: 90)
    }
}

struct RecordingBar: View {
    @ObservedObject var app: Dictation
    private let accent = Color(red: 0.44, green: 0.97, blue: 0.8)
    var body: some View {
        Group {
            if app.phase == .idle {
                if !app.message.isEmpty {
                    Text(app.message).font(.system(size: 13, weight: .medium)).multilineTextAlignment(.center)
                        .lineLimit(2).padding(.horizontal, 22)
                }
            } else {
                HStack(spacing: 13) {
                    Button { app.stop(cancel: true) } label: {
                        Image(systemName: "xmark").font(.system(size: 12, weight: .bold))
                            .frame(width: 28, height: 28).background(.white.opacity(0.13), in: Circle())
                    }.help("Cancel (Esc)")
                    if app.phase == .recording {
                        HStack(alignment: .center, spacing: 2.4) {
                            ForEach(app.levels.indices, id: \.self) { i in
                                Capsule().fill(accent).frame(width: 3, height: 3 + CGFloat(app.levels[i]) * 24)
                            }
                        }.frame(height: 29).animation(.easeOut(duration: 0.06), value: app.levels)
                        HStack(spacing: 5) {
                            Image(systemName: app.handsFree ? "lock.fill" : "mic.fill")
                                .font(.system(size: 10)).foregroundStyle(accent)
                            Text(app.duration).font(.system(size: 12, weight: .medium)).monospacedDigit()
                        }
                    } else {
                        HStack(spacing: 10) {
                            ProgressView().controlSize(.small).colorScheme(.dark)
                            Text(app.phase == .starting ? "Starting microphone…" : "Transcribing…")
                                .font(.system(size: 13, weight: .medium))
                        }.frame(width: 158)
                    }
                    Button { app.stop() } label: {
                        Image(systemName: "checkmark").font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.black).frame(width: 29, height: 29).background(accent, in: Circle())
                    }.help("Finish dictation").disabled(!app.active)
                }.padding(.horizontal, 10).buttonStyle(.plain)
            }
        }.foregroundStyle(.white).frame(height: 49)
            .background(Color(red: 0.05, green: 0.07, blue: 0.08).opacity(0.98), in: Capsule())
            .overlay(Capsule().stroke(.white.opacity(0.2), lineWidth: 0.7))
    }
}

private final class PassivePanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

final class Overlay {
    private let controls = PassivePanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                        backing: .buffered, defer: false)
    private let preview = PassivePanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                       backing: .buffered, defer: false)

    init(_ app: Dictation) {
        for panel in [controls, preview] {
            panel.isReleasedWhenClosed = false
            panel.backgroundColor = .clear
            panel.isOpaque = false
            panel.level = .statusBar
            panel.hasShadow = true
            panel.hidesOnDeactivate = false
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
            panel.animationBehavior = .none
        }
        controls.contentView = NSHostingView(rootView: RecordingBar(app: app).frame(maxWidth: .infinity, maxHeight: .infinity))
        preview.contentView = NSHostingView(rootView: Caption(app: app))
        preview.ignoresMouseEvents = true
    }

    func show(_ app: Dictation) {
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main else { return }
        let frame = screen.visibleFrame
        let width: CGFloat = app.busy ? 285 : 450
        let y = frame.minY + 26
        controls.setFrame(NSRect(x: frame.midX - width / 2, y: y, width: width, height: 52), display: true)
        controls.ignoresMouseEvents = !app.busy
        controls.orderFrontRegardless()
        if app.busy && app.preview {
            preview.setFrame(NSRect(x: frame.midX - 230, y: y + 59, width: 460, height: 90), display: true)
            preview.orderFrontRegardless()
        } else { preview.orderOut(nil) }
    }

    func hide() {
        controls.orderOut(nil)
        preview.orderOut(nil)
    }
}
