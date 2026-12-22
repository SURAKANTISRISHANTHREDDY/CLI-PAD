import SwiftUI

@main
struct EdgeTouchApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    // The real Settings window is owned by AppDelegate; SwiftUI just needs one scene.
    var body: some Scene {
        Settings { EmptyView() }
    }
}
