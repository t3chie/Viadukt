import Foundation
import ViaduktKit

final class Helper: NSObject, NSXPCListenerDelegate, HelperInterface, @unchecked Sendable {
    private let engine: TunnelEngine
    private let version: String
    private let lock = NSLock()
    private var lastUse = ContinuousClock.now
    // Kept alive for as long as the helper runs.
    private var listener: NSXPCListener?
    private var signals: [DispatchSourceSignal] = []

    init(version: String) {
        self.version = version
        let program = (Bundle.main.executableURL ?? URL(filePath: CommandLine.arguments[0])).resolvingSymlinksInPath()
        let contents = program.deletingLastPathComponent().deletingLastPathComponent()
        // Only root may write to /private/var/run. Without root, as in the tests, nothing there is needed.
        let base = geteuid() == 0 ? URL(filePath: "/private/var/run") : FileManager.default.temporaryDirectory
        engine = TunnelEngine(folder: base.appending(path: HelperIdentity.app), nebula: contents.appending(path: "Helpers/nebula"), version: version) {
            file throws(TunnelFailure) in try CodeTrust.verify(file, requirement: CodeTrust.nebula)
        }
    }

    func run(_ listener: NSXPCListener) {
        self.listener = listener
        // launchd sends SIGTERM when the Mac shuts down or the helper is removed. Nebula then has to clean up first.
        for number in [SIGTERM, SIGINT] {
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            source.setEventHandler { [engine] in
                Task {
                    await engine.stop()
                    exit(0)
                }
            }
            source.resume()
            signals.append(source)
        }
        Task { [self] in
            await engine.removeLeftovers()
            self.listener?.resume()
            while true {
                try? await Task.sleep(for: .seconds(5))
                if await engine.isIdle, unusedFor > .seconds(20) { exit(0) }
            }
        }
    }

    private var unusedFor: Duration { lock.withLock { ContinuousClock.now - lastUse } }
    private func used() { lock.withLock { lastUse = .now } }

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        used()
        connection.exportedInterface = NSXPCInterface(with: HelperInterface.self)
        connection.exportedObject = self
        connection.resume()
        return true
    }

    // MARK: HelperInterface

    func start(_ request: Data, reply: @escaping @Sendable (Data) -> Void) {
        used()
        guard let request = try? JSONDecoder().decode(StartRequest.self, from: request) else {
            return reply(Self.encoded(TunnelStatus(failure: .system("The request cannot be read."), helper: version)))
        }
        Task { reply(Self.encoded(await engine.start(request))) }
    }

    func stop(reply: @escaping @Sendable (Data) -> Void) {
        used()
        Task { reply(Self.encoded(await engine.stop())) }
    }

    func status(reply: @escaping @Sendable (Data) -> Void) {
        used()
        Task { reply(Self.encoded(await engine.currentStatus())) }
    }

    func log(after number: Int, reply: @escaping @Sendable (Data) -> Void) {
        used()
        Task { reply(Self.encoded(await engine.log(after: number))) }
    }

    func quit(reply: @escaping @Sendable () -> Void) {
        Task {
            await engine.stop()
            reply()
            try? await Task.sleep(for: .milliseconds(200))
            exit(0)
        }
    }

    private static func encoded(_ value: some Encodable) -> Data { (try? JSONEncoder().encode(value)) ?? Data() }
}
