import AppKit
import Carbon.HIToolbox
import EdgeTouchCore

enum HotkeyRegistrationResult: Equatable {
    case active(HotkeyBackend)
    case failed(String)
}

/// Registers global hotkeys using Carbon `RegisterEventHotKey` when supported (⌘ or ⌃ present),
/// and falls back to a lightweight `CGEventTap` for Option/Shift-only combinations (e.g. `⌥⇧P`,
/// `⌥⇧C`) that macOS 15+ may refuse or silently ignore via Carbon, or when Carbon returns an error.
final class HotkeyManager {
    private var refs: [EventHotKeyRef] = []
    private var carbonActions: [UInt32: () -> Void] = [:]
    private var nextID: UInt32 = 1
    private var handler: EventHandlerRef?

    private struct KeyBinding: Hashable {
        let keyCode: UInt32
        let modifiers: UInt32
    }
    private var tapActions: [KeyBinding: () -> Void] = [:]
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?

    init() {
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                 eventKind: UInt32(kEventHotKeyPressed))
        let callback: EventHandlerUPP = { _, event, info in
            guard let event, let info else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject),
                              EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &id)
            let me = Unmanaged<HotkeyManager>.fromOpaque(info).takeUnretainedValue()
            me.carbonActions[id.id]?()
            return noErr
        }
        InstallEventHandler(GetApplicationEventTarget(), callback, 1, &type,
                            Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    deinit {
        stopEventTap()
    }

    func register(_ spec: HotkeySpec, label: String = "", action: @escaping () -> Void) -> HotkeyRegistrationResult {
        var carbonStatus: OSStatus = noErr

        if HotkeyRouter.preferredBackend(for: spec) == .carbon {
            let id = EventHotKeyID(signature: OSType(0x4544_4754), id: nextID)  // "EDGT"
            var ref: EventHotKeyRef?
            carbonStatus = RegisterEventHotKey(spec.keyCode, spec.modifiers, id,
                                               GetApplicationEventTarget(), 0, &ref)
            if carbonStatus == noErr, let ref {
                refs.append(ref)
                carbonActions[nextID] = action
                nextID += 1
                NSLog("EdgeTouch hotkey [%@] %@ -> active (carbon)", label, spec.display)
                return .active(.carbon)
            }
            NSLog("EdgeTouch hotkey [%@] %@ -> Carbon refused (OSStatus %d), trying CGEventTap",
                  label, spec.display, carbonStatus)
        }

        let binding = KeyBinding(keyCode: spec.keyCode, modifiers: spec.modifiers)
        tapActions[binding] = action
        if ensureEventTap() {
            NSLog("EdgeTouch hotkey [%@] %@ -> active (eventTap)", label, spec.display)
            return .active(.eventTap)
        }
        tapActions.removeValue(forKey: binding)

        if !AXIsProcessTrusted() {
            NSLog("EdgeTouch hotkey [%@] %@ -> failed (needs Accessibility)", label, spec.display)
            return .failed("Needs Accessibility")
        }
        if carbonStatus != noErr {
            NSLog("EdgeTouch hotkey [%@] %@ -> failed (OSStatus %d)", label, spec.display, carbonStatus)
            return .failed("macOS refused this combination (OSStatus \(carbonStatus))")
        }
        NSLog("EdgeTouch hotkey [%@] %@ -> failed (could not create event tap)", label, spec.display)
        return .failed("Could not start shortcut listener")
    }

    func unregisterAll() {
        refs.forEach { UnregisterEventHotKey($0) }
        refs = []
        carbonActions = [:]
        tapActions = [:]
        stopEventTap()
    }

    private func ensureEventTap() -> Bool {
        if eventTap != nil { return true }
        guard AXIsProcessTrusted() else { return false }

        let mask = CGEventMask(1) << CGEventType.keyDown.rawValue
        let callback: CGEventTapCallBack = { _, type, event, info in
            guard let info else { return Unmanaged.passUnretained(event) }
            let me = Unmanaged<HotkeyManager>.fromOpaque(info).takeUnretainedValue()
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                if let tap = me.eventTap {
                    CGEvent.tapEnable(tap: tap, enable: true)
                }
                return Unmanaged.passUnretained(event)
            }
            guard type == .keyDown,
                  event.getIntegerValueField(.keyboardEventAutorepeat) == 0 else {
                return Unmanaged.passUnretained(event)
            }
            let keyCode = UInt32(event.getIntegerValueField(.keyboardEventKeycode))
            let modifiers = HotkeyManager.carbonModifiers(from: event.flags)
            let binding = KeyBinding(keyCode: keyCode, modifiers: modifiers)
            if let action = me.tapActions[binding] {
                DispatchQueue.main.async(execute: action)
                return nil
            }
            return Unmanaged.passUnretained(event)
        }

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: callback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            return false
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        eventTap = tap
        runLoopSource = source
        return true
    }

    private func stopEventTap() {
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            runLoopSource = nil
        }
        if let tap = eventTap {
            CFMachPortInvalidate(tap)
            eventTap = nil
        }
    }

    private static func carbonModifiers(from flags: CGEventFlags) -> UInt32 {
        var result: UInt32 = 0
        if flags.contains(.maskCommand) { result |= HotkeySpec.command }
        if flags.contains(.maskShift) { result |= HotkeySpec.shift }
        if flags.contains(.maskAlternate) { result |= HotkeySpec.option }
        if flags.contains(.maskControl) { result |= HotkeySpec.control }
        return result
    }
}
