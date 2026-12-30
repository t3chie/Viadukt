import Foundation
import Testing

@testable import ViaduktKit

/// Tests with the real Nebula from `tools/nebula.sh`: two hosts on this Mac that talk over 127.0.0.1. They have no tunnel
/// device, so they need no administrator and change nothing on the Mac.
private let programs = URL(filePath: #filePath).appending(path: "../../../../build/nebula").standardizedFileURL
private let nebula = programs.appending(path: "nebula"), nebulaCert = programs.appending(path: "nebula-cert")

@Suite(.enabled(if: FileManager.default.isExecutableFile(atPath: nebula.path), "run tools/nebula.sh first"), .timeLimit(.minutes(2)))
struct NebulaTests {
    let lab = URL(filePath: "/tmp/viadukt-\(UUID().uuidString.prefix(8))")

    init() throws { try FileManager.default.createDirectory(at: lab, withIntermediateDirectories: true) }
    private func cleanUp() { try? FileManager.default.removeItem(at: lab) }

    @discardableResult private func cert(_ arguments: String...) async throws -> Command.Result {
        let result = try await Command.run(nebulaCert, arguments)
        try #require(result.status == 0, "\(result.text)")
        return result
    }

    private func path(_ name: String) -> String { lab.appending(path: name).path }

    /// Creates a CA and a profile folder for each host.
    private func makeProfiles(version: String = "2", port: Int) async throws -> (lighthouse: ImportedProfile, laptop: ImportedProfile) {
        try await cert("ca", "-version", version, "-name", "Lab", "-duration", "48h", "-out-crt", path("ca.crt"), "-out-key", path("ca.key"))
        func profile(_ name: String, _ network: String, _ config: String) async throws -> ImportedProfile {
            let folder = lab.appending(path: name)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try await cert("sign", "-version", version, "-name", name, "-networks", network, "-groups", "trusted", "-ca-crt", path("ca.crt"), "-ca-key", path("ca.key"), "-out-crt", path("\(name)/host.crt"), "-out-key", path("\(name)/host.key"))
            try FileManager.default.copyItem(at: lab.appending(path: "ca.crt"), to: folder.appending(path: "ca.crt"))
            try Data(config.utf8).write(to: folder.appending(path: "config.yml"))
            return try ImportedProfile(folder: folder)
        }
        let common = "tun:\n  disabled: true\nfirewall:\n  outbound: [{port: any, proto: any, host: any}]\n  inbound: [{port: any, proto: any, host: any}]\n"
        let lighthouse = try await profile("lighthouse", "10.77.0.1/24", "pki:\n  ca: /etc/nebula/ca.crt\n  cert: /etc/nebula/host.crt\n  key: /etc/nebula/host.key\nlighthouse:\n  am_lighthouse: true\nlisten:\n  host: 127.0.0.1\n  port: \(port)\n" + common)
        let laptop = try await profile("laptop", "10.77.0.4/24", "pki:\n  ca: ca.crt\n  cert: host.crt\n  key: host.key\n  blocklist:\n    - c99d4e650533b92061b09918e838a5a0a6aaee21eed1d12fd937682865936c72\nstatic_host_map:\n  \"10.77.0.1\": [\"127.0.0.1:\(port)\"]\nlighthouse:\n  hosts: [\"10.77.0.1\"]\nlisten:\n  host: 127.0.0.1\n  port: 0\n" + common)
        return (lighthouse, laptop)
    }

    private func engine(_ name: String) -> TunnelEngine {
        TunnelEngine(folder: lab.appending(path: "run-\(name)"), nebula: nebula, version: "test") { file throws(TunnelFailure) in try CodeTrust.verify(file, requirement: CodeTrust.nebula) }
    }

    private func wait(_ engine: TunnelEngine, until condition: (TunnelStatus) -> Bool) async throws -> TunnelStatus {
        for _ in 0..<200 {
            let status = await engine.currentStatus()
            if condition(status) { return status }
            try await Task.sleep(for: .milliseconds(100))
        }
        return await engine.currentStatus()
    }

    private func pid(of engine: String) async throws -> pid_t? {
        let folder = lab.appending(path: "run-\(engine)/nebula").resolvingSymlinksInPath().path
        return pid_t(try await Command.run(URL(filePath: "/usr/bin/pgrep"), ["-f", folder]).text.split(separator: "\n").first ?? "")
    }

    @Test(arguments: ["1", "2"]) func connectsAndDisconnects(version: String) async throws {
        defer { cleanUp() }
        let port = version == "1" ? 42431 : 42439
        let (lighthouse, laptop) = try await makeProfiles(version: version, port: port)
        let a = engine("a"), b = engine("b")
        let first = await a.start(StartRequest(profile: lighthouse.profile, privateKey: lighthouse.privateKey))
        #expect(first.phase == .running)
        #expect(first.failure == nil)
        let second = await b.start(StartRequest(profile: laptop.profile, privateKey: laptop.privateKey))
        #expect(second.phase == .running)
        let status = try await wait(b) { !$0.peers.isEmpty }
        #expect(status.peers.map(\.name) == ["lighthouse"])
        #expect(status.peers.first?.addresses == ["10.77.0.1"])
        #expect(status.peers.first?.path == .direct("127.0.0.1:\(port)"))
        #expect(ConnectionState(status) == .connected)

        // The key is nowhere on the disk while Nebula runs, and the blocklist of the profile has arrived.
        let files = FileManager.default.enumerator(at: lab.appending(path: "run-b"), includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? []
        #expect(files.count >= 3)
        for file in files where file.pathExtension == "yml" { #expect(try !String(contentsOf: file, encoding: .utf8).contains("PRIVATE KEY")) }
        let log = await b.log(after: 0)
        #expect(log.contains { $0.message == "Blocklisted certificates" })
        #expect(!log.contains { ($0.message + $0.details).contains("PRIVATE KEY") })

        await b.stop()
        #expect(await b.isIdle)
        #expect(!FileManager.default.fileExists(atPath: path("run-b")))
        #expect(try await pid(of: "b") == nil)
        await a.stop()
    }

    @Test func startsAgainAfterACrash() async throws {
        defer { cleanUp() }
        let (lighthouse, _) = try await makeProfiles(port: 42432)
        let a = engine("a")
        _ = await a.start(StartRequest(profile: lighthouse.profile, privateKey: lighthouse.privateKey))
        let old = try #require(try await pid(of: "a"))
        kill(old, SIGKILL)
        #expect(try await wait(a) { $0.phase == .restarting }.phase == .restarting)
        #expect(try await wait(a) { $0.phase == .running }.phase == .running)
        #expect(try await pid(of: "a") != old)
        await a.stop()
        #expect(try await pid(of: "a") == nil)
    }

    @Test func theLatestOrderWins() async throws {
        defer { cleanUp() }
        let (lighthouse, _) = try await makeProfiles(port: 42433)
        let a = engine("a"), request = StartRequest(profile: lighthouse.profile, privateKey: lighthouse.privateKey)
        async let first = a.start(request)
        async let second = a.start(request)
        async let third = a.start(request)
        _ = await (first, second, third)
        #expect(await a.currentStatus().phase == .running)
        #expect(try await Command.run(URL(filePath: "/usr/bin/pgrep"), ["-f", lab.resolvingSymlinksInPath().appending(path: "run-a/nebula").path]).text.split(separator: "\n").count == 1)

        async let again = a.start(request)
        try await Task.sleep(for: .milliseconds(30))
        await a.stop()
        _ = await again
        #expect(await a.currentStatus() == TunnelStatus(helper: "test"))
        #expect(try await pid(of: "a") == nil)
    }

    @Test func removesWhatACrashedHelperLeftBehind() async throws {
        defer { cleanUp() }
        let (lighthouse, _) = try await makeProfiles(port: 42434)
        let a = engine("a")
        _ = await a.start(StartRequest(profile: lighthouse.profile, privateKey: lighthouse.privateKey))
        #expect(try await pid(of: "a") != nil)
        await engine("a").removeLeftovers()
        #expect(try await pid(of: "a") == nil)
        await a.stop()
    }

    @Test func passesOnNebulasReason() async throws {
        defer { cleanUp() }
        let (lighthouse, laptop) = try await makeProfiles(port: 42435)
        try await ProfileCheck.run(StartRequest(profile: laptop.profile, privateKey: laptop.privateKey), nebula: nebula)

        // The key of the other host does not belong to this certificate.
        let mixed = StartRequest(profile: laptop.profile, privateKey: lighthouse.privateKey)
        let failure = await #expect(throws: TunnelFailure.self) { try await ProfileCheck.run(mixed, nebula: nebula) }
        guard case .refused(let reason) = failure else { return #expect(Bool(false), "\(String(describing: failure))") }
        #expect(reason.contains("private key"))
        let a = engine("a"), status = await a.start(mixed)
        #expect(status.phase == .stopped)
        #expect(status.failure == .refused(reason))
        #expect(await a.isIdle)

        var broken = laptop
        broken.profile.configuration = "tun: [\n"
        await #expect(throws: TunnelFailure.self) { try await ProfileCheck.run(StartRequest(profile: broken.profile, privateKey: broken.privateKey), nebula: nebula) }
    }

    @Test func acceptsDNSSettings() async throws {
        defer { cleanUp() }
        var (_, laptop) = try await makeProfiles(port: 42436)
        laptop.profile.configuration = laptop.profile.configuration.replacing("tun:\n  disabled: true\n", with: "")
        let dns = DNSSettings(servers: ["10.77.0.53"], domains: ["home.example"])
        try await ProfileCheck.run(StartRequest(profile: laptop.profile, privateKey: laptop.privateKey, dns: dns), nebula: nebula)
        let wrong = DNSSettings(servers: ["nonsense"], domains: ["home.example"])
        await #expect(throws: TunnelFailure.self) { try await ProfileCheck.run(StartRequest(profile: laptop.profile, privateKey: laptop.privateKey, dns: wrong), nebula: nebula) }
    }

    @Test func refusesAChangedNebula() async throws {
        defer { cleanUp() }
        let (lighthouse, _) = try await makeProfiles(port: 42437)
        let changed = lab.appending(path: "changed")
        var data = try Data(contentsOf: nebula)
        data[data.count / 3] ^= 0xff
        try data.write(to: changed)
        let engine = TunnelEngine(folder: lab.appending(path: "run-x"), nebula: changed, version: "test") { file throws(TunnelFailure) in try CodeTrust.verify(file, requirement: CodeTrust.nebula) }
        let status = await engine.start(StartRequest(profile: lighthouse.profile, privateKey: lighthouse.privateKey))
        #expect(status.failure == .untrustedNebula)
        #expect(!FileManager.default.fileExists(atPath: path("run-x")))
    }

    @Test(arguments: ["1", "2"]) func readsCertificates(version: String) async throws {
        defer { cleanUp() }
        let (_, laptop) = try await makeProfiles(version: version, port: 42438)
        let own = try #require(try await Certificate.read(pem: laptop.profile.certificate, tool: nebulaCert).first)
        #expect(own.name == "laptop")
        #expect(own.addresses == ["10.77.0.4"])
        #expect(own.groups == ["trusted"])
        #expect(!own.isAuthority)
        #expect(own.validity(at: .now + 60) == .endsSoon)
        #expect(try await Certificate.read(pem: laptop.profile.authority, tool: nebulaCert).first?.isAuthority == true)
        await #expect(throws: Certificate.ReadError.self) { try await Certificate.read(pem: "nonsense", tool: nebulaCert) }
    }
}
