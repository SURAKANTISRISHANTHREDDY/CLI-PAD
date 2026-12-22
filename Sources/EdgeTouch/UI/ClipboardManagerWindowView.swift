import SwiftUI
import AppKit
import UniformTypeIdentifiers
import EdgeTouchCore

enum ManagerSelection: Equatable {
    case historyGroup
    case historyItem(UUID)
    case snippetFolder(UUID)
    case snippet(UUID)
}

final class ClipboardManagerModel: ObservableObject {
    @Published var selection: ManagerSelection? = .historyGroup
}

/// Unified window combining Clipboard History and Snippet Folders in a single Clipy-style layout.
struct ClipboardManagerWindowView: View {
    @ObservedObject var state: AppState
    @ObservedObject var model: ClipboardManagerModel

    @State private var historyExpanded = true
    @State private var pinnedExpanded = true
    @State private var expandedRanges: Set<Int> = [0]
    @State private var expandedFolders: Set<UUID> = []
    @State private var renamingFolderID: UUID?
    @State private var renameDraft = ""
    @State private var statusMessage = ""
    @State private var statusIsError = false
    @State private var confirmClearPresented = false
    @State private var dragPayload: String?
    @State private var dropTargetFolderID: UUID?

    private var sortedFolders: [SnippetFolder] {
        state.snippetFolders.sorted(by: { $0.order < $1.order })
    }

    private var pinnedHistory: [ClipItem] {
        state.history.filter(\.isPinned)
    }

    private var unpinnedHistory: [ClipItem] {
        state.history.filter { !$0.isPinned }
    }

    private var rangeSize: Int {
        max(5, state.config.menuItemsPerFolder)
    }

    private var selectedFolder: SnippetFolder? {
        switch model.selection {
        case .snippetFolder(let id):
            return sortedFolders.first(where: { $0.id == id })
        case .snippet(let sid):
            return sortedFolders.first(where: { $0.snippets.contains(where: { $0.id == sid }) })
        default:
            return nil
        }
    }

    private var selectedSnippet: Snippet? {
        guard case .snippet(let id) = model.selection else { return nil }
        for folder in sortedFolders {
            if let s = folder.snippets.first(where: { $0.id == id }) { return s }
        }
        return nil
    }

    private var selectedHistoryItem: ClipItem? {
        guard case .historyItem(let id) = model.selection else { return nil }
        return state.history.first(where: { $0.id == id })
    }

    private var canAddSnippet: Bool { selectedFolder != nil }
    private var canDelete: Bool {
        switch model.selection {
        case .snippetFolder, .snippet, .historyItem: return true
        default: return false
        }
    }
    private var canToggleEnabled: Bool {
        switch model.selection {
        case .snippetFolder, .snippet: return true
        default: return false
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
            HSplitView {
                outlinePane
                    .frame(minWidth: 240, idealWidth: 270, maxWidth: 360)
                detailPane
                    .frame(minWidth: 420, idealWidth: 510)
            }
            if !statusMessage.isEmpty {
                Divider()
                HStack {
                    Text(statusMessage)
                        .font(.caption)
                        .foregroundStyle(statusIsError ? Color.red : Color.secondary)
                        .lineLimit(1)
                    Spacer()
                    Button {
                        statusMessage = ""
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
            }
        }
        .frame(minWidth: 700, minHeight: 480)
        .onAppear {
            if expandedFolders.isEmpty {
                expandedFolders = Set(sortedFolders.map(\.id))
            }
        }
        .onChange(of: state.snippetFolders.map(\.id)) { _, newIDs in
            let known = Set(newIDs)
            expandedFolders = expandedFolders.intersection(known)
        }
        .alert("Clear unpinned clipboard history?", isPresented: $confirmClearPresented) {
            Button("Cancel", role: .cancel) {}
            Button("Clear History", role: .destructive) {
                state.clearHistory(keepPinned: true)
                model.selection = .historyGroup
            }
        } message: {
            Text("Pinned items will be kept. This cannot be undone.")
        }
    }

    // MARK: Top Toolbar (icon above, small bold label below)

    private var toolbar: some View {
        HStack(spacing: 18) {
            toolbarButton(title: "Add Snippet", symbol: "doc.badge.plus", enabled: canAddSnippet) {
                addSnippet()
            }
            toolbarButton(title: "Add Folder", symbol: "folder.badge.plus", enabled: true) {
                addFolder()
            }
            toolbarButton(title: "Delete", symbol: "minus", enabled: canDelete) {
                deleteSelected()
            }
            toolbarButton(title: "Enable/Disable", symbol: "switch.2", enabled: canToggleEnabled) {
                toggleSelectedEnabled()
            }

            Divider()
                .frame(height: 30)

            toolbarButton(title: "Import", symbol: "square.and.arrow.down", enabled: true) {
                importArchive()
            }
            toolbarButton(title: "Export", symbol: "square.and.arrow.up", enabled: !sortedFolders.isEmpty) {
                exportArchive()
            }

            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color(NSColor.windowBackgroundColor))
    }

    private func toolbarButton(title: String, symbol: String, enabled: Bool,
                               action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: symbol)
                    .font(.system(size: 16, weight: .regular))
                    .frame(height: 20)
                Text(title)
                    .font(.system(size: 10.5, weight: .semibold))
            }
            .foregroundStyle(enabled ? Color.primary : Color.secondary.opacity(0.45))
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }

    // MARK: Left Outline Pane

    private var outlinePane: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
                historyGroupRow

                if historyExpanded {
                    historyChildren
                }

                Divider()
                    .padding(.vertical, 6)
                    .padding(.horizontal, 8)

                if sortedFolders.isEmpty {
                    Text("No snippet folders yet")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                } else {
                    ForEach(Array(sortedFolders.enumerated()), id: \.element.id) { index, folder in
                        folderBlock(folder, index: index, total: sortedFolders.count)
                    }
                }
            }
            .padding(8)
        }
        .background(Color(NSColor.controlBackgroundColor).opacity(0.55))
    }

    private var historyGroupRow: some View {
        let isSelected = model.selection == .historyGroup
        return HStack(spacing: 5) {
            Button {
                withAnimation(.easeOut(duration: 0.12)) { historyExpanded.toggle() }
            } label: {
                Image(systemName: historyExpanded ? "chevron.down" : "chevron.right")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(isSelected ? .white.opacity(0.85) : .secondary)
                    .frame(width: 12)
            }
            .buttonStyle(.plain)

            Image(systemName: "clock.arrow.circlepath")
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(isSelected ? .white : .secondary)

            Text("History")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(isSelected ? .white : .primary)

            Spacer()

            Text("\(state.history.count)")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(isSelected ? Color.white.opacity(0.8) : Color.secondary.opacity(0.75))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(selectionBar(isSelected))
        .contentShape(Rectangle())
        .onTapGesture {
            model.selection = .historyGroup
        }
    }

    @ViewBuilder
    private var historyChildren: some View {
        if state.history.isEmpty {
            Text("Nothing copied yet")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .padding(.leading, 30)
                .padding(.vertical, 3)
        } else {
            if !pinnedHistory.isEmpty {
                rangeDisclosureRow(
                    title: "Pinned",
                    symbol: "pin.fill",
                    count: pinnedHistory.count,
                    isExpanded: pinnedExpanded
                ) {
                    pinnedExpanded.toggle()
                }
                if pinnedExpanded {
                    ForEach(pinnedHistory) { item in
                        historyItemRow(item, number: nil)
                    }
                }
            }

            let ranges = historyRanges()
            ForEach(ranges, id: \.index) { range in
                rangeDisclosureRow(
                    title: range.label,
                    symbol: "folder",
                    count: range.items.count,
                    isExpanded: expandedRanges.contains(range.index)
                ) {
                    if expandedRanges.contains(range.index) {
                        expandedRanges.remove(range.index)
                    } else {
                        expandedRanges.insert(range.index)
                    }
                }
                if expandedRanges.contains(range.index) {
                    ForEach(Array(range.items.enumerated()), id: \.element.id) { offset, item in
                        historyItemRow(item, number: range.start + offset + 1)
                    }
                }
            }
        }
    }

    private func rangeDisclosureRow(title: String, symbol: String, count: Int,
                                    isExpanded: Bool, toggle: @escaping () -> Void) -> some View {
        Button(action: { withAnimation(.easeOut(duration: 0.12)) { toggle() } }) {
            HStack(spacing: 5) {
                Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .frame(width: 12)
                Image(systemName: symbol)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(count)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.tertiary)
            }
            .padding(.leading, 18)
            .padding(.trailing, 8)
            .padding(.vertical, 3)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func historyItemRow(_ item: ClipItem, number: Int?) -> some View {
        let isSelected = model.selection == .historyItem(item.id)
        let prefix = number.map { "\($0). " } ?? ""
        return HStack(spacing: 5) {
            Image(systemName: item.kind.symbol)
                .font(.system(size: 10.5))
                .foregroundStyle(isSelected ? .white.opacity(0.9) : .secondary)
                .frame(width: 13)
            Text(prefix + shortPreview(item.text))
                .font(.system(size: 11.5))
                .foregroundStyle(isSelected ? .white : .primary)
                .lineLimit(1)
            Spacer()
            if item.isPinned {
                Image(systemName: "pin.fill")
                    .font(.system(size: 8.5))
                    .foregroundStyle(isSelected ? .white.opacity(0.85) : .secondary)
            }
        }
        .padding(.leading, 34)
        .padding(.trailing, 8)
        .padding(.vertical, 3.5)
        .background(selectionBar(isSelected))
        .contentShape(Rectangle())
        .onTapGesture {
            model.selection = .historyItem(item.id)
        }
        .onDrag {
            let payload = "history:\(item.id.uuidString)"
            dragPayload = payload
            return NSItemProvider(object: payload as NSString)
        }
        .contextMenu {
            Button("Copy") { state.copyOnly(item) }
            Button("Paste into Previous App") { state.use(item, target: state.apps.lastExternalApp) }
            Button(item.isPinned ? "Unpin" : "Pin") { state.togglePin(item) }
            if !sortedFolders.isEmpty {
                Menu("Save as Snippet in…") {
                    ForEach(sortedFolders) { folder in
                        Button(folder.title) {
                            let created = state.saveAsSnippet(item, in: folder.id)
                            expandedFolders.insert(folder.id)
                            model.selection = .snippet(created.id)
                        }
                    }
                }
            }
            Divider()
            Button("Delete", role: .destructive) {
                if model.selection == .historyItem(item.id) { model.selection = .historyGroup }
                state.delete(item)
            }
        }
    }

    private func folderBlock(_ folder: SnippetFolder, index: Int, total: Int) -> some View {
        let isSelected = model.selection == .snippetFolder(folder.id)
        let isExpanded = expandedFolders.contains(folder.id)
        let isDropTarget = dropTargetFolderID == folder.id

        return VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 5) {
                Button {
                    withAnimation(.easeOut(duration: 0.12)) {
                        if isExpanded { expandedFolders.remove(folder.id) } else { expandedFolders.insert(folder.id) }
                    }
                } label: {
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(isSelected ? .white.opacity(0.85) : .secondary)
                        .frame(width: 12)
                }
                .buttonStyle(.plain)

                Image(systemName: folder.isEnabled ? "folder.fill" : "folder")
                    .font(.system(size: 12.5))
                    .foregroundStyle(isSelected ? .white : (folder.isEnabled ? Color.primary.opacity(0.75) : Color.secondary))

                if renamingFolderID == folder.id {
                    TextField("Folder name", text: $renameDraft, onCommit: {
                        state.renameFolder(folder.id, to: renameDraft)
                        renamingFolderID = nil
                    })
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12))
                } else {
                    Text(folder.title)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(isSelected ? .white : .primary)
                        .lineLimit(1)
                        .onTapGesture(count: 2) {
                            renamingFolderID = folder.id
                            renameDraft = folder.title
                        }
                }

                Spacer()

                if let sc = folder.customShortcut {
                    Text(sc.display)
                        .font(.system(size: 9.5, weight: .medium))
                        .strikethrough(!folder.isEnabled)
                        .foregroundStyle(isSelected ? .white.opacity(0.85) : .secondary)
                        .help(folder.isEnabled ? "Folder shortcut" : "Inactive because folder is disabled")
                }
                Text("\(folder.snippets.count)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(isSelected ? Color.white.opacity(0.8) : Color.secondary.opacity(0.75))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .opacity(folder.isEnabled || isSelected ? 1 : 0.45)
            .background(
                ZStack {
                    selectionBar(isSelected)
                    if isDropTarget && !isSelected {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(Color.accentColor, lineWidth: 1.5)
                    }
                }
            )
            .contentShape(Rectangle())
            .onTapGesture {
                model.selection = .snippetFolder(folder.id)
            }
            .onDrag {
                let payload = "folder:\(folder.id.uuidString)"
                dragPayload = payload
                return NSItemProvider(object: payload as NSString)
            }
            .onDrop(of: [UTType.text], isTargeted: Binding(
                get: { dropTargetFolderID == folder.id },
                set: { targeted in
                    if targeted { dropTargetFolderID = folder.id }
                    else if dropTargetFolderID == folder.id { dropTargetFolderID = nil }
                }
            )) { providers in
                handleDrop(providers, ontoFolder: folder.id, folderIndex: index, snippetIndex: nil)
            }
            .contextMenu {
                Button("Add Snippet") {
                    model.selection = .snippetFolder(folder.id)
                    addSnippet()
                }
                Button("Rename…") {
                    renamingFolderID = folder.id
                    renameDraft = folder.title
                }
                Button(folder.isEnabled ? "Disable" : "Enable") {
                    state.setFolderEnabled(folder.id, !folder.isEnabled)
                }
                if index > 0 {
                    Button("Move Up") { state.moveFolder(id: folder.id, toIndex: index - 1) }
                }
                if index < total - 1 {
                    Button("Move Down") { state.moveFolder(id: folder.id, toIndex: index + 1) }
                }
                Divider()
                Button("Delete Folder", role: .destructive) {
                    deleteFolder(folder)
                }
            }

            if isExpanded {
                ForEach(Array(folder.snippets.enumerated()), id: \.element.id) { sIndex, snippet in
                    snippetRow(snippet, in: folder, index: sIndex)
                }
            }
        }
    }

    private func snippetRow(_ snippet: Snippet, in folder: SnippetFolder, index: Int) -> some View {
        let isSelected = model.selection == .snippet(snippet.id)
        let dimmed = !folder.isEnabled || !snippet.isEnabled
        return HStack(spacing: 5) {
            Image(systemName: "doc.text")
                .font(.system(size: 11))
                .foregroundStyle(isSelected ? .white.opacity(0.9) : .secondary)
            Text(snippet.title.isEmpty ? "Untitled" : snippet.title)
                .font(.system(size: 12))
                .foregroundStyle(isSelected ? .white : .primary)
                .lineLimit(1)
            Spacer()
            if snippet.isPinned {
                Image(systemName: "pin.fill")
                    .font(.system(size: 8.5))
                    .foregroundStyle(isSelected ? .white.opacity(0.85) : .secondary)
            }
            if let sc = snippet.customShortcut {
                Text(sc.display)
                    .font(.system(size: 9.5))
                    .foregroundStyle(isSelected ? .white.opacity(0.85) : .secondary)
            }
        }
        .padding(.leading, 28)
        .padding(.trailing, 8)
        .padding(.vertical, 3.5)
        .opacity(dimmed && !isSelected ? 0.45 : 1)
        .background(selectionBar(isSelected))
        .contentShape(Rectangle())
        .onTapGesture {
            model.selection = .snippet(snippet.id)
        }
        .onDrag {
            let payload = "snippet:\(snippet.id.uuidString)"
            dragPayload = payload
            return NSItemProvider(object: payload as NSString)
        }
        .onDrop(of: [UTType.text], isTargeted: nil) { providers in
            handleDrop(providers, ontoFolder: folder.id, folderIndex: nil, snippetIndex: index)
        }
        .contextMenu {
            Button(snippet.isEnabled ? "Disable" : "Enable") {
                state.setSnippetEnabled(snippet.id, !snippet.isEnabled)
            }
            if index > 0 {
                Button("Move Up") { state.moveSnippet(id: snippet.id, toFolder: folder.id, at: index - 1) }
            }
            if index < folder.snippets.count - 1 {
                Button("Move Down") { state.moveSnippet(id: snippet.id, toFolder: folder.id, at: index + 1) }
            }
            Divider()
            Button("Delete", role: .destructive) {
                if model.selection == .snippet(snippet.id) {
                    model.selection = .snippetFolder(folder.id)
                }
                state.delete(snippet)
            }
        }
    }

    private func selectionBar(_ selected: Bool) -> some View {
        RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(selected ? Color.accentColor : Color.clear)
    }

    // MARK: Right Detail Pane

    @ViewBuilder
    private var detailPane: some View {
        switch model.selection {
        case .historyGroup:
            historyGroupDetail
        case .historyItem(let id):
            if let item = state.history.first(where: { $0.id == id }) {
                historyItemDetail(item)
                    .id(item.id)
            } else {
                emptyDetail
            }
        case .snippetFolder(let id):
            if let folder = sortedFolders.first(where: { $0.id == id }) {
                FolderDetailPane(
                    folder: folder,
                    permissions: state.permissions,
                    shortcutStatus: state.hotkeyStatuses["folder:\(folder.id.uuidString)"],
                    onRename: { state.renameFolder(folder.id, to: $0) },
                    onSetEnabled: { state.setFolderEnabled(folder.id, $0) },
                    onSetShortcut: { state.setFolderShortcut(folder.id, $0) },
                    onAddSnippet: { addSnippet() }
                )
                .id(folder.id)
            } else {
                emptyDetail
            }
        case .snippet:
            if let snippet = selectedSnippet {
                SnippetDetailPane(
                    snippet: snippet,
                    folders: sortedFolders,
                    shortcutStatus: state.hotkeyStatuses["snippet:\(snippet.id.uuidString)"],
                    onSave: { updated, folderID in
                        state.save(updated, in: folderID)
                        expandedFolders.insert(folderID)
                    },
                    onDelete: {
                        let parentID = snippet.folderID
                        state.delete(snippet)
                        model.selection = parentID.map(ManagerSelection.snippetFolder)
                    }
                )
                .id(snippet.id)
            } else {
                emptyDetail
            }
        case nil:
            emptyDetail
        }
    }

    private var emptyDetail: some View {
        VStack(spacing: 8) {
            Image(systemName: "sidebar.left")
                .font(.system(size: 28))
                .foregroundStyle(.tertiary)
            Text("Select an item on the left")
                .font(.headline)
                .foregroundStyle(.secondary)
            Text("Choose History, a snippet folder, or a snippet to view and edit.")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var historyGroupDetail: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: 22))
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Clipboard History")
                        .font(.title3.bold())
                    Text("\(state.history.count) item\(state.history.count == 1 ? "" : "s") · \(pinnedHistory.count) pinned")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }

            Divider()

            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
                GridRow {
                    Text("Unpinned items").foregroundStyle(.secondary)
                    Text("\(unpinnedHistory.count)").monospacedDigit()
                }
                GridRow {
                    Text("History limit").foregroundStyle(.secondary)
                    Text("\(state.config.maxItems) items").monospacedDigit()
                }
                GridRow {
                    Text("Retention").foregroundStyle(.secondary)
                    Text(state.config.retentionDays == 0 ? "Keep forever" : "\(state.config.retentionDays) days")
                }
                GridRow {
                    Text("Recording").foregroundStyle(.secondary)
                    Text(state.config.recordingEnabled ? "Active" : "Paused")
                }
            }
            .font(.callout)

            Text("Tip: drag any history item from the left pane onto a snippet folder to save it as a snippet.")
                .font(.caption)
                .foregroundStyle(.secondary)

            Spacer()

            HStack {
                Toggle("Pause recording", isOn: Binding(
                    get: { !state.config.recordingEnabled },
                    set: { state.config.recordingEnabled = !$0 }
                ))
                Spacer()
                Button("Clear History", role: .destructive) {
                    if state.config.confirmClearHistory {
                        confirmClearPresented = true
                    } else {
                        state.clearHistory(keepPinned: true)
                    }
                }
                .disabled(unpinnedHistory.isEmpty)
            }
        }
        .padding(22)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func historyItemDetail(_ item: ClipItem) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: item.kind.symbol)
                    .font(.system(size: 16))
                    .foregroundStyle(.secondary)
                Text(item.kind.rawValue.capitalized)
                    .font(.headline)
                if item.isPinned {
                    Image(systemName: "pin.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(item.date.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if let source = item.sourceApp, !source.isEmpty {
                Text("Source: \(source)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            // Content preview
            if item.kind == .image, let file = item.imageFile,
               let img = NSImage(contentsOf: state.imagesDirectory.appendingPathComponent(file)) {
                ScrollView([.vertical, .horizontal]) {
                    Image(nsImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: 460, maxHeight: 300)
                        .cornerRadius(6)
                        .padding(8)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color(NSColor.textBackgroundColor))
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 1)
                        )
                )
            } else {
                ScrollView {
                    Text(item.text)
                        .font(.system(size: 12.5, design: item.kind == .command ? .monospaced : .default))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color(NSColor.textBackgroundColor))
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 1)
                        )
                )
            }

            // Action bar
            HStack(spacing: 8) {
                Button("Copy") { state.copyOnly(item) }
                Button("Paste") { state.use(item, target: state.apps.lastExternalApp) }
                    .buttonStyle(.borderedProminent)
                Button(item.isPinned ? "Unpin" : "Pin") { state.togglePin(item) }

                if sortedFolders.isEmpty {
                    Button("Save as Snippet…") {
                        let created = state.saveAsSnippet(item)
                        if let fid = created.folderID { expandedFolders.insert(fid) }
                        model.selection = .snippet(created.id)
                    }
                } else {
                    Menu("Save as Snippet…") {
                        ForEach(sortedFolders) { folder in
                            Button(folder.title) {
                                let created = state.saveAsSnippet(item, in: folder.id)
                                expandedFolders.insert(folder.id)
                                model.selection = .snippet(created.id)
                            }
                        }
                    }
                    .fixedSize()
                }

                Spacer()

                Button("Delete", role: .destructive) {
                    state.delete(item)
                    model.selection = .historyGroup
                }
            }
        }
        .padding(18)
    }

    // MARK: Actions

    private func historyRanges() -> [(index: Int, start: Int, label: String, items: [ClipItem])] {
        let items = unpinnedHistory
        let size = rangeSize
        var out: [(index: Int, start: Int, label: String, items: [ClipItem])] = []
        var idx = 0
        var start = 0
        while start < items.count {
            let end = min(start + size, items.count)
            out.append((idx, start, "\(start + 1) - \(end)", Array(items[start..<end])))
            start = end
            idx += 1
        }
        return out
    }

    private func shortPreview(_ text: String) -> String {
        let collapsed = text
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if collapsed.isEmpty { return "(empty)" }
        let limit = max(16, state.config.menuTitleLength)
        return collapsed.count <= limit ? collapsed : String(collapsed.prefix(limit)) + "…"
    }

    private func addFolder() {
        let created = state.addFolder(title: "New Folder")
        expandedFolders.insert(created.id)
        model.selection = .snippetFolder(created.id)
        renamingFolderID = created.id
        renameDraft = created.title
    }

    private func addSnippet() {
        guard let folder = selectedFolder else { return }
        let created = Snippet(folderID: folder.id, title: "New Snippet", body: "")
        state.save(created, in: folder.id)
        expandedFolders.insert(folder.id)
        model.selection = .snippet(created.id)
    }

    private func deleteFolder(_ folder: SnippetFolder) {
        state.deleteFolder(folder.id)
        if case .snippetFolder(let id) = model.selection, id == folder.id {
            model.selection = sortedFolders.first.map { .snippetFolder($0.id) } ?? .historyGroup
        } else if case .snippet(let sid) = model.selection,
                  folder.snippets.contains(where: { $0.id == sid }) {
            model.selection = sortedFolders.first.map { .snippetFolder($0.id) } ?? .historyGroup
        }
    }

    private func deleteSelected() {
        switch model.selection {
        case .snippetFolder(let id):
            if let folder = sortedFolders.first(where: { $0.id == id }) {
                deleteFolder(folder)
            }
        case .snippet:
            if let s = selectedSnippet {
                let fid = s.folderID
                state.delete(s)
                model.selection = fid.map(ManagerSelection.snippetFolder)
            }
        case .historyItem(let id):
            if let item = state.history.first(where: { $0.id == id }) {
                state.delete(item)
                model.selection = .historyGroup
            }
        default:
            break
        }
    }

    private func toggleSelectedEnabled() {
        switch model.selection {
        case .snippetFolder(let id):
            if let folder = sortedFolders.first(where: { $0.id == id }) {
                state.setFolderEnabled(id, !folder.isEnabled)
            }
        case .snippet(let id):
            if let snippet = selectedSnippet {
                state.setSnippetEnabled(id, !snippet.isEnabled)
            }
        default:
            break
        }
    }

    private func handleDrop(_ providers: [NSItemProvider],
                            ontoFolder folderID: UUID,
                            folderIndex: Int?,
                            snippetIndex: Int?) -> Bool {
        func apply(_ payload: String) {
            if payload.hasPrefix("history:"),
               let id = UUID(uuidString: String(payload.dropFirst("history:".count))),
               let item = state.history.first(where: { $0.id == id }) {
                let created = state.saveAsSnippet(item, in: folderID)
                expandedFolders.insert(folderID)
                model.selection = .snippet(created.id)
                setStatus("Saved history item as snippet.", error: false)
            } else if payload.hasPrefix("snippet:"),
                      let id = UUID(uuidString: String(payload.dropFirst("snippet:".count))) {
                state.moveSnippet(id: id, toFolder: folderID, at: snippetIndex)
                expandedFolders.insert(folderID)
            } else if payload.hasPrefix("folder:"),
                      let id = UUID(uuidString: String(payload.dropFirst("folder:".count))),
                      let destIndex = folderIndex {
                state.moveFolder(id: id, toIndex: destIndex)
            }
        }

        if let payload = dragPayload {
            dragPayload = nil
            apply(payload)
            return true
        }
        guard let provider = providers.first else { return false }
        provider.loadObject(ofClass: NSString.self) { object, _ in
            guard let str = object as? String else { return }
            DispatchQueue.main.async { apply(str) }
        }
        return true
    }

    private func importArchive() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.xml, .json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.title = "Import Snippets (Clipy XML or EdgeTouch JSON)"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let report = try state.importSnippets(from: url)
            expandedFolders = Set(state.snippetFolders.map(\.id))
            setStatus(report.summary, error: false)
        } catch {
            setStatus(error.localizedDescription, error: true)
        }
    }

    private func exportArchive() {
        let panel = NSSavePanel()
        panel.title = "Export Snippets"
        panel.allowedContentTypes = [.xml]
        panel.nameFieldStringValue = "snippets.xml"

        let container = NSView(frame: NSRect(x: 0, y: 0, width: 420, height: 64))
        let formatLabel = NSTextField(labelWithString: "Format:")
        formatLabel.font = .systemFont(ofSize: 12, weight: .medium)
        formatLabel.frame = NSRect(x: 16, y: 34, width: 54, height: 20)

        let popup = NSPopUpButton(frame: NSRect(x: 72, y: 31, width: 170, height: 24), pullsDown: false)
        popup.addItems(withTitles: ["Clipy XML", "EdgeTouch JSON"])
        popup.selectItem(at: 0)

        let noteLabel = NSTextField(wrappingLabelWithString:
            "Clipy XML cannot hold shortcuts or enabled flags. Choose EdgeTouch JSON to keep them.")
        noteLabel.font = .systemFont(ofSize: 11)
        noteLabel.textColor = .secondaryLabelColor
        noteLabel.frame = NSRect(x: 16, y: 4, width: 392, height: 24)

        let delegate = ExportFormatAccessoryDelegate(panel: panel, popup: popup, noteLabel: noteLabel)
        popup.target = delegate
        popup.action = #selector(ExportFormatAccessoryDelegate.formatChanged)
        // Retain delegate for the duration of the modal panel.
        objc_setAssociatedObject(panel, "ExportFormatDelegate", delegate, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)

        container.addSubview(formatLabel)
        container.addSubview(popup)
        container.addSubview(noteLabel)
        panel.accessoryView = container

        guard panel.runModal() == .OK, let url = panel.url else { return }
        let isXML = popup.indexOfSelectedItem == 0
        do {
            if isXML {
                try state.exportClipyXML(to: url)
                setStatus("Exported Clipy XML to \(url.lastPathComponent).", error: false)
            } else {
                try state.exportSnippetsJSON(to: url)
                setStatus("Exported EdgeTouch JSON to \(url.lastPathComponent).", error: false)
            }
        } catch {
            setStatus(error.localizedDescription, error: true)
        }
    }

    private func setStatus(_ message: String, error: Bool) {
        statusMessage = message
        statusIsError = error
    }
}

private final class ExportFormatAccessoryDelegate: NSObject {
    weak var panel: NSSavePanel?
    weak var popup: NSPopUpButton?
    weak var noteLabel: NSTextField?

    init(panel: NSSavePanel, popup: NSPopUpButton, noteLabel: NSTextField) {
        self.panel = panel
        self.popup = popup
        self.noteLabel = noteLabel
    }

    @objc func formatChanged() {
        guard let panel, let popup, let noteLabel else { return }
        let isXML = popup.indexOfSelectedItem == 0
        panel.allowedContentTypes = [isXML ? .xml : .json]
        let base = URL(fileURLWithPath: panel.nameFieldStringValue)
            .deletingPathExtension().lastPathComponent
        let safeBase = base.isEmpty ? "snippets" : base
        panel.nameFieldStringValue = safeBase + (isXML ? ".xml" : ".json")
        noteLabel.stringValue = isXML
            ? "Clipy XML cannot hold shortcuts or enabled flags. Choose EdgeTouch JSON to keep them."
            : "EdgeTouch JSON keeps shortcuts, enabled flags, tags, and pinned states."
    }
}

private struct FolderDetailPane: View {
    @State private var name: String
    @ObservedObject var permissions: PermissionsManager
    private let folder: SnippetFolder
    private let shortcutStatus: String?
    private let onRename: (String) -> Void
    private let onSetEnabled: (Bool) -> Void
    private let onSetShortcut: (HotkeySpec?) -> Void
    private let onAddSnippet: () -> Void

    init(folder: SnippetFolder,
         permissions: PermissionsManager,
         shortcutStatus: String?,
         onRename: @escaping (String) -> Void,
         onSetEnabled: @escaping (Bool) -> Void,
         onSetShortcut: @escaping (HotkeySpec?) -> Void,
         onAddSnippet: @escaping () -> Void) {
        self.folder = folder
        self.permissions = permissions
        self.shortcutStatus = shortcutStatus
        self.onRename = onRename
        self.onSetEnabled = onSetEnabled
        self.onSetShortcut = onSetShortcut
        self.onAddSnippet = onAddSnippet
        _name = State(initialValue: folder.title)
    }

    private var needsAccessibilityForShortcut: Bool {
        guard let sc = folder.customShortcut else { return false }
        let hasCmdOrCtrl = (sc.modifiers & (HotkeySpec.command | HotkeySpec.control)) != 0
        return folder.isEnabled && !hasCmdOrCtrl && !permissions.accessibility
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 10) {
                Image(systemName: folder.isEnabled ? "folder.fill" : "folder")
                    .font(.system(size: 24))
                    .foregroundStyle(folder.isEnabled ? Color.primary.opacity(0.75) : Color.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(folder.title)
                        .font(.title3.bold())
                    Text("\(folder.snippets.count) snippet\(folder.snippets.count == 1 ? "" : "s")")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Divider()

            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 12) {
                GridRow {
                    Text("Folder Name")
                        .foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        TextField("Folder name", text: $name, onCommit: { onRename(name) })
                            .textFieldStyle(.roundedBorder)
                            .frame(maxWidth: 260)
                        Button("Save") { onRename(name) }
                            .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || name == folder.title)
                    }
                }
                GridRow {
                    Text("Shortcut")
                        .foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 6) {
                        ShortcutFieldWithClear(spec: Binding(
                            get: { folder.customShortcut },
                            set: { onSetShortcut($0) }
                        ))
                        if !folder.isEnabled && folder.customShortcut != nil {
                            HStack(spacing: 8) {
                                Label("Folder is disabled, so this shortcut is inactive",
                                      systemImage: "exclamationmark.triangle.fill")
                                    .font(.caption)
                                    .foregroundStyle(.orange)
                                Button("Enable") { onSetEnabled(true) }
                                    .controlSize(.small)
                            }
                        } else if needsAccessibilityForShortcut {
                            HStack(spacing: 8) {
                                Label("Option/Shift-only shortcuts need Accessibility permission",
                                      systemImage: "lock.shield")
                                    .font(.caption)
                                    .foregroundStyle(.orange)
                                Button("Grant Accessibility") { permissions.requestAccessibility() }
                                    .controlSize(.small)
                            }
                        } else if folder.customShortcut != nil, let status = shortcutStatus {
                            Text(status)
                                .font(.caption)
                                .foregroundStyle(status == "Active" ? Color.secondary : Color.orange)
                        }
                    }
                }
                GridRow {
                    Text("Status")
                        .foregroundStyle(.secondary)
                    Toggle("Enabled in menu", isOn: Binding(
                        get: { folder.isEnabled },
                        set: { onSetEnabled($0) }
                    ))
                }
            }

            Spacer()

            HStack {
                Spacer()
                Button("Add Snippet", action: onAddSnippet)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(22)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct SnippetDetailPane: View {
    @State private var title: String
    @State private var bodyText: String
    @State private var tagsText: String
    @State private var isPinned: Bool
    @State private var isEnabled: Bool
    @State private var shortcut: HotkeySpec?
    @State private var folderID: UUID

    private let snippetID: UUID
    private let folders: [SnippetFolder]
    private let shortcutStatus: String?
    private let onSave: (Snippet, UUID) -> Void
    private let onDelete: () -> Void

    init(snippet: Snippet,
         folders: [SnippetFolder],
         shortcutStatus: String?,
         onSave: @escaping (Snippet, UUID) -> Void,
         onDelete: @escaping () -> Void) {
        self.snippetID = snippet.id
        self.folders = folders
        self.shortcutStatus = shortcutStatus
        self.onSave = onSave
        self.onDelete = onDelete
        _title = State(initialValue: snippet.title)
        _bodyText = State(initialValue: snippet.body)
        _tagsText = State(initialValue: snippet.tags.joined(separator: ", "))
        _isPinned = State(initialValue: snippet.isPinned)
        _isEnabled = State(initialValue: snippet.isEnabled)
        _shortcut = State(initialValue: snippet.customShortcut)
        _folderID = State(initialValue: snippet.folderID ?? folders.first?.id ?? UUID())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                TextField("Snippet Title", text: $title)
                    .textFieldStyle(.roundedBorder)
                    .font(.headline)

                Picker("Folder", selection: $folderID) {
                    ForEach(folders) { folder in
                        Text(folder.title).tag(folder.id)
                    }
                }
                .labelsHidden()
                .frame(width: 145)
            }

            TextEditor(text: $bodyText)
                .font(.system(size: 12.5, design: .monospaced))
                .padding(4)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color(NSColor.textBackgroundColor))
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 1)
                        )
                )

            HStack(spacing: 5) {
                Text("Placeholders:")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                ForEach(["{{date}}", "{{time}}", "{{datetime}}", "{{clipboard}}", "{{cursor}}"], id: \.self) { token in
                    Button(token) { bodyText += token }
                        .font(.system(size: 10.5, design: .monospaced))
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                }
                Spacer()
            }

            HStack(spacing: 12) {
                TextField("Tags (comma separated)", text: $tagsText)
                    .textFieldStyle(.roundedBorder)
                    .font(.callout)
                Toggle("Pinned", isOn: $isPinned)
                Toggle("Enabled", isOn: $isEnabled)
            }

            HStack {
                Text("Shortcut:")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                ShortcutFieldWithClear(spec: $shortcut)
                if shortcut != nil, let status = shortcutStatus {
                    Text(status)
                        .font(.caption)
                        .foregroundStyle(status == "Active" ? Color.secondary : Color.orange)
                }
                Spacer()
                Button("Delete", role: .destructive, action: onDelete)
                Button("Save Changes") {
                    let tags = tagsText.split(separator: ",")
                        .map { $0.trimmingCharacters(in: .whitespaces) }
                        .filter { !$0.isEmpty }
                    let updated = Snippet(
                        id: snippetID,
                        folderID: folderID,
                        title: title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Untitled" : title,
                        body: bodyText,
                        tags: tags,
                        isPinned: isPinned,
                        isEnabled: isEnabled,
                        customShortcut: shortcut
                    )
                    onSave(updated, folderID)
                }
                .keyboardShortcut("s", modifiers: [.command])
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(16)
    }
}

private struct ShortcutFieldWithClear: View {
    @Binding var spec: HotkeySpec?

    var body: some View {
        HStack(spacing: 5) {
            ShortcutRecorder(spec: $spec)
            if spec != nil {
                Button {
                    spec = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                        .font(.system(size: 13))
                }
                .buttonStyle(.plain)
                .help("Clear shortcut")
            }
        }
    }
}
