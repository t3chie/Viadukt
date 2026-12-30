import AppKit
import SwiftUI
import Testing
import ViaduktKit

@testable import Viadukt

nonisolated private let folder = ProcessInfo.processInfo.environment["SCREENSHOTS"].map { URL(filePath: $0) }

/// Pictures for the README, docs/ and the website, only when `SCREENSHOTS` names a folder. The interface is the real one,
/// the network is invented. See README.md.
@Suite(.enabled(if: folder != nil), .serialized) struct Screenshots {
    @Test func takeAll() async throws {
        let lab = try Lab()
        defer { lab.remove() }
        let backend = FakeBackend()
        backend.answer.since = .now - 5400
        backend.answer.peers = [
            Peer(name: "lighthouse", addresses: ["10.77.0.1"], path: .direct("192.0.2.10:4242")),
            Peer(name: "home-gateway", addresses: ["10.77.0.2"], path: .direct("198.51.100.23:4242")),
            Peer(name: "nas", addresses: ["10.77.0.20"], path: .relayed(["10.77.0.1"]))
        ]
        let messages: [(LogLine.Level, String, String)] = [
            (.info, "Nebula interface is active", "build=1.12.0 interface=utun8 networks=[10.77.0.4/24]"),
            (.info, "Handshake message received", "certName=lighthouse from={direct=192.0.2.10:4242} vpnAddrs=[10.77.0.1]"),
            (.warning, "Failed to resolve hostname", "hostname=vpn.example.com"),
            (.info, "Handshake message received", "certName=home-gateway from={direct=198.51.100.23:4242} vpnAddrs=[10.77.0.2]"),
            (.info, "Handshake message received", "certName=nas from={relay=10.77.0.1} vpnAddrs=[10.77.0.20]")
        ]
        backend.lines = messages.enumerated().map { LogLine(id: $0.offset + 1, date: .now - 5400 + Double($0.offset * 7), level: $0.element.0, message: $0.element.1, details: $0.element.2) }
        let settings = AppSettings(defaults: temporaryDefaults())
        settings.registeredBuild = AppVersion.label
        settings.usesDNS = true
        settings.dnsServers = "10.77.0.53"
        settings.dnsDomains = "home.example"
        let times: [String: Duration] = ["10.77.0.1": .milliseconds(18), "10.77.0.2": .milliseconds(31), "10.77.0.20": .milliseconds(44)]
        let helper = FakeHelper(.notRegistered)
        let model = AppModel(settings: settings, backend: backend, helper: helper, storage: FakeStorage(), programs: Lab.programs, ping: { times[$0] })

        try drawAsActive()
        let window = SettingsWindow(model: model)
        window.show(.profile)
        let shown = try #require(window.window)
        shown.setFrameAutosaveName("")
        shown.setContentSize(Theme.Size.window)
        shown.center()
        settings.usesDNS = false
        try await save(shown, "setup")
        settings.usesDNS = true
        await model.importProfile(from: lab.folder)
        window.show(.connection)
        try await save(shown, "disconnected")
        await model.connect()
        try await save(shown, "approval")
        helper.state = .ready
        await model.refresh()
        try #require(model.problem == nil && model.state == .connected)
        await model.refresh()
        for section in SettingsSection.allCases {
            window.show(section)
            try await save(shown, section.rawValue)
        }
        shown.appearance = NSAppearance(named: .darkAqua)
        window.show(.connection)
        try await save(shown, "connection-dark")
        model.problem = .addressInUse("10.77.0.4", interface: "utun10")
        try await save(shown, "problem")
        model.problem = nil
        shown.close()
        try saveMenu(MenuBuilder(model: model, showSettings: { _ in }).items())
    }

    /// Only the window in front has colored controls. Nobody should have to keep their hands off the Mac for that.
    private func drawAsActive() throws {
        let yes = imp_implementationWithBlock({ _ in true } as @convention(block) (AnyObject) -> Bool)
        for name in ["isKeyWindow", "isMainWindow", "_hasActiveAppearance", "_hasKeyAppearance", "_hasMainAppearance"] {
            guard let method = class_getInstanceMethod(NSWindow.self, Selector((name))) else { continue }
            method_setImplementation(method, yes)
        }
        try method_setImplementation(#require(class_getInstanceMethod(NSApplication.self, #selector(getter: NSApplication.isActive))), yes)
    }

    private func save(_ window: NSWindow, _ name: String) async throws {
        try await Task.sleep(for: .milliseconds(900))
        try write(capture([UInt32(window.windowNumber)]), name)
    }

    /// An open menu holds up everything else, so a timer inside its event loop takes the picture and closes it.
    private func saveMenu(_ items: [NSMenuItem]) throws {
        nonisolated(unsafe) let menu = NSMenu()
        menu.items = items
        nonisolated(unsafe) var image: CGImage?
        let timer = Timer(timeInterval: 0.8, repeats: false) { _ in
            MainActor.assumeIsolated {
                let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[CFString: Any]] ?? []
                let own = list.filter { $0[kCGWindowOwnerPID] as? pid_t == getpid() && $0[kCGWindowLayer] as? Int == NSWindow.Level.popUpMenu.rawValue }
                image = own.compactMap { $0[kCGWindowNumber] as? UInt32 }.first.flatMap { try? capture([$0]) }
                menu.cancelTrackingWithoutAnimation()
            }
        }
        RunLoop.main.add(timer, forMode: .eventTracking)
        let screen = try #require(NSScreen.main).visibleFrame
        menu.popUp(positioning: nil, at: NSPoint(x: screen.midX, y: screen.maxY - 40), in: nil)
        try write(#require(image), "menu")
    }

    /// The window server draws what `cacheDisplay` leaves out. An app may always capture its own windows this way. The SDK hides
    /// the function in favour of ScreenCaptureKit, which would ask for access to the whole screen.
    private func capture(_ windows: [UInt32]) throws -> CGImage {
        typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        let symbol = try #require(dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"))
        let onlyThisWindow: UInt32 = 1 << 3, withoutShadow: UInt32 = 1 << 0
        return try #require(unsafeBitCast(symbol, to: Capture.self)(.null, onlyThisWindow, windows[0], withoutShadow)).takeRetainedValue()
    }

    private func write(_ image: CGImage, _ name: String) throws {
        let folder = try #require(folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])).write(to: folder.appending(path: "\(name).png"))
    }
}
