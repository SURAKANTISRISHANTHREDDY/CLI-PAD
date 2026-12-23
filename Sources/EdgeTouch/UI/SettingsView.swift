import SwiftUI
import AppKit
import ServiceManagement
import EdgeTouchCore

enum SettingsTab: String, Hashable, CaseIterable, Identifiable {
    case general, type, trackpad, displays, teleprompter, about
    var id: String { rawValue }
    var title: String {
        switch self {
        case .general: return "General"
        case .type: return "Snippets"
        case .trackpad: return "Trackpad"
        case .displays: return "Displays"
        case .teleprompter: return "Teleprompter"
        case .about: return "About"
        }
    }
    var icon: String {
        switch self {
        case .general: return "gearshape"
        case .type: return "doc.text"
        case .trackpad: return "rectangle.and.hand.point.up.left"
        case .displays: return "sun.max"
        case .teleprompter: return "text.viewfinder"
        case .about: return "info.circle"
        }
    }
}

final class SettingsNavigationModel: ObservableObject {
    @Published var selectedTab: SettingsTab = .general
}

struct SettingsView: View {
    @ObservedObject var state: AppState
    @ObservedObject var navigation: SettingsNavigationModel
    @State private var searchText: String = ""

    private var filteredTabs: [SettingsTab] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return q.isEmpty ? SettingsTab.allCases : SettingsTab.allCases.filter { $0.title.localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        NavigationSplitView {
            List(filteredTabs, selection: Binding(
                get: { navigation.selectedTab },
                set: { if let tab = $0 { navigation.selectedTab = tab } }
            )) { tab in
                HStack(spacing: 10) {
                    Image(systemName: tab.icon)
                        .symbolRenderingMode(.monochrome)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(navigation.selectedTab == tab ? .white : .secondary)
                        .frame(width: 18, alignment: .center)
                    Text(tab.title)
                        .font(.system(size: 13, weight: navigation.selectedTab == tab ? .semibold : .regular))
                }
                .padding(.vertical, 3)
                .tag(tab)
            }
            .onReceive(NotificationCenter.default.publisher(for: Notification.Name("EdgeTouch.openTeleprompterSettings"))) { _ in
                navigation.selectedTab = .teleprompter
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 185, ideal: 200, max: 230)
            .searchable(text: $searchText, placement: .sidebar, prompt: "Search")
        } detail: {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text(navigation.selectedTab.title).font(.title2.weight(.semibold)).padding(.horizontal, 4)
                    detailContent
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(18)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(nsColor: .controlBackgroundColor).opacity(0.6)))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
                }
                .padding(24)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(minWidth: 720, idealWidth: 840, minHeight: 560, idealHeight: 680)
    }

    @ViewBuilder
    private var detailContent: some View {
        switch navigation.selectedTab {
        case .general: GeneralSettingsTab(state: state, permissions: state.permissions)
        case .type: TypeSettingsTab(state: state)
        case .trackpad: TrackpadSettingsTab(state: state, permissions: state.permissions, engine: state.engine)
        case .displays: DisplaySettingsTab(state: state)
        case .teleprompter: TeleprompterSettingsTab()
        case .about: AboutSettingsTab()
        }
    }
}

// MARK: Shared Layout Helper

private struct ClipyRow<Content: View>: View {
    let label: String
    @ViewBuilder let content: Content

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Text(label)
                .frame(width: 150, alignment: .trailing)
                .foregroundStyle(.primary)
            VStack(alignment: .leading, spacing: 4) {
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct ShortcutStatusBadge: View {
    let status: String?

    var body: some View {
        if let status {
            HStack(spacing: 4) {
                Circle()
                    .fill(status == "Active" ? Color.primary.opacity(0.75) : Color.secondary.opacity(0.45))
                    .frame(width: 6, height: 6)
                Text(status)
                    .font(.caption)
                    .foregroundStyle(status == "Active" ? .secondary : .primary)
            }
        }
    }
}

/// Click, then press a key with at least one of ⌘ ⌃ ⌥. Esc cancels, ⌫ clears.
struct ShortcutRecorder: View {
    @Binding var spec: HotkeySpec?
    @State private var monitor: Any?

    var body: some View {
        Button(monitor == nil ? (spec?.display ?? "Record…") : "Press keys…") {
            monitor == nil ? start() : stop()
        }
        .onDisappear { stop() }
    }

    private func start() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { stop(); return nil }
            if event.keyCode == 51 { spec = nil; stop(); return nil }
            let flags = event.modifierFlags
            var modifiers: UInt32 = 0
            if flags.contains(.command) { modifiers |= HotkeySpec.command }
            if flags.contains(.option) { modifiers |= HotkeySpec.option }
            if flags.contains(.control) { modifiers |= HotkeySpec.control }
            guard modifiers != 0 else { return nil }
            if flags.contains(.shift) { modifiers |= HotkeySpec.shift }
            let label = event.keyCode == 49
                ? "Space" : (event.charactersIgnoringModifiers?.uppercased() ?? "?")
            spec = HotkeySpec(keyCode: UInt32(event.keyCode), modifiers: modifiers, keyLabel: label)
            stop()
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}

struct BundleList: View {
    @Binding var ids: [String]
    @State private var entry = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if ids.isEmpty {
                Text("None")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(ids, id: \.self) { id in
                    HStack {
                        Text(id).font(.system(size: 12, design: .monospaced))
                        Spacer()
                        Button("Remove") { ids.removeAll { $0 == id } }
                            .controlSize(.small)
                    }
                }
            }
            HStack(spacing: 8) {
                TextField("Bundle ID or pasteboard type", text: $entry)
                    .textFieldStyle(.roundedBorder)
                Button("Add") {
                    let value = entry.trimmingCharacters(in: .whitespaces)
                    if !value.isEmpty && !ids.contains(value) { ids.append(value) }
                    entry = ""
                }
            }
        }
    }
}

// MARK: 1. General Tab

private struct GeneralSettingsTab: View {
    @ObservedObject var state: AppState
    @ObservedObject var permissions: PermissionsManager
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var error = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ClipyRow(label: "Behavior:") {
                    Toggle("Launch at login", isOn: Binding(
                        get: { launchAtLogin },
                        set: { on in
                            do {
                                try on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
                                error = ""
                            } catch let failure {
                                error = failure.localizedDescription
                            }
                            launchAtLogin = SMAppService.mainApp.status == .enabled
                        }))
                    if !error.isEmpty {
                        Text(error).font(.caption).foregroundStyle(.secondary)
                    }
                    Toggle("Privacy filter (skip passwords and OTP markers)",
                           isOn: $state.config.privacyFilter)
                    Toggle("Capture images", isOn: $state.config.captureImages)
                }

                Divider()

                ClipyRow(label: "When item chosen:") {
                    Picker("", selection: $state.config.retrievalMode) {
                        Text("Paste into previous app").tag(RetrievalMode.paste)
                        Text("Copy only").tag(RetrievalMode.copyOnly)
                    }
                    .labelsHidden()
                    .frame(width: 220)
                }

                Divider()

                ClipyRow(label: "Permissions:") {
                    permissionRow("Accessibility", permissions.accessibility) {
                        permissions.requestAccessibility()
                    }
                    permissionRow("Input Monitoring", permissions.inputMonitoring) {
                        permissions.requestInputMonitoring()
                    }
                }
            }
            .padding(24)
.onAppear { permissions.refresh() }
        }
    }

    private func permissionRow(_ name: String, _ ok: Bool, action: @escaping () -> Void) -> some View {
        HStack {
            Text(name)
            Spacer()
            if ok {
                Text("Granted").font(.caption).foregroundStyle(.secondary)
            } else {
                Button("Open System Settings…", action: action).controlSize(.small)
            }
        }
        .frame(maxWidth: 320)
}
}

// MARK: 2. Menu Tab

private struct MenuSettingsTab: View {
    @ObservedObject var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ClipyRow(label: "History folders:") {
                Stepper("Items per folder: \(state.config.menuItemsPerFolder)",
                        value: $state.config.menuItemsPerFolder, in: 5...30, step: 5)
                Stepper("Number of folders: \(state.config.menuFolderCount)",
                        value: $state.config.menuFolderCount, in: 1...20)
                Stepper("Title length: \(state.config.menuTitleLength) characters",
                        value: $state.config.menuTitleLength, in: 20...100, step: 5)
                Text("Changes apply the next time the menu opens.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Divider()

            ClipyRow(label: "Manager window:") {
                Button("Open Snippets…") { state.openSnippetEditor() }
            }

            Spacer()
        .padding(24)
    }
}

// MARK: 3. Type Tab
}

private struct TypeSettingsTab: View {
    @ObservedObject var state: AppState
    @StateObject private var managerModel = ClipboardManagerModel()
    @State private var pendingSnippetID: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ClipboardManagerWindowView(state: state, model: managerModel)
                .frame(minHeight: 340)
            Divider()
            ClipyRow(label: "Snippet shortcuts:") {
                let allSnippets = state.snippetFolders
                    .sorted(by: { $0.order < $1.order })
                    .flatMap { folder in folder.snippets.map { (folder, $0) } }
                let assigned = allSnippets.filter { $0.1.customShortcut != nil || $0.1.id == pendingSnippetID }
                let unassigned = allSnippets.filter { $0.1.customShortcut == nil && $0.1.id != pendingSnippetID }

                VStack(alignment: .leading, spacing: 8) {
                    if assigned.isEmpty {
                        Text("No snippet shortcuts assigned yet.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(assigned, id: \.1.id) { folder, snippet in
                            HStack(spacing: 8) {
                                Text(snippet.title)
                                    .frame(minWidth: 120, maxWidth: 200, alignment: .leading)
                                    .lineLimit(1)
                                    .foregroundStyle(snippet.isEnabled && folder.isEnabled ? .primary : .secondary)
                                ShortcutRecorder(spec: Binding(
                                    get: { snippet.customShortcut },
                                    set: {
                                        var copy = snippet
                                        copy.customShortcut = $0
                                        state.save(copy, in: folder.id)
                                        if $0 != nil {
                                            pendingSnippetID = nil
                                        }
                                    }))
                                Button("Clear") {
                                    var copy = snippet
                                    copy.customShortcut = nil
                                    state.save(copy, in: folder.id)
                                    if pendingSnippetID == snippet.id {
                                        pendingSnippetID = nil
                                    }
                                }
                                .controlSize(.small)
                                ShortcutStatusBadge(
                                    status: snippet.customShortcut != nil
                                        ? state.hotkeyStatuses["snippet:\(snippet.id.uuidString)"] : nil
                                )
                            }
                        }
                    }

                    if !unassigned.isEmpty {
                        Menu("Add Shortcut…") {
                            ForEach(unassigned, id: \.1.id) { folder, snippet in
                                Button("\(folder.title) — \(snippet.title)") {
                                    pendingSnippetID = snippet.id
                                }
                            }
                        }
                        .controlSize(.small)
                        .frame(maxWidth: 160, alignment: .leading)
                    }
                }
            }
            Spacer()
        .padding(24)
    }
}

// MARK: 4. Exclude Tab
}

private struct ExcludeSettingsTab: View {
    @ObservedObject var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ClipyRow(label: "Clipboard exclusions:") {
                BundleList(ids: $state.config.clipboardExcludedApps)
                Text("Copies made while these apps are frontmost are never recorded.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
        .padding(24)
    }
}

// MARK: 5. Shortcuts Tab
}

private struct ShortcutsSettingsTab: View {
    @ObservedObject var state: AppState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ClipyRow(label: "Quick Picker:") {
                    HStack(spacing: 10) {
                        ShortcutRecorder(spec: Binding(
                            get: { state.config.pickerHotkey },
                            set: { if let v = $0 { state.config.pickerHotkey = v } }))
                        ShortcutStatusBadge(status: state.hotkeyStatuses["picker"])
                    }
                }

                ClipyRow(label: "Pause Edge Controls:") {
                    HStack(spacing: 10) {
                        ShortcutRecorder(spec: Binding(
                            get: { state.config.pauseHotkey },
                            set: { if let v = $0 { state.config.pauseHotkey = v } }))
                        ShortcutStatusBadge(status: state.hotkeyStatuses["pause"])
                    }
                }

                ClipyRow(label: "Quick slots:") {
                    Toggle("⌃⌥1…9 use pinned snippets, then pinned history",
                           isOn: $state.config.slotHotkeysEnabled)
                }

                Divider()

                ClipyRow(label: "Folder shortcuts:") {
                    let folders = state.snippetFolders.sorted(by: { $0.order < $1.order })
                    if folders.isEmpty {
                        Text("No snippet folders yet.").font(.caption).foregroundStyle(.secondary)
                    } else {
                        ForEach(folders) { folder in
                            HStack(spacing: 8) {
                                Text(folder.title)
                                    .frame(width: 110, alignment: .leading)
                                    .foregroundStyle(folder.isEnabled ? .primary : .secondary)
                                ShortcutRecorder(spec: Binding(
                                    get: { folder.customShortcut },
                                    set: { state.setFolderShortcut(folder.id, $0) }))
                                if folder.customShortcut != nil {
                                    Button("Clear") { state.setFolderShortcut(folder.id, nil) }
                                        .controlSize(.small)
                                }
                                ShortcutStatusBadge(
                                    status: folder.customShortcut != nil
                                        ? state.hotkeyStatuses["folder:\(folder.id.uuidString)"] : nil
                                )
                            }
                        }
                    }
                }

                Divider()

                ClipyRow(label: "Snippet shortcuts:") {
                    let snippets = state.snippetFolders
                        .sorted(by: { $0.order < $1.order })
                        .flatMap { folder in folder.snippets.map { (folder, $0) } }
                    if snippets.isEmpty {
                        Text("No snippets yet.").font(.caption).foregroundStyle(.secondary)
                    } else {
                        ForEach(snippets, id: \.1.id) { folder, snippet in
                            HStack(spacing: 8) {
                                Text(snippet.title)
                                    .frame(width: 110, alignment: .leading)
                                    .lineLimit(1)
                                    .foregroundStyle(snippet.isEnabled && folder.isEnabled ? .primary : .secondary)
                                ShortcutRecorder(spec: Binding(
                                    get: { snippet.customShortcut },
                                    set: {
                                        var copy = snippet
                                        copy.customShortcut = $0
                                        state.save(copy, in: folder.id)
                                    }))
                                if snippet.customShortcut != nil {
                                    Button("Clear") {
                                        var copy = snippet
                                        copy.customShortcut = nil
                                        state.save(copy, in: folder.id)
                                    }
                                    .controlSize(.small)
                                }
                                ShortcutStatusBadge(
                                    status: snippet.customShortcut != nil
                                        ? state.hotkeyStatuses["snippet:\(snippet.id.uuidString)"] : nil
                                )
                            }
                        }
                    }
                }

                Text("Shortcuts with ⌘ or ⌃ use Carbon. Option/Shift-only shortcuts (e.g. ⌥⇧C) use a passive event tap and require Accessibility.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.leading, 164)
            .padding(24)
        }
    }
}

// MARK: 6. Trackpad Tab (strictly monochrome)
}

private struct TrackpadSettingsTab: View {
    @ObservedObject var state: AppState
    @ObservedObject var permissions: PermissionsManager
    @ObservedObject var engine: EdgeControlEngine
    @State private var selectedZone: EdgeZone = .left
    @State private var showDoubleTapSection = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // 1. Zones diagram
                VStack(alignment: .leading, spacing: 6) {
                    TrackpadZoneVisualizer(state: state, selectedZone: $selectedZone)
                    Text("Drag handles to adjust edge width (3%–25%). Touch the trackpad to inspect live coordinates.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Divider()

                // 2. Edges vs Double-Tap section switcher
                ClipyRow(label: "Section:") {
                    Picker("", selection: $showDoubleTapSection) {
                        Text("Edge Sliders").tag(false)
                        Text("Corner Double-Tap").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(maxWidth: 320)
                }

                if !showDoubleTapSection {
                    ClipyRow(label: "Edge:") {
                        Picker("", selection: $selectedZone) {
                            Text("Left (Brightness)").tag(EdgeZone.left)
                            Text("Right (Volume)").tag(EdgeZone.right)
                            Text("Top (Backlight)").tag(EdgeZone.top)
                            Text("Bottom").tag(EdgeZone.bottom)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(maxWidth: 420)
                    }

                    ClipyRow(label: "\(selectedZone.shortName) settings:") {
                        Toggle("Enabled", isOn: edgeBinding(selectedZone).enabled)
                        HStack(spacing: 8) {
                            Text("Sensitivity")
                                .frame(width: 72, alignment: .leading)
                            Slider(value: Binding(
                                get: { state.config[selectedZone].sensitivity },
                                set: { newVal in
                                    var s = state.config[selectedZone]
                                    s.sensitivity = newVal
                                    state.config[selectedZone] = s
                                }
                            ), in: 0.25...3.0)
                                .tint(Color.primary.opacity(0.65))
                                .frame(maxWidth: 200)
                            Text(String(format: "%.2f×", state.config[selectedZone].sensitivity))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .frame(width: 40, alignment: .trailing)
                        }
                        HStack(spacing: 8) {
                            Text("Edge width")
                                .frame(width: 72, alignment: .leading)
                            Slider(value: Binding(
                                get: { state.config[selectedZone].width },
                                set: { newVal in
                                    var s = state.config[selectedZone]
                                    s.width = min(max(newVal, 0.03), 0.25)
                                    state.config[selectedZone] = s
                                }
                            ), in: 0.03...0.25)
                                .tint(Color.primary.opacity(0.65))
                                .frame(maxWidth: 200)
                            Text("\(Int((state.config[selectedZone].width * 100).rounded()))%")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .frame(width: 40, alignment: .trailing)
                        }
                        Toggle("Invert direction", isOn: edgeBinding(selectedZone).inverted)
                        if selectedZone == .bottom {
                            HStack(spacing: 8) {
                                Text("Controls:")
                                    .frame(width: 72, alignment: .leading)
                                Picker("", selection: $state.config.bottomTarget) {
                                    Text("Volume").tag(EdgeZone.right)
                                    Text("Brightness").tag(EdgeZone.left)
                                    Text("Backlight").tag(EdgeZone.top)
                                }
                                .labelsHidden()
                                .frame(width: 140)
                            }
                        }
                    }

                }
                if showDoubleTapSection {
                    ClipyRow(label: "Corner double-tap:") {
                        HStack(spacing: 8) {
                            Text("Corner size")
                                .frame(width: 78, alignment: .leading)
                            Slider(value: $state.config.cornerSize, in: 0.05...0.25)
                                .tint(Color.primary.opacity(0.65))
                                .frame(maxWidth: 180)
                            Text("\(Int((state.config.cornerSize * 100).rounded()))%")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        ForEach(CornerZone.allCases, id: \.self) { c in
                            HStack(spacing: 8) {
                                Toggle(c.displayName, isOn: cornerBinding(c).enabled)
                                    .frame(width: 120, alignment: .leading)
                                Picker("", selection: cornerBinding(c).action) {
                                    Text("None").tag(CornerActionKind.none)
                                    Text("Open App…").tag(CornerActionKind.openApp)
                                    Text("Toggle Mute").tag(CornerActionKind.toggleMute)
                                    Text("Sleep Display").tag(CornerActionKind.sleepDisplay)
                                    Text("Next Track").tag(CornerActionKind.nextTrack)
                                    Text("Previous Track").tag(CornerActionKind.previousTrack)
                                }
                                .labelsHidden()
                                .frame(width: 130)
                                if state.config[c].action == .openApp {
                                    Button(state.config[c].appName ?? "Choose App…") {
                                        pickApp(for: c)
                                    }
                                    .controlSize(.small)
                                }
                            }
                        }
                    }
                }

                Divider()

                // 3. Gestures
                ClipyRow(label: "Gestures:") {
                    Picker("Fingers:", selection: $state.config.fingerMode) {
                        Text("One").tag(FingerMode.one)
                        Text("Two").tag(FingerMode.two)
                        Text("One or two").tag(FingerMode.either)
                    }
                    .frame(width: 220)
                    Toggle("Ignore touches while typing", isOn: $state.config.ignoreTouchesWhileTyping)
                    Toggle("Show HUD overlay", isOn: $state.config.showHUD)
                }

                Divider()

                // 5. Excluded apps
                ClipyRow(label: "Excluded apps:") {
                    if let currentID = state.apps.lastExternalBundleID,
                       !state.config.excludedApps.contains(currentID) {
                        Button("Exclude \(state.currentAppName ?? currentID)") {
                            state.config.excludedApps.append(currentID)
                        }
                        .controlSize(.small)
                    }
                    BundleList(ids: $state.config.excludedApps)
                }
            }
            .padding(24)
            .onAppear { permissions.refresh() }
        }
    }

    private func edgeBinding(_ zone: EdgeZone) -> Binding<EdgeSettings> {
        Binding(get: { state.config[zone] }, set: { state.config[zone] = $0 })
    }
    private func cornerAreaBinding(_ c: CornerZone) -> Binding<Double> {
        Binding(
            get: { state.config.area(for: c) },
            set: { newVal in
                var s = state.config[c]
                s.areaSize = min(max(newVal, 0.05), 0.25)
                state.config[c] = s
            }
        )
    }

    private func cornerBinding(_ c: CornerZone) -> Binding<CornerSettings> {
        Binding(get: { state.config[c] }, set: { state.config[c] = $0 })
    }
    private func pickApp(for c: CornerZone) {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.application]
        p.directoryURL = URL(fileURLWithPath: "/Applications")
        if p.runModal() == .OK, let u = p.url {
            var s = state.config[c]; s.appPath = u.path
            s.appName = u.deletingPathExtension().lastPathComponent
            s.appBundleID = Bundle(url: u)?.bundleIdentifier
            s.action = .openApp; s.enabled = true; state.config[c] = s
        }
    }

    private func modifierPicker(_ title: String, _ value: Binding<ModifierKey>) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .frame(width: 72, alignment: .leading)
            Picker("", selection: value) {
                ForEach(ModifierKey.allCases, id: \.self) {
                    Text($0.rawValue.capitalized).tag($0)
                }
            }
            .labelsHidden()
            .frame(width: 140)
        }
    }

    private func statusLine(_ name: String, _ ok: Bool) -> some View {
        HStack {
            Text(name)
            Spacer()
            Text(ok ? "Working" : "Unavailable")
                .font(.caption)
                .foregroundStyle(ok ? .secondary : .primary)
        }
        .frame(maxWidth: 280)
    }
}

// MARK: 7. About Tab

private struct AboutSettingsTab: View {
    var body: some View {
        VStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: 72, height: 72)

            Text("CLI-PAD")
                .font(.title2.weight(.bold))

            Text("Trackpad edge controls, native clipboard history, and snippet folders for macOS.")
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)

            Text("Snippet XML import/export schema follows Clipy (MIT License).")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
    }
}


private struct TeleprompterSettingsTab: View {
    @ObservedObject var model = TeleprompterModel.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Toggle("Enable Notch Teleprompter", isOn: $model.isVisible)
                .toggleStyle(.switch)

            Toggle("Expand only on hover", isOn: $model.hoverToExpand)
                .toggleStyle(.switch)
                .disabled(!model.isVisible)

            HStack(spacing: 10) {
                Button(model.isVisible ? "Hide Notch Prompter" : "Show Notch Prompter") {
                    model.toggleOverlay()
                }
                .buttonStyle(.borderedProminent)

                Button(model.isPlaying ? "Pause" : "Play") {
                    if !model.isVisible { model.isVisible = true }
                    model.isPlaying.toggle()
                }
                .buttonStyle(.bordered)

                Button("Reset") {
                    model.resetScroll()
                }
                .buttonStyle(.bordered)
            }

            Divider()

            VStack(alignment: .leading, spacing: 12) {
                Text("Script").font(.headline)
                TextEditor(text: $model.script)
                    .font(.system(size: 13))
                    .frame(height: 110)
                    .padding(6)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .textBackgroundColor)))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
            }

            Divider()

            VStack(alignment: .leading, spacing: 12) {
                Text("Appearance").font(.headline)

                Picker("Font style", selection: $model.fontStyle) {
                    ForEach(PrompterFontStyle.allCases) { style in
                        Text(style.rawValue).tag(style)
                    }
                }
                .pickerStyle(.segmented)

                Picker("Alignment", selection: $model.alignment) {
                    ForEach(PrompterAlignment.allCases) { align in
                        Text(align.rawValue).tag(align)
                    }
                }
                .pickerStyle(.segmented)

                HStack {
                    Text("Font size").frame(width: 90, alignment: .leading)
                    Slider(value: $model.fontSize, in: 12...28, step: 1)
                    Text("\(Int(model.fontSize)) pt").monospacedDigit().frame(width: 48, alignment: .trailing)
                }

                HStack {
                    Text("Line spacing").frame(width: 90, alignment: .leading)
                    Slider(value: $model.lineSpacing, in: 0...14, step: 1)
                    Text("\(Int(model.lineSpacing)) pt").monospacedDigit().frame(width: 48, alignment: .trailing)
                }

                HStack {
                    Text("Width").frame(width: 90, alignment: .leading)
                    Slider(value: $model.width, in: 340...720, step: 10)
                    Text("\(Int(model.width)) px").monospacedDigit().frame(width: 48, alignment: .trailing)
                }

                HStack {
                    Text("Height").frame(width: 90, alignment: .leading)
                    Slider(value: $model.height, in: 90...260, step: 10)
                    Text("\(Int(model.height)) px").monospacedDigit().frame(width: 48, alignment: .trailing)
                }

                HStack {
                    Text("Scroll speed").frame(width: 90, alignment: .leading)
                    Slider(value: $model.scrollSpeed, in: 8...90, step: 2)
                    Text("\(Int(model.scrollSpeed)) pt/s").monospacedDigit().frame(width: 56, alignment: .trailing)
                }
            }
        }
    }
}


// MARK: Displays Tab

private struct DisplaySettingsTab: View {
    @ObservedObject var state: AppState
    @State private var externalLevels: [CGDirectDisplayID: Double] = BrightnessController.sharedExternalLevel

    var body: some View {
        Form {
            Section("Monitor Brightness") {
                ForEach(NSScreen.screens, id: \.self) { screen in
                    if let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
                        let id = CGDirectDisplayID(num.uint32Value)
                        let isBuiltIn = screen.localizedName.localizedCaseInsensitiveContains("Built-in")
                        let title = isBuiltIn ? "Built-in Display" : screen.localizedName

                        HStack {
                            Image(systemName: isBuiltIn ? "laptopcomputer" : "display")
                                .frame(width: 20)
                            Text(title)
                            Spacer()
                            Slider(
                                value: Binding(
                                    get: {
                                        if isBuiltIn {
                                            return BrightnessController.getBuiltInBrightness(displayID: id) ?? state.levels[.left] ?? 0.5
                                        }
                                        return externalLevels[id] ?? BrightnessController.sharedExternalLevel[id] ?? 1.0
                                    },
                                    set: { val in
                                        if isBuiltIn {
                                            BrightnessController.setBuiltInBrightness(displayID: id, value: val)
                                            state.levels[.left] = val
                                        } else {
                                            externalLevels[id] = val
                                            BrightnessController.setExternalBrightness(displayID: id, value: val)
                                        }
                                    }
                                ),
                                in: 0...1
                            )
                            .frame(width: 180)
                            Text("\(Int(((isBuiltIn ? (BrightnessController.getBuiltInBrightness(displayID: id) ?? state.levels[.left] ?? 0.5) : (externalLevels[id] ?? 1.0)) * 100).rounded()))%")
                                .monospacedDigit()
                                .frame(width: 40, alignment: .trailing)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            state.refreshLevels()
            externalLevels = BrightnessController.sharedExternalLevel
        }
    }
}
