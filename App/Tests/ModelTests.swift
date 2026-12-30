import AppKit
import Foundation
import Testing
import ViaduktKit

@testable import Viadukt

@Suite struct ModelTests {
    let peer = Peer(name: "lighthouse", addresses: ["10.77.0.1"], path: .direct("192.0.2.10:4242"))

    @Test func importsConnectsAndRemoves() async throws {
        let lab = try Lab()
        defer { lab.remove() }
        let backend = FakeBackend(), storage = FakeStorage(), model = makeModel(backend: backend, storage: storage)
        await model.importProfile(from: lab.folder)
        #expect(model.problem == nil)
        #expect(model.certificate?.name == "macbook")
        #expect(model.authority?.name == "Example Network")
        #expect(storage.stored?.key.contains("PRIVATE KEY") == true)
        #expect(storage.stored?.profile.configuration.contains("host.key") == false)

        backend.answer.peers = [peer]
        await model.connect()
        #expect(model.problem == nil)
        #expect(model.state == .connected)
        #expect(backend.request?.privateKey == storage.stored?.key)
        #expect(backend.request?.dns == nil)
        await model.disconnect()
        #expect(model.state == .disconnected)
        #expect(backend.orders == ["start", "stop"])
        await model.removeProfile()
        #expect(storage.stored == nil)
        #expect(model.certificate == nil)
    }

    @Test func importsNothingThatNebulaRefuses() async throws {
        let lab = try Lab(), other = try Lab(name: "other")
        defer { lab.remove(); other.remove() }
        let key = lab.folder.appending(path: "host.key")
        try FileManager.default.removeItem(at: key)
        try FileManager.default.copyItem(at: other.folder.appending(path: "host.key"), to: key)
        let storage = FakeStorage(), model = makeModel(storage: storage)
        await model.importProfile(from: lab.folder)
        guard case .profileRefused(let reason) = model.problem else { return #expect(Bool(false), "\(String(describing: model.problem))") }
        #expect(!reason.isEmpty)
        #expect(!reason.contains("PRIVATE KEY-----"))
        #expect(storage.stored == nil)
    }

    @Test func waitsForApprovalAndThenConnects() async throws {
        let lab = try Lab()
        defer { lab.remove() }
        let backend = FakeBackend(), helper = FakeHelper(.notRegistered), model = makeModel(backend: backend, helper: helper)
        await model.importProfile(from: lab.folder)
        await model.connect()
        #expect(helper.orders == ["register"])
        #expect(model.isWaitingForApproval)
        #expect(backend.orders.isEmpty)
        await model.refresh()
        #expect(backend.orders.isEmpty)
        helper.state = .ready
        await model.refresh()
        #expect(!model.isWaitingForApproval)
        #expect(backend.orders == ["start"])
    }

    @Test func registersTheHelperAgainAfterAnUpdate() async throws {
        let lab = try Lab()
        defer { lab.remove() }
        let backend = FakeBackend(), helper = FakeHelper(), model = makeModel(backend: backend, helper: helper)
        await model.importProfile(from: lab.folder)
        model.settings.registeredBuild = "0.0.1r1"
        await model.connect()
        #expect(helper.orders == ["unregister", "register"])
        #expect(backend.orders == ["quit", "start"])
        #expect(model.settings.registeredBuild == AppVersion.label)
        await model.connect()
        #expect(helper.orders.count == 2)
    }

    @Test func saysWhyItDoesNotConnect() async throws {
        let lab = try Lab()
        defer { lab.remove() }
        let backend = FakeBackend(), model = makeModel(backend: backend)
        await model.importProfile(from: lab.folder)

        model.settings.usesDNS = true
        await model.connect()
        #expect(model.problem == .dns(.noServer))
        model.settings.dnsServers = "10.77.0.53"
        model.settings.dnsDomains = "home.example"
        backend.answer = TunnelStatus(failure: .refused("no route"))
        await model.connect()
        #expect(model.problem == .refused("no route"))
        #expect(model.state == .disconnected)
        #expect(backend.request?.dns == DNSSettings(servers: ["10.77.0.53"], domains: ["home.example"]))
    }

    @Test func noticesThatTheConnectionHasEnded() async throws {
        let lab = try Lab()
        defer { lab.remove() }
        let backend = FakeBackend(), model = makeModel(backend: backend)
        await model.importProfile(from: lab.folder)
        backend.answer.peers = [peer]
        await model.connect()
        backend.answer = TunnelStatus()
        await model.refresh()
        #expect(model.state == .disconnected)
        #expect(model.problem == .interrupted(nil))
    }

    @Test func menuOffersWhatIsPossible() async throws {
        let lab = try Lab()
        defer { lab.remove() }
        let backend = FakeBackend(), model = makeModel(backend: backend)
        func titles() -> [String] { MenuBuilder(model: model, showSettings: { _ in }).items().map(\.title) }
        #expect(!titles().contains(String(localized: "Connect")))
        await model.importProfile(from: lab.folder)
        #expect(titles().contains(String(localized: "Connect")))
        backend.answer.peers = [peer]
        await model.connect()
        #expect(titles().contains(String(localized: "Disconnect")))
        #expect(titles().contains("lighthouse"))
    }

    @Test func remembersTheSettings() {
        let defaults = temporaryDefaults(), settings = AppSettings(defaults: defaults)
        #expect(settings.location == .menuBar)
        #expect(settings.disconnectsOnQuit)
        settings.location = .both
        settings.disconnectsOnQuit = false
        #expect(AppSettings(defaults: defaults).location == .both)
        #expect(!AppSettings(defaults: defaults).disconnectsOnQuit)
    }

    /// Uses the real keychain, with an entry of its own.
    @Test func keepsTheKeyInTheKeychainOnly() throws {
        let lab = try Lab()
        defer { lab.remove() }
        let store = ProfileStore(file: lab.folder.appending(path: "store/profile.json"), service: "de.nextproject.viadukt.tests.\(UUID().uuidString)")
        defer { try? store.remove() }
        let imported = try ImportedProfile(folder: lab.folder)
        try store.save(imported)
        try store.save(imported)
        #expect(store.load() == imported.profile)
        #expect(try store.privateKey() == imported.privateKey)
        #expect(try !String(contentsOf: store.file, encoding: .utf8).contains("PRIVATE KEY"))
        #expect(try FileManager.default.attributesOfItem(atPath: store.file.path)[.posixPermissions] as? Int == 0o600)
        try store.remove()
        #expect(store.load() == nil)
        #expect(throws: Problem.self) { try store.privateKey() }
    }
}

@Suite(.serialized) struct WindowTests {
    private let key = "NSWindow Frame \(SettingsWindow.name)"

    private func isVisible(_ window: NSWindow) -> Bool { NSScreen.screens.contains { $0.visibleFrame.contains(window.frame) } }

    /// The saved position is on a display that is gone, or was made for a higher resolution.
    @Test(arguments: ["9000 9000 760 560 9000 9000 1920 1080 ", "-4000 -3000 760 560 -4000 -3000 1920 1080 ", "100 100 9000 7000 0 0 9999 9999 "])
    func opensWhereItCanBeSeen(_ saved: String) throws {
        try #require(!NSScreen.screens.isEmpty)
        let old = UserDefaults.standard.string(forKey: key)
        defer { UserDefaults.standard.set(old, forKey: key) }
        UserDefaults.standard.set(saved, forKey: key)
        let settings = SettingsWindow(model: makeModel())
        settings.show()
        let window = try #require(settings.window)
        defer { window.close() }
        #expect(isVisible(window), "\(window.frame)")

        // And again when it was moved away while open.
        window.setFrameOrigin(NSPoint(x: 20000, y: 20000))
        NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: NSApp)
        #expect(isVisible(window), "\(window.frame)")
    }

    @Test func openingTheRunningAppShowsTheSettings() throws {
        let old = UserDefaults.standard.string(forKey: key)
        defer { UserDefaults.standard.set(old, forKey: key) }
        let delegate = try #require(NSApp.delegate)
        let before = Set(NSApp.windows.filter(\.isVisible))
        #expect(delegate.applicationShouldHandleReopen?(NSApp, hasVisibleWindows: false) == false)
        let window = try #require(NSApp.windows.first { $0.isVisible && !before.contains($0) })
        #expect(window.delegate is SettingsWindow)
        #expect(isVisible(window))
        window.close()
    }
}
