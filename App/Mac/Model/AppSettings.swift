import Foundation
import Observation

enum AppLocation: String, CaseIterable, Identifiable {
    case menuBar, dock, both

    var id: Self { self }
    var showsDockIcon: Bool { self != .menuBar }
    var showsMenuBarIcon: Bool { self != .dock }
}

/// What the user has chosen. Changes are saved at once.
@Observable
final class AppSettings {
    @ObservationIgnored private let defaults: UserDefaults

    var location: AppLocation { didSet { defaults.set(location.rawValue, forKey: "location") } }
    var connectsOnLaunch: Bool { didSet { defaults.set(connectsOnLaunch, forKey: "connectsOnLaunch") } }
    var disconnectsOnQuit: Bool { didSet { defaults.set(disconnectsOnQuit, forKey: "disconnectsOnQuit") } }
    var usesDNS: Bool { didSet { defaults.set(usesDNS, forKey: "usesDNS") } }
    /// As typed, `DNSSettings` reads it.
    var dnsServers: String { didSet { defaults.set(dnsServers, forKey: "dnsServers") } }
    var dnsDomains: String { didSet { defaults.set(dnsDomains, forKey: "dnsDomains") } }
    /// The build whose helper was registered last. After an update macOS wants to have it registered again.
    @ObservationIgnored var registeredBuild: String? {
        get { defaults.string(forKey: "registeredBuild") }
        set { defaults.set(newValue, forKey: "registeredBuild") }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        location = defaults.string(forKey: "location").flatMap(AppLocation.init) ?? .menuBar
        connectsOnLaunch = defaults.bool(forKey: "connectsOnLaunch")
        disconnectsOnQuit = defaults.object(forKey: "disconnectsOnQuit") as? Bool ?? true
        usesDNS = defaults.bool(forKey: "usesDNS")
        dnsServers = defaults.string(forKey: "dnsServers") ?? ""
        dnsDomains = defaults.string(forKey: "dnsDomains") ?? ""
    }
}
