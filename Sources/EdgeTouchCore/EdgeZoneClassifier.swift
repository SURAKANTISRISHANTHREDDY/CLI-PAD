import Foundation

/// One finger in normalized trackpad coordinates; origin is bottom-left.
public struct TouchPoint: Equatable, Sendable {
    public var id: Int
    public var x: Double
    public var y: Double
    public init(id: Int, x: Double, y: Double) {
        self.id = id
        self.x = x
        self.y = y
    }
}

/// Pure gesture state machine: edge lock, palm rejection, curves.
///
/// A gesture is everything between the first finger landing and the last one lifting.
/// Once rejected it stays rejected, so an interior stroke can never be hijacked.
public struct EdgeZoneClassifier: Sendable {
    public struct Adjustment: Equatable, Sendable {
        public var zone: EdgeZone
        /// Change in the control's 0...1 range.
        public var delta: Double
    }

    private enum Phase: Equatable, Sendable {
        case idle
        case pending(EdgeZone)
        case engaged(EdgeZone)
        case cornerPending(CornerZone)
        case rejected
    }

    public static let minDuration = 0.08
    public static let minTravelMM = 3.0
    /// A second finger may join the gesture within this window.
    public static let joinWindow = 0.12

    // Corner double-tap thresholds.
    public static let maxTapDuration = 0.22
    public static let maxTapTravel = 0.02
    public static let doubleTapWindow = 0.35

    public var config: AppConfig
    public var widthMM = 130.0
    public var heightMM = 80.0

    private var phase = Phase.idle
    private var startTime = 0.0
    private var lastTime = 0.0
    private var start: [Int: TouchPoint] = [:]
    private var last: [Int: TouchPoint] = [:]
    private var cornerMaxTravel = 0.0
    private var lastTapCorner: CornerZone?
    private var lastTapTime = -10.0
    private var pendingDoubleTap: CornerZone?

    public init(config: AppConfig) { self.config = config }

    /// True while the underlying scroll / pointer movement should be swallowed.
    public var isCapturing: Bool {
        switch phase {
        case .pending, .engaged: return true
        case .idle, .cornerPending, .rejected: return false
        }
    }

    public var isEngaged: Bool {
        if case .engaged = phase { return true }
        return false
    }

    public var fingerCount: Int { start.count }

    /// Returns and clears the most recent double-tap detected in a bottom corner.
    public mutating func consumeDoubleTap() -> CornerZone? {
        defer { pendingDoubleTap = nil }
        return pendingDoubleTap
    }

    public func corner(x: Double, y: Double) -> CornerZone? {
        let size = min(max(config.cornerSize, 0.05), 0.25)
        if config.bottomLeft.enabled && config.bottomLeft.action != .none && x <= size && y <= size { return .bottomLeft }
        if config.bottomRight.enabled && config.bottomRight.action != .none && x >= 1 - size && y <= size { return .bottomRight }
        if config.topLeft.enabled && config.topLeft.action != .none && x <= size && y >= 1 - size { return .topLeft }
        if config.topRight.enabled && config.topRight.action != .none && x >= 1 - size && y >= 1 - size { return .topRight }
        return nil
    }

    public func zone(x: Double, y: Double) -> EdgeZone? {
        if corner(x: x, y: y) != nil { return nil }
        if config.left.enabled && x <= config.left.width { return .left }
        if config.right.enabled && x >= 1 - config.right.width { return .right }
        if config.top.enabled && y >= 1 - config.top.width { return .top }
        if config.bottom.enabled && y <= config.bottom.width { return .bottom }
        return nil
    }

    public mutating func reset() {
        phase = .idle
        start = [:]
        last = [:]
        cornerMaxTravel = 0.0
    }

    public mutating func process(
        _ touches: [TouchPoint], at time: Double, modifiers: Set<ModifierKey> = []
    ) -> Adjustment? {
        if touches.isEmpty {
            if case .cornerPending(let corner) = phase,
               time - startTime < Self.maxTapDuration,
               cornerMaxTravel < Self.maxTapTravel {
                if lastTapCorner == corner && (time - lastTapTime) <= Self.doubleTapWindow {
                    pendingDoubleTap = corner
                    lastTapCorner = nil
                    lastTapTime = -10.0
                } else {
                    lastTapCorner = corner
                    lastTapTime = time
                }
            }
            reset()
            return nil
        }
        let points = Dictionary(touches.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        defer {
            last = points
            lastTime = time
        }

        if phase == .idle {
            startTime = time
            start = points
            cornerMaxTravel = 0.0
            phase = initialPhase(for: touches, modifiers: modifiers)
            return nil
        }
        if phase == .rejected { return nil }
        if touches.count > 2 {  // 3+ fingers are system gestures
            phase = .rejected
            return nil
        }

        if case .cornerPending = phase {
            if points.count != 1 || Set(points.keys) != Set(start.keys) {
                phase = .rejected
                return nil
            }
            if let firstStart = start.values.first, let current = points.values.first {
                let dist = hypot(current.x - firstStart.x, current.y - firstStart.y)
                cornerMaxTravel = max(cornerMaxTravel, dist)
            }
            if cornerMaxTravel >= Self.maxTapTravel || (time - startTime) >= Self.maxTapDuration {
                phase = .rejected
            }
            return nil
        }

        if Set(points.keys) != Set(start.keys) {
            // Allow a late second finger; any other change ends the gesture.
            let isJoin = Set(start.keys).isSubset(of: Set(points.keys))
            if case .pending(let zone) = phase, isJoin,
               time - startTime <= Self.joinWindow,
               config.fingerMode.allows(points.count),
               points.values.allSatisfy({ self.zone(x: $0.x, y: $0.y) == zone }) {
                for (id, p) in points where start[id] == nil { start[id] = p }
            } else {
                phase = .rejected
            }
            return nil
        }

        switch phase {
        case .pending(let zone):
            // In two-finger-only mode, a lone finger has until the join window closes.
            if !config.fingerMode.allows(points.count) {
                if time - startTime > Self.joinWindow { phase = .rejected }
                return nil
            }
            let moved = travel(from: start, to: points)
            let vertical = axis(for: zone) == .vertical
            let along = abs(vertical ? moved.dy * heightMM : moved.dx * widthMM)
            let across = abs(vertical ? moved.dx * widthMM : moved.dy * heightMM)
            if across >= Self.minTravelMM && across > along {
                phase = .rejected  // moving inward: give the pointer back
            } else if along >= Self.minTravelMM && time - startTime >= Self.minDuration {
                phase = .engaged(zone)
            }
            return nil

        case .engaged(let zone):
            let moved = travel(from: last, to: points)
            var delta = axis(for: zone) == .vertical ? moved.dy : moved.dx
            if delta == 0 { return nil }
            let settings = config[zone]
            if settings.curve == .damped {
                let speed = abs(delta) / max(time - lastTime, 0.001)
                delta *= 0.35 + 0.65 * min(1, speed)
            }
            delta *= settings.sensitivity * (settings.inverted ? -1 : 1)
            return Adjustment(zone: zone, delta: delta)

        case .idle, .cornerPending, .rejected:
            return nil
        }
    }

    private func initialPhase(for touches: [TouchPoint], modifiers: Set<ModifierKey>) -> Phase {
        guard config.edgeControlsEnabled, touches.count <= 2,
              let first = touches.first
        else { return .rejected }
        // Bottom corners take priority over vertical Left/Right strips.
        if touches.count == 1, let corner = self.corner(x: first.x, y: first.y) {
            return .cornerPending(corner)
        }
        guard let zone = self.zone(x: first.x, y: first.y),
              touches.allSatisfy({ self.zone(x: $0.x, y: $0.y) == zone })
        else { return .rejected }
        // A lone finger is still pending in two-finger mode: the second may follow.
        if touches.count == 2 && !config.fingerMode.allows(2) { return .rejected }
        let required = config[zone].modifier
        if required != .none && !modifiers.contains(required) { return .rejected }
        return .pending(zone)
    }

    private func axis(for zone: EdgeZone) -> SwipeAxis {
        zone == .top ? config.topAxis : (zone == .bottom ? config.bottomAxis : .vertical)
    }

    private func travel(
        from a: [Int: TouchPoint], to b: [Int: TouchPoint]
    ) -> (dx: Double, dy: Double) {
        var dx = 0.0, dy = 0.0, n = 0.0
        for (id, p) in b {
            guard let q = a[id] else { continue }
            dx += p.x - q.x
            dy += p.y - q.y
            n += 1
        }
        return n == 0 ? (0, 0) : (dx / n, dy / n)
    }
}
