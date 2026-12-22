import AppKit
import SwiftUI
import EdgeTouchCore

/// Click-through overlay that never takes focus.
final class EdgeHUDController {
    private var panel: NSPanel?
    private var dismiss: DispatchWorkItem?

    func show(zone: EdgeZone, level: Double) {
        let icon: String
        switch zone {
        case .left: icon = "sun.max.fill"
        case .right: icon = level <= 0.001 ? "speaker.slash.fill" : "speaker.wave.2.fill"
        case .top: icon = "keyboard"
        case .bottom: icon = "slider.horizontal.3"
        }
        present(AnyView(VStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 30)).frame(height: 34)
            ProgressView(value: min(max(level, 0), 1))
            Text("\(Int((level * 100).rounded()))%").monospacedDigit()
        }))
    }

    func show(message: String) {
        present(AnyView(Label(message, systemImage: "doc.on.clipboard").font(.headline)))
    }

    private func present(_ content: AnyView) {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        let view = NSHostingView(rootView: content
            .padding(18)
            .frame(width: 180)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16)))
        panel.contentView = view
        panel.setContentSize(view.fittingSize)
        if let screen = NSScreen.main {
            let f = screen.visibleFrame
            panel.setFrameOrigin(NSPoint(x: f.midX - panel.frame.width / 2, y: f.minY + 100))
        }
        panel.orderFrontRegardless()

        dismiss?.cancel()
        let work = DispatchWorkItem { [weak panel] in panel?.orderOut(nil) }
        dismiss = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9, execute: work)
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        return panel
    }
}
