import SwiftUI

struct GeneralView: View {
    @Environment(AppModel.self) private var model
    @State private var asksForRemoval = false

    var body: some View {
        @Bindable var settings = model.settings
        Form {
            if let problem = model.problem { Section { ProblemRow(problem: problem) } }
            Section {
                Picker("Show Viadukt in", selection: $settings.location) {
                    Text("Menu Bar").tag(AppLocation.menuBar)
                    Text("Dock").tag(AppLocation.dock)
                    Text("Menu Bar and Dock").tag(AppLocation.both)
                }
            } footer: {
                Text("If you open Viadukt while it is already running, this window appears.").foregroundStyle(.secondary)
            }
            Section("Start and Quit") {
                Toggle("Open at login", isOn: Binding { model.opensAtLogin } set: { model.setOpensAtLogin($0) })
                Toggle("Connect when Viadukt opens", isOn: $settings.connectsOnLaunch)
                Toggle("Disconnect when Viadukt quits", isOn: $settings.disconnectsOnQuit)
            }
            Section("Helper") {
                LabeledContent("Status") { Text(helperText) }
                switch model.helperState {
                case .needsApproval: Button("Open System Settings") { HelperService.openSystemSettings() }
                case .ready: Button("Remove Helper…") { asksForRemoval = true }
                case .notRegistered: EmptyView()
                }
            }
        }
        .formStyle(.grouped)
        .confirmationDialog(Text("Remove the helper?"), isPresented: $asksForRemoval) {
            Button("Remove Helper", role: .destructive) { Task { await model.removeHelper() } }
        } message: {
            Text("This ends the connection. The next time you connect, macOS may ask for your approval again.")
        }
    }

    private var helperText: LocalizedStringResource {
        switch model.helperState {
        case .notRegistered: "Is set up when you first connect"
        case .needsApproval: "Waits for approval in System Settings"
        case .ready: "Ready"
        }
    }
}
