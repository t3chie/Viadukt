import AppKit
import SwiftUI
import ViaduktKit

/// The only window of the app. It remembers its place and always opens where it can be seen completely.
final class SettingsWindow: NSObject, NSWindowDelegate {
    static let name = "Settings"
    let navigation = Navigation()
    private let model: AppModel
    private(set) var window: NSWindow?

    init(model: AppModel) {
        self.model = model
        super.init()
        // The resolution changes or a display disappears while the window is open.
        NotificationCenter.default.addObserver(self, selector: #selector(displaysChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    func show(_ section: SettingsSection? = nil) {
        if let section { navigation.section = section }
        let window = window ?? makeWindow()
        self.window = window
        if window.isMiniaturized { window.deminiaturize(nil) }
        fitToDisplay()
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
        model.isWatched = true
    }

    private func makeWindow() -> NSWindow {
        let content = NSHostingController(rootView: SettingsView().environment(model).environment(navigation))
        // The window has the say about its size, not the content.
        content.sizingOptions = []
        let window = NSWindow(contentViewController: content)
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.toolbarStyle = .unified
        // SwiftUI only sets the title when the section changes.
        window.title = String(localized: navigation.section.title)
        window.isReleasedWhenClosed = false
        window.contentMinSize = Theme.Size.smallestWindow
        window.collectionBehavior.insert(.moveToActiveSpace)
        window.delegate = self
        window.setContentSize(Theme.Size.window)
        if !window.setFrameUsingName(Self.name) { window.center() }
        window.setFrameAutosaveName(Self.name)
        return window
    }

    private func fitToDisplay() {
        guard let window else { return }
        let frame = WindowPlacement.fitted(window.frame, displays: NSScreen.screens.map(\.visibleFrame), main: NSScreen.main?.visibleFrame)
        if frame != window.frame { window.setFrame(frame, display: true) }
    }

    @objc private func displaysChanged() {
        guard let window, window.isVisible, !window.styleMask.contains(.fullScreen) else { return }
        fitToDisplay()
    }

    func windowWillClose(_ notification: Notification) { model.isWatched = false }
    func windowDidMiniaturize(_ notification: Notification) { model.isWatched = false }
    func windowDidDeminiaturize(_ notification: Notification) { model.isWatched = true }
}
