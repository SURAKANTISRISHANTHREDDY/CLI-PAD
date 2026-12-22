import AppKit
import SwiftUI
import EdgeTouchCore

private final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

enum PickerEntry: Identifiable {
    case snippet(Snippet)
    case item(ClipItem)

    var id: UUID {
        switch self {
        case .snippet(let s): return s.id
        case .item(let i): return i.id
        }
    }
}

final class PickerModel: ObservableObject {
    @Published var query = "" { didSet { selection = 0 } }
    @Published var selection = 0
    /// Bumped on every open so the search field regains focus.
    @Published var session = 0
}

final class QuickPickerPanelController: NSObject, NSWindowDelegate {
    private let state: AppState
    private let model = PickerModel()
    private var panel: NSPanel?
    private var keyMonitor: Any?
    private var target: NSRunningApplication?

    init(state: AppState) { self.state = state }

    private var entries: [PickerEntry] {
        state.searchSnippets(model.query).map(PickerEntry.snippet)
            + state.searchHistory(model.query).map(PickerEntry.item)
    }

    func toggle() {
        if panel?.isVisible == true { return close() }
        target = state.apps.lastExternalApp  // cache before we take key focus
        model.query = ""
        model.session += 1
        let panel = self.panel ?? makePanel()
        self.panel = panel
        if let screen = NSScreen.main {
            let f = screen.visibleFrame
            panel.setFrameOrigin(NSPoint(x: f.midX - panel.frame.width / 2,
                                         y: f.midY - panel.frame.height / 2 + 80))
        }
        panel.makeKeyAndOrderFront(nil)
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            (self?.handle(event) ?? false) ? nil : event
        }
    }

    func close() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        panel?.orderOut(nil)
    }

    func windowDidResignKey(_ notification: Notification) { close() }

    private func choose(_ entry: PickerEntry) {
        close()
        switch entry {
        case .snippet(let s): state.use(s, target: target)
        case .item(let i): state.use(i, target: target)
        }
    }

    private func handle(_ event: NSEvent) -> Bool {
        guard panel?.isKeyWindow == true else { return false }
        let list = entries
        let current = list.indices.contains(model.selection) ? list[model.selection] : nil
        let command = event.modifierFlags.contains(.command)
        switch event.keyCode {
        case 53: close()  // esc
        case 125: model.selection = min(model.selection + 1, max(list.count - 1, 0))
        case 126: model.selection = max(model.selection - 1, 0)
        case 36, 76: if let current { choose(current) }  // return
        case 35 where command:  // ⌘P
            if case .item(let item) = current { state.togglePin(item) }
        case 51 where command:  // ⌘⌫
            if case .item(let item) = current { state.delete(item) }
        default: return false
        }
        return true
    }

    private func makePanel() -> NSPanel {
        let panel = KeyPanel(contentRect: NSRect(x: 0, y: 0, width: 560, height: 420),
                             styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel],
                             backing: .buffered, defer: false)
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.delegate = self
        panel.contentViewController = NSHostingController(rootView: PickerView(
            state: state, model: model,
            entries: { [weak self] in self?.entries ?? [] },
            choose: { [weak self] in self?.choose($0) }))
        panel.setContentSize(NSSize(width: 560, height: 420))
        return panel
    }
}

private struct PickerView: View {
    @ObservedObject var state: AppState  // refresh after pin / delete
    @ObservedObject var model: PickerModel
    let entries: () -> [PickerEntry]
    let choose: (PickerEntry) -> Void
    @FocusState private var focused: Bool

    var body: some View {
        let list = entries()
        VStack(spacing: 0) {
            TextField("Search history and commands", text: $model.query)
                .textFieldStyle(.plain)
                .font(.title2)
                .padding(14)
                .focused($focused)
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(list.enumerated()), id: \.element.id) { index, entry in
                            row(entry)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 6)
                                .background(index == model.selection
                                            ? Color.accentColor.opacity(0.25) : Color.clear)
                                .contentShape(Rectangle())
                                .onTapGesture { choose(entry) }
                                .id(entry.id)
                        }
                    }
                }
                .onChange(of: model.selection) { _, i in
                    if list.indices.contains(i) { proxy.scrollTo(list[i].id) }
                }
            }
            Divider()
            Text("↩ use   ⌘P pin   ⌘⌫ delete   esc close")
                .font(.caption).foregroundStyle(.secondary).padding(6)
        }
        .frame(width: 560, height: 420)
        .onAppear { focused = true }
        .onChange(of: model.session) { _, _ in focused = true }
    }

    @ViewBuilder private func row(_ entry: PickerEntry) -> some View {
        HStack {
            switch entry {
            case .snippet(let s):
                Image(systemName: "terminal")
                Text(s.title).bold().lineLimit(1)
                Text(s.body).foregroundStyle(.secondary).lineLimit(1)
            case .item(let i):
                Image(systemName: i.kind.symbol)
                Text(i.preview).lineLimit(1)
                if i.isPinned { Image(systemName: "pin.fill").font(.caption) }
            }
            Spacer()
        }
    }
}

extension ClipKind {
    var symbol: String {
        switch self {
        case .text: return "doc.text"
        case .command: return "chevron.left.forwardslash.chevron.right"
        case .url: return "link"
        case .file: return "doc"
        case .image: return "photo"
        }
    }
}

extension ClipItem {
    var preview: String {
        String(text.prefix(200)).replacingOccurrences(of: "\n", with: " ⏎ ")
    }
}
