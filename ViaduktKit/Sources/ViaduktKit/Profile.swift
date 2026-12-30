import Foundation

/// What Viadukt keeps of an imported Nebula profile. The private key is not part of it, it belongs in the keychain.
public struct Profile: Codable, Equatable, Sendable {
    /// The configuration without certificate and key.
    public var configuration: String
    /// One or more CA certificates, PEM.
    public var authority: String
    /// The certificate of this Mac, PEM.
    public var certificate: String
    public var importedAt: Date

    public init(configuration: String, authority: String, certificate: String, importedAt: Date) {
        self.configuration = configuration
        self.authority = authority
        self.certificate = certificate
        self.importedAt = importedAt
    }
}

public enum ImportError: Error, Equatable, Sendable {
    case noConfiguration
    case severalConfigurations
    case unreadable(file: String)
    case missing(file: String)
    case unsupportedPKI
    case notACertificate(file: String)
    case notAKey(file: String)
}

/// Reads a folder with a Nebula configuration, certificates and key.
public struct ImportedProfile: Equatable, Sendable {
    public var profile: Profile
    public var privateKey: String

    /// Folders where Nebula profiles usually are.
    public static let usualFolders = ["/opt/homebrew/etc/nebula", "/usr/local/etc/nebula", "/etc/nebula"].map { URL(filePath: $0, directoryHint: .isDirectory) }

    /// The first usual folder that has a configuration this user may read.
    public static func suggestedFolder(in folders: [URL] = usualFolders) -> URL? {
        folders.first { (try? configurationFile(in: $0)).map { FileManager.default.isReadableFile(atPath: $0.path) } == true }
    }

    public init(folder: URL, now: Date = .now) throws(ImportError) {
        let text = try ConfigText(Self.read(Self.configurationFile(in: folder)))
        let authority = try Self.credential(text.ca, fallback: "ca.crt", in: folder)
        let certificate = try Self.credential(text.cert, fallback: "host.crt", in: folder)
        let key = try Self.credential(text.key, fallback: "host.key", in: folder)
        guard authority.text.contains("-----BEGIN NEBULA CERTIFICATE") else { throw .notACertificate(file: authority.name) }
        guard certificate.text.contains("-----BEGIN NEBULA CERTIFICATE") else { throw .notACertificate(file: certificate.name) }
        guard key.text.contains("PRIVATE KEY-----") else { throw .notAKey(file: key.name) }
        // A mixed up file would put the key where the certificate belongs, and that one is not kept in the keychain.
        guard !authority.text.contains("PRIVATE KEY-----") else { throw .notACertificate(file: authority.name) }
        guard !certificate.text.contains("PRIVATE KEY-----") else { throw .notACertificate(file: certificate.name) }
        profile = Profile(configuration: text.remaining, authority: authority.text, certificate: certificate.text, importedAt: now)
        privateKey = key.text
    }

    private static func configurationFile(in folder: URL) throws(ImportError) -> URL {
        for name in ["config.yml", "config.yaml"] {
            let file = folder.appending(path: name)
            if FileManager.default.fileExists(atPath: file.path) { return file }
        }
        let found = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { ["yml", "yaml"].contains($0.pathExtension.lowercased()) && !$0.lastPathComponent.hasPrefix(".") }
        guard let file = found.first else { throw .noConfiguration }
        guard found.count == 1 else { throw .severalConfigurations }
        return file
    }

    /// A file next to the configuration wins over the path named in it, so that a copied folder works anywhere.
    private static func credential(_ credential: ConfigText.Credential?, fallback: String, in folder: URL) throws(ImportError) -> (text: String, name: String) {
        var candidates = [folder.appending(path: fallback)]
        switch credential {
        case .pem(let text): return (text, "config.yml")
        case .path(let path):
            let named = path.hasPrefix("/") ? URL(filePath: path) : folder.appending(path: path)
            candidates = [folder.appending(path: named.lastPathComponent), named]
        case nil: break
        }
        guard let file = candidates.first(where: { FileManager.default.fileExists(atPath: $0.path) }) else {
            throw .missing(file: candidates[0].lastPathComponent)
        }
        return (try read(file), file.lastPathComponent)
    }

    private static func read(_ file: URL) throws(ImportError) -> String {
        guard let handle = try? FileHandle(forReadingFrom: file), let data = try? handle.read(upToCount: 1 << 20),
            let text = String(data: data, encoding: .utf8)
        else { throw .unreadable(file: file.lastPathComponent) }
        return text
    }
}
