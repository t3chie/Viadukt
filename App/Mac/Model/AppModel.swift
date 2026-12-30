import AppKit
import Observation
import ViaduktKit

/// The state of the app and everything one can do with it.
@Observable
final class AppModel {
    let settings: AppSettings
    private(set) var profile: Profile?
    private(set) var certificate: Certificate?
    private(set) var authority: Certificate?
    private(set) var suggestedFolder: URL?
    private(set) var helperState: HelperState
    private(set) var status = TunnelStatus()
    private(set) var state = ConnectionState.disconnected
    /// Round trip times by overlay address. No entry: not measured yet. `nil`: no answer.
    private(set) var latencies: [String: Duration?] = [:]
    private(set) var log: [LogLine] = []
    private(set) var isImporting = false
    /// Connects as soon as the helper is approved.
    private(set) var isWaitingForApproval = false
    var problem: Problem?
    var opensAtLogin: Bool

    /// Someone is looking: ask more often and measure the round trip times.
    @ObservationIgnored var isWatched = false { didSet { if isWatched, !oldValue { startPolling() } } }

    @ObservationIgnored private let backend: any TunnelBackend
    @ObservationIgnored private let helper: any HelperRegistration
    @ObservationIgnored private let storage: any ProfileStorage
    @ObservationIgnored private let programs: URL
    @ObservationIgnored private let ping: @Sendable (String) async -> Duration?
    @ObservationIgnored private var polling: Task<Void, Never>?
    @ObservationIgnored private var isBusy = false

    init(
        settings: AppSettings = AppSettings(), backend: any TunnelBackend = HelperClient(), helper: any HelperRegistration = HelperService(),
        storage: any ProfileStorage = ProfileStore(), programs: URL = Bundle.main.bundleURL.appending(path: "Contents/Helpers"),
        ping: @escaping @Sendable (String) async -> Duration? = { await Ping.roundTrip(to: $0) }
    ) {
        self.settings = settings
        self.backend = backend
        self.helper = helper
        self.storage = storage
        self.programs = programs
        self.ping = ping
        helperState = helper.state
        opensAtLogin = LoginItem.isOn
        profile = storage.load()
        if profile == nil { suggestedFolder = ImportedProfile.suggestedFolder() }
    }

    /// Once after the start of the app.
    func launch() async {
        await readCertificates()
        // The connection may have outlived the app.
        if helperState == .ready { await refresh() }
        if settings.connectsOnLaunch, profile != nil, helperState == .ready, state == .disconnected { await connect() }
        startPolling()
    }

    // MARK: Connection

    var isActive: Bool { state.isActive || isWaitingForApproval }

    var toggleTitle: LocalizedStringResource { isWaitingForApproval ? "Cancel" : isActive ? "Disconnect" : "Connect" }
    func toggleConnection() async { if isActive { await disconnect() } else { await connect() } }

    func connect() async {
        guard !isBusy else { return }
        isBusy = true
        defer {
            isBusy = false
            startPolling()
        }
        problem = nil
        do {
            guard let profile else { return }
            if let certificate, certificate.validity(at: .now) == .expired { throw Problem.certificateExpired(certificate.notAfter) }
            let dns = settings.usesDNS ? try DNSSettings(servers: settings.dnsServers, domains: settings.dnsDomains) : nil
            guard try await prepareHelper() else { return }
            if let addresses = certificate?.addresses, status.phase == .stopped, let interface = LocalNetwork.interface(using: addresses) {
                throw Problem.addressInUse(addresses.first ?? "", interface: interface)
            }
            let request = StartRequest(profile: profile, privateKey: try storage.privateKey(), dns: dns)
            state = .connecting
            let answer = try await backend.start(request)
            if let failure = answer.failure { throw Problem(failure) }
            apply(answer)
        } catch {
            apply(TunnelStatus())
            problem = error is DecodingError || (error as NSError).domain == NSCocoaErrorDomain ? .helper(error.localizedDescription) : Problem(error)
        }
    }

    func disconnect() async {
        problem = nil
        isWaitingForApproval = false
        do {
            if helperState == .ready { _ = try await backend.stop() }
            apply(TunnelStatus())
        } catch { problem = .helper(error.localizedDescription) }
    }

    /// After a change that only takes effect with a new connection.
    func reconnect() async {
        await disconnect()
        if problem == nil { await connect() }
    }

    /// Returns `true` when the helper may run. Otherwise macOS waits for approval, and `refresh` goes on from there.
    private func prepareHelper() async throws -> Bool {
        let path = Bundle.main.bundlePath
        if path.contains("/AppTranslocation/") || path.hasPrefix("/Volumes/") { throw Problem.moveToApplications }
        helperState = helper.state
        if helperState == .ready, settings.registeredBuild != AppVersion.label {
            // After an update macOS wants the helper to be registered again, and the old one must not go on running.
            await backend.quit()
            try? await helper.unregister()
            helperState = .notRegistered
        }
        if helperState == .notRegistered {
            // Right after unregistering, macOS may need a moment.
            for attempt in 1...3 {
                do {
                    try helper.register()
                    break
                } catch {
                    guard attempt < 3 else { throw Problem.system(error.localizedDescription) }
                    try? await Task.sleep(for: .seconds(1))
                }
            }
            settings.registeredBuild = AppVersion.label
            helperState = helper.state
        }
        isWaitingForApproval = helperState != .ready
        return !isWaitingForApproval
    }

    func removeHelper() async {
        await disconnect()
        do {
            try await helper.unregister()
            settings.registeredBuild = nil
        } catch { problem = .system(error.localizedDescription) }
        helperState = helper.state
    }

    // MARK: Polling

    /// Only while there is something to see: a connection, an approval that is pending or somebody who looks at the app.
    private func startPolling() {
        polling?.cancel()
        polling = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, state.isActive || isWaitingForApproval || isWatched else { return }
                await refresh()
                try? await Task.sleep(for: isWatched || isWaitingForApproval || state != .connected ? .seconds(2) : .seconds(10))
            }
        }
    }

    func refresh() async {
        guard !isBusy else { return }
        helperState = helper.state
        if isWaitingForApproval {
            guard helperState == .ready else { return }
            isWaitingForApproval = false
            return await connect()
        }
        guard helperState == .ready, state.isActive || status.helper.isEmpty else { return }
        do {
            let answer = try await backend.status()
            guard !isBusy else { return }
            // Stopped, but not by us.
            if state.isActive, answer.phase == .stopped { problem = .interrupted(answer.failure.flatMap { Problem($0).details }) }
            apply(answer)
        } catch {
            guard !isBusy, state.isActive else { return }
            apply(TunnelStatus())
            problem = .helper(error.localizedDescription)
        }
        if isWatched, status.phase == .running { await measure() }
    }

    private func apply(_ status: TunnelStatus) {
        self.status = status
        state = ConnectionState(status)
        latencies = latencies.filter { entry in status.peers.contains { $0.addresses.contains(entry.key) } }
    }

    private func measure() async {
        let addresses = status.peers.compactMap(\.ipv4)
        await withTaskGroup(of: (String, Duration?).self) { group in
            for address in addresses { group.addTask { [ping] in (address, await ping(address)) } }
            for await (address, time) in group { latencies[address] = .some(time) }
        }
    }

    func updateLog() async {
        guard helperState == .ready, state.isActive || log.isEmpty else { return }
        guard let lines = try? await backend.log(after: log.last?.id ?? 0) else { return }
        // A new helper starts counting at one again.
        if lines.isEmpty, state.isActive, let all = try? await backend.log(after: 0), let last = all.last, last.id < log.last?.id ?? 0 { log = all }
        log = (log + lines).suffix(1000)
    }

    // MARK: Profile

    func importProfile(from folder: URL) async {
        isImporting = true
        defer { isImporting = false }
        problem = nil
        do {
            let imported = try ImportedProfile(folder: folder)
            do throws(TunnelFailure) {
                try await ProfileCheck.run(StartRequest(profile: imported.profile, privateKey: imported.privateKey), nebula: programs.appending(path: "nebula"))
            } catch .refused(let reason) { throw Problem.profileRefused(reason) }
            if state.isActive { await disconnect() }
            try storage.save(imported)
            profile = imported.profile
            suggestedFolder = nil
            await readCertificates()
        } catch { problem = Problem(error) }
    }

    func removeProfile() async {
        await disconnect()
        do {
            try storage.remove()
            profile = nil
            certificate = nil
            authority = nil
            suggestedFolder = ImportedProfile.suggestedFolder()
        } catch { problem = Problem(error) }
    }

    private func readCertificates() async {
        guard let profile else { return }
        let tool = programs.appending(path: "nebula-cert")
        do {
            certificate = try await Certificate.read(pem: profile.certificate, tool: tool).first
            authority = try await Certificate.read(pem: profile.authority, tool: tool).first
        } catch { problem = .certificateUnreadable((error as? Certificate.ReadError).map { if case .failed(let text) = $0 { text } else { "" } } ?? error.localizedDescription) }
    }

    // MARK: Other

    func setOpensAtLogin(_ on: Bool) {
        do { try LoginItem.set(on) } catch { problem = .system(error.localizedDescription) }
        opensAtLogin = LoginItem.isOn
    }

    var address: String? { certificate?.addresses.first }

    func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

extension Peer {
    var ipv4: String? { addresses.first { !$0.contains(":") } }
}
