import SwiftUI
import EdgeTouchCore

extension EdgeZone {
    var shortName: String {
        switch self {
        case .left: return "Left"
        case .right: return "Right"
        case .top: return "Top"
        }
    }

    var symbol: String {
        switch self {
        case .left: return "sun.max"
        case .right: return "speaker.wave.2"
        case .top: return "keyboard"
        }
    }
}

/// Strictly monochrome interactive trackpad zone diagram for Settings > Trackpad.
struct TrackpadZoneVisualizer: View {
    @ObservedObject var state: AppState
    @ObservedObject private var engine: EdgeControlEngine
    @Binding var selectedZone: EdgeZone

    init(state: AppState, selectedZone: Binding<EdgeZone>) {
        self.state = state
        self._selectedZone = selectedZone
        self.engine = state.engine
    }

    var body: some View {
        GeometryReader { geo in
            let w = Double(geo.size.width)
            let h = Double(geo.size.height)
            let left = state.config.left.width * w
            let right = state.config.right.width * w
            let top = state.config.top.width * h
            let touchedZones = activeZones()

            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.primary.opacity(0.05))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(
                                Color.primary.opacity(0.28),
                                style: StrokeStyle(lineWidth: 1, dash: [3, 3.5])
                            )
                    )

                if engine.debugTouches.isEmpty {
                    Text("Drag handles to resize · Click label to enable/disable")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                        .frame(width: w, height: h)
                        .allowsHitTesting(false)
                }

                stripView(zone: .top, width: max(w - left - right, 0), height: top,
                          isTouched: touchedZones.contains(.top))
                    .offset(x: left, y: 0)

                stripView(zone: .left, width: left, height: h,
                          isTouched: touchedZones.contains(.left))

                stripView(zone: .right, width: right, height: h,
                          isTouched: touchedZones.contains(.right))
                    .offset(x: w - right, y: 0)

                stripBadge(.left, point: CGPoint(x: max(left / 2, 24), y: h - 18))
                stripBadge(.right, point: CGPoint(x: min(w - right / 2, w - 24), y: h - 18))
                stripBadge(.top, point: CGPoint(x: w / 2, y: max(top / 2, 13)))

                handle(zone: .left, verticalBar: true, at: CGPoint(x: left, y: h / 2)) {
                    set(.left, $0.x / w)
                }
                handle(zone: .right, verticalBar: true, at: CGPoint(x: w - right, y: h / 2)) {
                    set(.right, 1 - $0.x / w)
                }
                handle(zone: .top, verticalBar: false, at: CGPoint(x: w / 2, y: top)) {
                    set(.top, $0.y / h)
                }

                // Monochrome white touch dots with coordinates.
                ForEach(engine.debugTouches, id: \.id) { t in
                    Circle()
                        .fill(Color.white)
                        .overlay(Circle().stroke(Color.black.opacity(0.45), lineWidth: 1))
                        .frame(width: 11, height: 11)
                        .position(x: t.x * w, y: (1 - t.y) * h)
                        .allowsHitTesting(false)

                    Text(String(format: "%.2f, %.2f", t.x, t.y))
                        .font(.system(size: 9.5, design: .monospaced))
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(Color.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 4))
                        .foregroundStyle(.white)
                        .position(x: min(max(t.x * w, 34), w - 34),
                                  y: max((1 - t.y) * h - 16, 12))
                        .allowsHitTesting(false)
                }
            }
            .coordinateSpace(name: "pad")
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .aspectRatio(2.1, contentMode: .fit)
        .onAppear { engine.setDebugging(true) }
        .onDisappear { engine.setDebugging(false) }
    }

    private func zoneFor(_ point: TouchPoint) -> EdgeZone? {
        if state.config.left.enabled && point.x <= state.config.left.width { return .left }
        if state.config.right.enabled && point.x >= 1 - state.config.right.width { return .right }
        if state.config.top.enabled && point.y >= 1 - state.config.top.width { return .top }
        return nil
    }

    private func activeZones() -> Set<EdgeZone> {
        Set(engine.debugTouches.compactMap(zoneFor))
    }

    private func stripView(zone: EdgeZone, width: Double, height: Double, isTouched: Bool) -> some View {
        let enabled = state.config[zone].enabled
        let selected = selectedZone == zone

        let fillOpacity: Double = {
            if !enabled { return 0.02 }
            if isTouched { return 0.55 }
            if selected { return 0.36 }
            return 0.16
        }()
        let borderOpacity: Double = {
            if !enabled { return 0.25 }
            if selected || isTouched { return 0.85 }
            return 0.45
        }()

        return Rectangle()
            .fill(Color.primary.opacity(fillOpacity))
            .overlay(
                Rectangle().strokeBorder(
                    Color.primary.opacity(borderOpacity),
                    style: enabled
                        ? StrokeStyle(lineWidth: selected ? 1.5 : 0.8)
                        : StrokeStyle(lineWidth: 1.0, dash: [2.5, 3])
                )
            )
            .frame(width: max(width, 4), height: max(height, 4))
            .contentShape(Rectangle())
            .onTapGesture { selectedZone = zone }
    }

    private func stripBadge(_ zone: EdgeZone, point: CGPoint) -> some View {
        let enabled = state.config[zone].enabled
        let pct = Int((state.config[zone].width * 100).rounded())
        return Button {
            selectedZone = zone
            state.config[zone].enabled.toggle()
        } label: {
            Text("\(zone.shortName) \(pct)%")
                .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                .foregroundStyle(enabled ? Color.primary : Color.secondary)
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color(NSColor.controlBackgroundColor).opacity(0.85))
                )
        }
        .buttonStyle(.plain)
        .help("Click to \(enabled ? "disable" : "enable") \(zone.controlName)")
        .position(point)
    }

    private func handle(zone: EdgeZone, verticalBar: Bool, at point: CGPoint,
                        drag: @escaping (CGPoint) -> Void) -> some View {
        let selected = selectedZone == zone
        return RoundedRectangle(cornerRadius: 2.5)
            .fill(Color.primary.opacity(selected ? 0.95 : 0.72))
            .frame(width: verticalBar ? 5 : 24, height: verticalBar ? 24 : 5)
            .padding(6)
            .contentShape(Rectangle())
            .position(point)
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named("pad"))
                    .onChanged { value in
                        selectedZone = zone
                        drag(value.location)
                    }
            )
            .onHover { hovering in
                if hovering {
                    (verticalBar ? NSCursor.resizeLeftRight : NSCursor.resizeUpDown).push()
                } else {
                    NSCursor.pop()
                }
            }
    }

    private func set(_ zone: EdgeZone, _ width: Double) {
        state.config[zone].width = min(max(width, 0.03), 0.25)
    }
}
