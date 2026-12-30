import Foundation

/// Everything the helper needs to start Nebula. It holds the private key: never write it to a file or a log.
public struct StartRequest: Codable, Equatable, Sendable {
    public var configuration: String
    public var authority: String
    public var certificate: String
    public var privateKey: String
    public var dns: DNSSettings?

    public init(profile: Profile, privateKey: String, dns: DNSSettings? = nil) {
        configuration = profile.configuration
        authority = profile.authority
        certificate = profile.certificate
        self.privateKey = privateKey
        self.dns = dns
    }
}

/// Another host of the network with an open tunnel.
public struct Peer: Codable, Equatable, Identifiable, Sendable {
    /// How the packets get there.
    public enum Path: Codable, Equatable, Sendable {
        case direct(String)
        /// Overlay addresses of the relays.
        case relayed([String])
        case unknown
    }

    public var name: String
    public var addresses: [String]
    public var path: Path
    public var id: String { addresses.first ?? name }

    public init(name: String, addresses: [String], path: Path) {
        self.name = name
        self.addresses = addresses
        self.path = path
    }
}

public enum TunnelFailure: Error, Codable, Equatable, Sendable {
    /// The Nebula program in the app is missing or not the one its makers signed.
    case untrustedNebula
    /// Nebula refused to start and said why.
    case refused(String)
    case timedOut
    case system(String)
}

public struct TunnelStatus: Codable, Equatable, Sendable {
    public enum Phase: String, Codable, Sendable { case stopped, starting, running, restarting }

    public var phase: Phase
    public var since: Date?
    public var interface: String?
    public var peers: [Peer]
    public var failure: TunnelFailure?
    /// Version of the helper, such as `1.2.0r37`.
    public var helper: String

    public init(phase: Phase = .stopped, since: Date? = nil, interface: String? = nil, peers: [Peer] = [], failure: TunnelFailure? = nil, helper: String = "") {
        self.phase = phase
        self.since = since
        self.interface = interface
        self.peers = peers
        self.failure = failure
        self.helper = helper
    }
}

/// What the app shows. A running Nebula alone is no connection: at least one other host has to answer.
public enum ConnectionState: Equatable, Sendable {
    case disconnected, connecting, connected
    /// Nebula runs, but nobody answers.
    case noAnswer

    public init(_ status: TunnelStatus, now: Date = .now) {
        switch status.phase {
        case .stopped: self = .disconnected
        case .starting, .restarting: self = .connecting
        case .running:
            if !status.peers.isEmpty {
                self = .connected
            } else {
                self = now.timeIntervalSince(status.since ?? now) < 15 ? .connecting : .noAnswer
            }
        }
    }

    public var isActive: Bool { self != .disconnected }
}

/// The interface between app and helper. Messages travel as JSON, so that both sides share plain Swift types.
@objc public protocol HelperInterface {
    /// `request` is a `StartRequest`, the reply a `TunnelStatus`.
    func start(_ request: Data, reply: @escaping @Sendable (Data) -> Void)
    func stop(reply: @escaping @Sendable (Data) -> Void)
    func status(reply: @escaping @Sendable (Data) -> Void)
    /// The reply is `[LogLine]`, newer than the given number.
    func log(after number: Int, reply: @escaping @Sendable (Data) -> Void)
    /// Stops Nebula and ends the helper, so that an updated one can take over.
    func quit(reply: @escaping @Sendable () -> Void)
}

public enum HelperIdentity {
    public static let app = "de.nextproject.viadukt"
    /// Bundle ID, name of the Mach service and label of the launchd job.
    public static let helper = "de.nextproject.viadukt.helper"
    public static let plist = "\(helper).plist"
}
