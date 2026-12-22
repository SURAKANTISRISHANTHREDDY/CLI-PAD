import AppKit

/// Tracks the frontmost app, and the last one that wasn't us (the paste target).
final class AppExclusionManager {
    private(set) var lastExternalApp: NSRunningApplication?
    private(set) var frontmostBundleID: String?
    var lastExternalBundleID: String? { lastExternalApp?.bundleIdentifier }
    var onChange: () -> Void = {}
    private var observer: NSObjectProtocol?

    init() {
        record(NSWorkspace.shared.frontmostApplication)
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            self?.record(app)
            self?.onChange()
        }
    }

    private func record(_ app: NSRunningApplication?) {
        frontmostBundleID = app?.bundleIdentifier
        if let app, app.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            lastExternalApp = app
        }
    }
}
