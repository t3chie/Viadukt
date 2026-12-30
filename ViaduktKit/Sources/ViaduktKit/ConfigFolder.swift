import Foundation

/// The folder Nebula reads its configuration from.
///
/// Nebula merges all files of a folder in alphabetical order, later ones win. The first is the imported configuration. The
/// second has certificate, key and the settings of the app. It is a named pipe: Nebula reads it once, and the key is never
/// on the disk.
struct ConfigFolder {
    let url: URL
    private var pipe: URL { url.appending(path: "90-viadukt.yml") }
    private let additions: Data

    init(at url: URL, request: StartRequest, socket: URL?) throws(TunnelFailure) {
        self.url = url
        additions = Data(Self.additions(request, socket: socket).utf8)
        do {
            try? FileManager.default.removeItem(at: url)
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            let profile = url.appending(path: "10-profile.yml")
            guard FileManager.default.createFile(atPath: profile.path, contents: Data(request.configuration.utf8), attributes: [.posixPermissions: 0o600]) else {
                throw CocoaError(.fileWriteUnknown)
            }
        } catch { throw .system(error.localizedDescription) }
        guard mkfifo(pipe.path, 0o600) == 0 else { throw .system(String(cString: strerror(errno))) }
    }

    /// Hands over certificate and key as soon as Nebula opens the pipe.
    func deliver(while isWaiting: () -> Bool) async throws(TunnelFailure) {
        defer { unlink(pipe.path) }
        let deadline = ContinuousClock.now + .seconds(10)
        var descriptor: Int32 = -1
        while descriptor < 0 {
            // Without a reader this fails with ENXIO instead of waiting forever.
            descriptor = open(pipe.path, O_WRONLY | O_NONBLOCK)
            if descriptor < 0 {
                guard isWaiting(), ContinuousClock.now < deadline else { throw .timedOut }
                try? await Task.sleep(for: .milliseconds(10))
            }
        }
        defer { close(descriptor) }
        _ = fcntl(descriptor, F_SETNOSIGPIPE, 1)
        var rest = additions[...]
        while !rest.isEmpty {
            let written = rest.withUnsafeBytes { write(descriptor, $0.baseAddress, $0.count) }
            if written > 0 {
                rest = rest.dropFirst(written)
            } else {
                guard errno == EAGAIN || errno == EINTR, isWaiting(), ContinuousClock.now < deadline else { throw .timedOut }
                try? await Task.sleep(for: .milliseconds(10))
            }
        }
    }

    /// Nebula ignores `false`, `0` and empty values here if the imported configuration sets something else, so this only turns things on.
    static func additions(_ request: StartRequest, socket: URL?) -> String {
        func block(_ name: String, _ pem: String) -> String {
            "  \(name): |\n" + pem.split(whereSeparator: \.isNewline).map { "    \($0)\n" }.joined()
        }
        var text = "pki:\n" + block("ca", request.authority) + block("cert", request.certificate) + block("key", request.privateKey)
        text += "logging:\n  format: json\n"
        if let socket { text += "local_api:\n  control:\n    enabled: true\n    socket: \(quoted(socket.path))\n" }
        // With the same identity every time, Nebula also removes DNS settings that a crash has left behind.
        text += "dns:\n  identity: viadukt\n"
        if let dns = request.dns {
            text += "  enabled: true\n  nameservers: [\(dns.servers.map(quoted).joined(separator: ", "))]\n"
            text += "  match_domains: [\(dns.domains.map(quoted).joined(separator: ", "))]\n"
        }
        return text
    }

    /// A JSON string is a valid YAML string as well.
    private static func quoted(_ text: String) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        return String(decoding: (try? encoder.encode(text)) ?? Data("\"\"".utf8), as: UTF8.self)
    }
}

public enum ProfileCheck {
    /// Lets Nebula test a profile without connecting: does the key belong to the certificate, does it understand every setting?
    public static func run(_ request: StartRequest, nebula: URL) async throws(TunnelFailure) {
        let folder = FileManager.default.temporaryDirectory.appending(path: "viadukt-check-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let config = try ConfigFolder(at: folder, request: request, socket: nil)
        // Nebula prints the whole configuration including the key when it is content. Only a refusal is looked at.
        async let result = Command.run(nebula, ["-test", "-config", folder.path])
        let finished = Finished()
        async let delivery: Result<Void, TunnelFailure> = {
            do throws(TunnelFailure) { return .success(try await config.deliver { !finished.value }) } catch { return .failure(error) }
        }()
        let outcome: Command.Result
        do { outcome = try await result } catch {
            finished.value = true
            throw .system(error.localizedDescription)
        }
        finished.value = true
        _ = await delivery
        guard outcome.status != 0 else { return }
        let lines = outcome.text.split(whereSeparator: \.isNewline).map { LogLine(id: 0, raw: String($0)) }.filter { $0.level == .error }
        throw .refused(lines.last?.explanation ?? "")
    }

    private final class Finished: @unchecked Sendable {
        private let lock = NSLock()
        private var done = false
        var value: Bool {
            get { lock.withLock { done } }
            set { lock.withLock { done = newValue } }
        }
    }
}

extension LogLine {
    /// The message with the reason that Nebula adds as a field.
    var explanation: String {
        guard let range = details.range(of: "error=") else { return message }
        return message + ": " + details[range.upperBound...]
    }
}
