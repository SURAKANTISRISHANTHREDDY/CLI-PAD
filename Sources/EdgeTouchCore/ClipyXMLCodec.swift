import Foundation

// XML import/export compatible with Clipy's snippet export format.
// Schema reference: Clipy (https://github.com/Clipy/Clipy), MIT License.
public enum ClipyXMLCodec {
    public enum CodecError: Error, LocalizedError {
        case invalidXML(String)

        public var errorDescription: String? {
            switch self {
            case .invalidXML(let detail): return "Invalid Clipy XML: \(detail)"
            }
        }
    }

    public static func parse(_ data: Data) throws -> [SnippetFolder] {
        let delegate = ClipyXMLParserDelegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        guard parser.parse() else {
            let msg = parser.parserError?.localizedDescription ?? "Unknown parse error"
            throw CodecError.invalidXML(msg)
        }
        guard delegate.sawFoldersRoot else {
            throw CodecError.invalidXML("Missing <folders> root element.")
        }
        return delegate.folders
    }

    public static func encode(_ folders: [SnippetFolder]) -> Data {
        var lines: [String] = [
            "<?xml version=\"1.0\" encoding=\"utf-8\" standalone=\"no\"?>",
            "<folders>"
        ]
        for folder in folders.sorted(by: { $0.order < $1.order }) {
            lines.append("    <folder>")
            lines.append("        <title>\(escape(folder.title))</title>")
            lines.append("        <snippets>")
            for snippet in folder.snippets {
                lines.append("            <snippet>")
                lines.append("                <title>\(escape(snippet.title))</title>")
                lines.append("                <content>\(escape(snippet.body))</content>")
                lines.append("            </snippet>")
            }
            lines.append("        </snippets>")
            lines.append("    </folder>")
        }
        lines.append("</folders>")
        lines.append("")
        return Data(lines.joined(separator: "\n").utf8)
    }

    private static func escape(_ string: String) -> String {
        string
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }
}

private final class ClipyXMLParserDelegate: NSObject, XMLParserDelegate {
    var sawFoldersRoot = false
    var folders: [SnippetFolder] = []

    private var stack: [String] = []
    private var buffer = ""
    private var currentFolderTitle = ""
    private var currentFolderEnabled = true
    private var currentSnippets: [Snippet] = []
    private var currentSnippetTitle = ""
    private var currentSnippetBody = ""

    func parser(_ parser: XMLParser, didStartElement elementName: String,
                namespaceURI: String?, qualifiedName qName: String?,
                attributes attributeDict: [String: String] = [:]) {
        stack.append(elementName)
        buffer = ""
        if elementName == "folders" {
            sawFoldersRoot = true
        } else if elementName == "folder" {
            currentFolderTitle = ""
            currentFolderEnabled = true
            currentSnippets = []
        } else if elementName == "snippet" {
            currentSnippetTitle = ""
            currentSnippetBody = ""
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        buffer += string
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        if let str = String(data: CDATABlock, encoding: .utf8) {
            buffer += str
        }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String,
                namespaceURI: String?, qualifiedName qName: String?) {
        let parent = stack.dropLast().last
        switch (parent, elementName) {
        case ("folder", "title"):
            currentFolderTitle = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
        case ("folder", "enabled"):
            let lower = buffer.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if lower == "false" || lower == "0" { currentFolderEnabled = false }
        case ("snippet", "title"):
            currentSnippetTitle = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
        case ("snippet", "content"):
            currentSnippetBody = buffer
        case ("snippets", "snippet"):
            let title = currentSnippetTitle.isEmpty ? "Untitled" : currentSnippetTitle
            currentSnippets.append(Snippet(title: title, body: currentSnippetBody))
        case ("folders", "folder"):
            let title = currentFolderTitle.isEmpty ? "Imported" : currentFolderTitle
            let folder = SnippetFolder(title: title, order: folders.count,
                                       isEnabled: currentFolderEnabled, snippets: currentSnippets)
            folders.append(folder)
        default:
            break
        }
        if !stack.isEmpty { stack.removeLast() }
        buffer = ""
    }
}
