import Foundation
import Network

/// DNS servers behind the tunnel that answer for certain domains only. Everything else keeps using the DNS of the network.
public struct DNSSettings: Codable, Equatable, Sendable {
    public var servers: [String]
    public var domains: [String]

    public init(servers: [String], domains: [String]) {
        self.servers = servers
        self.domains = domains
    }

    public enum Problem: Error, Equatable, Sendable {
        case noServer, noDomain
        case notAnAddress(String)
        case notADomain(String)
    }

    /// Reads what someone typed: entries separated by commas, spaces or lines.
    public init(servers: String, domains: String) throws(Problem) {
        let servers = Self.entries(servers), domains = Self.entries(domains).map(Self.normalized)
        guard !servers.isEmpty else { throw .noServer }
        guard !domains.isEmpty else { throw .noDomain }
        if let wrong = servers.first(where: { IPv4Address($0) == nil && IPv6Address($0) == nil || $0.contains("%") }) { throw .notAnAddress(wrong) }
        if let wrong = domains.first(where: { !Self.isDomain($0) }) { throw .notADomain(wrong) }
        self.init(servers: servers, domains: domains)
    }

    private static func entries(_ text: String) -> [String] {
        text.split { $0 == "," || $0 == ";" || $0.isWhitespace }.map(String.init)
    }

    /// `*.example.com`, `.example.com` and `example.com.` all mean `example.com`.
    private static func normalized(_ domain: String) -> String {
        var domain = Substring(domain.lowercased())
        if domain.hasPrefix("*.") { domain = domain.dropFirst(2) }
        if domain.hasPrefix(".") { domain = domain.dropFirst() }
        if domain.hasSuffix(".") { domain = domain.dropLast() }
        return String(domain)
    }

    private static func isDomain(_ domain: String) -> Bool {
        // Only digits and dots would be an address in the wrong field.
        guard domain.count <= 253, !domain.allSatisfy({ $0.isNumber || $0 == "." }) else { return false }
        return domain.split(separator: ".", omittingEmptySubsequences: false).allSatisfy { label in
            (1...63).contains(label.count) && !label.hasPrefix("-") && !label.hasSuffix("-")
                && label.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
        }
    }
}
