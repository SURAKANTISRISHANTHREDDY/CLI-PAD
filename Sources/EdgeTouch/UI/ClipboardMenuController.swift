import AppKit
import UniformTypeIdentifiers
import EdgeTouchCore

enum StatusBarIcons {
    static func dottedCircle(active: Bool) -> NSImage {
        let symbolName = active ? "circle.dotted" : "circle.dashed"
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

    static func icon(for item: ClipItem, imagesDirectory: URL) -> NSImage? {
        switch item.kind {
        case .image:
            guard let name = item.imageFile else {
                return NSImage(systemSymbolName: "photo", accessibilityDescription: nil)
            }
            let url = imagesDirectory.appendingPathComponent(name)
            guard let src = NSImage(contentsOf: url) else {
                return NSImage(systemSymbolName: "photo", accessibilityDescription: nil)
            }
            let target = NSSize(width: 16, height: 16)
            return NSImage(size: target, flipped: false) { rect in
                NSBezierPath(roundedRect: rect, xRadius: 3, yRadius: 3).addClip()
                let srcSize = src.size
                guard srcSize.width > 0 && srcSize.height > 0 else { return false }
                let scale = max(rect.width / srcSize.width, rect.height / srcSize.height)
                let drawSize = NSSize(width: srcSize.width * scale, height: srcSize.height * scale)
                let drawOrigin = NSPoint(x: rect.midX - drawSize.width / 2,
                                         y: rect.midY - drawSize.height / 2)
                src.draw(in: NSRect(origin: drawOrigin, size: drawSize))
                return true
            }
        case .file:
            let firstPath = item.text.split(separator: "\n").first.map(String.init) ?? ""
            let icon = NSWorkspace.shared.icon(forFile: firstPath)
            let copy = (icon.copy() as? NSImage) ?? icon
            copy.size = NSSize(width: 16, height: 16)
            return copy
        case .url:
            let img = NSImage(systemSymbolName: "link", accessibilityDescription: nil)
            img?.isTemplate = true
            return img
        case .command:
            let img = NSImage(systemSymbolName: "terminal", accessibilityDescription: nil)
            img?.isTemplate = true
            return img
        case .text:
            return documentIcon()
        }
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

        super.init(frame: NSRect(x: 0, y: 0, width: 292, height: 24))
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
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 22),
            titleLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            titleLabel.widthAnchor.constraint(equalToConstant: 122),

            slider.leadingAnchor.constraint(equalTo: titleLabel.trailingAnchor, constant: 6),
            slider.centerYAnchor.constraint(equalTo: centerYAnchor),
            slider.widthAnchor.constraint(greaterThanOrEqualToConstant: 96),

            valueLabel.leadingAnchor.constraint(equalTo: slider.trailingAnchor, constant: 8),
            valueLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            valueLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            valueLabel.widthAnchor.constraint(equalToConstant: 36),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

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
        populate(menu)
    }
}

final class ClipboardMenuController: NSObject, NSMenuDelegate {
    private let state: AppState
    private var targetApp: NSRunningApplication?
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
        statusItem.menu = menu
        button.performClick(nil)
        statusItem.menu = nil
    }

    func popUpFolderMenu(_ folder: SnippetFolder) {
        let enabledSnippets = folder.snippets.filter(\.isEnabled)
        guard folder.isEnabled, !enabledSnippets.isEmpty else { return }
        targetApp = state.apps.lastExternalApp
        let sub = NSMenu(title: folder.title)
        sub.autoenablesItems = false
        sub.addItem(sectionHeader(folder.title))
        populateSnippets(sub, snippets: enabledSnippets, titleLimit: max(12, state.config.menuTitleLength))
        sub.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        submenuDelegates.removeAll()

        // 1. Native Trackpad submenu at the top (monochrome, condensed).
        let trackpadItem = makeFolderMenuItem(
            title: "Trackpad",
            icon: StatusBarIcons.trackpadIcon()
        ) { [weak self] sub in
            self?.populateTrackpad(sub)
        }
        menu.addItem(trackpadItem)
        menu.addItem(.separator())

        // 2. History section
        menu.addItem(sectionHeader("History"))
        let pinned = state.history.filter(\.isPinned)
        let unpinned = state.history.filter { !$0.isPinned }
        let itemsPerFolder = max(1, state.config.menuItemsPerFolder)
        let folderCount = max(1, state.config.menuFolderCount)
        let titleLimit = max(12, state.config.menuTitleLength)

        if !pinned.isEmpty {
            let folderItem = makeFolderMenuItem(title: "Pinned (\(pinned.count))") { [weak self] sub in
                self?.populateHistory(sub, items: pinned, startNumber: 1, titleLimit: titleLimit)
            }
            menu.addItem(folderItem)
        }

        if unpinned.isEmpty && pinned.isEmpty {
            let empty = NSMenuItem(title: "No history yet", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
        } else if !unpinned.isEmpty {
            let folderIcon = StatusBarIcons.folderIcon()
            for idx in 0..<folderCount {
                let start = idx * itemsPerFolder
                guard start < unpinned.count else { break }
                let end = min(start + itemsPerFolder, unpinned.count)
                let slice = Array(unpinned[start..<end])
                let label = "\(start + 1) - \(end)"
                let item = makeFolderMenuItem(title: label, icon: folderIcon) { [weak self] sub in
                    self?.populateHistory(sub, items: slice, startNumber: start + 1, titleLimit: titleLimit)
                }
                menu.addItem(item)
            }
        }

        menu.addItem(.separator())

        // 3. Snippet section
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
            for folder in visibleFolders {
                let enabledSnippets = folder.snippets.filter(\.isEnabled)
                let label = folder.customShortcut.map { "\(folder.title)   \($0.display)" } ?? folder.title
                let item = makeFolderMenuItem(title: label, icon: folderIcon) { [weak self] sub in
                    self?.populateSnippets(sub, snippets: enabledSnippets, titleLimit: titleLimit)
                }
                menu.addItem(item)
            }
        }

        menu.addItem(.separator())

        // 4. Footer
        let pauseItem = NSMenuItem(title: "Pause Clipboard Recording",
                                   action: #selector(toggleRecording), keyEquivalent: "")
        pauseItem.target = self
        pauseItem.state = state.config.recordingEnabled ? .off : .on
        menu.addItem(pauseItem)

        let clearItem = NSMenuItem(title: "Clear History",
                                   action: #selector(clearHistory), keyEquivalent: "")
        clearItem.target = self
        clearItem.isEnabled = !unpinned.isEmpty
        menu.addItem(clearItem)

        let managerItem = NSMenuItem(title: "Clipboard Manager…",
                                     action: #selector(openClipboardManager), keyEquivalent: "")
        managerItem.target = self
        menu.addItem(managerItem)

        let editSnippets = NSMenuItem(title: "Edit Snippets…",
                                      action: #selector(editSnippets), keyEquivalent: "")
        editSnippets.target = self
        menu.addItem(editSnippets)

        let settings = NSMenuItem(title: "Settings…",
                                  action: #selector(openSettings), keyEquivalent: ",")
        settings.keyEquivalentModifierMask = [.command]
        settings.target = self
        menu.addItem(settings)

        menu.addItem(.separator())

        let quit = NSMenuItem(title: "Quit", action: #selector(quitApp), keyEquivalent: "q")
        quit.keyEquivalentModifierMask = [.command]
        quit.target = self
        menu.addItem(quit)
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

        for zone in EdgeZone.allCases {
            let item = NSMenuItem()
            item.view = MenuSliderView(
                title: zone.controlName,
                value: state.levels[zone] ?? 0,
                range: 0...1,
                enabled: state.isAvailable(zone)
            ) { [weak self] newValue in
                self?.state.setLevel(zone, newValue)
            }
            menu.addItem(item)
        }

        menu.addItem(.separator())
        menu.addItem(sectionHeader("Edge Width"))

        for (title, zone) in [("Left", EdgeZone.left), ("Right", EdgeZone.right), ("Top", EdgeZone.top)] {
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

    private func populateHistory(_ menu: NSMenu, items: [ClipItem],
                                 startNumber: Int, titleLimit: Int) {
        let imagesDir = state.imagesDirectory
        for (offset, clip) in items.enumerated() {
            let number = startNumber + offset
            let preview = truncatedTitle(clip.text, limit: titleLimit)
            let item = NSMenuItem(title: "\(number). \(preview)",
                                  action: #selector(selectHistoryItem(_:)),
                                  keyEquivalent: "")
            item.target = self
            item.representedObject = clip
            item.image = StatusBarIcons.icon(for: clip, imagesDirectory: imagesDir)
            item.toolTip = String(clip.text.prefix(2000))
            menu.addItem(item)
        }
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

    @objc private func selectHistoryItem(_ sender: NSMenuItem) {
        guard let item = sender.representedObject as? ClipItem else { return }
        state.use(item, target: targetApp)
    }

    @objc private func selectSnippet(_ sender: NSMenuItem) {
        guard let snippet = sender.representedObject as? Snippet else { return }
        state.use(snippet, target: targetApp)
    }

    @objc private func toggleRecording() {
        state.config.recordingEnabled.toggle()
    }

    @objc private func clearHistory() {
        if state.config.confirmClearHistory {
            let alert = NSAlert()
            alert.messageText = "Clear unpinned clipboard history?"
            alert.informativeText = "Pinned items will be kept. This cannot be undone."
            alert.alertStyle = .warning
            alert.addButton(withTitle: "Clear History")
            alert.addButton(withTitle: "Cancel")
            NSApp.activate(ignoringOtherApps: true)
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        state.clearHistory(keepPinned: true)
    }

    @objc private func openClipboardManager() {
        state.openClipboardManager()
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
}
