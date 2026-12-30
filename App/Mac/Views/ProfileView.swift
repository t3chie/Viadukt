import SwiftUI
import ViaduktKit

struct ProfileView: View {
    @Environment(AppModel.self) private var model
    @State private var choosesFolder = false
    @State private var asksForRemoval = false

    var body: some View {
        Form {
            if let problem = model.problem { Section { ProblemRow(problem: problem) } }
            if model.profile == nil { empty } else { certificate }
            DNSSection()
        }
        .formStyle(.grouped)
        .fileImporter(isPresented: $choosesFolder, allowedContentTypes: [.folder]) { result in
            guard let folder = try? result.get() else { return }
            Task { await model.importProfile(from: folder) }
        }
        .fileDialogDefaultDirectory(model.suggestedFolder?.deletingLastPathComponent())
        .fileDialogMessage(Text("Choose the folder with config.yml, the certificates and the key."))
        .fileDialogConfirmationLabel(Text("Import"))
        .confirmationDialog(Text("Remove this profile?"), isPresented: $asksForRemoval) {
            Button("Remove Profile", role: .destructive) { Task { await model.removeProfile() } }
        } message: {
            Text("The configuration and the private key are deleted from Viadukt. The folder you imported them from stays as it is.")
        }
    }

    private var empty: some View {
        Section {
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                Text("No Profile Yet").font(.headline)
                Text("A profile is a folder with the configuration config.yml, the certificates ca.crt and host.crt and the key host.key. You get it from whoever runs the network.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    if let folder = model.suggestedFolder {
                        Button("Import from \(folder.path)") { Task { await model.importProfile(from: folder) } }.buttonStyle(.borderedProminent)
                    }
                    Button("Choose Folder…") { choosesFolder = true }
                    if model.isImporting { ProgressView().controlSize(.small) }
                }
                .disabled(model.isImporting)
            }
            .padding(.vertical, Theme.Space.s)
        }
    }

    private var certificate: some View {
        Section {
            if let certificate = model.certificate {
                LabeledContent("Name") { Text(verbatim: certificate.name).textSelection(.enabled) }
                LabeledContent("Address") { Text(verbatim: certificate.networks.formatted()).monospacedDigit().textSelection(.enabled) }
                if !certificate.groups.isEmpty { LabeledContent("Groups") { Text(verbatim: certificate.groups.formatted()) } }
                LabeledContent("Valid until") { validity(certificate) }
            }
            if let authority = model.authority { LabeledContent("Issued by") { Text(verbatim: authority.name) } }
        } header: {
            Text("Certificate")
        } footer: {
            HStack {
                if model.isImporting { ProgressView().controlSize(.small) }
                Spacer()
                Button("Remove Profile…") { asksForRemoval = true }
                Button("Import Another Profile…") { choosesFolder = true }
            }
            .disabled(model.isImporting)
        }
    }

    private func validity(_ certificate: Certificate) -> some View {
        let date = Text(certificate.notAfter, format: .dateTime.day().month(.wide).year())
        return Group {
            switch certificate.validity(at: .now) {
            case .valid: date
            case .notYet: Label { Text("Not valid before \(certificate.notBefore, format: .dateTime.day().month(.wide).year())") } icon: { warning }
            case .endsSoon: Label { Text("\(date), ends soon") } icon: { warning }
            case .expired: Label { Text("\(date), expired") } icon: { Image(systemName: "xmark.octagon.fill").foregroundStyle(Theme.critical) }
            }
        }
    }

    private var warning: some View { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.warning) }
}

private struct DNSSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var settings = model.settings
        Section {
            Toggle("Use a DNS server in the Nebula network", isOn: $settings.usesDNS)
            if settings.usesDNS {
                field("Servers", text: $settings.dnsServers, hint: "IP addresses, separated by commas. Example: 10.77.0.53")
                field("Domains", text: $settings.dnsDomains, hint: "Only these domains are looked up there, separated by commas. Example: home.example")
                if let problem { Label { Text(verbatim: problem.message) } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.warning) } }
            }
        } header: {
            Text("DNS")
        } footer: {
            if model.state.isActive {
                HStack {
                    Text("Changes take effect with the next connection.").foregroundStyle(.secondary)
                    Spacer()
                    Button("Reconnect") { Task { await model.reconnect() } }.disabled(settings.usesDNS && problem != nil)
                }
            }
        }
    }

    private var problem: DNSSettings.Problem? {
        do throws(DNSSettings.Problem) {
            _ = try DNSSettings(servers: model.settings.dnsServers, domains: model.settings.dnsDomains)
            return nil
        } catch { return error }
    }

    /// The format stands below the field, so that it stays readable while typing.
    private func field(_ title: LocalizedStringKey, text: Binding<String>, hint: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            TextField(title, text: text).autocorrectionDisabled().monospacedDigit()
            Text(hint).font(.callout).foregroundStyle(.secondary)
        }
    }
}
