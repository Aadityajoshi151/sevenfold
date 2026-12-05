import SwiftUI

@main
struct SevenfoldApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        // Archive windows are managed by WindowManager (AppKit), so Finder
        // "open" events, the Dock and File > Open all go through one place.
        Settings {
            SettingsView()
        }
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Archive…") { WindowManager.shared.showNewArchivePanel() }
                    .keyboardShortcut("n")
                Button("Open…") { WindowManager.shared.showOpenPanel() }
                    .keyboardShortcut("o")
            }
        }
    }
}
