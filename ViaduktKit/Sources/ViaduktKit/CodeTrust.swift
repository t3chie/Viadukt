import Foundation
import Security

/// Decides which programs app and helper trust, by their code signature.
public enum CodeTrust {
    /// Nebula as signed by its makers, Defined Networking.
    public static let nebula = requirement(identifier: "net.defined.nebula", team: "576H3XS7FP")

    /// A program with this identifier, signed with the Developer ID of this team. A build for development does not count,
    /// because a debugger could take it over.
    public static func requirement(identifier: String, team: String) -> String {
        "anchor apple generic and identifier \"\(identifier)\" and certificate 1[field.1.2.840.113635.100.6.2.6] exists"
            + " and certificate leaf[field.1.2.840.113635.100.6.1.13] exists and certificate leaf[subject.OU] = \"\(team)\""
    }

    /// The team that signed the running program. `nil` without a real signature.
    public static let ownTeam: String? = {
        var code: SecCode?
        var file: SecStaticCode?
        var info: CFDictionary?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code,
            SecCodeCopyStaticCode(code, [], &file) == errSecSuccess, let file,
            SecCodeCopySigningInformation(file, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess
        else { return nil }
        return (info as? [String: Any])?[kSecCodeInfoTeamIdentifier as String] as? String
    }()

    /// Throws unless the file is complete, unchanged and meets the requirement.
    public static func verify(_ file: URL, requirement text: String) throws(TunnelFailure) {
        var code: SecStaticCode?
        var requirement: SecRequirement?
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate)
        guard SecStaticCodeCreateWithPath(file as CFURL, [], &code) == errSecSuccess, let code,
            SecRequirementCreateWithString(text as CFString, [], &requirement) == errSecSuccess, let requirement,
            SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess
        else { throw .untrustedNebula }
    }
}
