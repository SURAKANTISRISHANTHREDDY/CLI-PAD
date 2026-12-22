import AppKit
import EdgeTouchCore

/// Joins raw touches, the classifier and the event tap.
/// Touch frames arrive on a background thread, so shared state sits behind `lock`.
final class EdgeControlEngine: ObservableObject {
    var onAdjust: (EdgeZone, Double) -> Void = { _, _ in }
    var onCornerDoubleTap: (CornerZone) -> Void = { _ in }
    @Published private(set) var rawTouchAvailable = false
    @Published private(set) var tapActive = false
    /// Only filled while the Settings diagram is visible.
    @Published private(set) var debugTouches: [TouchPoint] = []

    private let input: TrackpadInputProvider
    private let interceptor = ScrollEventInterceptor()
    private let lock = NSLock()
    private let volumeHaptics = EdgeHapticFeedback()
    private var lastActiveZone: EdgeZone?
    private lazy var volumePacer = CoalescedLevelPacer(flushInterval: 1.0 / 120.0, minDelta: 0.001) { [weak self] delta in
        guard let self else { return }
        DispatchQueue.main.async {
            self.onAdjust(.right, delta)
            if let vol = self.currentVolumeLevel?() {
                self.volumeHaptics.emitForLevel(vol)
            }
        }
    }
    private lazy var brightnessPacer = CoalescedLevelPacer(flushInterval: 1.0 / 120.0, minDelta: 0.001) { [weak self] delta in
        guard let self else { return }
        DispatchQueue.main.async {
            self.onAdjust(.left, delta)
        }
    }
    private lazy var keyboardPacer = CoalescedLevelPacer(flushInterval: 1.0 / 120.0, minDelta: 0.001) { [weak self] delta in
        guard let self else { return }
        DispatchQueue.main.async {
            self.onAdjust(.top, delta)
        }
    }
    var currentVolumeLevel: (() -> Double?)?
    private var classifier: EdgeZoneClassifier
    private var activeDevice: Int?
    private var cursorAnchor: CGPoint?
    private var swallowMomentum = false
    private var debugging = false
    private var wakeObserver: NSObjectProtocol?

    init(config: AppConfig, input: TrackpadInputProvider = MultitouchMonitor()) {
        self.input = input
        classifier = EdgeZoneClassifier(config: config)
    }

    func start() {
        input.onFrame = { [weak self] in self?.handle($0) }
        rawTouchAvailable = input.start()
        interceptor.handler = { [weak self] in self?.filter($0, $1) ?? false }
        tapActive = interceptor.start()
        if wakeObserver == nil {
            wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
            ) { [weak self] _ in self?.restart() }
        }
    }

    func stop() {
        input.stop()
        interceptor.stop()
        lock.lock()
        classifier.reset()
        activeDevice = nil
        cursorAnchor = nil
        lock.unlock()
    }

    func restart() {
        stop()
        start()
    }

    func update(config: AppConfig) {
        lock.lock()
        classifier.config = config
        lock.unlock()
    }

    func setDebugging(_ on: Bool) {
        lock.lock()
        debugging = on
        lock.unlock()
        if !on { debugTouches = [] }
    }

    private static func modifiers(_ flags: CGEventFlags) -> Set<ModifierKey> {
        var set: Set<ModifierKey> = []
        if flags.contains(.maskAlternate) { set.insert(.option) }
        if flags.contains(.maskControl) { set.insert(.control) }
        if flags.contains(.maskCommand) { set.insert(.command) }
        if flags.contains(.maskSecondaryFn) { set.insert(.fn) }
        return set
    }

    private func handle(_ frame: TouchFrame) {
        let held = Self.modifiers(CGEventSource.flagsState(.combinedSessionState))
        let idleKeySeconds = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown)
        lock.lock()
        // Don't let an idle second trackpad reset a gesture in progress.
        if let device = activeDevice, device != frame.device {
            lock.unlock()
            return
        }
        let typingSuppressed = classifier.config.ignoreTouchesWhileTyping
            && !classifier.isCapturing
            && idleKeySeconds < 0.35
        activeDevice = frame.touches.isEmpty ? nil : frame.device
        classifier.widthMM = frame.widthMM
        classifier.heightMM = frame.heightMM
        let result: EdgeZoneClassifier.Adjustment?
        if typingSuppressed {
            result = nil
        } else {
            result = classifier.process(frame.touches, at: frame.timestamp, modifiers: held)
        }
        if classifier.isCapturing {
            if cursorAnchor == nil { cursorAnchor = CGEvent(source: nil)?.location }
            if classifier.isEngaged { swallowMomentum = true }
        } else {
            cursorAnchor = nil
        }
        let tapped = classifier.consumeDoubleTap()
        let debug = debugging
        lock.unlock()

        if result != nil || tapped != nil || debug {
            DispatchQueue.main.async { [weak self] in
                if debug { self?.debugTouches = frame.touches }
                if let result {
                        if result.zone != self?.lastActiveZone {
                            self?.lastActiveZone = result.zone
                            if result.zone == .right {
                                self?.volumeHaptics.resetDetent()
                                self?.volumeHaptics.emit(.zoneSwitch)
                            }
                        }
                        switch result.zone {
                        case .right:
                            self?.volumePacer.enqueue(delta: result.delta)
                        case .left:
                            self?.brightnessPacer.enqueue(delta: result.delta)
                        case .top:
                            self?.keyboardPacer.enqueue(delta: result.delta)
                        default:
                            self?.onAdjust(result.zone, result.delta)
                        }
                    } else {
                        self?.lastActiveZone = nil
                    }
                if let tapped { self?.onCornerDoubleTap(tapped) }
            }
        }
    }

    private func filter(_ type: CGEventType, _ event: CGEvent) -> Bool {
        lock.lock()
        let config = classifier.config
        let capturing = classifier.isCapturing
        let anchor = cursorAnchor
        let oneFinger = classifier.fingerCount == 1
        let momentum = event.getIntegerValueField(.scrollWheelEventMomentumPhase) != 0
        if type == .scrollWheel && !capturing && !momentum { swallowMomentum = false }
        let dropMomentum = momentum && swallowMomentum
        lock.unlock()

        if type == .mouseMoved {
            // A one-finger edge swipe would otherwise drag the pointer along.
            guard capturing, oneFinger, let anchor else { return false }
            CGWarpMouseCursorPosition(anchor)
            CGAssociateMouseAndMouseCursorPosition(1)  // cancels the post-warp delay
            return true
        }
        guard type == .scrollWheel else { return false }
        if capturing || dropMomentum { return true }
        return rawTouchAvailable ? false : fallback(event, config: config)
    }

    /// No raw coordinates: modifier + vertical scroll drives a control.
    private func fallback(_ event: CGEvent, config: AppConfig) -> Bool {
        guard config.edgeControlsEnabled else { return false }
        let held = Self.modifiers(event.flags)
        let bindings: [(EdgeZone, ModifierKey)] = [
            (.right, config.fallbackVolume),
            (.left, config.fallbackBrightness),
            (.top, config.fallbackKeyboard),
        ]
        guard let zone = bindings.first(where: {
            $0.1 != .none && held.contains($0.1) && config[$0.0].enabled
        })?.0 else { return false }
        let points = event.getDoubleValueField(.scrollWheelEventPointDeltaAxis1)
        let settings = config[zone]
        let delta = points / 1400 * settings.sensitivity * (settings.inverted ? -1 : 1)
        if delta != 0 {
            switch zone {
            case .right:
                volumePacer.enqueue(delta: delta)
            case .left:
                brightnessPacer.enqueue(delta: delta)
            case .top:
                keyboardPacer.enqueue(delta: delta)
            default:
                onAdjust(zone, delta)
            }
        }
        return true
    }
}
