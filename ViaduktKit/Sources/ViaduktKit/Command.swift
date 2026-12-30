import Foundation

/// Runs a short command and waits for it.
enum Command {
    struct Result: Sendable {
        var status: Int32
        var output: Data
        var text: String { String(decoding: output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    static func run(_ tool: URL, _ arguments: [String], input: Data = Data()) async throws -> Result {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                let stdin = Pipe(), stdout = Pipe()
                process.executableURL = tool
                process.arguments = arguments
                process.environment = [:]
                process.standardInput = stdin
                process.standardOutput = stdout
                process.standardError = stdout
                do { try process.run() } catch { return continuation.resume(throwing: error) }
                _ = fcntl(stdin.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
                try? stdin.fileHandleForWriting.write(contentsOf: input)
                try? stdin.fileHandleForWriting.close()
                let output = (try? stdout.fileHandleForReading.readToEnd()) ?? Data()
                process.waitUntilExit()
                continuation.resume(returning: Result(status: process.terminationStatus, output: output))
            }
        }
    }
}
