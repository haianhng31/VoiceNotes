import BebeKit
import SwiftUI

/// The Mac app: the same journal as the phone, kept in step through iCloud.
/// Voice notes arrive from the phone, since the recorder pairs with the phone only.
@main
struct BebeMacApp: App {
    @NSApplicationDelegateAdaptor(MacAppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            BebeRootView()
                .preferredColorScheme(.light)
                .frame(minWidth: 1040, minHeight: 700)
        }
        .defaultSize(width: 1440, height: 900)
        .windowResizability(.contentMinSize)
    }
}

/// Registers for silent pushes, which is how iCloud tells this Mac the phone changed something.
final class MacAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.registerForRemoteNotifications()
    }
}
