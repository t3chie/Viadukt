import SwiftUI

/// The window and the icon in the menu bar belong to `AppDelegate`. SwiftUI only provides the menus here.
struct ViaduktApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Settings { EmptyView() }
            .commands {
                CommandGroup(replacing: .appInfo) { Button("About Viadukt") { delegate.showAbout() } }
                CommandGroup(replacing: .appSettings) {
                    Button("Settings…") { delegate.showSettings() }.keyboardShortcut(",")
                }
                CommandMenu("Connection") { ConnectionCommands(delegate: delegate) }
                CommandGroup(replacing: .help) {
                    Link("Viadukt Help", destination: Website.help)
                    Link("Privacy Policy", destination: Website.privacy)
                }
            }
    }
}

private struct ConnectionCommands: View {
    let delegate: AppDelegate
    private var model: AppModel { delegate.model }

    var body: some View {
        Button(model.toggleTitle) { Task { await model.toggleConnection() } }
            .keyboardShortcut("k").disabled(model.profile == nil)
        Button("Copy My Address") { model.copy(model.address ?? "") }
            .keyboardShortcut("c", modifiers: [.command, .shift]).disabled(model.address == nil)
        Divider()
        ForEach(Array(SettingsSection.allCases.enumerated()), id: \.element) { index, section in
            Button { delegate.showSettings(section) } label: { Text(section.title) }
                .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")))
        }
    }
}
