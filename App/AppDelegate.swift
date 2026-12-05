import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Called for Finder double-clicks, "Open With", drops on the Dock icon,
    /// and `open -a Sevenfold file.7z`. Runs before applicationDidFinishLaunching
    /// when the app is launched by opening a file.
    func application(_ application: NSApplication, open urls: [URL]) {
        WindowManager.shared.route(urls)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Finder right-click actions (see NSServices in project.yml).
        NSApp.servicesProvider = QuickActions.shared
        NSUpdateDynamicServices()

        // A Quick Action that launched the app arrives just after launch;
        // wait a moment so the welcome window doesn't flash up behind it.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            if WindowManager.shared.hasNoWindows {
                WindowManager.shared.showWelcome()
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { WindowManager.shared.showWelcome() }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Files extracted for "Open" (double-click) live here.
        try? FileManager.default.removeItem(at: TempFiles.root)
    }
}
