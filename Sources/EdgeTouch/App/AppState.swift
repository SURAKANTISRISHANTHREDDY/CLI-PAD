import AppKit
import Combine
import EdgeTouchCore

/// Single owner of stores, controllers and services. Main thread only.
final class AppState: ObservableObject {
    @Published var config: AppConfig {
        didSet { if config != oldValue { configStore.save(config); applyConfig() } }
    }
    @Published private(set) var snippetFolders: [SnippetFolder] = []
    @Published private(set) var snippets: [Snippet] = []
    @Published var levels: [EdgeZone: Double] = [:]
    @Published private(set) var hotkeyProblems: [String] = []
    @Published private(set) var hotkeyStatuses: [String: String] = [:]

    var openSettings: () -> Void = {}
    var openTrackpadSettings: () -> Void = {}
    var openSnippetEditor: () -> Void = {}
    var openFolderMenu: (SnippetFolder) -> Void = { _ in }
    var closePopover: () -> Void = {}

    let permissions = PermissionsManager()
    let apps = AppExclusionManager()
    let engine: EdgeControlEngine
    private let configStore = ConfigStore()
    private let snippetStore: SnippetCommandStore
    private let hotkeys = HotkeyManager()
    private let paster = PasteInjector()
    private let hud = EdgeHUDController()
    private let controls: [EdgeZone: SystemControl] = [
        .left: BrightnessController(),
        .right: VolumeController(),
        .top: KeyboardBacklightController(),
    ]
    private var permissionSubscription: AnyCancellable?

    init() {
        let loaded = configStore.load()
        config = loaded
        snippetStore = SnippetCommandStore(directory: configStore.directory)
        engine = EdgeControlEngine(config: loaded)
    }

    func start() {
        publishStores()
        engine.onAdjust = { [weak self] zone, delta in self?.adjust(zone, by: delta) }
        engine.onCornerDoubleTap = { [weak self] c in self?.handleCornerDoubleTap(c) }
        engine.onCornerDoubleTap = { [weak self] c in self?.handleCornerDoubleTap(c) }
        apps.onChange = { [weak self] in self?.applyEngineConfig() }
        applyConfig()
        engine.start()
        refreshLevels()
        // Event taps can only be created once Accessibility is granted, so retry then.
        permissionSubscription = permissions.$accessibility
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] granted in
                if granted {
                    self?.engine.restart()
                    self?.registerHotkeys()
                }
            }
    }

    func stop() {
        engine.stop()
    }

    private func applyEngineConfig() {
        var effective = config
        if let id = apps.frontmostBundleID, config.excludedApps.contains(id) {
            effective.edgeControlsEnabled = false
        }
        engine.update(config: effective)
    }

    private func applyConfig() {
        applyEngineConfig()
        registerHotkeys()
    }

    // MARK: Levels

    func isAvailable(_ zone: EdgeZone) -> Bool { controls[zone]?.isAvailable ?? false }

    func refreshLevels() {
        for (zone, control) in controls { levels[zone] = control.level ?? 0 }
    }

    func setLevel(_ zone: EdgeZone, _ value: Double) {
        let v = min(max(value, 0), 1)
        controls[zone]?.setLevel(v)
        levels[zone] = v
    }

    private var lastHapticBucket: [EdgeZone: Int] = [:]

    private func adjust(_ zone: EdgeZone, by delta: Double) {
        let t: EdgeZone = zone == .bottom ? (config.bottomTarget == .bottom ? .right : config.bottomTarget) : zone
        guard let control = controls[t], let current = control.level else { return }
        let base = levels[t].flatMap { abs($0 - current) < 0.07 ? $0 : nil } ?? current
        setLevel(t, base + delta)
        let newVal = levels[t] ?? 0
        let bucket = Int((newVal * 20).rounded()) // tick every 5%
        if lastHapticBucket[t] != bucket {
            lastHapticBucket[t] = bucket
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
        if config.showHUD { NativeOSDTrigger.postThrottled(zone: t, delta: delta) }
    }

    private func handleCornerDoubleTap(_ corner: CornerZone) {
        let s = config[corner]
        guard s.enabled else { return }
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        switch s.action {
        case .none, .openQuickPicker: break
        case .openApp:
            let targetURL: URL? = {
                if let path = s.appPath { return URL(fileURLWithPath: path) }
                if let bid = s.appBundleID { return NSWorkspace.shared.urlForApplication(withBundleIdentifier: bid) }
                return nil
            }()
            guard let url = targetURL else { return }

            let front = NSWorkspace.shared.frontmostApplication
            let targetBundleID = s.appBundleID ?? Bundle(url: url)?.bundleIdentifier
            let isFrontmost: Bool = {
                if let frontBID = front?.bundleIdentifier, let targetBundleID, frontBID == targetBundleID {
                    return true
                }
                if let frontURL = front?.bundleURL?.standardizedFileURL, frontURL == url.standardizedFileURL {
                    return true
                }
                return false
            }()

            if isFrontmost, let app = front {
                minimizeOrHide(app: app)
            } else {
                NSWorkspace.shared.openApplication(at: url, configuration: .init())
            }
        case .toggleMute:
            if let cur = controls[.right]?.level {
                let next = cur > 0.01 ? 0.0 : 0.5
                setLevel(.right, next)
                if config.showHUD { NativeOSDTrigger.post(zone: .right, delta: next - (levels[.right] ?? 0)) }
            }
        case .sleepDisplay:
            let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/pmset"); p.arguments = ["displaysleepnow"]; try? p.run()
        case .nextTrack:
            sendMediaKey(NX_KEYTYPE_NEXT)
        case .previousTrack:
            sendMediaKey(NX_KEYTYPE_PREVIOUS)
        }
    }


    private func sendMediaKey(_ keyType: Int32) {
        func post(keyDown: Bool) {
            let flags = NSEvent.ModifierFlags(rawValue: keyDown ? 0xa00 : 0xb00)
            let data1 = Int((keyType << 16) | ((keyDown ? 0xa : 0xb) << 8))
            guard let ev = NSEvent.otherEvent(
                with: .systemDefined,
                location: .zero,
                modifierFlags: flags,
                timestamp: 0,
                windowNumber: 0,
                context: nil,
                subtype: 8,
                data1: data1,
                data2: -1
            ) else { return }
            ev.cgEvent?.post(tap: .cghidEventTap)
        }
        post(keyDown: true)
        post(keyDown: false)
    }


    private func minimizeOrHide(app: NSRunningApplication) {
        let name = app.localizedName ?? ""
        if !name.isEmpty {
            let escaped = name.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
            let script = """
            tell application "System Events"
                tell process "\(escaped)"
                    set miniaturized of every window to true
                end tell
            end tell
            """
            if let appleScript = NSAppleScript(source: script) {
                var error: NSDictionary?
                appleScript.executeAndReturnError(&error)
                if error == nil { return }
            }
        }
        app.hide()
    }

    // MARK: Current app

    var currentAppPaused: Bool {
        apps.lastExternalBundleID.map { config.excludedApps.contains($0) } ?? false
    }

    var currentAppName: String? {
        apps.lastExternalApp?.localizedName ?? apps.lastExternalBundleID
    }

    func togglePauseCurrentApp() {
        guard let id = apps.lastExternalBundleID else { return }
        if let i = config.excludedApps.firstIndex(of: id) {
            config.excludedApps.remove(at: i)
        } else {
            config.excludedApps.append(id)
        }
    }

    // MARK: Snippets

    private func publishStores() {
        snippetFolders = snippetStore.folders
        snippets = snippetStore.snippets
    }

    func searchSnippets(_ q: String) -> [Snippet] { snippetStore.search(q) }

    func save(_ snippet: Snippet, in folderID: UUID? = nil) {
        snippetStore.upsert(snippet, in: folderID)
        publishStores()
        registerHotkeys()
    }

    func delete(_ snippet: Snippet) {
        snippetStore.delete(snippet.id)
        publishStores()
        registerHotkeys()
    }

    @discardableResult
    func addFolder(title: String) -> SnippetFolder {
        let folder = snippetStore.addFolder(title: title)
        publishStores()
        return folder
    }

    func renameFolder(_ id: UUID, to title: String) {
        snippetStore.renameFolder(id, to: title)
        publishStores()
    }

    func setFolderEnabled(_ id: UUID, _ enabled: Bool) {
        snippetStore.setFolderEnabled(id, enabled)
        publishStores()
    }

    func setFolderShortcut(_ id: UUID, _ shortcut: HotkeySpec?) {
        snippetStore.setFolderShortcut(id, shortcut)
        publishStores()
        registerHotkeys()
    }

    func setSnippetEnabled(_ id: UUID, _ enabled: Bool) {
        snippetStore.setSnippetEnabled(id, enabled)
        publishStores()
        registerHotkeys()
    }

    func deleteFolder(_ id: UUID) {
        snippetStore.deleteFolder(id)
        publishStores()
        registerHotkeys()
    }

    func moveFolder(id: UUID, toIndex index: Int) {
        snippetStore.moveFolder(id: id, toIndex: index)
        publishStores()
    }

    func moveSnippet(id: UUID, toFolder folderID: UUID, at index: Int? = nil) {
        snippetStore.moveSnippet(id: id, toFolder: folderID, at: index)
        publishStores()
    }

    func importSnippets(from url: URL) throws -> SnippetImportReport {
        let data = try Data(contentsOf: url)
        let report = try snippetStore.importAuto(data: data, fileExtension: url.pathExtension)
        publishStores()
        registerHotkeys()
        return report
    }

    func exportClipyXML(to url: URL) throws {
        let data = snippetStore.exportClipyXMLData()
        try data.write(to: url, options: .atomic)
    }

    func exportSnippetsJSON(to url: URL) throws {
        let data = try snippetStore.exportArchiveData()
        try data.write(to: url, options: .atomic)
    }

    func use(_ snippet: Snippet, target: NSRunningApplication?) {
        let current = NSPasteboard.general.string(forType: .string) ?? ""
        let expanded = Placeholders.expand(snippet.body, clipboard: current)
        paster.deliver(.snippet(expanded), mode: config.retrievalMode, target: target)
    }

    /// Slots 1...9: pinned snippets.
    private func useSlot(_ index: Int) {
        let target = apps.lastExternalApp
        let commands = snippets.filter(\.isPinned)
        if index < commands.count { use(commands[index], target: target) }
    }

    // MARK: Hotkeys

    private func registerHotkeys() {
        hotkeys.unregisterAll()
        var problems: [String] = []
        var statuses: [String: String] = [:]
        var claimed: [HotkeySpec: String] = [:]

        func add(_ spec: HotkeySpec, statusKey: String, _ name: String, _ action: @escaping () -> Void) {
            if let existing = claimed[spec] {
                let reason = "Already used by \(existing)"
                statuses[statusKey] = reason
                problems.append("\(name): \(spec.display) — \(reason)")
                return
            }
            switch hotkeys.register(spec, label: name, action: action) {
            case .active:
                claimed[spec] = name
                statuses[statusKey] = "Active"
            case .failed(let reason):
                statuses[statusKey] = reason
                problems.append("\(name): \(spec.display) — \(reason)")
            }
        }

        add(config.pauseHotkey, statusKey: "pause", "Pause Edge Controls") { [weak self] in
            self?.config.edgeControlsEnabled.toggle()
        }
        if config.slotHotkeysEnabled {
            let digits: [UInt32] = [18, 19, 20, 21, 23, 22, 26, 28, 25]
            for (i, code) in digits.enumerated() {
                let spec = HotkeySpec(keyCode: code,
                                      modifiers: HotkeySpec.control | HotkeySpec.option,
                                      keyLabel: "\(i + 1)")
                add(spec, statusKey: "slot:\(i + 1)", "Slot \(i + 1)") { [weak self] in self?.useSlot(i) }
            }
        }
        for folder in snippetStore.folders.sorted(by: { $0.order < $1.order }) {
            guard let spec = folder.customShortcut else { continue }
            guard folder.isEnabled else {
                statuses["folder:\(folder.id.uuidString)"] = "Folder is disabled"
                continue
            }
            add(spec, statusKey: "folder:\(folder.id.uuidString)", "Folder \(folder.title)") { [weak self] in
                guard let self else { return }
                self.openFolderMenu(folder)
            }
        }
        for snippet in snippetStore.snippets {
            guard let spec = snippet.customShortcut else { continue }
            guard snippet.isEnabled else {
                statuses["snippet:\(snippet.id.uuidString)"] = "Snippet is disabled"
                continue
            }
            add(spec, statusKey: "snippet:\(snippet.id.uuidString)", snippet.title) { [weak self] in
                guard let self else { return }
                self.use(snippet, target: self.apps.lastExternalApp)
            }
        }
        hotkeyProblems = problems
        hotkeyStatuses = statuses
    }
}

private enum NativeOSDTrigger {
    private static let nxSysDefined: UInt32 = 14
    private static let keySoundUp: UInt32 = 0
    private static let keySoundDown: UInt32 = 1
    private static let keyBrightnessUp: UInt32 = 2
    private static let keyBrightnessDown: UInt32 = 3
    private static let keyIllumUp: UInt32 = 21
    private static let keyIllumDown: UInt32 = 22

    private static var accumulators: [EdgeZone: Double] = [:]
    private static let stepSize: Double = 1.0 / 16.0

    static func postThrottled(zone: EdgeZone, delta: Double) {
        guard zone != .bottom, abs(delta) > 0.0001 else { return }
        let total = (accumulators[zone] ?? 0) + delta
        if abs(total) < stepSize {
            accumulators[zone] = total
            return
        }
        let isUp = total > 0
        accumulators[zone] = total.truncatingRemainder(dividingBy: stepSize)
        post(zone: zone, delta: isUp ? stepSize : -stepSize)
    }

    static func post(zone: EdgeZone, delta: Double) {
        guard abs(delta) > 0.0001 else { return }
        let isUp = delta > 0
        let key: UInt32
        switch zone {
        case .left:
            guard let event = CGEvent(source: nil) else { return }
            var displayID: CGDirectDisplayID = 0
            var count: UInt32 = 0
            guard CGGetDisplaysWithPoint(event.location, 1, &displayID, &count) == .success, count > 0 else { return }
            let isBuiltIn = NSScreen.screens.first { s in
                (s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber).map { CGDirectDisplayID($0.uint32Value) == displayID } ?? false
            }?.localizedName.localizedCaseInsensitiveContains("Built-in") ?? false
            guard isBuiltIn else { return }
            key = isUp ? keyBrightnessUp : keyBrightnessDown
        case .right:  key = isUp ? keySoundUp : keySoundDown
        case .top:    key = isUp ? keyIllumUp : keyIllumDown
        case .bottom: return
        }
        sendMediaKey(key, down: true)
        sendMediaKey(key, down: false)
    }

    private static func sendMediaKey(_ key: UInt32, down: Bool) {
        let flags: NSEvent.ModifierFlags = down ? .init(rawValue: 0xa00) : .init(rawValue: 0xb00)
        let data1 = Int((key << 16) | (down ? 0xa00 : 0xb00))
        guard let event = NSEvent.otherEvent(
            with: .systemDefined,
            location: .zero,
            modifierFlags: flags,
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            subtype: 8,
            data1: data1,
            data2: -1
        ), let cgEvent = event.cgEvent else { return }
        cgEvent.post(tap: .cghidEventTap)
    }
}
