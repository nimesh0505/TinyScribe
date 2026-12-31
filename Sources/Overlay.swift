import SwiftUI

struct Caption: View {
    @ObservedObject var app: Dictation
    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            if app.busy && !app.partial.isEmpty {
                Text(app.partial.split(whereSeparator: { $0.isNewline }).joined(separator: " "))
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.white).lineLimit(1).truncationMode(.head)
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .background(Palette.midnight.opacity(0.93), in: Capsule())
            }
        }.frame(width: 362, height: 34)
    }
}

private struct BarButton: ButtonStyle {
    @State private var hovered = false
    let finish: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: finish ? 11 : 10, weight: .bold))
            .foregroundStyle(finish ? Palette.midnight : Color.white.opacity(hovered ? 1 : 0.75))
            .frame(width: 24, height: 24)
            .background(finish ? Palette.wave : Color.white.opacity(hovered ? 0.18 : 0.06), in: Circle())
            .scaleEffect(configuration.isPressed ? 0.9 : (hovered ? 1.06 : 1))
            .frame(width: 32, height: 34).contentShape(Rectangle())
            .onHover { hovered = $0 }
            .animation(.easeOut(duration: 0.1), value: hovered)
    }
}

struct RecordingBar: View {
    @ObservedObject var app: Dictation

    var body: some View {
        Group {
            if app.phase == .idle {
                if !app.message.isEmpty {
                    Text(app.message).font(.system(size: 12, weight: .medium)).multilineTextAlignment(.center)
                        .lineLimit(2).padding(.horizontal, 20).padding(.vertical, 9)
                }
            } else {
                HStack(spacing: 4) {
                    Button { app.stop(cancel: true) } label: { Image(systemName: "xmark") }
                        .buttonStyle(BarButton(finish: false))
                        .accessibilityLabel("Cancel dictation").help("Cancel (Esc)")
                    Group {
                        if app.phase == .recording {
                            HStack(spacing: 8) {
                                HStack(spacing: 2) {
                                    ForEach(app.levels.indices, id: \.self) { i in
                                        let sample = min(1, max(0, CGFloat(app.levels[i])))
                                        Capsule().fill(Palette.wave.opacity(0.65 + 0.35 * sample))
                                            .frame(width: 2, height: 2.5 + 11.5 * sample)
                                    }
                                }
                                .frame(width: 50, height: 15)
                                .animation(.easeOut(duration: 0.09), value: app.levels)
                                .accessibilityHidden(true)
                                HStack(spacing: 4) {
                                    Image(systemName: app.handsFree ? "lock.fill" : "mic.fill")
                                        .font(.system(size: 9)).foregroundStyle(app.handsFree ? Palette.wave : .white)
                                        .accessibilityLabel(app.handsFree ? "Hands-free" : "Hold to talk")
                                    Text(app.duration).font(.system(size: 11, weight: .medium)).monospacedDigit()
                                }
                            }
                        } else {
                            Text(app.phase == .starting ? "Starting…" : "Transcribing…")
                                .font(.system(size: 11.5, weight: .medium)).foregroundStyle(.white.opacity(0.85))
                        }
                    }.frame(width: 110)
                    Button { app.stop() } label: { Image(systemName: "checkmark") }
                        .buttonStyle(BarButton(finish: true))
                        .accessibilityLabel("Finish dictation").help("Finish dictation")
                        .disabled(!app.active).opacity(app.active ? 1 : 0.5)
                }.padding(.horizontal, 2).frame(height: 36)
            }
        }.foregroundStyle(.white)
            .background(Palette.midnight.opacity(0.97), in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.17), lineWidth: 0.7))
    }
}

// The first click should finish dictation without taking focus from the receiving editor.
private final class BarHost<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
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
        controls.contentView = BarHost(rootView: RecordingBar(app: app).frame(maxWidth: .infinity, maxHeight: .infinity))
        preview.contentView = NSHostingView(rootView: Caption(app: app))
        preview.ignoresMouseEvents = true
    }

    func show(_ app: Dictation) {
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main else { return }
        let frame = screen.visibleFrame
        let width: CGFloat = app.busy ? 188 : 450
        let y = frame.minY + 18
        controls.setFrame(NSRect(x: frame.midX - width / 2, y: y, width: width, height: app.busy ? 38 : 52), display: true)
        controls.ignoresMouseEvents = !app.busy
        controls.orderFrontRegardless()
        if app.busy && app.preview {
            preview.setFrame(NSRect(x: frame.midX - 181, y: y + 42, width: 362, height: 34), display: true)
            preview.orderFrontRegardless()
        } else { preview.orderOut(nil) }
    }

    func hide() {
        controls.orderOut(nil)
        preview.orderOut(nil)
    }
}
