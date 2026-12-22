import Foundation
import ObjectiveC

/// Private CoreBrightness `KeyboardBrightnessClient`. A no-op if anything is missing.
final class KeyboardBacklightController: SystemControl {
    private typealias CopyIDs = @convention(c) (AnyObject, Selector) -> Unmanaged<NSArray>?
    private typealias Getter = @convention(c) (AnyObject, Selector, UInt64) -> Float
    private typealias SetBool = @convention(c) (AnyObject, Selector, Bool, UInt64) -> Bool
    private typealias SetFade = @convention(c) (AnyObject, Selector, Float, UInt32, Bool, UInt64) -> Bool
    private typealias Setter = @convention(c) (AnyObject, Selector, Float, UInt64) -> Bool

    private let getSelector = NSSelectorFromString("brightnessForKeyboard:")
    private let setFadeSelector = NSSelectorFromString("setBrightness:fadeSpeed:commit:forKeyboard:")
    private let setSelector = NSSelectorFromString("setBrightness:forKeyboard:")
    private let autoSelector = NSSelectorFromString("enableAutoBrightness:forKeyboard:")
    private var client: NSObject?
    private var keyboard: UInt64?
    private var cachedLevel: Double?
    private var lastWriteTime: TimeInterval = 0
    private var disabledAutoBrightness = false

    init() {
        let bundle = Bundle(path: "/System/Library/PrivateFrameworks/CoreBrightness.framework")
        guard bundle?.load() == true,
              let type = NSClassFromString("KeyboardBrightnessClient") as? NSObject.Type
        else { return }
        let object = type.init()
        let copySelector = NSSelectorFromString("copyKeyboardBacklightIDs")
        guard object.responds(to: copySelector),
              object.responds(to: getSelector),
              object.responds(to: setFadeSelector) || object.responds(to: setSelector)
        else { return }
        let copy = unsafeBitCast(object.method(for: copySelector), to: CopyIDs.self)
        let ids = copy(object, copySelector)?.takeRetainedValue() as? [NSNumber]
        client = object
        keyboard = ids?.first?.uint64Value
    }

    var isAvailable: Bool { client != nil && keyboard != nil }

    var level: Double? {
        guard let client, let keyboard else { return nil }
        let now = ProcessInfo.processInfo.systemUptime
        if let cached = cachedLevel, now - lastWriteTime < 0.35 {
            return cached
        }
        let get = unsafeBitCast(client.method(for: getSelector), to: Getter.self)
        let hw = Double(get(client, getSelector, keyboard))
        cachedLevel = hw
        return hw
    }

    func setLevel(_ value: Double) {
        guard let client, let keyboard else { return }
        let clamped = min(max(value, 0), 1)
        cachedLevel = clamped
        lastWriteTime = ProcessInfo.processInfo.systemUptime

        if !disabledAutoBrightness && client.responds(to: autoSelector) {
            let setAuto = unsafeBitCast(client.method(for: autoSelector), to: SetBool.self)
            disabledAutoBrightness = setAuto(client, autoSelector, false, keyboard)
        }

        if client.responds(to: setFadeSelector) {
            let setFade = unsafeBitCast(client.method(for: setFadeSelector), to: SetFade.self)
            _ = setFade(client, setFadeSelector, Float(clamped), 0, true, keyboard)
        } else if client.responds(to: setSelector) {
            let set = unsafeBitCast(client.method(for: setSelector), to: Setter.self)
            _ = set(client, setSelector, Float(clamped), keyboard)
        }
    }
}
