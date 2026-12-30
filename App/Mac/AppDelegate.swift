import AppKit
import Observation
import SwiftUI
import ViaduktKit

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let model = AppModel()
    private lazy var settingsWindow = SettingsWindow(model: model)
    private var statusItem: NSStatusItem?
    private var openMenu: NSMenu?
    private var observers: [Task<Void, Never>] = []

    /// The unit tests start the app too. Then it must not do anything by itself.
    static let isTesting = ProcessInfo.processInfo.environment["VIADUKT_TESTS"] != nil

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard !Self.isTesting, !handOverToRunningCopy() else { return }
        let atLogin = NSAppleEventManager.shared().currentAppleEvent?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        apply(model.settings.location)
        observers = [
            Task { [model] in for await location in Observations({ model.settings.location }) { apply(location) } },
            Task { [model] in for await _ in Observations({ [model.stateTitle, "\(model.state)"] }) { updateIcon() } },
            Task { [model] in for await _ in Observations({ (model.status, model.latencies.count) }) { if let openMenu { rebuild(openMenu) } } }
        ]
        Task { await model.launch() }
        // Without a profile there is something to do, and without an icon in the menu bar nothing would be visible.
        if model.profile == nil || (!model.settings.location.showsMenuBarIcon && !atLogin) { showSettings() }
    }

    /// A second copy of the app, for example one in the Downloads folder, brings the running one to the front and quits.
    private func handOverToRunningCopy() -> Bool {
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: HelperIdentity.app).filter { $0 != .current && !$0.isTerminated }
        guard let url = others.first?.bundleURL else { return false }
        Task {
            _ = try? await NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
            NSApp.terminate(nil)
        }
        return true
    }

    // MARK: Windows

    func showSettings(_ section: SettingsSection? = nil) { settingsWindow.show(section) }

    /// Opened again while it is already running, by a double click in the Finder or a click in the Dock.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showSettings()
        return false
    }

    func showAbout() {
        let credits = NSAttributedString(
            string: String(localized: "Contains Nebula by Defined Networking, MIT License. Viadukt is an independent app."),
            attributes: [.font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize), .foregroundColor: NSColor.secondaryLabelColor])
        NSApp.activate()
        // The build number is part of the version, so the brackets with it stay empty.
        NSApp.orderFrontStandardAboutPanel(options: [.applicationVersion: AppVersion.label, .version: "", .credits: credits])
    }

    // MARK: Menu bar and Dock

    private func apply(_ location: AppLocation) {
        if location.showsMenuBarIcon { addStatusItem() }
        let policy: NSApplication.ActivationPolicy = location.showsDockIcon ? .regular : .accessory
        if NSApp.activationPolicy() != policy {
            guard NSApp.setActivationPolicy(policy) else { return addStatusItem() }
            // macOS hides the windows of an app that leaves the Dock.
            if settingsWindow.window?.isVisible == true { showSettings() }
        }
        if !location.showsMenuBarIcon, let statusItem {
            NSStatusBar.system.removeStatusItem(statusItem)
            self.statusItem = nil
        }
    }

    private func addStatusItem() {
        guard statusItem == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item
        updateIcon()
    }

    private func updateIcon() {
        let description = "Viadukt: \(model.stateTitle)"
        statusItem?.button?.image = ViaductGlyph.menuBarImage(model.state, description: description)
        statusItem?.button?.toolTip = description
    }

    func menuNeedsUpdate(_ menu: NSMenu) { rebuild(menu) }

    func menuWillOpen(_ menu: NSMenu) {
        openMenu = menu
        model.isWatched = true
    }

    func menuDidClose(_ menu: NSMenu) {
        openMenu = nil
        model.isWatched = settingsWindow.window?.isVisible == true
    }

    func rebuild(_ menu: NSMenu) {
        menu.items = MenuBuilder(model: model, showSettings: { [weak self] in self?.showSettings($0) }).items()
    }

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let menu = NSMenu()
        menu.items = [MenuBuilder(model: model, showSettings: { [weak self] in self?.showSettings($0) }).connectItem()]
        return menu
    }

    // MARK: Quit

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !Self.isTesting, model.settings.disconnectsOnQuit, model.state.isActive else { return .terminateNow }
        Task {
            // Do not keep the user or a shutdown waiting forever.
            let limit = Task {
                try await Task.sleep(for: .seconds(8))
                NSApp.reply(toApplicationShouldTerminate: true)
            }
            await model.disconnect()
            limit.cancel()
            NSApp.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}
