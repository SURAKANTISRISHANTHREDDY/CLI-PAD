import AppKit
import EdgeTouchCore
import CoreGraphics

/// Shows the real macOS system HUD (the same one the keyboard keys use) through the private
/// OSD.framework `OSDManager`. Falls back silently (returns false) if the class is missing.
/// Approach follows Ledge (MIT), written independently here.
enum SystemOSD {
    private typealias ShowFn = @convention(c) (
        AnyObject, Selector, Int64, UInt32, UInt32, UInt32, UInt32, UInt32, Bool
    ) -> Void

    private static let selector = NSSelectorFromString(
        "showImage:onDisplayID:priority:msecUntilFade:filledChiclets:totalChiclets:locked:")

    private static let manager: NSObject? = {
        dlopen("/System/Library/PrivateFrameworks/OSD.framework/OSD", RTLD_LAZY)
        guard let cls = NSClassFromString("OSDManager") as? NSObject.Type,
              cls.instancesRespond(to: selector),
              let shared = cls.perform(NSSelectorFromString("sharedManager"))?.takeUnretainedValue() as? NSObject
        else { return nil }
        return shared
    }()

    private static let chiclets: UInt32 = 16

    /// Image codes used by the system HUD.
    private enum Image: Int64 {
        case brightness = 1, speaker = 3, muted = 4, keyboardBacklight = 25, keyboardBacklightOff = 26
    }

    static func displayUnderCursor() -> CGDirectDisplayID {
        guard let event = CGEvent(source: nil) else { return CGMainDisplayID() }
        var id: CGDirectDisplayID = 0
        var count: UInt32 = 0
        if CGGetDisplaysWithPoint(event.location, 1, &id, &count) == .success, count > 0 { return id }
        return CGMainDisplayID()
    }

    @discardableResult
    static func show(_ image: Int64, level: Double, display: CGDirectDisplayID) -> Bool {
        guard let manager else { return false }
        let filled = UInt32((min(max(level, 0), 1) * Double(chiclets)).rounded())
        let imp = manager.method(for: selector)
        let fn = unsafeBitCast(imp, to: ShowFn.self)
        fn(manager, selector, image, display, 0x1f4, 1000, filled, chiclets, false)
        return true
    }

    /// Shows the HUD for an edge zone. Returns false if the system HUD is unavailable.
    @discardableResult
    static func show(zone: EdgeZone, level: Double) -> Bool {
        let display = displayUnderCursor()
        switch zone {
        case .left:
            return show(Image.brightness.rawValue, level: level, display: display)
        case .right:
            return show(level <= 0.001 ? Image.muted.rawValue : Image.speaker.rawValue,
                        level: level, display: display)
        case .top:
            return show(level <= 0.001 ? Image.keyboardBacklightOff.rawValue
                                       : Image.keyboardBacklight.rawValue,
                        level: level, display: display)
        case .bottom:
            return false
        }
    }

    static func isBuiltInUnderCursor() -> Bool {
        CGDisplayIsBuiltin(displayUnderCursor()) != 0
    }
}
