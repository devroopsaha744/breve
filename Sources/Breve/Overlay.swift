import AppKit
import SwiftUI

/// The breve mark: a shallow bowl that deepens with `depth`.
struct BreveCurve: Shape {
    var depth: CGFloat
    var animatableData: CGFloat {
        get { depth }
        set { depth = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let drop = rect.height * depth * 4 / 3  // A cubic reaches 3/4 of its control points.
        let top = rect.midY - rect.height * depth / 2
        path.move(to: CGPoint(x: rect.minX, y: top))
        path.addCurve(
            to: CGPoint(x: rect.maxX, y: top),
            control1: CGPoint(x: rect.minX + rect.width * 0.2, y: top + drop),
            control2: CGPoint(x: rect.maxX - rect.width * 0.2, y: top + drop))
        return path
    }
}

struct OverlayView: View {
    let phase: Phase
    let level: Float

    var body: some View {
        content
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .frame(height: 24)
            .background(Capsule().fill(Color(white: 0.07)))
            .overlay(Capsule().strokeBorder(.white.opacity(0.14)))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder private var content: some View {
        switch phase {
        case .notice(let text):
            Text(text).font(.system(size: 12, weight: .medium)).fixedSize()
        case .transcribing:
            TimelineView(.animation) { context in
                let time = context.date.timeIntervalSinceReferenceDate
                curve(depth: 0.12).opacity(0.55 + 0.35 * sin(time * 7))
            }
            .accessibilityLabel("Transcribing")
        case .listening, .idle:
            curve(depth: 0.12 + 0.88 * CGFloat(level))
                .animation(.easeOut(duration: 0.1), value: level)
                .accessibilityLabel("Listening")
        }
    }

    private func curve(depth: CGFloat) -> some View {
        BreveCurve(depth: depth)
            .stroke(style: StrokeStyle(lineWidth: 1.75, lineCap: .round))
            .frame(width: 18, height: 9)
    }
}

/// A click-through capsule near the bottom of the screen that never takes focus.
@MainActor
final class OverlayPanel {
    private let model: AppModel
    private let panel: NSPanel

    init(model: AppModel) {
        self.model = model
        panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 60),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.contentView = NSHostingView(rootView: OverlayRoot(model: model))
        observe()
    }

    private func observe() {
        withObservationTracking {
            _ = model.phase
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.update()
                self?.observe()
            }
        }
    }

    private func update() {
        guard model.phase != .idle else { return panel.orderOut(nil) }
        guard !panel.isVisible else { return }
        let mouse = NSEvent.mouseLocation
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? .main {
            let area = screen.visibleFrame
            panel.setFrameOrigin(NSPoint(x: area.midX - panel.frame.width / 2, y: area.minY + 8))
        }
        panel.orderFrontRegardless()
    }
}

private struct OverlayRoot: View {
    let model: AppModel
    var body: some View { OverlayView(phase: model.phase, level: model.level) }
}
