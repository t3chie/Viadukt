import Foundation

/// Runs Nebula: prepares its files, starts and stops it, starts it again after a crash and reports its state.
///
/// In the helper this is root, so it runs only a private copy of Nebula that has passed the signature check.
public actor TunnelEngine {
    private let folder: URL
    private let source: URL
    private let version: String
    private let verify: @Sendable (URL) throws(TunnelFailure) -> Void

    private var program: URL { folder.appending(path: "nebula") }
    private var control: ControlSocket { ControlSocket(path: folder.appending(path: "ctl.sock").path) }

    /// Kept while the connection is wanted, to start again after a crash.
    private var request: StartRequest?
    private var process: Process?
    /// The previous Nebula on its way out. The next one has to wait for it, both would use the same address.
    private var ending: Task<Void, Never>?
    /// Every order gets a ticket. Whoever has waited checks whether it is still the latest and otherwise leaves the field.
    private var ticket = 0
    private var orders = 0
    private var status: TunnelStatus
    private var crashes = 0
    private var log: [LogLine] = []
    private var lastNumber = 0

    /// - Parameters:
    ///   - folder: private folder for the running copy, created and removed by the engine.
    ///   - nebula: the program in the app.
    public init(folder: URL, nebula: URL, version: String, verify: @escaping @Sendable (URL) throws(TunnelFailure) -> Void) {
        self.folder = folder
        source = nebula
        self.version = version
        self.verify = verify
        status = TunnelStatus(helper: version)
    }

    public var isIdle: Bool { orders == 0 && status.phase == .stopped }

    public func start(_ request: StartRequest) async -> TunnelStatus {
        orders += 1
        defer { orders -= 1 }
        ticket += 1
        let mine = ticket
        self.request = request
        crashes = 0
        status = TunnelStatus(phase: .starting, helper: version)
        await endCurrent()
        guard ticket == mine else { return currentStatus() }
        do throws(TunnelFailure) {
            try prepare()
            try await launch(request, mine)
        } catch {
            // Stopped or replaced in the meantime: that is no failure.
            guard ticket == mine else { return currentStatus() }
            await stop()
            status.failure = error
        }
        return currentStatus()
    }

    @discardableResult
    public func stop() async -> TunnelStatus {
        orders += 1
        defer { orders -= 1 }
        ticket += 1
        let mine = ticket
        request = nil
        status = TunnelStatus(helper: version)
        await endCurrent()
        if ticket == mine { try? FileManager.default.removeItem(at: folder) }
        return status
    }

    private func endCurrent() async {
        if let running = process {
            process = nil
            ending = Task { await Self.end(running) }
        }
        await ending?.value
    }

    public func currentStatus() -> TunnelStatus {
        var status = status
        if status.phase == .running { status.peers = (try? control.peers()) ?? [] }
        return status
    }

    public func log(after number: Int) -> [LogLine] { log.filter { $0.id > number } }

    /// Ends a Nebula that an earlier helper has left behind, for example after a crash.
    public func removeLeftovers() async {
        // Not `resolvingSymlinksInPath`: it hides the leading /private, the system does not.
        guard process == nil, let resolved = realpath(program.path, nil) else { return }
        let path = String(cString: resolved)
        free(resolved)
        for pid in Self.processes(running: path) {
            kill(pid, SIGTERM)
            for _ in 0..<50 where kill(pid, 0) == 0 { try? await Task.sleep(for: .milliseconds(100)) }
            kill(pid, SIGKILL)
        }
    }

    // MARK: Start

    private func prepare() throws(TunnelFailure) {
        do {
            try? FileManager.default.removeItem(at: folder)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        } catch { throw .system(error.localizedDescription) }
        // Check the copy, not the original: anyone who may change the app could swap that one after the check.
        guard copyfile(source.path, program.path, nil, copyfile_flags_t(COPYFILE_DATA | COPYFILE_EXCL)) == 0, chmod(program.path, 0o500) == 0 else {
            throw .untrustedNebula
        }
        try verify(program)
    }

    /// Returns once Nebula answers, or early if another order has come in.
    private func launch(_ request: StartRequest, _ mine: Int) async throws(TunnelFailure) {
        let config = try ConfigFolder(at: folder.appending(path: "config"), request: request, socket: folder.appending(path: "ctl.sock"))

        let process = Process()
        let output = Pipe()
        process.executableURL = program
        process.arguments = ["-config", config.url.path]
        process.currentDirectoryURL = folder
        process.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = output
        process.terminationHandler = { _ in
            Task {
                // The last lines are still on their way.
                try? await Task.sleep(for: .milliseconds(200))
                await self.ended(mine)
            }
        }
        let (chunks, continuation) = AsyncStream.makeStream(of: Data.self)
        output.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                continuation.finish()
            } else {
                continuation.yield(data)
            }
        }
        Task { await self.collect(chunks) }

        do { try process.run() } catch { throw .system(error.localizedDescription) }
        self.process = process
        let firstLine = lastNumber

        do throws(TunnelFailure) { try await config.deliver { process.isRunning } } catch {
            throw await explain(error, process, since: firstLine)
        }
        let deadline = ContinuousClock.now + .seconds(15)
        while ticket == mine {
            guard process.isRunning else { throw await explain(.timedOut, process, since: firstLine) }
            if let device = try? control.device() {
                status = TunnelStatus(phase: .running, since: .now, interface: device.name, helper: version)
                return
            }
            guard ContinuousClock.now < deadline else { throw .timedOut }
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    /// Nebula names the reason in its log before it gives up.
    private func explain(_ failure: TunnelFailure, _ process: Process, since number: Int) async -> TunnelFailure {
        guard !process.isRunning else { return failure }
        try? await Task.sleep(for: .milliseconds(200))
        guard let line = log.last(where: { $0.id > number && $0.level == .error }) else { return failure }
        return .refused(line.explanation)
    }

    /// Called when Nebula has ended. Starts it again unless that was intended.
    private func ended(_ launched: Int) async {
        guard ticket == launched, let request, status.phase == .running else { return }
        if let since = status.since, Date.now.timeIntervalSince(since) > 60 { crashes = 0 }
        process = nil
        status = TunnelStatus(phase: .restarting, helper: version)
        while true {
            crashes += 1
            ticket += 1
            let mine = ticket
            try? await Task.sleep(for: restartDelay(crashes))
            guard ticket == mine else { return }
            do throws(TunnelFailure) {
                return try await launch(request, mine)
            } catch {
                guard ticket == mine else { return }
                await endCurrent()
                guard ticket == mine else { return }
                status = TunnelStatus(phase: .restarting, failure: error, helper: version)
            }
        }
    }

    /// 2, 4, 8 seconds and so on, at most a minute.
    private func restartDelay(_ crashes: Int) -> Duration { .seconds(min(60, 1 << min(crashes, 6))) }

    // MARK: Log

    private func collect(_ chunks: AsyncStream<Data>) async {
        var rest = Data()
        for await chunk in chunks {
            rest.append(chunk)
            while let end = rest.firstIndex(of: UInt8(ascii: "\n")) {
                add(String(decoding: rest[..<end], as: UTF8.self))
                rest = Data(rest[rest.index(after: end)...])
            }
        }
        if !rest.isEmpty { add(String(decoding: rest, as: UTF8.self)) }
    }

    private func add(_ raw: String) {
        guard !raw.isEmpty else { return }
        lastNumber += 1
        log.append(LogLine(id: lastNumber, raw: raw))
        if log.count > 600 { log.removeFirst(100) }
    }

    // MARK: Processes

    /// Asks nicely first, because Nebula then removes its DNS settings and says goodbye to the other hosts.
    private static func end(_ process: Process) async {
        guard process.isRunning else { return }
        process.terminate()
        for _ in 0..<100 where process.isRunning { try? await Task.sleep(for: .milliseconds(50)) }
        if process.isRunning { kill(process.processIdentifier, SIGKILL) }
    }

    private static func processes(running path: String) -> [pid_t] {
        var pids = [pid_t](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 64)
        let count = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size)))
        return pids.prefix(max(count, 0)).filter { pid in
            var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
            guard pid > 0, proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return false }
            return String(decoding: buffer.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self) == path
        }
    }
}
