import Foundation

/// What the app shows of a Nebula certificate.
public struct Certificate: Equatable, Sendable {
    public var name: String
    /// Addresses with prefix length, such as `10.77.0.4/24`.
    public var networks: [String]
    public var groups: [String]
    public var notBefore: Date
    public var notAfter: Date
    public var isAuthority: Bool

    public init(name: String, networks: [String] = [], groups: [String] = [], notBefore: Date, notAfter: Date, isAuthority: Bool = false) {
        self.name = name
        self.networks = networks
        self.groups = groups
        self.notBefore = notBefore
        self.notAfter = notAfter
        self.isAuthority = isAuthority
    }

    /// Addresses without the prefix length.
    public var addresses: [String] { networks.map { String($0.prefix { $0 != "/" }) } }

    public enum Validity: Equatable, Sendable { case notYet, valid, endsSoon, expired }

    public func validity(at date: Date) -> Validity {
        if date < notBefore { return .notYet }
        if date >= notAfter { return .expired }
        return notAfter.timeIntervalSince(date) < 30 * 86400 ? .endsSoon : .valid
    }

    public enum ReadError: Error, Equatable { case failed(String) }

    /// Reads certificates from PEM text with Nebula's own `nebula-cert`.
    public static func read(pem: String, tool: URL) async throws -> [Certificate] {
        let result = try await Command.run(tool, ["print", "-json", "-path", "/dev/stdin"], input: Data(pem.utf8))
        guard result.status == 0 else { throw ReadError.failed(result.text) }
        return try decode(result.output)
    }

    static func decode(_ data: Data) throws -> [Certificate] {
        struct Entry: Decodable {
            struct Details: Decodable {
                var name: String
                var networks: [String]?
                var groups: [String]?
                var isCa: Bool
                var notBefore: Date
                var notAfter: Date
            }
            var details: Details
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode([Entry].self, from: data).map(\.details).map {
            Certificate(name: $0.name, networks: $0.networks ?? [], groups: $0.groups ?? [], notBefore: $0.notBefore, notAfter: $0.notAfter, isAuthority: $0.isCa)
        }
    }
}
