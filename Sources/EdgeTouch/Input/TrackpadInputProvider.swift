import EdgeTouchCore

struct TouchFrame {
    var device: Int
    var touches: [TouchPoint]
    var timestamp: Double
    var widthMM: Double
    var heightMM: Double
}

protocol TrackpadInputProvider: AnyObject {
    /// Called on a background thread.
    var onFrame: ((TouchFrame) -> Void)? { get set }
    /// Returns false when raw touches are unavailable.
    func start() -> Bool
    func stop()
}
