import AppKit
import Combine
import EdgeTouchCore

/// Single owner of stores, controllers and services. Main thread only.
final class AppState: ObservableObject {
    @Published var config: AppConfig {
        didSet { if config != oldValue { configStore.save(config); applyConfig() } }
    }
    @Published private(set) var history: [ClipItem] = []
    @Published private(set) var snippetFolders: [SnippetFolder] = []
    @Published private(set) var snippets: [Snippet] = []
    @Published var levels: [EdgeZone: Double] = [:]
    @Published private(set) var hotkeyProblems: [String] = []
    @Published private(set) var hotkeyStatuses: [String: String] = [:]

    var openPicker: () -> Void = {}
    var openSettings: () -> Void = {}
    var openTrackpadSettings: () -> Void = {}
    var openSnippetEditor: () -> Void = {}
    var openClipboardManager: () -> Void = {}
    var openFolderMenu: (SnippetFolder) -> Void = { _ in }
    var closePopover: () -> Void = {}
    var imagesDirectory: URL { clipboard.imagesDirectory }

    let permissions = PermissionsManager()
    let apps = AppExclusionManager()
    let engine: EdgeControlEngine
    private let configStore = ConfigStore()
    private let clipboard: ClipboardStore
    private let snippetStore: SnippetCommandStore
    private let monitor: ClipboardMonitor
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
        clipboard = ClipboardStore(directory: configStore.directory,
                                   maxItems: loaded.maxItems, retentionDays: loaded.retentionDays)
        snippetStore = SnippetCommandStore(directory: configStore.directory)
        monitor = ClipboardMonitor(store: clipboard)
        engine = EdgeControlEngine(config: loaded)
    }

    func start() {
        clipboard.prune()
        publishStores()
        monitor.onChange = { [weak self] in self?.publishStores() }
        engine.onAdjust = { [weak self] zone, delta in self?.adjust(zone, by: delta) }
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
        monitor.stop()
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
        clipboard.maxItems = config.maxItems
        clipboard.retentionDays = config.retentionDays
        monitor.config = config
        config.recordingEnabled ? monitor.start() : monitor.stop()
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

    private func adjust(_ zone: EdgeZone, by delta: Double) {
        guard let control = controls[zone], let current = control.level else { return }
        // Keep our own running value: some devices quantize and would swallow small steps.
        let base = levels[zone].flatMap { abs($0 - current) < 0.07 ? $0 : nil } ?? current
        setLevel(zone, base + delta)
        if config.showHUD { hud.show(zone: zone, level: levels[zone] ?? 0) }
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

    // MARK: Clipboard & snippets

    private func publishStores() {
        history = clipboard.items
        snippetFolders = snippetStore.folders
        snippets = snippetStore.snippets
    }

    func searchHistory(_ q: String) -> [ClipItem] { clipboard.search(q) }
    func searchSnippets(_ q: String) -> [Snippet] { snippetStore.search(q) }
    func togglePin(_ item: ClipItem) { clipboard.togglePin(item.id); publishStores() }
    func delete(_ item: ClipItem) { clipboard.delete(item.id); publishStores() }
    func clearHistory(keepPinned: Bool) { clipboard.clear(keepPinned: keepPinned); publishStores() }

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

    @discardableResult
    func saveAsSnippet(_ item: ClipItem, in folderID: UUID? = nil) -> Snippet {
        let firstLine = item.text.split(separator: "\n").first.map { String($0.prefix(40)) } ?? ""
        let title = firstLine.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Snippet" : firstLine
        let snippet = Snippet(folderID: folderID, title: title, body: item.text)
        save(snippet, in: folderID)
        return snippet
    }

    func copyOnly(_ item: ClipItem) {
        paster.deliver(.item(item, images: clipboard.imagesDirectory),
                       mode: .copyOnly, target: nil)
    }

    func use(_ item: ClipItem, target: NSRunningApplication?) {
        paster.deliver(.item(item, images: clipboard.imagesDirectory),
                       mode: config.retrievalMode, target: target)
    }

    func use(_ snippet: Snippet, target: NSRunningApplication?) {
        let current = NSPasteboard.general.string(forType: .string) ?? ""
        let expanded = Placeholders.expand(snippet.body, clipboard: current)
        paster.deliver(.snippet(expanded), mode: config.retrievalMode, target: target)
    }

    /// Slots 1...9: pinned commands first, then pinned history.
    private func useSlot(_ index: Int) {
        let target = apps.lastExternalApp
        let commands = snippets.filter(\.isPinned)
        if index < commands.count { return use(commands[index], target: target) }
        let pinned = history.filter(\.isPinned)
        let j = index - commands.count
        if j < pinned.count { use(pinned[j], target: target) }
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

        add(config.pickerHotkey, statusKey: "picker", "Quick Picker") { [weak self] in self?.openPicker() }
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
