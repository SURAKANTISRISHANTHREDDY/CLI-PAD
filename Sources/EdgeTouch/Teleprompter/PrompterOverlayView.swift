import SwiftUI
import AppKit

/// Captures trackpad/mouse wheel scroll events over the expanded notch overlay.
private struct ScrollWheelCaptureView: NSViewRepresentable {
    let onScroll: (CGFloat) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = ScrollNSView()
        view.onScroll = onScroll
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        (nsView as? ScrollNSView)?.onScroll = onScroll
    }

    private final class ScrollNSView: NSView {
        var onScroll: ((CGFloat) -> Void)?

        override func scrollWheel(with event: NSEvent) {
            let delta = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.scrollingDeltaY * 10
            onScroll?(delta)
        }
    }
}

struct PrompterOverlayView: View {
    @ObservedObject var model: TeleprompterModel
    @State private var hoverWorkItem: DispatchWorkItem?

    /// Dynamically matches the real MacBook Pro notch width & height.
    private var notchSize: CGSize {
        guard let screen = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.main else {
            return CGSize(width: 184, height: 32)
        }
        if let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            let notchWidth = max(160, screen.frame.width - left.width - right.width)
            let notchHeight = max(28, screen.safeAreaInsets.top)
            return CGSize(width: notchWidth, height: notchHeight)
        }
        return CGSize(width: 184, height: max(28, screen.safeAreaInsets.top))
    }

    var body: some View {
        let collapsed = notchSize
        let currentWidth = model.isExpanded ? model.width : collapsed.width
        let currentHeight = model.isExpanded ? model.height : collapsed.height
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: 0,
            bottomLeadingRadius: model.isExpanded ? 18 : 10,
            bottomTrailingRadius: model.isExpanded ? 18 : 10,
            topTrailingRadius: 0,
            style: .continuous
        )

        ZStack(alignment: .top) {
            shape
                .fill(Color.black)

            Text(model.script)
                .font(.system(size: model.fontSize, weight: .regular, design: model.fontStyle.design))
                .lineSpacing(model.lineSpacing)
                .multilineTextAlignment(model.alignment.textAlignment)
                .foregroundStyle(.white)
                .frame(width: model.width - 36, alignment: alignmentForFrame)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 18)
                .padding(.top, collapsed.height + 12)
                .offset(y: -model.scrollOffset)
                .frame(width: currentWidth, height: currentHeight, alignment: .top)
                .mask(
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.0),
                            .init(color: .black, location: 0.24),
                            .init(color: .black, location: 0.86),
                            .init(color: .clear, location: 1.0)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .opacity(model.isExpanded ? 1 : 0)
                .allowsHitTesting(model.isExpanded)

            if model.isExpanded {
                ScrollWheelCaptureView { deltaY in
                    model.adjustScroll(by: deltaY)
                }
            }
        }
        .frame(width: currentWidth, height: currentHeight, alignment: .top)
        .clipShape(shape)
        .shadow(color: .black.opacity(model.isExpanded ? 0.34 : 0), radius: 14, y: 6)
        .contentShape(shape)
        .onHover { hovering in
            hoverWorkItem?.cancel()
            let item = DispatchWorkItem {
                withAnimation(.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.38)) {
                    model.isHovering = hovering
                }
            }
            hoverWorkItem = item
            // Short delay on exit prevents flicker if cursor grazes the edge
            DispatchQueue.main.asyncAfter(deadline: .now() + (hovering ? 0.0 : 0.12), execute: item)
        }
        .animation(.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.38), value: model.isExpanded)
        .frame(width: model.width, height: model.height, alignment: .top)
    }

    private var alignmentForFrame: Alignment {
        switch model.alignment {
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        }
    }
}
