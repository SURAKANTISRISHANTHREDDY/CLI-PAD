import AppKit
import Combine
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var clipboardMenu: ClipboardMenuController!
    private var settingsWindow: NSWindow?
    private let settingsModel = SettingsNavigationModel()
    private var managerWindow: NSWindow?
    private let managerModel = ClipboardManagerModel()
    private var state: AppState!
    private var picker: QuickPickerPanelController!
    private var iconSubscription: AnyCancellable?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        state = AppState()
        picker = QuickPickerPanelController(state: state)

        state.openPicker = { [weak self] in
            self?.picker.toggle()
        }
        state.openSettings = { [weak self] in
            self?.showSettings(tab: .general)
        }
        state.openTrackpadSettings = { [weak self] in
            self?.showSettings(tab: .trackpad)
        }
        state.openClipboardManager = { [weak self] in
            self?.showManagerWindow(select: .historyGroup)
        }
        state.openSnippetEditor = { [weak self] in
            guard let self else { return }
            let firstFolder = self.state.snippetFolders.sorted(by: { $0.order < $1.order }).first
            self.showManagerWindow(select: firstFolder.map { .snippetFolder($0.id) } ?? .historyGroup)
        }
        state.openFolderMenu = { [weak self] folder in
            self?.clipboardMenu.popUpFolderMenu(folder)
        }

        clipboardMenu = ClipboardMenuController(state: state)

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = StatusBarIcons.dottedCircle(active: state.config.edgeControlsEnabled)
        statusItem.button?.target = self
        statusItem.button?.action = #selector(statusItemClicked)

        iconSubscription = state.$config
            .map(\.edgeControlsEnabled)
            .removeDuplicates()
            .sink { [weak self] enabled in
                self?.statusItem.button?.image = StatusBarIcons.dottedCircle(active: enabled)
            }

        state.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        state.stop()
    }

    @objc private func statusItemClicked() {
        clipboardMenu.popUp(from: statusItem)
    }

    private func showSettings(tab: SettingsTab) {
        settingsModel.selectedTab = tab
        if settingsWindow == nil {
            let window = NSWindow(contentViewController: NSHostingController(
                rootView: SettingsView(state: state, navigation: settingsModel)))
            window.title = "EdgeTouch Settings"
            window.styleMask = [.titled, .closable, .miniaturizable]
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    private func showManagerWindow(select selection: ManagerSelection) {
        managerModel.selection = selection
        if managerWindow == nil {
            let window = NSWindow(contentViewController: NSHostingController(
                rootView: ClipboardManagerWindowView(state: state, model: managerModel)))
            window.title = "EdgeTouch – Clipboard & Snippets"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.setContentSize(NSSize(width: 780, height: 520))
            window.isReleasedWhenClosed = false
            window.center()
            managerWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        managerWindow?.makeKeyAndOrderFront(nil)
    }
}
