import Foundation
import ViaduktKit

/// Everything that can go wrong, in words. First what has happened, then what to do about it.
nonisolated enum Problem: Error, Equatable {
    case profile(ImportError)
    case profileRefused(String)
    case certificateUnreadable(String)
    case certificateExpired(Date)
    case keyMissing(String), keyNotSaved(String)
    case dns(DNSSettings.Problem)
    case addressInUse(String, interface: String)
    case refused(String)
    case untrustedNebula, timedOut
    case interrupted(String?)
    case helper(String)
    case moveToApplications, notSigned
    case system(String)

    init(_ failure: TunnelFailure) {
        self =
            switch failure {
            case .untrustedNebula: .untrustedNebula
            case .refused(let reason): .refused(reason)
            case .timedOut: .timedOut
            case .system(let text): .system(text)
            }
    }

    init(_ error: any Error) {
        self =
            switch error {
            case let problem as Problem: problem
            case let failure as TunnelFailure: Problem(failure)
            case let error as ImportError: .profile(error)
            case let error as DNSSettings.Problem: .dns(error)
            default: .system(error.localizedDescription)
            }
    }

    var message: String {
        switch self {
        case .profile(let error): error.message
        case .profileRefused: String(localized: "Nebula does not accept this profile, so nothing was imported. Check the configuration or ask whoever gave it to you.")
        case .certificateUnreadable: String(localized: "The certificate cannot be read. Import the profile again.")
        case .certificateExpired(let date): String(localized: "The certificate ended on \(date.formatted(date: .long, time: .omitted)). Import a profile with a new one.")
        case .keyMissing: String(localized: "The private key is not in the keychain. Import the profile again.")
        case .keyNotSaved: String(localized: "The private key could not be saved in the keychain, so nothing was imported. Unlock the keychain and try again.")
        case .dns(let problem): problem.message
        case .addressInUse(let address, let interface): String(localized: "\(interface) already uses the address \(address). Another Nebula is probably running. Stop it, then connect again.")
        case .refused: String(localized: "Nebula could not start. Check the profile and the log.")
        case .untrustedNebula: String(localized: "The Nebula program in this app is missing or was changed, so it was not started. Install Viadukt again.")
        case .timedOut: String(localized: "Nebula did not start in time. Try again and look at the log if it happens again.")
        case .interrupted: String(localized: "The connection has ended unexpectedly. Connect again and look at the log if it happens again.")
        case .helper: String(localized: "The helper does not answer. Remove it in the settings under General and connect again to set it up anew.")
        case .moveToApplications: String(localized: "Viadukt is not in the Applications folder, and macOS only allows the helper from there. Move the app and open it again.")
        case .notSigned: String(localized: "This build of Viadukt is not signed, so the helper does not trust it. Install a signed version.")
        case .system: String(localized: "That did not work. The details say why.")
        }
    }

    /// What the system or Nebula said, in its own words.
    var details: String? {
        switch self {
        case .profileRefused(let text), .certificateUnreadable(let text), .keyMissing(let text), .keyNotSaved(let text), .refused(let text), .helper(let text), .system(let text): text.isEmpty ? nil : text
        case .interrupted(let text): text
        default: nil
        }
    }
}

nonisolated extension ImportError {
    var message: String {
        switch self {
        case .noConfiguration: String(localized: "There is no config.yml in this folder. Choose the folder with the configuration, the certificates and the key.")
        case .severalConfigurations: String(localized: "There are several configurations in this folder. Name the right one config.yml.")
        case .unreadable(let file): String(localized: "\(file) cannot be read. Check its permissions in the Finder.")
        case .missing(let file): String(localized: "\(file) is missing. Put it in the folder next to the configuration.")
        case .unsupportedPKI: String(localized: "Viadukt cannot read the section “pki” of the configuration. Write ca, cert and key on a line each, as in the example that comes with Nebula.")
        case .notACertificate(let file): String(localized: "\(file) is not a Nebula certificate.")
        case .notAKey(let file): String(localized: "\(file) is not a private key for Nebula.")
        }
    }
}

nonisolated extension DNSSettings.Problem {
    var message: String {
        switch self {
        case .noServer: String(localized: "Enter the address of a DNS server.")
        case .noDomain: String(localized: "Enter a domain.")
        case .notAnAddress(let text): String(localized: "“\(text)” is not an IP address.")
        case .notADomain(let text): String(localized: "“\(text)” is not a domain.")
        }
    }
}
