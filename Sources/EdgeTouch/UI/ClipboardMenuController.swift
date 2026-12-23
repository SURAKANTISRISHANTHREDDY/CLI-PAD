import AppKit
import SwiftUI
import Combine
import UniformTypeIdentifiers
import EdgeTouchCore

enum StatusBarIcons {
    static func dottedCircle(active: Bool) -> NSImage {
        let symbolName = active ? "circle.fill" : "circle"
        if let sym = NSImage(systemSymbolName: symbolName, accessibilityDescription: "EdgeTouch") {
            let config = NSImage.SymbolConfiguration(pointSize: 15, weight: .regular)
            let configured = sym.withSymbolConfiguration(config) ?? sym
            configured.isTemplate = true
            return configured
        }
        let size = NSSize(width: 18, height: 18)
        let img = NSImage(size: size, flipped: false) { _ in
            NSColor.black.setFill()
            let count = 12
            let center = NSPoint(x: 9, y: 9)
            let radius: CGFloat = 6.2
            let dotRadius: CGFloat = active ? 1.1 : 0.85
            for i in 0..<count {
                let angle = (CGFloat(i) / CGFloat(count)) * .pi * 2
                let pt = NSPoint(x: center.x + cos(angle) * radius,
                                 y: center.y + sin(angle) * radius)
                let rect = NSRect(x: pt.x - dotRadius, y: pt.y - dotRadius,
                                  width: dotRadius * 2, height: dotRadius * 2)
                NSBezierPath(ovalIn: rect).fill()
            }
            return true
        }
        img.isTemplate = true
        return img
    }

    /// Monochrome template trackpad glyph matching the native menu style.
    static func trackpadIcon() -> NSImage {
        let size = NSSize(width: 16, height: 12)
        let img = NSImage(size: size, flipped: false) { rect in
            let inset = rect.insetBy(dx: 1.0, dy: 1.0)
            let outline = NSBezierPath(roundedRect: inset, xRadius: 2.2, yRadius: 2.2)
            outline.lineWidth = 1.15
            NSColor.black.setStroke()
            outline.stroke()

            let clickLine = NSBezierPath()
            clickLine.move(to: NSPoint(x: inset.minX + 2.5, y: inset.minY + 2.1))
            clickLine.line(to: NSPoint(x: inset.maxX - 2.5, y: inset.minY + 2.1))
            clickLine.lineWidth = 0.75
            clickLine.lineCapStyle = .round
            NSColor.black.withAlphaComponent(0.55).setStroke()
            clickLine.stroke()
            return true
        }
        img.isTemplate = true
        return img
    }

    static func folderIcon() -> NSImage {
        let icon = NSWorkspace.shared.icon(for: .folder)
        let copy = (icon.copy() as? NSImage) ?? icon
        copy.size = NSSize(width: 16, height: 16)
        return copy
    }

    static func documentIcon() -> NSImage {
        if let sym = NSImage(systemSymbolName: "doc.text", accessibilityDescription: nil) {
            let cfg = NSImage.SymbolConfiguration(pointSize: 12, weight: .regular)
            let out = sym.withSymbolConfiguration(cfg) ?? sym
            out.isTemplate = true
            return out
        }
        let icon = NSWorkspace.shared.icon(for: .plainText)
        let copy = (icon.copy() as? NSImage) ?? icon
        copy.size = NSSize(width: 15, height: 15)
        return copy
    }

}

/// Strictly monochrome slider cell for native NSMenu rows (no accent blue).
private final class MonochromeSliderCell: NSSliderCell {
    override func drawBar(inside rect: NSRect, flipped: Bool) {
        let barHeight: CGFloat = 3.5
        let barRect = NSRect(x: rect.minX, y: rect.midY - barHeight / 2,
                             width: rect.width, height: barHeight)
        let track = NSBezierPath(roundedRect: barRect, xRadius: barHeight / 2, yRadius: barHeight / 2)
        NSColor.labelColor.withAlphaComponent(0.18).setFill()
        track.fill()

        let range = max(maxValue - minValue, 0.0001)
        let fraction = CGFloat(min(max((doubleValue - minValue) / range, 0), 1))
        let fillRect = NSRect(x: barRect.minX, y: barRect.minY,
                              width: max(barRect.width * fraction, 0), height: barHeight)
        let fill = NSBezierPath(roundedRect: fillRect, xRadius: barHeight / 2, yRadius: barHeight / 2)
        let alpha: CGFloat = isEnabled ? 0.72 : 0.25
        NSColor.labelColor.withAlphaComponent(alpha).setFill()
        fill.fill()
    }

    override func drawKnob(_ knobRect: NSRect) {
        let size: CGFloat = 11
        let circleRect = NSRect(x: knobRect.midX - size / 2, y: knobRect.midY - size / 2,
                                width: size, height: size)
        let path = NSBezierPath(ovalIn: circleRect)
        NSColor.labelColor.withAlphaComponent(isEnabled ? 0.92 : 0.35).setFill()
        path.fill()
        NSColor.controlBackgroundColor.withAlphaComponent(0.85).setStroke()
        path.lineWidth = 0.75
        path.stroke()
    }
}

/// Compact native monochrome slider row for the Trackpad NSMenu submenu.
private final class MenuSliderView: NSView {
    private let slider: NSSlider
    private let valueLabel: NSTextField
    private let onChange: (Double) -> Void
    private let formatter: (Double) -> String

    init(title: String,
         value: Double,
         range: ClosedRange<Double>,
         enabled: Bool,
         formatter: @escaping (Double) -> String = { "\(Int(($0 * 100).rounded()))%" },
         onChange: @escaping (Double) -> Void) {
        self.onChange = onChange
        self.formatter = formatter

        slider = NSSlider(frame: .zero)
        slider.cell = MonochromeSliderCell()
        slider.minValue = range.lowerBound
        slider.maxValue = range.upperBound
        slider.doubleValue = min(max(value, range.lowerBound), range.upperBound)
        slider.isContinuous = true
        slider.isEnabled = enabled
        slider.controlSize = .small
        slider.translatesAutoresizingMaskIntoConstraints = false

        valueLabel = NSTextField(labelWithString: enabled ? formatter(slider.doubleValue) : "N/A")
        valueLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        valueLabel.textColor = .secondaryLabelColor
        valueLabel.alignment = .right
        valueLabel.translatesAutoresizingMaskIntoConstraints = false

        super.init(frame: NSRect(x: 0, y: 0, width: 268, height: 22))
        autoresizingMask = [.width]

        slider.target = self
        slider.action = #selector(sliderChanged)

        let titleLabel = NSTextField(labelWithString: title)
        titleLabel.font = .systemFont(ofSize: 13, weight: .regular)
        titleLabel.textColor = enabled ? .labelColor : .tertiaryLabelColor
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        addSubview(titleLabel)
        addSubview(slider)
        addSubview(valueLabel)

        NSLayoutConstraint.activate([
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 28),
            titleLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            titleLabel.widthAnchor.constraint(equalToConstant: 120),

            slider.leadingAnchor.constraint(equalTo: titleLabel.trailingAnchor, constant: 6),
            slider.centerYAnchor.constraint(equalTo: centerYAnchor),
            slider.widthAnchor.constraint(greaterThanOrEqualToConstant: 72),

            valueLabel.leadingAnchor.constraint(equalTo: slider.trailingAnchor, constant: 8),
            valueLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            valueLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            valueLabel.widthAnchor.constraint(equalToConstant: 36),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func updateValue(_ value: Double) {
        let clamped = min(max(value, slider.minValue), slider.maxValue)
        slider.doubleValue = clamped
        if slider.isEnabled {
            valueLabel.stringValue = formatter(clamped)
        }
    }

    @objc private func sliderChanged() {
        let v = slider.doubleValue
        valueLabel.stringValue = formatter(v)
        onChange(v)
    }
}

/// Lazily populates a single submenu only when hovered/opened.
private final class LazySubmenuDelegate: NSObject, NSMenuDelegate {
    private let populate: (NSMenu) -> Void

    init(populate: @escaping (NSMenu) -> Void) {
        self.populate = populate
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.minimumWidth = 268
        populate(menu)
    }
}

final class ClipboardMenuController: NSObject, NSMenuDelegate {
    private let state: AppState
    private var targetApp: NSRunningApplication?
    private enum MenuTab: Int {
        case clipboard = 0
        case trackpad
        case teleprompter = 2
        case displays = 3
    }

    private var activeTab: MenuTab = .clipboard
    private weak var activeFolderMenu: NSMenu?
    private lazy var popover: NSPopover = {
        let p = NSPopover()
        p.behavior = .transient
        p.animates = true
        return p
    }()
    private var liveLevelViews: [EdgeZone: MenuSliderView] = [:]
    private var levelsCancellable: AnyCancellable?
    private var submenuDelegates: [LazySubmenuDelegate] = []
    private lazy var menu: NSMenu = {
        let m = NSMenu(title: "EdgeTouch")
        m.autoenablesItems = false
        m.delegate = self
        return m
    }()

    init(state: AppState) {
        self.state = state
        super.init()
    }

    func popUp(from statusItem: NSStatusItem) {
        targetApp = state.apps.lastExternalApp
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
            return
        }
        let view = MenuPopoverView(
            state: state,
            onOpenSettings: { [weak self] in self?.openSettings() },
            onEditSnippets: { [weak self] in self?.editSnippets() },
            onOpenTrackpadSettings: { [weak self] in self?.openTrackpadSettings() },
            onOpenTeleprompterSettings: { [weak self] in Task { @MainActor in self?.openTeleprompterSettings() } },
            onQuit: { NSApp.terminate(nil) },
            onDismiss: { [weak self] in self?.popover.performClose(nil) }
        )
        popover.contentViewController = NSHostingController(rootView: view)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        NSApp.activate(ignoringOtherApps: true)
    }

    func popUpFolderMenu(_ folder: SnippetFolder) {
        let enabledSnippets = folder.snippets.filter(\.isEnabled)
        guard folder.isEnabled, !enabledSnippets.isEmpty else { return }
        targetApp = state.apps.lastExternalApp

        let hadOpenMenu = activeFolderMenu != nil || popover.isShown
        if popover.isShown {
            popover.performClose(nil)
        }
        if let existing = activeFolderMenu {
            existing.cancelTracking()
            activeFolderMenu = nil
        }

        let show = { [weak self] in
            guard let self else { return }
            let sub = NSMenu(title: folder.title)
            sub.autoenablesItems = false
            sub.addItem(self.sectionHeader(folder.title))
            self.populateSnippets(sub, snippets: enabledSnippets, titleLimit: max(12, self.state.config.menuTitleLength))
            self.activeFolderMenu = sub
            sub.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
            if self.activeFolderMenu === sub {
                self.activeFolderMenu = nil
            }
        }

        if hadOpenMenu {
            DispatchQueue.main.async(execute: show)
        } else {
            show()
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        rebuildMenu(menu)
    }

    @MainActor private func rebuildMenu(_ menu: NSMenu) {
        menu.removeAllItems()
        submenuDelegates.removeAll()

        // 1. Top icon-only tab bar (add more feature icons here as you grow)
        let tabItem = NSMenuItem()
        tabItem.view = makeTabBarView(width: 268)
        menu.addItem(tabItem)

        // 2. Active tab content rendered directly inside this menu (no side submenu box)
        switch activeTab {
        case .clipboard:
            populateClipboardTab(menu)
        case .trackpad:
            populateTrackpad(menu)
        case .teleprompter:
            populateTeleprompter(menu)
        case .displays:
            populateDisplays(menu)
        }

        // 3. Shared footer (Settings gear + Quit power button)
        let footerItem = NSMenuItem()
        footerItem.view = makeFooterView(for: menu)
        menu.addItem(footerItem)
    }

    private func populateClipboardTab(_ menu: NSMenu) {
        let titleLimit = max(12, state.config.menuTitleLength)

        menu.addItem(sectionHeader("Snippet"))
        let visibleFolders = state.snippetFolders
            .sorted(by: { $0.order < $1.order })
            .filter { $0.isEnabled && $0.snippets.contains(where: \.isEnabled) }

        if visibleFolders.isEmpty {
            let empty = NSMenuItem(title: "No snippets", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
        } else {
            let folderIcon = StatusBarIcons.folderIcon()
            let paragraph = NSMutableParagraphStyle()
            paragraph.tabStops = [NSTextTab(textAlignment: .right, location: 176)]

            for folder in visibleFolders {
                let enabledSnippets = folder.snippets.filter(\.isEnabled)
                let item = makeFolderMenuItem(title: folder.title, icon: folderIcon) { [weak self] sub in
                    self?.populateSnippets(sub, snippets: enabledSnippets, titleLimit: titleLimit)
                }
                if let shortcut = folder.customShortcut?.display {
                    let attr = NSMutableAttributedString(
                        string: "\(folder.title)\t",
                        attributes: [.paragraphStyle: paragraph]
                    )
                    attr.append(NSAttributedString(
                        string: shortcut,
                        attributes: [
                            .paragraphStyle: paragraph,
                            .foregroundColor: NSColor.secondaryLabelColor,
                        ]
                    ))
                    item.attributedTitle = attr
                }
                menu.addItem(item)
            }
        }

        menu.addItem(.separator())

        let editSnippets = NSMenuItem(title: "Edit Snippets…",
                                      action: #selector(editSnippets), keyEquivalent: "")
        editSnippets.target = self
        menu.addItem(editSnippets)
    }

    private func makeTabBarView(width: CGFloat) -> NSView {
        let container = NSView(frame: NSRect(x: 0, y: 0, width: width, height: 34))
        container.autoresizingMask = [.width]
        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor.white.cgColor
        container.layer?.cornerRadius = 10
        container.layer?.maskedCorners = [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]
        let topDivider = NSView(frame: NSRect(x: 0, y: 0, width: width, height: 1))
        topDivider.autoresizingMask = [.width]
        topDivider.wantsLayer = true
        topDivider.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.14).cgColor
        container.addSubview(topDivider)

        let stack = NSStackView()
        stack.orientation = .horizontal
        stack.spacing = 4
        stack.distribution = .fillEqually
        stack.translatesAutoresizingMaskIntoConstraints = false

        let trackpadImg = StatusBarIcons.trackpadIcon()
        trackpadImg.size = NSSize(width: 20, height: 15)
        let cfg = NSImage.SymbolConfiguration(pointSize: 16, weight: .medium)
        let clipboardImg = (NSImage(systemSymbolName: "doc.text", accessibilityDescription: "Snippets")?.withSymbolConfiguration(cfg)) ?? StatusBarIcons.documentIcon()
        clipboardImg.isTemplate = true

        let prompterImg = (NSImage(systemSymbolName: "list.bullet.rectangle.portrait", accessibilityDescription: "Teleprompter")?.withSymbolConfiguration(cfg)) ?? clipboardImg
        prompterImg.isTemplate = true

        let displaysImg = (NSImage(systemSymbolName: "sun.max", accessibilityDescription: "Displays")?.withSymbolConfiguration(cfg)) ?? clipboardImg
        displaysImg.isTemplate = true

        let tabs: [(tab: MenuTab, image: NSImage, tooltip: String)] = [
            (.clipboard, clipboardImg, "Clipboard & Snippets"),
            (.trackpad, trackpadImg, "Trackpad Controls"),
            (.teleprompter, prompterImg, "Teleprompter"),
            (.displays, displaysImg, "Displays"),
        ]

        for entry in tabs {
            let button = NSButton()
            button.isBordered = false
            button.bezelStyle = .inline
            button.setButtonType(.momentaryChange)
            button.focusRingType = .none
            button.tag = entry.tab.rawValue
            button.image = entry.image
            button.imagePosition = .imageOnly
            button.imageScaling = .scaleProportionallyDown
            let isSelected = (activeTab == entry.tab)
            button.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 14, weight: isSelected ? .bold : .regular)
            button.contentTintColor = isSelected ? .black : .black.withAlphaComponent(0.32)
            button.target = self
            button.action = #selector(switchTab(_:))
            button.translatesAutoresizingMaskIntoConstraints = false
            button.heightAnchor.constraint(equalToConstant: 26).isActive = true
            stack.addArrangedSubview(button)
        }

        container.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -12),
            stack.topAnchor.constraint(equalTo: container.topAnchor, constant: 3),
            stack.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -3),
        ])
        return container
    }

    @MainActor @objc private func switchTab(_ sender: NSButton) {
        guard let next = MenuTab(rawValue: sender.tag), next != activeTab else { return }
        let previousTab = activeTab
        activeTab = next
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        rebuildMenu(menu)
        CATransaction.commit()

        // Subtle fade + horizontal slide on the footer label & new items
        let slideOffset: CGFloat = (next.rawValue > previousTab.rawValue) ? 8 : -8
        for item in menu.items {
            guard let v = item.view else { continue }
            v.wantsLayer = true
            v.alphaValue = 0.0
            v.layer?.transform = CATransform3DMakeTranslation(slideOffset, 0, 0)
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.18
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                v.animator().alphaValue = 1.0
                v.layer?.transform = CATransform3DIdentity
            }
        }
    }

    // MARK: Trackpad Submenu (monochrome, condensed)

    private func populateTrackpad(_ menu: NSMenu) {
        state.refreshLevels()

        let edgeToggle = NSMenuItem(title: "Edge Controls",
                                    action: #selector(toggleEdgeControls), keyEquivalent: "")
        edgeToggle.target = self
        edgeToggle.state = state.config.edgeControlsEnabled ? .on : .off
        menu.addItem(edgeToggle)

        let appName = state.currentAppName ?? "Current App"
        let pauseApp = NSMenuItem(title: "Pause in \(appName)",
                                  action: #selector(togglePauseCurrentApp), keyEquivalent: "")
        pauseApp.target = self
        pauseApp.isEnabled = state.apps.lastExternalBundleID != nil
        pauseApp.state = state.currentAppPaused ? .on : .off
        menu.addItem(pauseApp)

        menu.addItem(.separator())

        liveLevelViews.removeAll()
        for zone in EdgeZone.allCases where zone != .bottom {
            let item = NSMenuItem()
            let sliderView = MenuSliderView(
                title: zone.controlName,
                value: state.levels[zone] ?? 0,
                range: 0...1,
                enabled: state.isAvailable(zone)
            ) { [weak self] newValue in
                self?.state.setLevel(zone, newValue)
            }
            liveLevelViews[zone] = sliderView
            item.view = sliderView
            menu.addItem(item)
        }

        levelsCancellable = state.$levels
            .receive(on: DispatchQueue.main)
            .sink { [weak self] levels in
                guard let self else { return }
                for (zone, view) in self.liveLevelViews {
                    if let val = levels[zone] {
                        view.updateValue(val)
                    }
                }
            }

        menu.addItem(.separator())
        menu.addItem(sectionHeader("Display Brightness"))

        for screen in NSScreen.screens {
            guard let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { continue }
            let displayID = CGDirectDisplayID(num.uint32Value)
            let isBuiltIn = screen.localizedName.localizedCaseInsensitiveContains("Built-in")
            let title = isBuiltIn ? "Built-in Display" : screen.localizedName
            let currentLevel: Double = {
                if isBuiltIn {
                    return state.levels[.left] ?? 0.5
                }
                return BrightnessController.sharedExternalLevel[displayID] ?? 1.0
            }()
            let item = NSMenuItem()
            item.view = MenuSliderView(
                title: title,
                value: currentLevel,
                range: 0...1,
                enabled: true
            ) { [weak self] newValue in
                if isBuiltIn {
                    BrightnessController.setBuiltInBrightness(displayID: displayID, value: newValue)
                    self?.state.levels[.left] = newValue
                } else {
                    BrightnessController.setExternalBrightness(displayID: displayID, value: newValue)
                }
            }
            menu.addItem(item)
        }

        menu.addItem(.separator())
        menu.addItem(sectionHeader("Edge Width"))

        for (title, zone) in [("Left", EdgeZone.left), ("Right", EdgeZone.right), ("Top", EdgeZone.top), ("Bottom", EdgeZone.bottom)] {
            let item = NSMenuItem()
            item.view = MenuSliderView(
                title: title,
                value: state.config[zone].width,
                range: 0.03...0.25,
                enabled: true
            ) { [weak self] newValue in
                self?.state.config[zone].width = min(max(newValue, 0.03), 0.25)
            }
            menu.addItem(item)
        }

        menu.addItem(.separator())

        menu.addItem(sectionHeader("Corner Double-Tap"))
        for corner in CornerZone.allCases {
            let s = state.config[corner]
            let desc: String
            if !s.enabled {
                desc = "Disabled"
            } else if s.action == .openApp {
                desc = s.appName ?? "No app selected"
            } else {
                desc = s.action.displayName
            }
            let item = NSMenuItem(title: "\(corner.displayName): \(desc)",
                                  action: #selector(openTrackpadSettings), keyEquivalent: "")
            item.target = self
            menu.addItem(item)
        }

        menu.addItem(.separator())

        let settingsItem = NSMenuItem(title: "Trackpad Settings…",
                                      action: #selector(openTrackpadSettings), keyEquivalent: "")
        settingsItem.target = self
        menu.addItem(settingsItem)
    }

    // MARK: History & Snippet Submenus

    private func sectionHeader(_ title: String) -> NSMenuItem {
        let item = NSMenuItem()
        item.isEnabled = false
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11, weight: .semibold),
            .foregroundColor: NSColor.secondaryLabelColor,
        ]
        item.attributedTitle = NSAttributedString(string: title, attributes: attrs)
        return item
    }

    private func makeFolderMenuItem(title: String,
                                    icon: NSImage? = nil,
                                    populate: @escaping (NSMenu) -> Void) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.image = icon ?? StatusBarIcons.folderIcon()
        let sub = NSMenu(title: title)
        sub.autoenablesItems = false
        let delegate = LazySubmenuDelegate(populate: populate)
        submenuDelegates.append(delegate)
        sub.delegate = delegate
        item.submenu = sub
        return item
    }

    private func populateSnippets(_ menu: NSMenu, snippets: [Snippet], titleLimit: Int) {
        let docIcon = StatusBarIcons.documentIcon()
        for (offset, snippet) in snippets.enumerated() {
            let label = truncatedTitle(snippet.title, limit: titleLimit)
            let title: String
            if let shortcut = snippet.customShortcut {
                title = "\(offset + 1). \(label)   \(shortcut.display)"
            } else {
                title = "\(offset + 1). \(label)"
            }
            let item = NSMenuItem(title: title,
                                  action: #selector(selectSnippet(_:)),
                                  keyEquivalent: "")
            item.target = self
            item.representedObject = snippet
            item.image = docIcon
            item.toolTip = String(snippet.body.prefix(2000))
            menu.addItem(item)
        }
    }

    private func truncatedTitle(_ raw: String, limit: Int) -> String {
        let collapsed = raw
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\t", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if collapsed.isEmpty { return "(empty)" }
        if collapsed.count <= limit { return collapsed }
        return String(collapsed.prefix(limit)).trimmingCharacters(in: .whitespaces) + "…"
    }

    // MARK: Actions

    @objc private func toggleEdgeControls() {
        state.config.edgeControlsEnabled.toggle()
    }

    @objc private func togglePauseCurrentApp() {
        state.togglePauseCurrentApp()
    }

    @objc private func openTrackpadSettings() {
        state.openTrackpadSettings()
    }

    @objc private func selectSnippet(_ sender: NSMenuItem) {
        guard let snippet = sender.representedObject as? Snippet else { return }
        state.use(snippet, target: targetApp)
    }

    @objc private func editSnippets() {
        state.openSnippetEditor()
    }

    @objc private func openSettings() {
        state.openSettings()
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }
    // MARK: Footer Icon Row

    private func makeFooterView(for menu: NSMenu) -> NSView {
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 268, height: 28))
        container.autoresizingMask = [.width]

        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor.white.cgColor
        container.layer?.cornerRadius = 10
        container.layer?.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        let bottomDivider = NSView(frame: NSRect(x: 0, y: container.bounds.height - 1, width: container.bounds.width, height: 1))
        bottomDivider.autoresizingMask = [.width, .minYMargin]
        bottomDivider.wantsLayer = true
        bottomDivider.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.14).cgColor
        container.addSubview(bottomDivider)

        let settingsBtn = NSButton()
        settingsBtn.bezelStyle = .inline
        settingsBtn.isBordered = false
        settingsBtn.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: "Settings")?.withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 13, weight: .bold))
        settingsBtn.imagePosition = .imageOnly
        settingsBtn.toolTip = "Settings (⌘,)"
        settingsBtn.target = self
        settingsBtn.action = #selector(footerOpenSettings(_:))
        settingsBtn.contentTintColor = .black
        settingsBtn.translatesAutoresizingMaskIntoConstraints = false

        let quitBtn = NSButton()
        quitBtn.bezelStyle = .inline
        quitBtn.isBordered = false
        quitBtn.image = NSImage(systemSymbolName: "power", accessibilityDescription: "Quit")?.withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 13, weight: .bold))
        quitBtn.imagePosition = .imageOnly
        quitBtn.toolTip = "Quit (⌘Q)"
        quitBtn.target = self
        quitBtn.action = #selector(footerQuitApp(_:))
        quitBtn.contentTintColor = .black
        quitBtn.translatesAutoresizingMaskIntoConstraints = false

        let tabLabelText: String
        switch activeTab {
        case .clipboard: tabLabelText = "SNIPPETS"
        case .trackpad: tabLabelText = "TOUCHPAD CONTROLS"
        case .teleprompter: tabLabelText = "TELEPROMPTER"
        case .displays: tabLabelText = "DISPLAYS"
        }

        let tabLabel = NSTextField(labelWithString: tabLabelText)
        tabLabel.font = .systemFont(ofSize: 10, weight: .semibold)
        tabLabel.textColor = .black
        tabLabel.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(tabLabel)

        let stack = NSStackView(views: [settingsBtn, quitBtn])
        stack.orientation = .horizontal
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false

        container.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -14),
            stack.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            container.heightAnchor.constraint(equalToConstant: 28),
            tabLabel.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 22),
            tabLabel.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            settingsBtn.widthAnchor.constraint(equalToConstant: 16),
            settingsBtn.heightAnchor.constraint(equalToConstant: 16),
            quitBtn.widthAnchor.constraint(equalToConstant: 16),
            quitBtn.heightAnchor.constraint(equalToConstant: 16)
        ])

        return container
    }

    @objc private func footerOpenSettings(_ sender: NSButton) {
        sender.enclosingMenuItem?.menu?.cancelTracking()
        openSettings()
    }

    @objc private func footerQuitApp(_ sender: NSButton) {
        sender.enclosingMenuItem?.menu?.cancelTracking()
        quitApp()
    }

    // MARK: Teleprompter Submenu


    // MARK: Displays Tab

    @MainActor private func populateDisplays(_ menu: NSMenu) {
        let isEnabled = UserDefaults.standard.object(forKey: "displayBrightnessEnabled") as? Bool ?? true

        let enableItem = NSMenuItem(
            title: "Enable Display Brightness",
            action: #selector(toggleDisplayBrightnessEnabled),
            keyEquivalent: ""
        )
        enableItem.target = self
        enableItem.state = isEnabled ? .on : .off
        menu.addItem(enableItem)

        menu.addItem(.separator())
        menu.addItem(sectionHeader("Monitor Brightness"))

        for screen in NSScreen.screens {
            guard let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { continue }
            let displayID = CGDirectDisplayID(num.uint32Value)
            let isBuiltIn = screen.localizedName.localizedCaseInsensitiveContains("Built-in")
            let title = isBuiltIn ? "Built-in Display" : screen.localizedName
            let currentLevel: Double = isBuiltIn
                ? (BrightnessController.getBuiltInBrightness(displayID: displayID) ?? state.levels[.left] ?? 0.5)
                : (BrightnessController.sharedExternalLevel[displayID] ?? 1.0)

            let item = NSMenuItem()
            item.view = MenuSliderView(
                title: title,
                value: currentLevel,
                range: 0...1,
                enabled: isEnabled
            ) { [weak self] newValue in
                if isBuiltIn {
                    BrightnessController.setBuiltInBrightness(displayID: displayID, value: newValue)
                    self?.state.levels[.left] = newValue
                } else {
                    BrightnessController.setExternalBrightness(displayID: displayID, value: newValue)
                }
            }
            menu.addItem(item)
        }

        menu.addItem(.separator())

        let settingsItem = NSMenuItem(
            title: "Display Settings…",
            action: #selector(openDisplaySettings),
            keyEquivalent: ""
        )
        settingsItem.target = self
        menu.addItem(settingsItem)
    }

    @MainActor @objc private func toggleDisplayBrightnessEnabled() {
        let current = UserDefaults.standard.object(forKey: "displayBrightnessEnabled") as? Bool ?? true
        UserDefaults.standard.set(!current, forKey: "displayBrightnessEnabled")
        rebuildMenu(menu)
    }

    @objc private func openDisplaySettings() {
        openTrackpadSettings()
    }

    @MainActor private func populateTeleprompter(_ menu: NSMenu) {
        let model = TeleprompterModel.shared

        let enableItem = NSMenuItem(title: "Enable Teleprompter",
                                    action: #selector(toggleTeleprompterEnabled), keyEquivalent: "")
        enableItem.target = self
        enableItem.state = model.isVisible ? .on : .off
        menu.addItem(enableItem)

        let hoverItem = NSMenuItem(title: "Expand Only on Hover",
                                   action: #selector(toggleTeleprompterHover), keyEquivalent: "")
        hoverItem.target = self
        hoverItem.isEnabled = model.isVisible
        hoverItem.state = model.hoverToExpand ? .on : .off
        menu.addItem(hoverItem)

        menu.addItem(.separator())

        let playItem = NSMenuItem(title: model.isPlaying ? "Pause Scroll" : "Play Scroll",
                                  action: #selector(toggleTeleprompterPlay), keyEquivalent: "")
        playItem.target = self
        playItem.isEnabled = model.isVisible
        menu.addItem(playItem)

        let resetItem = NSMenuItem(title: "Reset to Top",
                                   action: #selector(resetTeleprompterScroll), keyEquivalent: "")
        resetItem.target = self
        resetItem.isEnabled = model.isVisible
        menu.addItem(resetItem)

        menu.addItem(.separator())

        let editItem = NSMenuItem(title: "Add / Edit Scripts…",
                                  action: #selector(openTeleprompterSettings), keyEquivalent: "")
        editItem.target = self
        menu.addItem(editItem)
    }

    @MainActor @objc private func toggleTeleprompterEnabled() {
        TeleprompterModel.shared.toggleOverlay()
    }

    @MainActor @objc private func toggleTeleprompterHover() {
        TeleprompterModel.shared.hoverToExpand.toggle()
    }

    @MainActor @objc private func toggleTeleprompterPlay() {
        let model = TeleprompterModel.shared
        if !model.isVisible { model.isVisible = true }
        model.isPlaying.toggle()
    }

    @MainActor @objc private func resetTeleprompterScroll() {
        TeleprompterModel.shared.resetScroll()
    }

    @MainActor @objc private func openTeleprompterSettings() {
        state.openSettings()
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: Notification.Name("EdgeTouch.openTeleprompterSettings"), object: nil)
        }
    }

}
