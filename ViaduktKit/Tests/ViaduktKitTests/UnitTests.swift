import CoreGraphics
import Foundation
import Testing

@testable import ViaduktKit

@Suite struct ConfigTextTests {
    let example = """
        # Laptop
        pki:
          # The CA
          ca: /etc/nebula/ca.crt
          cert: "/etc/nebula/host.crt"   # this Mac
          key: '/etc/nebula/host.key'
          blocklist:
            - c99d4e650533b92061b09918e838a5a0a6aaee21eed1d12fd937682865936c72
          disconnect_invalid: true

        static_host_map:
          "10.77.0.1": ["vpn.example.com:4242"]
        lighthouse:
          hosts:
            - "10.77.0.1"
        """

    @Test func takesOutTheCredentialsOnly() throws {
        let text = try ConfigText(example)
        #expect(text.ca == .path("/etc/nebula/ca.crt"))
        #expect(text.cert == .path("/etc/nebula/host.crt"))
        #expect(text.key == .path("/etc/nebula/host.key"))
        #expect(!text.remaining.contains("host.key"))
        #expect(text.remaining.contains("    - c99d4e65"))
        #expect(text.remaining.contains("  disconnect_invalid: true"))
        #expect(text.remaining.contains("static_host_map:\n  \"10.77.0.1\""))
        #expect(text.remaining.contains("# Laptop"))
    }

    @Test func readsInlinePEM() throws {
        let text = try ConfigText(
            "pki:\n    ca: |\n        -----BEGIN NEBULA CERTIFICATE-----\n        abc\n\n        -----END NEBULA CERTIFICATE-----\n    key: \"-----BEGIN X PRIVATE KEY-----\\nk\\n\"\ntun:\n    mtu: 1300\n")
        #expect(text.ca == .pem("-----BEGIN NEBULA CERTIFICATE-----\nabc\n-----END NEBULA CERTIFICATE-----\n"))
        #expect(text.key == .pem("-----BEGIN X PRIVATE KEY-----\nk\n"))
        #expect(text.cert == nil)
        #expect(text.remaining == "pki:\ntun:\n    mtu: 1300\n")
    }

    @Test func leavesTheSameNamesElsewhereAlone() throws {
        let text = try ConfigText("sshd:\n  key: /tmp/a\npki:\n  key: b\n  nested:\n    key: c\nother:\n  ca: d\n")
        #expect(text.key == .path("b"))
        #expect(text.remaining == "sshd:\n  key: /tmp/a\npki:\n  nested:\n    key: c\nother:\n  ca: d\n")
    }

    @Test func understandsWindowsLineEnds() throws {
        #expect(try ConfigText("pki:\r\n  key: b\r\ntun: {}\r\n").remaining == "pki:\ntun: {}\n")
    }

    @Test(arguments: ["pki: {key: /a}", "pki: &x", "tun:\n  a: |\n    -----BEGIN NEBULA X25519 PRIVATE KEY-----\n"])
    func refusesWhatItCannotTakeApart(_ config: String) {
        #expect(throws: ImportError.unsupportedPKI) { try ConfigText(config) }
    }
}

@Suite struct ImportTests {
    let folder = FileManager.default.temporaryDirectory.appending(path: "viadukt-import-\(UUID().uuidString)")
    let certificate = "-----BEGIN NEBULA CERTIFICATE-----\nabc\n-----END NEBULA CERTIFICATE-----\n"
    let key = "-----BEGIN NEBULA X25519 PRIVATE KEY-----\nabc\n-----END NEBULA X25519 PRIVATE KEY-----\n"

    private func write(_ files: [String: String]) throws {
        try? FileManager.default.removeItem(at: folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (name, text) in files { try Data(text.utf8).write(to: folder.appending(path: name)) }
    }

    @Test func prefersFilesInTheFolderOverNamedPaths() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try write(["config.yml": "pki:\n  ca: /nowhere/my-ca.crt\n  cert: /nowhere/mac.crt\n  key: mac.key\n", "my-ca.crt": certificate, "mac.crt": certificate, "mac.key": key])
        let imported = try ImportedProfile(folder: folder)
        #expect(imported.privateKey == key)
        #expect(imported.profile.configuration == "pki:\n")
        #expect(!String(describing: imported.profile).contains("PRIVATE KEY"))
        #expect(ImportedProfile.suggestedFolder(in: [URL(filePath: "/nowhere"), folder]) == folder)
    }

    @Test func saysWhatIsMissing() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try write([:])
        #expect(throws: ImportError.noConfiguration) { try ImportedProfile(folder: folder) }
        try write(["a.yml": "", "b.yaml": ""])
        #expect(throws: ImportError.severalConfigurations) { try ImportedProfile(folder: folder) }
        try write(["config.yml": "tun: {}", "ca.crt": certificate, "host.crt": certificate])
        #expect(throws: ImportError.missing(file: "host.key")) { try ImportedProfile(folder: folder) }
        try write(["config.yml": "tun: {}", "ca.crt": certificate, "host.crt": certificate, "host.key": certificate])
        #expect(throws: ImportError.notAKey(file: "host.key")) { try ImportedProfile(folder: folder) }
        try write(["config.yml": "tun: {}", "ca.crt": certificate, "host.crt": certificate + key, "host.key": key])
        #expect(throws: ImportError.notACertificate(file: "host.crt")) { try ImportedProfile(folder: folder) }
    }
}

@Suite struct DNSTests {
    @Test func readsListsAndSpellings() throws {
        let dns = try DNSSettings(servers: "10.77.0.53, fd00::53", domains: "*.Home.example  .lan.example\ncorp.example.")
        #expect(dns.servers == ["10.77.0.53", "fd00::53"])
        #expect(dns.domains == ["home.example", "lan.example", "corp.example"])
    }

    @Test func refusesMistakes() {
        #expect(throws: DNSSettings.Problem.noServer) { try DNSSettings(servers: " ", domains: "a.example") }
        #expect(throws: DNSSettings.Problem.noDomain) { try DNSSettings(servers: "10.0.0.1", domains: "") }
        #expect(throws: DNSSettings.Problem.notAnAddress("dns.example")) { try DNSSettings(servers: "dns.example", domains: "a.example") }
        #expect(throws: DNSSettings.Problem.notADomain("10.0.0.1")) { try DNSSettings(servers: "10.0.0.1", domains: "10.0.0.1") }
        #expect(throws: DNSSettings.Problem.notADomain("a..b")) { try DNSSettings(servers: "10.0.0.1", domains: "a..b") }
        #expect(throws: DNSSettings.Problem.notADomain("a\"]")) { try DNSSettings(servers: "10.0.0.1", domains: "a\"]") }
    }
}

@Suite struct WindowPlacementTests {
    let display = CGRect(x: 0, y: 40, width: 1440, height: 820)
    let second = CGRect(x: 1440, y: 0, width: 1920, height: 1055)

    @Test func leavesAVisibleWindowAlone() {
        let frame = CGRect(x: 100, y: 100, width: 720, height: 520)
        #expect(WindowPlacement.fitted(frame, displays: [display, second], main: display) == frame)
    }

    @Test func bringsAWindowBackFromAMissingDisplay() {
        let frame = CGRect(x: 2600, y: 300, width: 720, height: 520)
        #expect(WindowPlacement.fitted(frame, displays: [display], main: display) == CGRect(x: 720, y: 300, width: 720, height: 520))
    }

    @Test func fitsAfterTheResolutionGotSmaller() {
        let small = CGRect(x: 0, y: 0, width: 1024, height: 640)
        let fitted = WindowPlacement.fitted(CGRect(x: 900, y: 500, width: 1200, height: 900), displays: [small], main: small)
        #expect(fitted == small)
    }

    @Test func choosesTheDisplayWithMostOfTheWindow() {
        let fitted = WindowPlacement.fitted(CGRect(x: 1340, y: 200, width: 720, height: 520), displays: [display, second], main: display)
        #expect(fitted == CGRect(x: 1440, y: 200, width: 720, height: 520))
    }

    @Test func keepsTheTitleBarBelowTheMenuBar() {
        let fitted = WindowPlacement.fitted(CGRect(x: 10, y: 700, width: 720, height: 520), displays: [display], main: display)
        #expect(fitted.maxY == display.maxY)
    }

    @Test func survivesWithoutADisplay() {
        let frame = CGRect(x: 5, y: 5, width: 10, height: 10)
        #expect(WindowPlacement.fitted(frame, displays: [], main: nil) == frame)
    }
}

@Suite struct StateTests {
    let peer = Peer(name: "lighthouse", addresses: ["10.77.0.1"], path: .unknown)

    @Test func runningAloneIsNotConnected() {
        let since = Date.now
        #expect(ConnectionState(TunnelStatus()) == .disconnected)
        #expect(ConnectionState(TunnelStatus(phase: .running, since: since), now: since + 5) == .connecting)
        #expect(ConnectionState(TunnelStatus(phase: .running, since: since), now: since + 20) == .noAnswer)
        #expect(ConnectionState(TunnelStatus(phase: .running, since: since, peers: [peer])) == .connected)
        #expect(ConnectionState(TunnelStatus(phase: .restarting)) == .connecting)
    }

    @Test func certificateValidity() {
        let now = Date.now, day = 86400.0
        func validity(_ from: Double, _ to: Double) -> Certificate.Validity {
            Certificate(name: "a", notBefore: now + from * day, notAfter: now + to * day).validity(at: now)
        }
        #expect(validity(1, 9) == .notYet)
        #expect(validity(-1, 300) == .valid)
        #expect(validity(-1, 29) == .endsSoon)
        #expect(validity(-9, -1) == .expired)
    }

    @Test func hostsFromTheControlSocket() throws {
        let json = """
            [{"vpnAddrs":["10.77.0.1"],"cert":{"details":{"name":"lighthouse"}},"currentRemote":"192.0.2.7:4242","currentRelaysToMe":[]},
             {"vpnAddrs":["10.77.0.9"],"cert":{"details":{"name":"nas"}},"currentRemote":"","currentRelaysToMe":["10.77.0.1"]},
             {"vpnAddrs":["10.77.0.8"],"cert":null,"currentRemote":"invalid AddrPort","currentRelaysToMe":null}]
            """
        let peers = try JSONDecoder().decode([ControlSocket.Host].self, from: Data(json.utf8)).map(\.peer)
        #expect(peers.map(\.name) == ["lighthouse", "nas", "10.77.0.8"])
        #expect(peers.map(\.path) == [.direct("192.0.2.7:4242"), .relayed(["10.77.0.1"]), .unknown])
    }
}

@Suite struct LogTests {
    @Test func readsNebulasLines() {
        let line = LogLine(id: 7, raw: #"{"time":"2026-12-30T21:29:03.949298+01:00","level":"WARN","msg":"Odd","b":[1,"x"],"a":{"c":null}}"#)
        #expect(line.level == .warning)
        #expect(line.message == "Odd")
        #expect(line.details == "a={c=–} b=[1 x]")
        #expect(abs(line.date.timeIntervalSince1970 - 1_798_662_543.949) < 0.01)
    }

    @Test func plainTextIsAnError() {
        let line = LogLine(id: 1, raw: "failed to load config: no such file")
        #expect(line.level == .error)
        #expect(line.explanation == "failed to load config: no such file")
    }
}

@Suite struct TrustTests {
    @Test func acceptsOnlyTheExpectedSigner() throws {
        // Apple's own program is signed, but by someone else.
        #expect(throws: TunnelFailure.untrustedNebula) { try CodeTrust.verify(URL(filePath: "/bin/ls"), requirement: CodeTrust.nebula) }
        #expect(throws: TunnelFailure.untrustedNebula) { try CodeTrust.verify(URL(filePath: "/nowhere"), requirement: CodeTrust.nebula) }
    }

    @Test func checksumOfAnEchoRequest() {
        #expect(Ping.checksum([8, 0, 0, 0, 0, 1, 0, 1]) == 0xf7fd)
    }

    @Test func findsAUsedAddress() {
        #expect(LocalNetwork.interface(using: ["127.0.0.1"]) == "lo0")
        #expect(LocalNetwork.interface(using: ["203.0.113.77"]) == nil)
    }
}
