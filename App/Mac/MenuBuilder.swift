import AppKit
import ViaduktKit

/// The menu under the icon in the menu bar.
struct MenuBuilder {
    let model: AppModel
    let showSettings: (SettingsSection?) -> Void

    func items() -> [NSMenuItem] {
        let title = NSMenuItem(title: model.stateTitle, action: nil, keyEquivalent: "")
        title.isEnabled = false
        if model.state == .connected, let address = model.address { title.subtitle = address }
        var items = [title]
        if model.profile == nil {
            items.append(menuItem(String(localized: "Set Up…")) { showSettings(.profile) })
        } else {
            items.append(connectItem())
        }
        if model.isWaitingForApproval || model.problem != nil {
            items.append(menuItem(String(localized: "Show Details…"), symbol: "exclamationmark.triangle") { showSettings(.connection) })
        }
        if !model.status.peers.isEmpty {
            items += [.separator(), .sectionHeader(title: String(localized: "Hosts"))]
            items += model.status.peers.map(item)
        }
        items.append(.separator())
        if let address = model.address { items.append(menuItem(String(localized: "Copy My Address")) { model.copy(address) }) }
        items.append(menuItem(String(localized: "Settings…"), key: ",") { showSettings(nil) })
        items.append(.separator())
        items.append(menuItem(String(localized: "Quit Viadukt"), key: "q") { NSApp.terminate(nil) })
        return items
    }

    func connectItem() -> NSMenuItem {
        let item = menuItem(String(localized: model.toggleTitle), key: "k") {
            Task {
                await model.toggleConnection()
                // Whatever has to be explained or decided does not fit into a menu.
                if model.problem != nil || model.isWaitingForApproval { showSettings(.connection) }
            }
        }
        if model.profile == nil { item.action = nil }
        return item
    }

    private func item(_ peer: Peer) -> NSMenuItem {
        let item = menuItem(peer.name) { model.copy(peer.addresses.first ?? "") }
        item.subtitle = model.pathText(peer)
        if let latency = model.latencyText(peer) { item.badge = NSMenuItemBadge(string: latency) }
        item.toolTip = String(localized: "Copies the address \(peer.addresses.first ?? "")")
        return item
    }
}

/// Runs a closure when its menu item is chosen.
private final class MenuAction: NSObject {
    private let action: () -> Void
    init(_ action: @escaping () -> Void) { self.action = action }
    @objc func run() { action() }
}

private func menuItem(_ title: String, symbol: String? = nil, key: String = "", action: @escaping () -> Void) -> NSMenuItem {
    let item = NSMenuItem(title: title, action: #selector(MenuAction.run), keyEquivalent: key)
    let target = MenuAction(action)
    item.target = target
    // The menu item does not keep its target alive.
    item.representedObject = target
    if let symbol { item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
    return item
}
