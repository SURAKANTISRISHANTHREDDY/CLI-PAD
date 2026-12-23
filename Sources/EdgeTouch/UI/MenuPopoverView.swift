import EdgeTouchCore
import SwiftUI
import AppKit

enum PopoverTab: Int, CaseIterable {
    case clipboard = 0
    case trackpad = 1
    case teleprompter = 2
    case displays = 3

    var title: String {
        switch self {
        case .clipboard: return "SNIPPETS"
        case .trackpad: return "TOUCHPAD CONTROLS"
        case .teleprompter: return "TELEPROMPTER"
        case .displays: return "DISPLAYS"
        }
    }

    var icon: String {
        switch self {
        case .clipboard: return "doc.text"
        case .trackpad: return "rectangle.on.rectangle"
        case .teleprompter: return "list.bullet.rectangle.portrait"
        case .displays: return "sun.max"
        }
    }
}

struct MenuPopoverView: View {
    @ObservedObject var state: AppState
    @ObservedObject var teleprompter = TeleprompterModel.shared
    @State private var activeTab: PopoverTab = .clipboard
    @State private var slideDirection: Edge = .trailing
    @AppStorage("displayBrightnessEnabled") private var displayBrightnessEnabled: Bool = true
    @State private var externalLevels: [CGDirectDisplayID: Double] = BrightnessController.sharedExternalLevel

    let onOpenSettings: () -> Void
    let onEditSnippets: () -> Void
    let onOpenTrackpadSettings: () -> Void
    let onOpenTeleprompterSettings: () -> Void
    let onQuit: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            // MARK: - Top Tab Bar (edge-to-edge white)
            HStack(spacing: 0) {
                ForEach(PopoverTab.allCases, id: \.rawValue) { tab in
                    let isSelected = (activeTab == tab)
                    Button {
                        guard activeTab != tab else { return }
                        slideDirection = tab.rawValue > activeTab.rawValue ? .trailing : .leading
                        withAnimation(.easeInOut(duration: 0.18)) {
                            activeTab = tab
                        }
                    } label: {
                        Image(systemName: tab.icon)
                            .font(.system(size: 14, weight: isSelected ? .bold : .regular))
                            .foregroundStyle(isSelected ? Color.black : Color.black.opacity(0.32))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(height: 36)
            .background(Color.white)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(Color.black.opacity(0.12))
                    .frame(height: 1)
            }

            // MARK: - Content Area (smooth animated tab switching)
            ZStack(alignment: .top) {
                switch activeTab {
                case .clipboard:
                    snippetsContent
                        .transition(.asymmetric(
                            insertion: .move(edge: slideDirection).combined(with: .opacity),
                            removal: .move(edge: slideDirection == .trailing ? .leading : .trailing).combined(with: .opacity)
                        ))
                case .trackpad:
                    trackpadContent
                        .transition(.asymmetric(
                            insertion: .move(edge: slideDirection).combined(with: .opacity),
                            removal: .move(edge: slideDirection == .trailing ? .leading : .trailing).combined(with: .opacity)
                        ))
                case .teleprompter:
                    teleprompterContent
                case .displays:
                    displaysContent
                        .transition(.asymmetric(
                            insertion: .move(edge: slideDirection).combined(with: .opacity),
                            removal: .move(edge: slideDirection == .trailing ? .leading : .trailing).combined(with: .opacity)
                        ))
                }
            }
            .frame(width: 268)
            .padding(.vertical, 8)
            .clipped()

            // MARK: - Bottom Footer Bar (edge-to-edge white)
            HStack {
                Text(activeTab.title)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Color.black)
                    .id(activeTab)
                    .transition(.opacity)

                Spacer()

                Button {
                    onDismiss()
                    onOpenSettings()
                } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Color.black)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Button {
                    onQuit()
                } label: {
                    Image(systemName: "power")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Color.black)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .frame(height: 36)
            .background(Color.white)
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(Color.black.opacity(0.12))
                    .frame(height: 1)
            }
        }
        .frame(width: 268)
        .background(.ultraThinMaterial)
    }

    // MARK: - Snippets Tab
    private var snippetsContent: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Snippet")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 16)
                .padding(.bottom, 2)

            ForEach(state.snippetFolders.filter(\.isEnabled)) { folder in
                Button {
                    onDismiss()
                    state.openFolderMenu(folder)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "folder.fill")
                            .foregroundStyle(Color.accentColor)
                        Text(folder.title)
                            .font(.system(size: 13))
                            .lineLimit(1)
                        Spacer()
                        if let shortcut = folder.customShortcut {
                            Text(shortcut.popoverBadge)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                        }
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 5)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            Divider().padding(.vertical, 4).padding(.horizontal, 12)

            Button {
                onDismiss()
                onEditSnippets()
            } label: {
                Text("Edit Snippets…")
                    .font(.system(size: 13))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 5)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Trackpad Tab
    private var trackpadContent: some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle("Edge Controls", isOn: Binding(
                get: { state.config.edgeControlsEnabled },
                set: { state.config.edgeControlsEnabled = $0 }
            ))
            .toggleStyle(.checkbox)
            .font(.system(size: 13))
            .padding(.horizontal, 16)
            .padding(.vertical, 2)

            Toggle("Pause in \(state.currentAppName ?? "Current App")", isOn: Binding(
                get: { state.currentAppPaused },
                set: { _ in state.togglePauseCurrentApp() }
            ))
            .toggleStyle(.checkbox)
            .font(.system(size: 13))
            .disabled(state.apps.lastExternalBundleID == nil)
            .padding(.horizontal, 16)
            .padding(.vertical, 2)

            Divider().padding(.vertical, 4).padding(.horizontal, 12)

            ForEach(EdgeZone.allCases.filter { $0 != .bottom }, id: \.self) { zone in
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(zone.controlName)
                            .font(.system(size: 12))
                        Spacer()
                        Text("\(Int(((state.levels[zone] ?? 0) * 100).rounded()))%")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    Slider(
                        value: Binding(
                            get: { state.levels[zone] ?? 0 },
                            set: { state.setLevel(zone, $0) }
                        ),
                        in: 0...1
                    )
                    .controlSize(.small)
                    .disabled(!state.isAvailable(zone))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 2)
            }

            Divider().padding(.vertical, 4).padding(.horizontal, 12)

            Text("Edge Width")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 16)

            ForEach([("Left", EdgeZone.left), ("Right", EdgeZone.right), ("Top", EdgeZone.top), ("Bottom", EdgeZone.bottom)], id: \.0) { title, zone in
                HStack(spacing: 8) {
                    Text(title)
                        .font(.system(size: 12))
                        .frame(width: 44, alignment: .leading)
                    Slider(
                        value: Binding(
                            get: { state.config[zone].width },
                            set: { state.config[zone].width = min(max($0, 0.03), 0.25) }
                        ),
                        in: 0.03...0.25
                    )
                    .controlSize(.small)
                    Text("\(Int((state.config[zone].width * 100).rounded()))%")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .frame(width: 32, alignment: .trailing)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 1)
            }

            Divider().padding(.vertical, 4).padding(.horizontal, 12)

            Button {
                onDismiss()
                onOpenTrackpadSettings()
            } label: {
                Text("Trackpad Settings…")
                    .font(.system(size: 13))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 5)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Teleprompter Tab
    private var displaysContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle("Enable Display Brightness", isOn: $displayBrightnessEnabled)
                .toggleStyle(.checkbox)

            Divider()

            Text("Monitor Brightness")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            ForEach(NSScreen.screens, id: \.self) { screen in
                if let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
                    let displayID = CGDirectDisplayID(num.uint32Value)
                    let isBuiltIn = screen.localizedName.localizedCaseInsensitiveContains("Built-in")
                    let title = isBuiltIn ? "Built-in Display" : screen.localizedName
                    let currentValue = isBuiltIn
                        ? (BrightnessController.getBuiltInBrightness(displayID: displayID) ?? state.levels[.left] ?? 0.5)
                        : (externalLevels[displayID] ?? BrightnessController.sharedExternalLevel[displayID] ?? 1.0)

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Image(systemName: isBuiltIn ? "laptopcomputer" : "display")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(title)
                                .font(.caption)
                            Spacer()
                            Text("\(Int((currentValue * 100).rounded()))%")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Slider(
                            value: Binding(
                                get: {
                                    isBuiltIn
                                        ? (BrightnessController.getBuiltInBrightness(displayID: displayID) ?? state.levels[.left] ?? 0.5)
                                        : (externalLevels[displayID] ?? BrightnessController.sharedExternalLevel[displayID] ?? 1.0)
                                },
                                set: { newValue in
                                    if isBuiltIn {
                                        BrightnessController.setBuiltInBrightness(displayID: displayID, value: newValue)
                                        state.levels[.left] = newValue
                                    } else {
                                        externalLevels[displayID] = newValue
                                        BrightnessController.setExternalBrightness(displayID: displayID, value: newValue)
                                    }
                                }
                            ),
                            in: 0...1
                        )
                        .disabled(!displayBrightnessEnabled)
                    }
                }
            }

            Divider()

            Button("Display Settings…") {
                onOpenSettings()
            }
            .buttonStyle(.plain)
            .font(.caption)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .onAppear {
            externalLevels = BrightnessController.sharedExternalLevel
        }
    }

    private var teleprompterContent: some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle("Enable Teleprompter", isOn: $teleprompter.isVisible)
                .toggleStyle(.checkbox)
                .font(.system(size: 13))
                .padding(.horizontal, 16)
                .padding(.vertical, 2)

            Toggle("Expand Only on Hover", isOn: $teleprompter.hoverToExpand)
                .toggleStyle(.checkbox)
                .font(.system(size: 13))
                .padding(.horizontal, 16)
                .padding(.vertical, 2)

            Divider().padding(.vertical, 4).padding(.horizontal, 12)

            Button {
                teleprompter.isPlaying.toggle()
            } label: {
                Text(teleprompter.isPlaying ? "Pause Scroll" : "Play Scroll")
                    .font(.system(size: 13))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                teleprompter.resetScroll()
            } label: {
                Text("Reset to Top")
                    .font(.system(size: 13))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Divider().padding(.vertical, 4).padding(.horizontal, 12)

            Button {
                onDismiss()
                onOpenTeleprompterSettings()
            } label: {
                Text("Add / Edit Scripts…")
                    .font(.system(size: 13))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}

private extension HotkeySpec {
    var popoverBadge: String {
        var s = ""
        if modifiers & HotkeySpec.control != 0 { s += "⌃" }
        if modifiers & HotkeySpec.option != 0 { s += "⌥" }
        if modifiers & HotkeySpec.shift != 0 { s += "⇧" }
        if modifiers & HotkeySpec.command != 0 { s += "⌘" }
        return s + keyLabel
    }
}
