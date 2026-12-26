import AppKit
import CoreGraphics
import Foundation

final class BrightnessController: SystemControl {
    private typealias DSGetter = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias DSSetter = @convention(c) (CGDirectDisplayID, Float) -> Int32

    private let dsGetter: DSGetter?
    private let dsSetter: DSSetter?

    static var sharedExternalLevel: [CGDirectDisplayID: Double] = [:]
    static weak var shared: BrightnessController?

    static func setBuiltInBrightness(displayID: CGDirectDisplayID, value: Double) {
        let clamped = min(max(value, 0.0), 1.0)
        guard let controller = shared else { return }
        _ = controller.dsSetter?(displayID, Float(clamped))
    }

    static func getBuiltInBrightness(displayID: CGDirectDisplayID) -> Double? {
        guard let controller = shared, let dsGetter = controller.dsGetter else { return nil }
        var val: Float = 0
        return dsGetter(displayID, &val) == 0 ? Double(val) : nil
    }

    static func setExternalBrightness(displayID: CGDirectDisplayID, value: Double) {
        let clamped = min(max(value, 0.0), 1.0)
        sharedExternalLevel[displayID] = clamped
        guard let controller = shared, let target = controller.screen(for: displayID) else { return }
        controller.applyExternal(id: displayID, screen: target, value: clamped)
    }

    private var cachedExternalLevel: [CGDirectDisplayID: Double] = [:]
    private var dimmerWindows: [CGDirectDisplayID: NSWindow] = [:]

    private var hudWindows: [CGDirectDisplayID: NSWindow] = [:]
    private var hudSegments: [CGDirectDisplayID: [NSView]] = [:]
    private var hudHideWorkItem: DispatchWorkItem?

    private var activeDisplayID: CGDirectDisplayID?
    private var lastSetTime: TimeInterval = 0

    private let segmentCount = 16

    init() {
        let handle = dlopen(
            "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)
        dsGetter = handle.flatMap { dlsym($0, "DisplayServicesGetBrightness") }
            .map { unsafeBitCast($0, to: DSGetter.self) }
        dsSetter = handle.flatMap { dlsym($0, "DisplayServicesSetBrightness") }
            .map { unsafeBitCast($0, to: DSSetter.self) }
        Self.shared = self
    }

    private func displayUnderCursor() -> CGDirectDisplayID? {
        guard let event = CGEvent(source: nil) else { return nil }
        var displayID: CGDirectDisplayID = 0
        var count: UInt32 = 0
        let err = CGGetDisplaysWithPoint(event.location, 1, &displayID, &count)
        return (err == .success && count > 0) ? displayID : nil
    }

    private func lockedOrCurrentDisplay() -> CGDirectDisplayID? {
        let now = Date().timeIntervalSince1970
        if now - lastSetTime > 1.0 || activeDisplayID == nil {
            activeDisplayID = displayUnderCursor()
        }
        lastSetTime = now
        return activeDisplayID
    }

    private func screen(for id: CGDirectDisplayID) -> NSScreen? {
        NSScreen.screens.first { s in
            guard let num = s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
                return false
            }
            return CGDirectDisplayID(num.uint32Value) == id
        }
    }

    private func isBuiltIn(_ screen: NSScreen) -> Bool {
        guard let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        else { return false }
        return CGDisplayIsBuiltin(CGDirectDisplayID(num.uint32Value)) != 0
    }

    var isAvailable: Bool { true }

    var level: Double? {
        guard let id = displayUnderCursor(), let target = screen(for: id) else { return nil }
        if isBuiltIn(target) {
            if let dsGetter {
                var value: Float = 0
                if dsGetter(id, &value) == 0 {
                    return Double(value)
                }
            }
            return nil
        }
        return cachedExternalLevel[id] ?? 1.0
    }

    func setLevel(_ value: Double) {
        let clamped = min(max(value, 0.0), 1.0)
        guard let id = lockedOrCurrentDisplay(), let target = screen(for: id) else { return }

        if isBuiltIn(target) {
            // Built-in panel: set it directly. The system HUD is shown by AppState via SystemOSD.
            _ = dsSetter?(id, Float(clamped))
            return
        }

        applyExternal(id: id, screen: target, value: clamped)
    }

    fileprivate func applyExternal(id: CGDirectDisplayID, screen target: NSScreen, value clamped: Double) {
        cachedExternalLevel[id] = clamped
        Self.sharedExternalLevel[id] = clamped
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let window = self.dimmerWindow(for: id, screen: target)
            let darkness = 1.0 - clamped
            window.backgroundColor = NSColor.black.withAlphaComponent(darkness * 0.92)
            if darkness > 0.005 {
                window.orderFrontRegardless()
            } else {
                window.orderOut(nil)
            }
        }
    }

    private func dimmerWindow(for id: CGDirectDisplayID, screen: NSScreen) -> NSWindow {
        if let existing = dimmerWindows[id] {
            return existing
        }
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: screen.frame.size),
            styleMask: .borderless,
            backing: .buffered,
            defer: false,
            screen: screen
        )
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.level = .screenSaver
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        window.backgroundColor = .clear
        window.setFrame(screen.frame, display: true)
        dimmerWindows[id] = window
        return window
    }

    private func showHUD(for id: CGDirectDisplayID, screen: NSScreen, value: Double) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let window = self.hudWindow(for: id, screen: screen)
            if let segments = self.hudSegments[id] {
                let filled = Int((value * Double(self.segmentCount)).rounded())
                for (index, seg) in segments.enumerated() {
                    seg.layer?.backgroundColor = index < filled
                        ? NSColor.white.withAlphaComponent(0.95).cgColor
                        : NSColor.white.withAlphaComponent(0.22).cgColor
                }
            }

            window.alphaValue = 1.0
            window.orderFrontRegardless()

            self.hudHideWorkItem?.cancel()
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                for (_, hud) in self.hudWindows {
                    NSAnimationContext.runAnimationGroup { ctx in
                        ctx.duration = 0.25
                        hud.animator().alphaValue = 0.0
                    } completionHandler: {
                        if hud.alphaValue == 0.0 {
                            hud.orderOut(nil)
                        }
                    }
                }
            }
            self.hudHideWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: work)
        }
    }

    private func hudWindow(for id: CGDirectDisplayID, screen: NSScreen) -> NSWindow {
        if let existing = hudWindows[id] {
            return existing
        }

        let width: CGFloat = 290
        let height: CGFloat = 56
        let x = screen.visibleFrame.maxX - width - 20
        let y = screen.visibleFrame.maxY - height - 16

        let window = NSWindow(
            contentRect: NSRect(x: x, y: y, width: width, height: height),
            styleMask: .borderless,
            backing: .buffered,
            defer: false,
            screen: screen
        )
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.hasShadow = true
        window.ignoresMouseEvents = true
        window.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        window.backgroundColor = .clear

        let visualEffect = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        visualEffect.material = .hudWindow
        visualEffect.blendingMode = .behindWindow
        visualEffect.appearance = NSAppearance(named: .darkAqua)
        visualEffect.state = .active
        visualEffect.wantsLayer = true
        visualEffect.layer?.cornerRadius = height / 2
        visualEffect.layer?.masksToBounds = true
        visualEffect.layer?.borderWidth = 0.5
        visualEffect.layer?.borderColor = NSColor.white.withAlphaComponent(0.18).cgColor
        window.contentView = visualEffect

        let iconView = NSImageView(frame: NSRect(x: 20, y: (height - 22) / 2, width: 22, height: 22))
        if let symbol = NSImage(systemSymbolName: "sun.max.fill", accessibilityDescription: "Brightness") {
            let config = NSImage.SymbolConfiguration(pointSize: 18, weight: .medium)
            iconView.image = symbol.withSymbolConfiguration(config)
        }
        iconView.contentTintColor = .white
        visualEffect.addSubview(iconView)

        let startX: CGFloat = 56
        let totalTrackWidth: CGFloat = width - startX - 24
        let gap: CGFloat = 2.5
        let segWidth = (totalTrackWidth - (gap * CGFloat(segmentCount - 1))) / CGFloat(segmentCount)
        let segHeight: CGFloat = 4
        let segY = (height - segHeight) / 2

        var segments: [NSView] = []
        for i in 0..<segmentCount {
            let seg = NSView(frame: NSRect(
                x: startX + CGFloat(i) * (segWidth + gap),
                y: segY,
                width: segWidth,
                height: segHeight
            ))
            seg.wantsLayer = true
            seg.layer?.cornerRadius = segHeight / 2
            seg.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.95).cgColor
            visualEffect.addSubview(seg)
            segments.append(seg)
        }
        hudSegments[id] = segments

        hudWindows[id] = window
        return window
    }
}
