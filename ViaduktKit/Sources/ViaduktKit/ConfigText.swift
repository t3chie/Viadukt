import Foundation

/// A Nebula configuration with the credentials taken out of its `pki` section.
///
/// The app supplies certificate and key itself, so that the key never has to be stored in a file. Everything else in the
/// configuration stays exactly as it was, including comments and the blocklist. This is no YAML parser: it only understands
/// the `pki` section in the block style that Nebula's own example uses, and refuses anything else instead of guessing.
public struct ConfigText: Equatable, Sendable {
    public enum Credential: Equatable, Sendable {
        case path(String)
        case pem(String)
    }

    /// The configuration without `ca`, `cert` and `key`.
    public private(set) var remaining: String
    public private(set) var ca: Credential?
    public private(set) var cert: Credential?
    public private(set) var key: Credential?

    public init(_ text: String) throws(ImportError) {
        var lines = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var kept: [String] = []
        var insidePKI = false
        var childIndent: Int?

        while !lines.isEmpty {
            let line = lines.removeFirst()
            let content = line.trimmingCharacters(in: .whitespaces)
            let isEmpty = content.isEmpty || content.hasPrefix("#")

            if !isEmpty, Self.indent(line) == 0 {
                insidePKI = false
                if let value = Self.value(of: "pki", in: content) {
                    guard value.isEmpty else { throw .unsupportedPKI }
                    insidePKI = true
                    childIndent = nil
                }
            } else if insidePKI, !isEmpty {
                let indent = Self.indent(line)
                if childIndent == nil { childIndent = indent }
                if indent == childIndent, let (name, value) = Self.credential(in: content) {
                    let credential = Self.read(value, indent: indent, following: &lines)
                    switch name {
                    case "ca": ca = credential
                    case "cert": cert = credential
                    default: key = credential
                    }
                    continue
                }
            }
            kept.append(line)
        }
        remaining = kept.joined(separator: "\n")
        // Whatever this parser has missed: a private key must never end up in the stored configuration.
        guard !remaining.contains("PRIVATE KEY-----") else { throw .unsupportedPKI }
    }

    private static func indent(_ line: String) -> Int { line.prefix { $0 == " " }.count }

    /// The rest of the line after `name:`, without a comment. `nil` if the line has another key.
    private static func value(of name: String, in content: String) -> String? {
        for spelling in [name, "\"\(name)\"", "'\(name)'"] where content.hasPrefix(spelling) {
            let rest = content.dropFirst(spelling.count).drop { $0 == " " }
            guard rest.first == ":" else { continue }
            return withoutComment(rest.dropFirst().trimmingCharacters(in: .whitespaces))
        }
        return nil
    }

    private static func credential(in content: String) -> (String, String)? {
        for name in ["ca", "cert", "key"] {
            if let value = value(of: name, in: content) { return (name, value) }
        }
        return nil
    }

    private static func withoutComment(_ value: String) -> String {
        if value.hasPrefix("#") { return "" }
        guard let first = value.first else { return value }
        if first == "\"" || first == "'" {
            guard let end = value.dropFirst().firstIndex(of: first) else { return value }
            return String(value[...end])
        }
        guard let comment = value.range(of: " #") else { return value }
        return value[..<comment.lowerBound].trimmingCharacters(in: .whitespaces)
    }

    private static func read(_ value: String, indent: Int, following lines: inout [String]) -> Credential? {
        if value.hasPrefix("|") || value.hasPrefix(">") {
            var block: [String] = []
            while let line = lines.first, line.trimmingCharacters(in: .whitespaces).isEmpty || Self.indent(line) > indent {
                block.append(lines.removeFirst().trimmingCharacters(in: .whitespaces))
            }
            return .pem(block.filter { !$0.isEmpty }.joined(separator: "\n") + "\n")
        }
        var plain = value
        if let quote = value.first, quote == "\"" || quote == "'", value.count > 1, value.last == quote {
            plain = String(value.dropFirst().dropLast())
            if quote == "\"" { plain = plain.replacingOccurrences(of: "\\n", with: "\n") }
        }
        if plain.isEmpty { return nil }
        return plain.contains("-----BEGIN") ? .pem(plain) : .path(plain)
    }
}
