import Foundation
import ServiceManagement
import ViaduktKit

enum HelperState: String {
    case notRegistered = "not registered"
    case needsApproval = "needs approval in System Settings"
    case ready
}

protocol HelperRegistration {
    var state: HelperState { get }
    func register() throws
    func unregister() async throws
}

/// The helper as a background item of macOS. An administrator approves it once in System Settings.
struct HelperService: HelperRegistration {
    private var service: SMAppService { .daemon(plistName: HelperIdentity.plist) }

    var state: HelperState {
        switch service.status {
        case .enabled: .ready
        case .requiresApproval: .needsApproval
        // macOS says "not found" as well for a helper that was never registered.
        default: .notRegistered
        }
    }

    func register() throws {
        do { try service.register() } catch {
            // Registered, but not approved yet: macOS reports that as an error too.
            guard service.status == .requiresApproval || service.status == .enabled else { throw error }
        }
    }

    func unregister() async throws { try await service.unregister() }

    /// For the command line, which has nothing else to do in the meantime.
    func unregisterNow() throws { try service.unregister() }

    static func openSystemSettings() { SMAppService.openSystemSettingsLoginItems() }
}

/// Whether Viadukt opens when the user logs in. macOS keeps this setting.
enum LoginItem {
    static var isOn: Bool { SMAppService.mainApp.status == .enabled }

    static func set(_ on: Bool) throws {
        if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
    }
}
