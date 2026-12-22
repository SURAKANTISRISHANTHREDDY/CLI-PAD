import AppKit
import Foundation

final class CoalescedLevelPacer {
    private let queue = DispatchQueue(label: "com.edgetouch.level.pacer", qos: .userInteractive)
    private var pendingDelta: Double = 0
    private var flushScheduled = false
    private let flushInterval: TimeInterval
    private let minDelta: Double
    private let applyDelta: (Double) -> Void

    init(flushInterval: TimeInterval = 1.0 / 100.0,
         minDelta: Double = 0.0015,
         applyDelta: @escaping (Double) -> Void) {
        self.flushInterval = flushInterval
        self.minDelta = minDelta
        self.applyDelta = applyDelta
    }

    func enqueue(delta: Double) {
        queue.async { [weak self] in
            guard let self else { return }
            self.pendingDelta += delta
            guard !self.flushScheduled else { return }
            self.flushScheduled = true
            self.queue.asyncAfter(deadline: .now() + self.flushInterval) { [weak self] in
                guard let self else { return }
                let delta = self.pendingDelta
                self.pendingDelta = 0
                self.flushScheduled = false
                if abs(delta) >= self.minDelta {
                    self.applyDelta(delta)
                }
            }
        }
    }
}

enum EdgeHapticStyle {
    case step
    case boundary
    case zoneSwitch
}

final class EdgeHapticFeedback {
    private var lastDetentIndex: Int?
    private var lastPulseTime: TimeInterval = 0
    private let minSpacing: TimeInterval = 0.035

    func resetDetent() {
        lastDetentIndex = nil
    }

    func emitForLevel(_ normalized: Double, detentCount: Int = 16) {
        let clamped = min(max(normalized, 0), 1)
        let detent = Int((clamped * Double(detentCount)).rounded())

        if clamped <= 0.0001 || clamped >= 0.9999 {
            if lastDetentIndex != detent {
                lastDetentIndex = detent
                performBoundaryAccent()
            }
            return
        }

        if detent != lastDetentIndex {
            lastDetentIndex = detent
            perform(.levelChange)
        }
    }

    func emit(_ style: EdgeHapticStyle) {
        switch style {
        case .step:
            perform(.levelChange)
        case .zoneSwitch:
            perform(.alignment)
        case .boundary:
            performBoundaryAccent()
        }
    }

    private func performBoundaryAccent() {
        perform(.alignment)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.045) { [weak self] in
            self?.perform(.generic)
        }
    }

    private func perform(_ pattern: NSHapticFeedbackManager.FeedbackPattern) {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastPulseTime >= minSpacing else { return }
        lastPulseTime = now
        NSHapticFeedbackManager.defaultPerformer.perform(pattern, performanceTime: .now)
    }
}
