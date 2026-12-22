import SwiftUI

@main
struct ImperatorAirdropApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        // SwiftUI wants a scene, and this app has no window for one, so the scene is
        // empty. Its menu item goes, or Cmd-comma opens a blank Settings window.
        Settings {
            EmptyView()
        }
        .commands { CommandGroup(replacing: .appSettings) {} }
    }
}
