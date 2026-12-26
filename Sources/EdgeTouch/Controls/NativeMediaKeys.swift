import AppKit

/// Posts real media-key events (the same ones the keyboard sends) so macOS itself changes the
/// level and draws its own native HUD.
enum NativeMediaKeys {
    enum Key: Int {
        case soundUp = 0, soundDown = 1, brightnessUp = 2, brightnessDown = 3
        case mute = 7, illuminationUp = 21, illuminationDown = 22
    }

    static func tap(_ key: Key) {
        post(key.rawValue, down: true)
        post(key.rawValue, down: false)
    }

    private static func post(_ key: Int, down: Bool) {
        let state = down ? 0xa00 : 0xb00
        guard let event = NSEvent.otherEvent(
            with: .systemDefined, location: .zero,
            modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(state)),
            timestamp: 0, windowNumber: 0, context: nil, subtype: 8,
            data1: (key << 16) | state, data2: -1) else { return }
        event.cgEvent?.post(tap: .cghidEventTap)
    }
}
