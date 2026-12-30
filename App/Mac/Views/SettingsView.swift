import SwiftUI
import ViaduktKit

enum SettingsSection: String, CaseIterable, Identifiable {
    case connection, profile, general, log
    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .connection: "Connection"
        case .profile: "Profile"
        case .general: "General"
        case .log: "Log"
        }
    }

    var symbol: String {
        switch self {
        case .connection: "network"
        case .profile: "person.text.rectangle"
        case .general: "gearshape"
        case .log: "text.alignleft"
        }
    }
}

/// Which part of the window is open. The menus change it too.
@Observable
final class Navigation {
    var section = SettingsSection.connection
}

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigation.self) private var navigation

    var body: some View {
        @Bindable var navigation = navigation
        NavigationSplitView {
            List(SettingsSection.allCases, selection: Binding($navigation.section)) { section in
                Label { Text(section.title) } icon: { Image(systemName: section.symbol) }
            }
            .navigationSplitViewColumnWidth(min: 150, ideal: 170, max: 220)
            .toolbar(removing: .sidebarToggle)
        } detail: {
            Group {
                switch navigation.section {
                case .connection: ConnectionView()
                case .profile: ProfileView()
                case .general: GeneralView()
                case .log: LogView()
                }
            }
            .navigationTitle(Text(navigation.section.title))
            .versionFooter()
        }
    }
}

/// What went wrong, with the words of the system behind a button.
struct ProblemRow: View {
    @Environment(AppModel.self) private var model
    var problem: Problem
    @State private var showsDetails = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            HStack(alignment: .firstTextBaseline) {
                Label { Text(verbatim: problem.message).fixedSize(horizontal: false, vertical: true) } icon: {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.warning).accessibilityLabel(Text("Problem"))
                }
                Spacer()
                Button("Dismiss", systemImage: "xmark") { model.problem = nil }.labelStyle(.iconOnly).buttonStyle(.borderless)
            }
            if let details = problem.details {
                DisclosureGroup("Details", isExpanded: $showsDetails) {
                    Text(verbatim: details).font(.callout.monospaced()).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(.callout)
            }
        }
    }
}
