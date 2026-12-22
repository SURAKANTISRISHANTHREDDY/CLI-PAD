import AppKit
import EdgeTouchCore

extension NSPasteboard.PasteboardType {
    /// Marks our own writes so they aren't recorded again.
    static let edgeTouchInternal = NSPasteboard.PasteboardType("com.edgetouch.internal")
}

final class ClipboardMonitor {
    var config = AppConfig()
    var onChange: () -> Void = {}
    private let store: ClipboardStore
    private var timer: Timer?
    private var changeCount = 0

    init(store: ClipboardStore) { self.store = store }

    func start() {
        guard timer == nil else { return }
        changeCount = NSPasteboard.general.changeCount  // skip anything copied while paused
        let t = Timer(timeInterval: 0.6, repeats: true) { [weak self] _ in self?.poll() }
        t.tolerance = 0.2
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func poll() {
        let board = NSPasteboard.general
        guard board.changeCount != changeCount else { return }
        changeCount = board.changeCount

        let types = (board.types ?? []).map(\.rawValue)
        if types.contains(NSPasteboard.PasteboardType.edgeTouchInternal.rawValue) { return }
        if PrivacyFilter.shouldIgnore(types: types, enabled: config.privacyFilter,
                                      extra: config.extraIgnoredTypes) { return }
        let source = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        if let source, config.clipboardExcludedApps.contains(source) { return }

        let fileOptions: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        if let urls = board.readObjects(forClasses: [NSURL.self], options: fileOptions) as? [URL],
           !urls.isEmpty {
            add(ClipItem(kind: .file, text: urls.map(\.path).joined(separator: "\n"),
                         sourceApp: source))
        } else if let text = board.string(forType: .string) {
            // Skip blank and very large payloads (over about 1 MB).
            guard text.utf8.count < 1_000_000,
                  !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            add(ClipItem(kind: PrivacyFilter.classify(text), text: text, sourceApp: source))
        } else if config.captureImages, let image = NSImage(pasteboard: board) {
            saveImage(image, source: source)
        }
    }

    private func add(_ item: ClipItem) {
        store.add(item)
        onChange()
    }

    private func saveImage(_ image: NSImage, source: String?) {
        guard let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]),
              png.count < 10_000_000 else { return }
        let name = UUID().uuidString + ".png"
        let url = store.imagesDirectory.appendingPathComponent(name)
        do {
            try FileManager.default.createDirectory(
                at: store.imagesDirectory, withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700])
            try png.write(to: url, options: .atomic)
        } catch { return }
        add(ClipItem(kind: .image, text: "Image \(rep.pixelsWide)×\(rep.pixelsHigh)",
                     imageFile: name, sourceApp: source))
    }
}
