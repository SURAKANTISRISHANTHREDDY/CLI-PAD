import Foundation
import ObjectiveC

/// Private CoreBrightness `KeyboardBrightnessClient`. A no-op if anything is missing.
final class KeyboardBacklightController: SystemControl {
    private typealias CopyIDs = @convention(c) (AnyObject, Selector) -> Unmanaged<NSArray>?
    private typealias Getter = @convention(c) (AnyObject, Selector, UInt64) -> Float
    private typealias Setter = @convention(c) (AnyObject, Selector, Float, UInt64) -> Bool

    private let getSelector = NSSelectorFromString("brightnessForKeyboard:")
    private let setSelector = NSSelectorFromString("setBrightness:forKeyboard:")
    private var client: NSObject?
    private var keyboard: UInt64?

    init() {
        let bundle = Bundle(path: "/System/Library/PrivateFrameworks/CoreBrightness.framework")
        guard bundle?.load() == true,
              let type = NSClassFromString("KeyboardBrightnessClient") as? NSObject.Type
        else { return }
        let object = type.init()
        let copySelector = NSSelectorFromString("copyKeyboardBacklightIDs")
        guard object.responds(to: copySelector),
              object.responds(to: getSelector),
              object.responds(to: setSelector)
        else { return }
        let copy = unsafeBitCast(object.method(for: copySelector), to: CopyIDs.self)
        let ids = copy(object, copySelector)?.takeRetainedValue() as? [NSNumber]
        client = object
        keyboard = ids?.first?.uint64Value
    }

    var isAvailable: Bool { client != nil && keyboard != nil }

    var level: Double? {
        guard let client, let keyboard else { return nil }
        let get = unsafeBitCast(client.method(for: getSelector), to: Getter.self)
        return Double(get(client, getSelector, keyboard))
    }

    func setLevel(_ value: Double) {
        guard let client, let keyboard else { return }
        let set = unsafeBitCast(client.method(for: setSelector), to: Setter.self)
        _ = set(client, setSelector, Float(value), keyboard)
    }
}
