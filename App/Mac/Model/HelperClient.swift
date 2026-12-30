import Foundation
import ViaduktKit

protocol TunnelBackend: Sendable {
    func start(_ request: StartRequest) async throws -> TunnelStatus
    func stop() async throws -> TunnelStatus
    func status() async throws -> TunnelStatus
    func log(after number: Int) async throws -> [LogLine]
    func quit() async
}

/// Talks to the helper. Both sides check the signature of the other one, so the private key goes to our own helper only.
nonisolated struct HelperClient: TunnelBackend {
    func start(_ request: StartRequest) async throws -> TunnelStatus {
        let data = try JSONEncoder().encode(request)
        return try await ask { $0.start(data, reply: $1) }
    }
    func stop() async throws -> TunnelStatus { try await ask { $0.stop(reply: $1) } }
    func status() async throws -> TunnelStatus { try await ask { $0.status(reply: $1) } }
    func log(after number: Int) async throws -> [LogLine] { try await ask { $0.log(after: number, reply: $1) } }
    func quit() async { _ = try? await send { helper, reply in helper.quit { reply(Data()) } } }

    private typealias Reply = @Sendable (Data) -> Void

    private func ask<Answer: Decodable>(_ order: @Sendable (any HelperInterface, @escaping Reply) -> Void) async throws -> Answer {
        let data: Data
        do { data = try await send(order) } catch let error as NSError where error.domain == NSCocoaErrorDomain && error.code == NSXPCConnectionInterrupted {
            // The helper ends itself when it is not needed. If that happens right now, launchd starts it again.
            data = try await send(order)
        }
        return try JSONDecoder().decode(Answer.self, from: data)
    }

    private func send(_ order: @Sendable (any HelperInterface, @escaping Reply) -> Void) async throws -> Data {
        guard let team = CodeTrust.ownTeam else { throw Problem.notSigned }
        let connection = NSXPCConnection(machServiceName: HelperIdentity.helper, options: .privileged)
        connection.remoteObjectInterface = NSXPCInterface(with: HelperInterface.self)
        connection.setCodeSigningRequirement(CodeTrust.requirement(identifier: HelperIdentity.helper, team: team))
        connection.resume()
        defer { connection.invalidate() }
        return try await withCheckedThrowingContinuation { continuation in
            let once = Once(continuation)
            let proxy = connection.remoteObjectProxyWithErrorHandler { once.resume(.failure($0)) }
            guard let helper = proxy as? any HelperInterface else { return once.resume(.failure(CocoaError(.featureUnsupported))) }
            order(helper) { once.resume(.success($0)) }
        }
    }

    /// XPC calls either the reply or the error handler. Should it ever call both, only the first one counts.
    private final class Once: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<Data, any Error>?
        init(_ continuation: CheckedContinuation<Data, any Error>) { self.continuation = continuation }

        func resume(_ result: Result<Data, any Error>) {
            let waiting = lock.withLock {
                defer { continuation = nil }
                return continuation
            }
            waiting?.resume(with: result)
        }
    }
}
