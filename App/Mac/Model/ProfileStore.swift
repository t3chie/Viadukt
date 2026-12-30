import Foundation
import Security
import ViaduktKit

protocol ProfileStorage {
    func load() -> Profile?
    func privateKey() throws -> String
    func save(_ imported: ImportedProfile) throws
    func remove() throws
}

/// Keeps the profile in Application Support and its private key in the keychain.
struct ProfileStore: ProfileStorage {
    var file = URL.applicationSupportDirectory.appending(path: "Viadukt/profile.json")
    var service = "de.nextproject.viadukt"

    private var item: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: "nebula-private-key"]
    }

    func load() -> Profile? {
        (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Profile.self, from: $0) }
    }

    func privateKey() throws -> String {
        var result: CFTypeRef?
        let status = SecItemCopyMatching(item.merging([kSecReturnData: true]) { $1 } as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data, let key = String(data: data, encoding: .utf8) else { throw Problem.keyMissing(Self.text(status)) }
        return key
    }

    func save(_ imported: ImportedProfile) throws {
        let key = Data(imported.privateKey.utf8)
        var status = SecItemUpdate(item as CFDictionary, [kSecValueData: key] as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(item.merging([kSecValueData: key, kSecAttrLabel: "Viadukt"]) { $1 } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw Problem.keyNotSaved(Self.text(status)) }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try JSONEncoder().encode(imported.profile).write(to: file, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }

    func remove() throws {
        let status = SecItemDelete(item as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Problem.system(Self.text(status)) }
        if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
    }

    private static func text(_ status: OSStatus) -> String { SecCopyErrorMessageString(status, nil) as String? ?? "\(status)" }
}
