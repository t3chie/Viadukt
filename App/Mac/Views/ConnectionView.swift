import SwiftUI
import ViaduktKit

struct ConnectionView: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigation.self) private var navigation

    var body: some View {
        Form {
            Section {
                header
                if let problem = model.problem { ProblemRow(problem: problem) }
                if model.isWaitingForApproval { approval }
            }
            if model.status.phase == .running {
                Section("Hosts") {
                    if model.status.peers.isEmpty {
                        Text(model.state == .connecting ? "Waiting for the first answer…" : "No host answers. Check the internet connection and whether the network you are in blocks UDP.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(model.status.peers) { PeerRow(peer: $0) }
                }
                Section("This Mac") {
                    LabeledContent("Address") { Text(verbatim: model.certificate?.networks.formatted() ?? "–").monospacedDigit().textSelection(.enabled) }
                    if let interface = model.status.interface { LabeledContent("Interface") { Text(verbatim: interface) } }
                    if let since = model.status.since {
                        LabeledContent("Running since") { Text(since, format: .dateTime.day().month().hour().minute()).monospacedDigit() }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private var header: some View {
        HStack(spacing: Theme.Space.l) {
            ViaductView(state: model.state).foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                HStack(spacing: Theme.Space.s) {
                    Text(verbatim: model.stateTitle).font(.title2.bold())
                    if model.state == .connecting { ProgressView().controlSize(.small) }
                }
                Text(subtitle).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            Spacer()
            if model.profile == nil {
                Button("Set Up…") { navigation.section = .profile }.buttonStyle(.borderedProminent)
            } else if model.isActive {
                Button(model.toggleTitle) { Task { await model.disconnect() } }
            } else {
                Button("Connect") { Task { await model.connect() } }.buttonStyle(.borderedProminent)
            }
        }
        .controlSize(.large)
        .padding(.vertical, Theme.Space.s)
    }

    private var subtitle: LocalizedStringResource {
        if model.profile == nil { return "Import a Nebula profile to get started." }
        if model.isWaitingForApproval { return "macOS has to allow the helper once." }
        let name = model.certificate?.name ?? "–"
        return switch model.state {
        case .disconnected: "Profile \(name)"
        case .connecting: "Nebula looks for the other hosts."
        case .connected: "\(model.status.peers.count) hosts reachable as \(name)"
        case .noAnswer: "Nebula runs, but no other host answers."
        }
    }

    private var approval: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Text("Nebula creates a network interface and needs administrator rights for that. Viadukt has a small helper for it, so you never have to enter a password when connecting. Turn on Viadukt in System Settings under “Login Items & Extensions”. The connection then starts by itself.")
                .fixedSize(horizontal: false, vertical: true)
            Button("Open System Settings") { HelperService.openSystemSettings() }
        }
    }
}

private struct PeerRow: View {
    @Environment(AppModel.self) private var model
    var peer: Peer

    var body: some View {
        HStack {
            Image(systemName: symbol).foregroundStyle(.secondary).frame(width: 20).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: peer.name)
                Text(verbatim: model.pathText(peer)).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(verbatim: peer.addresses.formatted()).textSelection(.enabled)
                Text(verbatim: model.latencyText(peer) ?? "…").font(.callout).foregroundStyle(.secondary)
            }
            .monospacedDigit()
        }
        .accessibilityElement(children: .combine)
        .contextMenu {
            Button("Copy Address") { model.copy(peer.addresses.first ?? "") }
        }
    }

    private var symbol: String {
        if case .relayed = peer.path { "arrow.trianglehead.swap" } else { "arrow.right" }
    }
}
