import Foundation

public struct Snippet: Codable, Identifiable, Equatable, Sendable {
    public var id = UUID()
    public var folderID: UUID?
    public var title: String
    public var body: String
    public var tags: [String]
    public var isPinned: Bool
    public var isEnabled: Bool
    public var customShortcut: HotkeySpec?

    public init(id: UUID = UUID(), folderID: UUID? = nil, title: String, body: String,
                tags: [String] = [], isPinned: Bool = false, isEnabled: Bool = true,
                customShortcut: HotkeySpec? = nil) {
        self.id = id
        self.folderID = folderID
        self.title = title
        self.body = body
        self.tags = tags
        self.isPinned = isPinned
        self.isEnabled = isEnabled
        self.customShortcut = customShortcut
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        folderID = try c.decodeIfPresent(UUID.self, forKey: .folderID)
        title = try c.decode(String.self, forKey: .title)
        body = try c.decode(String.self, forKey: .body)
        tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
        isPinned = try c.decodeIfPresent(Bool.self, forKey: .isPinned) ?? false
        isEnabled = try c.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
        customShortcut = try c.decodeIfPresent(HotkeySpec.self, forKey: .customShortcut)
    }
}

public struct SnippetFolder: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var title: String
    public var order: Int
    public var isEnabled: Bool
    public var customShortcut: HotkeySpec?
    public var snippets: [Snippet]

    public init(id: UUID = UUID(), title: String, order: Int = 0,
                isEnabled: Bool = true, customShortcut: HotkeySpec? = nil,
                snippets: [Snippet] = []) {
        self.id = id
        self.title = title
        self.order = order
        self.isEnabled = isEnabled
        self.customShortcut = customShortcut
        self.snippets = snippets.map {
            var copy = $0
            copy.folderID = id
            return copy
        }
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let decodedID = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        id = decodedID
        title = try c.decode(String.self, forKey: .title)
        order = try c.decodeIfPresent(Int.self, forKey: .order) ?? 0
        isEnabled = try c.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
        customShortcut = try c.decodeIfPresent(HotkeySpec.self, forKey: .customShortcut)
        let rawSnippets = try c.decode([Snippet].self, forKey: .snippets)
        snippets = rawSnippets.map {
            var copy = $0
            copy.folderID = decodedID
            return copy
        }
    }
}

public struct SnippetImportReport: Equatable, Sendable {
    public var foldersInFile: Int
    public var foldersAdded: Int
    public var snippetsAdded: Int
    public var snippetsSkipped: Int

    public init(foldersInFile: Int, foldersAdded: Int, snippetsAdded: Int, snippetsSkipped: Int) {
        self.foldersInFile = foldersInFile
        self.foldersAdded = foldersAdded
        self.snippetsAdded = snippetsAdded
        self.snippetsSkipped = snippetsSkipped
    }

    public var summary: String {
        let sLabel = snippetsAdded == 1 ? "snippet" : "snippets"
        let fLabel = foldersInFile == 1 ? "folder" : "folders"
        return "Imported \(snippetsAdded) \(sLabel) in \(foldersInFile) \(fLabel) (\(snippetsSkipped) skipped)"
    }
}

public enum SnippetImportFormat: String, CaseIterable, Sendable {
    case clipyXML
    case edgeTouchJSON
}

public struct EdgeTouchSnippetArchive: Codable, Equatable, Sendable {
    public var format: String
    public var version: Int
    public var folders: [SnippetFolder]

    public init(folders: [SnippetFolder]) {
        self.format = "edgetouch.snippets"
        self.version = 1
        self.folders = folders.sorted(by: { $0.order < $1.order })
    }
}

public struct ExpandedSnippet: Equatable, Sendable {
    public var text: String
    /// Characters after `{{cursor}}`; nil when the snippet has none.
    public var charactersAfterCursor: Int?
}

public enum Placeholders {
    /// Single pass, so placeholder-like text inside the clipboard is never expanded.
    public static func expand(_ body: String, clipboard: String,
                              now: Date = Date(), timeZone: TimeZone = .current) -> ExpandedSnippet {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        func format(_ pattern: String) -> String {
            formatter.dateFormat = pattern
            return formatter.string(from: now)
        }

        var out = ""
        var cursor: Int?
        var rest = Substring(body)
        while let open = rest.range(of: "{{") {
            out += rest[..<open.lowerBound]
            let tail = rest[open.upperBound...]
            guard let close = tail.range(of: "}}") else {
                rest = rest[open.lowerBound...]
                break
            }
            switch String(tail[..<close.lowerBound]) {
            case "date": out += format("yyyy-MM-dd")
            case "time": out += format("HH:mm")
            case "datetime": out += format("yyyy-MM-dd HH:mm")
            case "clipboard": out += clipboard
            case "cursor": if cursor == nil { cursor = out.count }
            default:  // unknown: keep the braces and rescan what follows
                out += "{{"
                rest = tail
                continue
            }
            rest = tail[close.upperBound...]
        }
        out += rest
        return ExpandedSnippet(text: out, charactersAfterCursor: cursor.map { out.count - $0 })
    }
}

public final class SnippetCommandStore {
    public private(set) var folders: [SnippetFolder]
    private let file: URL

    public var snippets: [Snippet] {
        folders.sorted(by: { $0.order < $1.order }).flatMap(\.snippets)
    }

    public init(directory: URL) {
        file = directory.appendingPathComponent("snippets.json")
        if let data = try? Data(contentsOf: file) {
            if let decoded = try? JSONDecoder().decode([SnippetFolder].self, from: data) {
                folders = decoded.sorted(by: { $0.order < $1.order })
                normalizeOrders()
                return
            }
            if let legacy = try? JSONDecoder().decode([Snippet].self, from: data) {
                if legacy.isEmpty {
                    folders = []
                } else {
                    folders = [SnippetFolder(title: "Unfiled", order: 0, isEnabled: true, snippets: legacy)]
                }
                save()
                return
            }
            // Neither schema decoded: preserve a backup via JSONFile.load semantics.
            let backup = file.appendingPathExtension("bak")
            try? FileManager.default.removeItem(at: backup)
            try? FileManager.default.copyItem(at: file, to: backup)
        }
        folders = []
    }

    public func save() {
        normalizeOrders()
        JSONFile.save(folders, to: file)
    }

    private func normalizeOrders() {
        for i in folders.indices {
            folders[i].order = i
            let fid = folders[i].id
            for j in folders[i].snippets.indices {
                folders[i].snippets[j].folderID = fid
            }
        }
    }

    public func folder(for snippetID: UUID) -> SnippetFolder? {
        folders.first(where: { $0.snippets.contains(where: { $0.id == snippetID }) })
    }

    @discardableResult
    public func addFolder(title: String) -> SnippetFolder {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let folder = SnippetFolder(title: trimmed.isEmpty ? "New Folder" : trimmed,
                                   order: folders.count, isEnabled: true)
        folders.append(folder)
        save()
        return folder
    }

    public func renameFolder(_ id: UUID, to title: String) {
        guard let i = folders.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            folders[i].title = trimmed
            save()
        }
    }

    public func setFolderEnabled(_ id: UUID, _ enabled: Bool) {
        guard let i = folders.firstIndex(where: { $0.id == id }) else { return }
        folders[i].isEnabled = enabled
        save()
    }

    public func setFolderShortcut(_ id: UUID, _ shortcut: HotkeySpec?) {
        guard let i = folders.firstIndex(where: { $0.id == id }) else { return }
        folders[i].customShortcut = shortcut
        save()
    }

    public func setSnippetEnabled(_ id: UUID, _ enabled: Bool) {
        for fi in folders.indices {
            if let si = folders[fi].snippets.firstIndex(where: { $0.id == id }) {
                folders[fi].snippets[si].isEnabled = enabled
                save()
                return
            }
        }
    }

    public func deleteFolder(_ id: UUID) {
        folders.removeAll { $0.id == id }
        save()
    }

    public func moveFolder(id: UUID, toIndex destination: Int) {
        guard let source = folders.firstIndex(where: { $0.id == id }) else { return }
        let folder = folders.remove(at: source)
        let clamped = min(max(destination, 0), folders.count)
        folders.insert(folder, at: clamped)
        save()
    }

    public func upsert(_ snippet: Snippet, in targetFolderID: UUID? = nil) {
        // Check if snippet already exists in any folder.
        for fi in folders.indices {
            if let si = folders[fi].snippets.firstIndex(where: { $0.id == snippet.id }) {
                if let targetFolderID, targetFolderID != folders[fi].id,
                   let dest = folders.firstIndex(where: { $0.id == targetFolderID }) {
                    var moved = snippet
                    moved.folderID = targetFolderID
                    folders[fi].snippets.remove(at: si)
                    folders[dest].snippets.append(moved)
                } else {
                    var updated = snippet
                    updated.folderID = folders[fi].id
                    folders[fi].snippets[si] = updated
                }
                save()
                return
            }
        }
        // New snippet.
        let desiredID = targetFolderID ?? snippet.folderID
        let destIndex: Int
        if let desiredID, let found = folders.firstIndex(where: { $0.id == desiredID }) {
            destIndex = found
        } else if let unfiled = folders.firstIndex(where: { $0.title == "Unfiled" }) {
            destIndex = unfiled
        } else if !folders.isEmpty {
            destIndex = 0
        } else {
            let unfiled = SnippetFolder(title: "Unfiled", order: 0, isEnabled: true)
            folders.append(unfiled)
            destIndex = 0
        }
        var inserted = snippet
        inserted.folderID = folders[destIndex].id
        folders[destIndex].snippets.append(inserted)
        save()
    }

    public func moveSnippet(id: UUID, toFolder targetFolderID: UUID, at destination: Int? = nil) {
        guard let destIndex = folders.firstIndex(where: { $0.id == targetFolderID }) else { return }
        for fi in folders.indices {
            if let si = folders[fi].snippets.firstIndex(where: { $0.id == id }) {
                var snippet = folders[fi].snippets.remove(at: si)
                snippet.folderID = targetFolderID
                let listCount = folders[destIndex].snippets.count
                let insertAt = destination.map { min(max($0, 0), listCount) } ?? listCount
                folders[destIndex].snippets.insert(snippet, at: insertAt)
                save()
                return
            }
        }
    }

    public func delete(_ id: UUID) {
        var changed = false
        for i in folders.indices {
            let before = folders[i].snippets.count
            folders[i].snippets.removeAll { $0.id == id }
            if folders[i].snippets.count != before { changed = true }
        }
        if changed { save() }
    }

    public func exportArchiveData() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(EdgeTouchSnippetArchive(folders: folders))
    }

    public func exportClipyXMLData() -> Data {
        ClipyXMLCodec.encode(folders)
    }

    /// Auto-detects Clipy XML vs EdgeTouch JSON by extension and leading content.
    public func importAuto(data: Data, fileExtension: String? = nil) throws -> SnippetImportReport {
        let ext = fileExtension?.lowercased() ?? ""
        let trimmedPrefix = String(decoding: data.prefix(256), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if ext == "xml" || trimmedPrefix.hasPrefix("<") {
            let parsed = try ClipyXMLCodec.parse(data)
            return importFolders(parsed)
        }
        return try importArchiveData(data)
    }

    @discardableResult
    public func importArchiveData(_ data: Data) throws -> SnippetImportReport {
        // Validate top-level JSON structure so error messages name the actual problem.
        let jsonObject: Any
        do {
            jsonObject = try JSONSerialization.jsonObject(with: data, options: [])
        } catch {
            throw NSError(domain: "EdgeTouch", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "Invalid JSON: \(error.localizedDescription)"
            ])
        }

        let decoder = JSONDecoder()
        if let dict = jsonObject as? [String: Any] {
            if let version = dict["version"] as? Int, version != 1 {
                throw NSError(domain: "EdgeTouch", code: 2, userInfo: [
                    NSLocalizedDescriptionKey: "Unsupported EdgeTouch archive version \(version) (expected 1)."
                ])
            }
            if let format = dict["format"] as? String, !format.isEmpty, format != "edgetouch.snippets" {
                throw NSError(domain: "EdgeTouch", code: 3, userInfo: [
                    NSLocalizedDescriptionKey: "Unsupported format \"\(format)\" (expected \"edgetouch.snippets\")."
                ])
            }
            guard let rawFolders = dict["folders"] as? [[String: Any]] else {
                throw NSError(domain: "EdgeTouch", code: 4, userInfo: [
                    NSLocalizedDescriptionKey: "Invalid EdgeTouch JSON: missing \"folders\" array."
                ])
            }
            let imported = rawFolders.enumerated().map { idx, fDict in
                Self.tolerantFolder(from: fDict, fallbackOrder: idx)
            }
            return importFolders(imported)
        }

        if let direct = try? decoder.decode([SnippetFolder].self, from: data) {
            return importFolders(direct)
        }

        throw NSError(domain: "EdgeTouch", code: 5, userInfo: [
            NSLocalizedDescriptionKey: "Invalid EdgeTouch JSON: expected an object with a \"folders\" array."
        ])
    }

    private static func tolerantFolder(from dict: [String: Any], fallbackOrder: Int) -> SnippetFolder {
        let fid = (dict["id"] as? String).flatMap(UUID.init(uuidString:)) ?? UUID()
        let rawTitle = (dict["title"] as? String) ?? "Imported"
        let title = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let order = (dict["order"] as? Int) ?? fallbackOrder
        let isEnabled = (dict["isEnabled"] as? Bool) ?? true
        var shortcut: HotkeySpec?
        if let scDict = dict["customShortcut"] as? [String: Any],
           let keyCode = (scDict["keyCode"] as? NSNumber)?.uint32Value,
           let modifiers = (scDict["modifiers"] as? NSNumber)?.uint32Value {
            let label = (scDict["keyLabel"] as? String) ?? "?"
            shortcut = HotkeySpec(keyCode: keyCode, modifiers: modifiers, keyLabel: label)
        }
        let rawSnippets = (dict["snippets"] as? [[String: Any]]) ?? []
        let snippets = rawSnippets.map { sDict -> Snippet in
            let sid = (sDict["id"] as? String).flatMap(UUID.init(uuidString:)) ?? UUID()
            let sTitle = ((sDict["title"] as? String) ?? "Untitled")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let sBody = (sDict["body"] as? String) ?? (sDict["content"] as? String) ?? ""
            let tags = (sDict["tags"] as? [String]) ?? []
            let isPinned = (sDict["isPinned"] as? Bool) ?? false
            let sEnabled = (sDict["isEnabled"] as? Bool) ?? true
            var sShortcut: HotkeySpec?
            if let scDict = sDict["customShortcut"] as? [String: Any],
               let keyCode = (scDict["keyCode"] as? NSNumber)?.uint32Value,
               let modifiers = (scDict["modifiers"] as? NSNumber)?.uint32Value {
                let label = (scDict["keyLabel"] as? String) ?? "?"
                sShortcut = HotkeySpec(keyCode: keyCode, modifiers: modifiers, keyLabel: label)
            }
            return Snippet(id: sid, folderID: fid,
                           title: sTitle.isEmpty ? "Untitled" : sTitle,
                           body: sBody, tags: tags, isPinned: isPinned,
                           isEnabled: sEnabled, customShortcut: sShortcut)
        }
        return SnippetFolder(id: fid, title: title.isEmpty ? "Imported" : title,
                             order: order, isEnabled: isEnabled,
                             customShortcut: shortcut, snippets: snippets)
    }

    /// Merges imported folders by case-insensitive trimmed title and skips duplicate
    /// snippets (same trimmed title and exact body) without overwriting existing entries.
    @discardableResult
    public func importFolders(_ imported: [SnippetFolder]) -> SnippetImportReport {
        var foldersAdded = 0
        var snippetsAdded = 0
        var snippetsSkipped = 0

        for folder in imported {
            let trimmedFolderTitle = folder.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let safeFolderTitle = trimmedFolderTitle.isEmpty ? "Imported" : trimmedFolderTitle
            if let i = folders.firstIndex(where: {
                $0.title.trimmingCharacters(in: .whitespacesAndNewlines)
                    .caseInsensitiveCompare(safeFolderTitle) == .orderedSame
            }) {
                let fid = folders[i].id
                for s in folder.snippets {
                    let sTitle = s.title.trimmingCharacters(in: .whitespacesAndNewlines)
                    let duplicate = folders[i].snippets.contains { existing in
                        existing.title.trimmingCharacters(in: .whitespacesAndNewlines) == sTitle
                            && existing.body == s.body
                    }
                    if duplicate {
                        snippetsSkipped += 1
                    } else {
                        var copy = s
                        copy.id = UUID()
                        copy.folderID = fid
                        copy.title = sTitle.isEmpty ? "Untitled" : sTitle
                        folders[i].snippets.append(copy)
                        snippetsAdded += 1
                    }
                }
            } else {
                let cleanSnippets = folder.snippets.map { s -> Snippet in
                    var copy = s
                    let sTitle = s.title.trimmingCharacters(in: .whitespacesAndNewlines)
                    copy.title = sTitle.isEmpty ? "Untitled" : sTitle
                    return copy
                }
                let copy = SnippetFolder(title: safeFolderTitle, order: folders.count,
                                         isEnabled: folder.isEnabled,
                                         customShortcut: folder.customShortcut,
                                         snippets: cleanSnippets)
                folders.append(copy)
                foldersAdded += 1
                snippetsAdded += cleanSnippets.count
            }
        }
        save()
        return SnippetImportReport(
            foldersInFile: imported.count,
            foldersAdded: foldersAdded,
            snippetsAdded: snippetsAdded,
            snippetsSkipped: snippetsSkipped
        )
    }

    public func search(_ query: String) -> [Snippet] {
        let words = query.lowercased().split(separator: " ")
        return folders.sorted(by: { $0.order < $1.order }).flatMap { folder in
            folder.snippets.filter { s in
                let hay = ([folder.title, s.title, s.body] + s.tags).joined(separator: " ").lowercased()
                return words.allSatisfy { hay.contains($0) }
            }
        }
    }
}
