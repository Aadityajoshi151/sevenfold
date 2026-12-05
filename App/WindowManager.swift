import AppKit
import SwiftUI

/// Owns all windows: one per open archive, plus the welcome window.
@MainActor
final class WindowManager: NSObject, NSWindowDelegate {
    static let shared = WindowManager()

    private var archiveWindows: [URL: NSWindow] = [:]
    private var compressWindows: [NSWindow] = []
    private var panels: [NSWindow] = []
    private var welcomeWindow: NSWindow?

    var hasNoWindows: Bool { archiveWindows.isEmpty && compressWindows.isEmpty && panels.isEmpty }

    /// Archives open in a browser window; everything else (files, folders)
    /// goes to a "New Archive" window to be compressed.
    func route(_ urls: [URL]) {
        let archives = urls.filter(ArchiveNaming.isArchive)
        let others = urls.filter { !ArchiveNaming.isArchive($0) }
        archives.forEach(open)
        // Items from different folders get one window per folder.
        let groups = Dictionary(grouping: others) { $0.deletingLastPathComponent().standardizedFileURL }
        for group in groups.values {
            showCompress(group)
        }
    }

    func open(_ url: URL) {
        let url = url.standardizedFileURL
        if let existing = archiveWindows[url] {
            existing.makeKeyAndOrderFront(nil)
            return
        }

        let model = ArchiveModel(url: url)
        let window = makeWindow(
            size: NSSize(width: 860, height: 540),
            resizable: true,
            content: ArchiveView(model: model)
        )
        window.representedURL = url // proxy icon in the title bar
        // Offset new windows from the current one, like Finder.
        if let key = NSApp.keyWindow, key !== welcomeWindow {
            window.cascadeTopLeft(from: NSPoint(x: key.frame.minX, y: key.frame.maxY))
        }

        archiveWindows[url] = window
        window.makeKeyAndOrderFront(nil)
        showToolbarLabels(in: window)

        welcomeWindow?.close()
        NSDocumentController.shared.noteNewRecentDocumentURL(url)
        model.load()
    }

    func showOpenPanel() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.message = "Choose an archive to open"
        panel.prompt = "Open"
        if panel.runModal() == .OK {
            panel.urls.forEach(open)
        }
    }

    /// File > New Archive…: pick files and folders to compress.
    func showNewArchivePanel() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.message = "Choose files and folders to compress"
        panel.prompt = "Choose"
        if panel.runModal() == .OK, !panel.urls.isEmpty {
            showCompress(panel.urls)
        }
    }

    func showCompress(_ items: [URL]) {
        let model = CompressModel(items: items)
        weak var windowRef: NSWindow?
        let window = makeWindow(
            size: NSSize(width: 520, height: 600),
            resizable: false,
            content: CompressView(model: model) { windowRef?.close() }
        )
        windowRef = window
        window.title = "New Archive"
        model.onFinished = { [weak window] _ in window?.close() }

        compressWindows.append(window)
        window.makeKeyAndOrderFront(nil)
        welcomeWindow?.close()
    }

    /// Small standalone window, e.g. progress for a Finder Quick Action.
    func showPanel<Content: View>(title: String, size: NSSize, @ViewBuilder content: () -> Content) -> NSWindow {
        let window = makeWindow(size: size, resizable: false, content: content())
        window.title = title
        window.level = .floating
        panels.append(window)
        window.makeKeyAndOrderFront(nil)
        welcomeWindow?.close()
        return window
    }

    func showWelcome() {
        if let welcomeWindow {
            welcomeWindow.makeKeyAndOrderFront(nil)
            return
        }
        let window = makeWindow(size: NSSize(width: 440, height: 320), resizable: false, content: WelcomeView())
        window.title = "Sevenfold"
        window.center()
        welcomeWindow = window
        window.makeKeyAndOrderFront(nil)
    }

    // MARK: - NSWindowDelegate

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        if window === welcomeWindow { welcomeWindow = nil }
        archiveWindows = archiveWindows.filter { $0.value !== window }
        compressWindows.removeAll { $0 === window }
        panels.removeAll { $0 === window }
    }

    // MARK: - Helpers

    private func makeWindow<Content: View>(size: NSSize, resizable: Bool, content: Content) -> NSWindow {
        var style: NSWindow.StyleMask = [.titled, .closable, .miniaturizable]
        if resizable { style.insert(.resizable) }

        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: style,
            backing: .buffered,
            defer: false
        )
        let hosting = NSHostingController(rootView: content)
        // Let SwiftUI's .toolbar, .navigationTitle and .searchable drive the AppKit window.
        hosting.sceneBridgingOptions = [.toolbars, .title]
        hosting.sizingOptions = []
        window.contentViewController = hosting
        window.setContentSize(size)
        window.isReleasedWhenClosed = false
        window.toolbarStyle = .unified
        window.delegate = self
        window.center()
        return window
    }

    /// WinRAR-style toolbar: icons with text labels underneath.
    /// SwiftUI creates the NSToolbar lazily, so set this on the next run loop turn.
    private func showToolbarLabels(in window: NSWindow) {
        DispatchQueue.main.async {
            window.toolbar?.displayMode = .iconAndLabel
        }
    }
}
