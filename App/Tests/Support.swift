import AppKit
import SwiftUI
import Testing
import ViaduktKit

@testable import Viadukt

/// Stand-ins for helper, keychain and macOS. Nothing in here touches the real ones.
final class FakeBackend: TunnelBackend, @unchecked Sendable {
    nonisolated(unsafe) var answer = TunnelStatus(phase: .running, since: .now, interface: "utun8", helper: "test")
    nonisolated(unsafe) private var isRunning = false
    nonisolated(unsafe) var lines: [LogLine] = []
    nonisolated(unsafe) private(set) var orders: [String] = []
    nonisolated(unsafe) private(set) var request: StartRequest?

    nonisolated init() {}
    nonisolated func start(_ request: StartRequest) async throws -> TunnelStatus {
        orders.append("start")
        self.request = request
        isRunning = true
        return answer
    }
    nonisolated func stop() async throws -> TunnelStatus {
        orders.append("stop")
        isRunning = false
        return TunnelStatus()
    }
    nonisolated func status() async throws -> TunnelStatus { isRunning ? answer : TunnelStatus(helper: "test") }
    nonisolated func log(after number: Int) async throws -> [LogLine] { lines.filter { $0.id > number } }
    nonisolated func quit() async { orders.append("quit") }
}

final class FakeHelper: HelperRegistration {
    var state: HelperState
    private(set) var orders: [String] = []
    init(_ state: HelperState = .ready) { self.state = state }
    func register() throws {
        orders.append("register")
        if state == .notRegistered { state = .needsApproval }
    }
    func unregister() async throws { orders.append("unregister") }
}

final class FakeStorage: ProfileStorage {
    var stored: (profile: Profile, key: String)?
    func load() -> Profile? { stored?.profile }
    func privateKey() throws -> String {
        guard let stored else { throw Problem.keyMissing("") }
        return stored.key
    }
    func save(_ imported: ImportedProfile) throws { stored = (imported.profile, imported.privateKey) }
    func remove() throws { stored = nil }
}

/// A throwaway network made with the real `nebula-cert`.
struct Lab {
    static let programs = Bundle.main.bundleURL.appending(path: "Contents/Helpers")
    let folder = FileManager.default.temporaryDirectory.appending(path: "viadukt-lab-\(UUID().uuidString)")

    init(name: String = "macbook", hours: Int = 8000) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try run("ca", "-name", "Example Network", "-duration", "\(hours + 24)h", "-out-crt", path("ca.crt"), "-out-key", path("ca.key"))
        try run("sign", "-name", name, "-networks", "10.77.0.4/24", "-groups", "laptops", "-duration", "\(hours)h", "-ca-crt", path("ca.crt"), "-ca-key", path("ca.key"), "-out-crt", path("host.crt"), "-out-key", path("host.key"))
        try Data("pki:\n  ca: ca.crt\n  cert: host.crt\n  key: host.key\nstatic_host_map:\n  \"10.77.0.1\": [\"192.0.2.10:4242\"]\nlighthouse:\n  hosts: [\"10.77.0.1\"]\nfirewall:\n  outbound: [{port: any, proto: any, host: any}]\n  inbound: [{port: any, proto: icmp, host: any}]\n".utf8).write(to: folder.appending(path: "config.yml"))
    }

    func remove() { try? FileManager.default.removeItem(at: folder) }
    private func path(_ name: String) -> String { folder.appending(path: name).path }

    private func run(_ arguments: String...) throws {
        let process = Process()
        process.executableURL = Self.programs.appending(path: "nebula-cert")
        process.arguments = arguments
        try process.run()
        process.waitUntilExit()
        try #require(process.terminationStatus == 0)
    }
}

/// Settings of their own that disappear after the test.
func temporaryDefaults() -> UserDefaults { MemoryDefaults(suiteName: "viadukt-tests")! }

/// Settings that are gone after the test. Real ones leave a file behind for every test.
nonisolated private final class MemoryDefaults: UserDefaults, @unchecked Sendable {
    private var values: [String: Any] = [:]

    override func object(forKey name: String) -> Any? { values[name] }
    override func string(forKey name: String) -> String? { values[name] as? String }
    override func bool(forKey name: String) -> Bool { values[name] as? Bool ?? false }
    override func set(_ value: Any?, forKey name: String) { values[name] = value }
    override func set(_ value: Bool, forKey name: String) { values[name] = value }
    override func removeObject(forKey name: String) { values[name] = nil }
}

func makeModel(backend: FakeBackend = FakeBackend(), helper: FakeHelper = FakeHelper(), storage: FakeStorage = FakeStorage()) -> AppModel {
    let settings = AppSettings(defaults: temporaryDefaults())
    settings.registeredBuild = AppVersion.label
    return AppModel(settings: settings, backend: backend, helper: helper, storage: storage, programs: Lab.programs)
}
