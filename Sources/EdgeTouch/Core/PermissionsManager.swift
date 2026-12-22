import AppKit
import ApplicationServices
import IOKit.hid

final class PermissionsManager: ObservableObject {
    @Published private(set) var accessibility = AXIsProcessTrusted()
    @Published private(set) var inputMonitoring =
        IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted
    private var timer: Timer?

    init() {
        // Poll only until both are granted, to keep idle CPU near zero.
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] t in
            guard let self else { return t.invalidate() }
            self.refresh()
            if self.accessibility && self.inputMonitoring { t.invalidate() }
        }
    }

    func refresh() {
        accessibility = AXIsProcessTrusted()
        inputMonitoring = IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted
    }

    func requestAccessibility() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
        open("Privacy_Accessibility")
    }

    func requestInputMonitoring() {
        _ = IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
        open("Privacy_ListenEvent")
    }

    private func open(_ pane: String) {
        let link = "x-apple.systempreferences:com.apple.preference.security?\(pane)"
        if let url = URL(string: link) { NSWorkspace.shared.open(url) }
    }
}
