import Foundation

public enum EdgeZone: String, Codable, CaseIterable, Sendable {
    case left, right, top, bottom
    public var controlName: String {
        switch self {
        case .left: return "Display Brightness"
        case .right: return "Volume"
        case .top: return "Keyboard Backlight"
        case .bottom: return "Bottom Slider"
        }
    }
}

public enum CornerZone: String, Codable, CaseIterable, Sendable {
    case topLeft, topRight, bottomLeft, bottomRight
    public var displayName: String {
        switch self {
        case .topLeft: return "Top Left"
        case .topRight: return "Top Right"
        case .bottomLeft: return "Bottom Left"
        case .bottomRight: return "Bottom Right"
        }
    }
    public var shortName: String {
        switch self {
        case .topLeft: return "TL"
        case .topRight: return "TR"
        case .bottomLeft: return "BL"
        case .bottomRight: return "BR"
        }
    }
}

public enum CornerActionKind: String, Codable, CaseIterable, Sendable {
    case none, openApp, toggleMute, openQuickPicker, sleepDisplay, nextTrack, previousTrack
    public var displayName: String {
        switch self {
        case .none: return "None"
        case .openApp: return "Open App…"
        case .toggleMute: return "Toggle Mute"
        case .openQuickPicker: return "Open Quick Picker"
        case .sleepDisplay: return "Sleep Display"
        case .nextTrack: return "Next Track"
        case .previousTrack: return "Previous Track"
        }
    }
}

public struct CornerSettings: Codable, Equatable, Sendable {
    public var areaSize: Double? = nil
    public var enabled = true
    public var action = CornerActionKind.none
    public var appBundleID: String?
    public var appName: String?
    public var appPath: String?
    public init() {}
}

public enum ModifierKey: String, Codable, CaseIterable, Sendable {
    case none, option, control, command, fn
}

public enum SwipeAxis: String, Codable, CaseIterable, Sendable { case horizontal, vertical }
public enum ResponseCurve: String, Codable, CaseIterable, Sendable { case linear, damped }
public enum FingerMode: String, Codable, CaseIterable, Sendable {
    case one, two, either
    public func allows(_ count: Int) -> Bool {
        switch self {
        case .one: return count == 1
        case .two: return count == 2
        case .either: return count == 1 || count == 2
        }
    }
}
public enum RetrievalMode: String, Codable, CaseIterable, Sendable { case paste, copyOnly }

public struct EdgeSettings: Codable, Equatable, Sendable {
    public var enabled = true
    public var width = 0.08
    public var sensitivity = 1.0
    public var inverted = false
    public var curve = ResponseCurve.linear
    public var modifier = ModifierKey.none
    public init() {}
}

/// Modifier bit values match Carbon's cmdKey / shiftKey / optionKey / controlKey.
public struct HotkeySpec: Codable, Equatable, Hashable, Sendable {
    public static let command: UInt32 = 1 << 8
    public static let shift: UInt32 = 1 << 9
    public static let option: UInt32 = 1 << 11
    public static let control: UInt32 = 1 << 12

    public var keyCode: UInt32
    public var modifiers: UInt32
    public var keyLabel: String

    public init(keyCode: UInt32, modifiers: UInt32, keyLabel: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.keyLabel = keyLabel
    }

    public var display: String {
        var s = ""
        if modifiers & Self.control != 0 { s += "⌃" }
        if modifiers & Self.option != 0 { s += "⌥" }
        if modifiers & Self.shift != 0 { s += "⇧" }
        if modifiers & Self.command != 0 { s += "⌘" }
        return s + keyLabel
    }
}

public enum HotkeyBackend: String, Equatable, Sendable {
    case carbon
    case eventTap
}

/// Routes shortcuts with ⌘ or ⌃ through Carbon `RegisterEventHotKey`, and
/// Option/Shift-only combinations (e.g. ⌥⇧C, ⌥⇧P) through a CGEventTap because
/// macOS 15+ may refuse or silently ignore those via Carbon.
public enum HotkeyRouter {
    public static func preferredBackend(for spec: HotkeySpec) -> HotkeyBackend {
        let hasCmdOrCtrl = (spec.modifiers & (HotkeySpec.command | HotkeySpec.control)) != 0
        return hasCmdOrCtrl ? .carbon : .eventTap
    }
}

public struct AppConfig: Codable, Equatable, Sendable {
    public static let currentVersion = 2

    public var configVersion = AppConfig.currentVersion
    public var edgeControlsEnabled = true
    public var left = EdgeSettings()
    public var right = EdgeSettings()
    public var top = EdgeSettings()
    public var bottom = EdgeSettings()
    public var topAxis = SwipeAxis.horizontal
    public var bottomAxis = SwipeAxis.horizontal
    public var bottomTarget: EdgeZone = .right
    public var fingerMode = FingerMode.either
    public var ignoreTouchesWhileTyping = true
    public var showHUD = true
    public var useSimpleOverlayFallback = false
    public var cornerSize = 0.12
    public var topLeft = CornerSettings()
    public var topRight = CornerSettings()
    public var bottomLeft = CornerSettings()
    public var bottomRight = CornerSettings()
    public var excludedApps: [String] = []

    // Used only when raw multitouch is unavailable (modifier + scroll).
    public var fallbackVolume = ModifierKey.option
    public var fallbackBrightness = ModifierKey.control
    public var fallbackKeyboard = ModifierKey.fn

    public var recordingEnabled = true
    public var privacyFilter = true
    public var captureImages = true
    public var maxItems = 200
    public var retentionDays = 30
    public var menuItemsPerFolder = 10
    public var menuFolderCount = 3
    public var menuTitleLength = 40
    public var confirmClearHistory = false
    public var clipboardExcludedApps = [
        "com.apple.Passwords", "com.apple.keychainaccess",
        "com.1password.1password", "com.agilebits.onepassword7", "com.bitwarden.desktop",
    ]
    public var extraIgnoredTypes: [String] = []

    public var retrievalMode = RetrievalMode.paste
    // Key codes: 9 = V, 35 = P.
    public var pickerHotkey = HotkeySpec(
        keyCode: 9, modifiers: HotkeySpec.command | HotkeySpec.shift, keyLabel: "V")
    public var pauseHotkey = HotkeySpec(
        keyCode: 35, modifiers: HotkeySpec.control | HotkeySpec.option, keyLabel: "P")
    public var slotHotkeysEnabled = true

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppConfig()
        let decodedVersion = try c.decodeIfPresent(Int.self, forKey: .configVersion) ?? 1
        configVersion = max(decodedVersion, AppConfig.currentVersion)
        edgeControlsEnabled = try c.decodeIfPresent(Bool.self, forKey: .edgeControlsEnabled) ?? d.edgeControlsEnabled
        left = try c.decodeIfPresent(EdgeSettings.self, forKey: .left) ?? d.left
        right = try c.decodeIfPresent(EdgeSettings.self, forKey: .right) ?? d.right
        top = try c.decodeIfPresent(EdgeSettings.self, forKey: .top) ?? d.top
        bottom = try c.decodeIfPresent(EdgeSettings.self, forKey: .bottom) ?? d.bottom
        topAxis = try c.decodeIfPresent(SwipeAxis.self, forKey: .topAxis) ?? d.topAxis
        bottomAxis = try c.decodeIfPresent(SwipeAxis.self, forKey: .bottomAxis) ?? d.bottomAxis
        bottomTarget = try c.decodeIfPresent(EdgeZone.self, forKey: .bottomTarget) ?? d.bottomTarget
        let decodedFingerMode = try c.decodeIfPresent(FingerMode.self, forKey: .fingerMode) ?? d.fingerMode
        // One-time v2 migration: reset saved "two"-only configs to "one or two".
        fingerMode = decodedVersion < 2 ? .either : decodedFingerMode
        ignoreTouchesWhileTyping = try c.decodeIfPresent(Bool.self, forKey: .ignoreTouchesWhileTyping) ?? d.ignoreTouchesWhileTyping
        showHUD = try c.decodeIfPresent(Bool.self, forKey: .showHUD) ?? d.showHUD
        useSimpleOverlayFallback = try c.decodeIfPresent(Bool.self, forKey: .useSimpleOverlayFallback) ?? d.useSimpleOverlayFallback
        cornerSize = try c.decodeIfPresent(Double.self, forKey: .cornerSize) ?? d.cornerSize
        topLeft = try c.decodeIfPresent(CornerSettings.self, forKey: .topLeft) ?? d.topLeft
        topRight = try c.decodeIfPresent(CornerSettings.self, forKey: .topRight) ?? d.topRight
        bottomLeft = try c.decodeIfPresent(CornerSettings.self, forKey: .bottomLeft) ?? d.bottomLeft
        bottomRight = try c.decodeIfPresent(CornerSettings.self, forKey: .bottomRight) ?? d.bottomRight
        excludedApps = try c.decodeIfPresent([String].self, forKey: .excludedApps) ?? d.excludedApps
        fallbackVolume = try c.decodeIfPresent(ModifierKey.self, forKey: .fallbackVolume) ?? d.fallbackVolume
        fallbackBrightness = try c.decodeIfPresent(ModifierKey.self, forKey: .fallbackBrightness) ?? d.fallbackBrightness
        fallbackKeyboard = try c.decodeIfPresent(ModifierKey.self, forKey: .fallbackKeyboard) ?? d.fallbackKeyboard
        recordingEnabled = try c.decodeIfPresent(Bool.self, forKey: .recordingEnabled) ?? d.recordingEnabled
        privacyFilter = try c.decodeIfPresent(Bool.self, forKey: .privacyFilter) ?? d.privacyFilter
        captureImages = try c.decodeIfPresent(Bool.self, forKey: .captureImages) ?? d.captureImages
        maxItems = try c.decodeIfPresent(Int.self, forKey: .maxItems) ?? d.maxItems
        retentionDays = try c.decodeIfPresent(Int.self, forKey: .retentionDays) ?? d.retentionDays
        menuItemsPerFolder = try c.decodeIfPresent(Int.self, forKey: .menuItemsPerFolder) ?? d.menuItemsPerFolder
        menuFolderCount = try c.decodeIfPresent(Int.self, forKey: .menuFolderCount) ?? d.menuFolderCount
        menuTitleLength = try c.decodeIfPresent(Int.self, forKey: .menuTitleLength) ?? d.menuTitleLength
        confirmClearHistory = try c.decodeIfPresent(Bool.self, forKey: .confirmClearHistory) ?? d.confirmClearHistory
        clipboardExcludedApps = try c.decodeIfPresent([String].self, forKey: .clipboardExcludedApps) ?? d.clipboardExcludedApps
        extraIgnoredTypes = try c.decodeIfPresent([String].self, forKey: .extraIgnoredTypes) ?? d.extraIgnoredTypes
        retrievalMode = try c.decodeIfPresent(RetrievalMode.self, forKey: .retrievalMode) ?? d.retrievalMode
        pickerHotkey = try c.decodeIfPresent(HotkeySpec.self, forKey: .pickerHotkey) ?? d.pickerHotkey
        pauseHotkey = try c.decodeIfPresent(HotkeySpec.self, forKey: .pauseHotkey) ?? d.pauseHotkey
        slotHotkeysEnabled = try c.decodeIfPresent(Bool.self, forKey: .slotHotkeysEnabled) ?? d.slotHotkeysEnabled
    }

    public subscript(zone: EdgeZone) -> EdgeSettings {
        get {
            switch zone {
            case .left: return left
            case .right: return right
            case .top: return top
            case .bottom: return bottom
            }
        }
        set {
            switch zone {
            case .left: left = newValue
            case .right: right = newValue
            case .top: top = newValue
            case .bottom: bottom = newValue
            }
        }
    }

    public func area(for corner: CornerZone) -> Double {
        return min(max(cornerSize, 0.05), 0.25)
    }

    public subscript(corner: CornerZone) -> CornerSettings {
        get {
            switch corner {
            case .topLeft: return topLeft
            case .topRight: return topRight
            case .bottomLeft: return bottomLeft
            case .bottomRight: return bottomRight
            }
        }
        set {
            switch corner {
            case .topLeft: topLeft = newValue
            case .topRight: topRight = newValue
            case .bottomLeft: bottomLeft = newValue
            case .bottomRight: bottomRight = newValue
            }
        }
    }
}
