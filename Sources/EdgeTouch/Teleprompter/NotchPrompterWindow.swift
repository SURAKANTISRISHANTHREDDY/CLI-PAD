import AppKit
import SwiftUI

@MainActor
final class NotchPrompterWindowController {
    static let shared = NotchPrompterWindowController()
    private var panel: NSPanel?

    private init() {}

    func setVisible(_ visible: Bool) {
        if visible {
            if panel == nil { createPanel() }
            updateFrame()
            panel?.orderFrontRegardless()
        } else {
            panel?.orderOut(nil)
        }
    }

    private func createPanel() {
        let contentView = NSHostingView(rootView: PrompterOverlayView(model: .shared))
        let p = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: TeleprompterModel.shared.width, height: TeleprompterModel.shared.height),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.level = .statusBar
        p.ignoresMouseEvents = false
        p.acceptsMouseMovedEvents = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        p.contentView = contentView
        panel = p
    }

    func updateFrame() {
        guard let panel, let screen = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.main else { return }
        let w = TeleprompterModel.shared.width
        let h = TeleprompterModel.shared.height
        let x = screen.frame.midX - (w / 2.0)
        // Flush with top edge of the MacBook Pro 14" display so it expands downward from the notch
        let y = screen.frame.maxY - h
        panel.setFrame(NSRect(x: x, y: y, width: w, height: h), display: true)
    }
}
