import Foundation

/// Asks a running Nebula about its state. One JSON object per line in each direction, see `localapi` in Nebula's source.
struct ControlSocket: Sendable {
    let path: String

    struct Failure: Error { var message: String }

    struct Device: Decodable { var name: String }

    func device() throws -> Device { try ask("device-info") }

    func peers() throws -> [Peer] {
        let hosts: [Host]? = try ask("list-hostmap")
        return (hosts ?? []).map(\.peer)
    }

    struct Host: Decodable {
        struct Cert: Decodable {
            struct Details: Decodable { var name: String }
            var details: Details
        }
        var vpnAddrs: [String]
        var cert: Cert?
        var currentRemote: String?
        var currentRelaysToMe: [String]?

        var peer: Peer {
            // Nebula leaves the address out while the packets go through a relay.
            let remote = currentRemote.flatMap { $0.isEmpty || $0.hasPrefix("invalid") ? nil : $0 }
            let relays = currentRelaysToMe ?? []
            let path: Peer.Path = if let remote { .direct(remote) } else if !relays.isEmpty { .relayed(relays) } else { .unknown }
            return Peer(name: cert?.details.name ?? vpnAddrs.first ?? "", addresses: vpnAddrs, path: path)
        }
    }

    private struct Answer<Value: Decodable>: Decodable {
        var result: Value?
        var error: String?
    }

    private func ask<Value: Decodable>(_ command: String) throws -> Value {
        let data = try exchange(Data("{\"version\":1,\"command\":\"\(command)\"}\n".utf8))
        let answer = try JSONDecoder().decode(Answer<Value>.self, from: data)
        guard let result = answer.result else { throw Failure(message: answer.error ?? "no result") }
        return result
    }

    private func exchange(_ request: Data) throws -> Data {
        func check(_ result: Int) throws { if result < 0 { throw Failure(message: String(cString: strerror(errno))) } }
        let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        try check(Int(descriptor))
        defer { close(descriptor) }
        var timeout = timeval(tv_sec: 2, tv_usec: 0)
        setsockopt(descriptor, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(descriptor, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        var on: Int32 = 1
        setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))

        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let room = MemoryLayout.size(ofValue: address.sun_path)
        guard path.utf8.count < room else { throw Failure(message: "socket path too long") }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path.utf8) }
        try check(Int(withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(descriptor, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }))
        try check(request.withUnsafeBytes { write(descriptor, $0.baseAddress, $0.count) })

        var answer = Data(), buffer = [UInt8](repeating: 0, count: 65536)
        while answer.last != UInt8(ascii: "\n") {
            let count = read(descriptor, &buffer, buffer.count)
            try check(count)
            if count == 0 { break }
            answer.append(contentsOf: buffer[..<count])
        }
        return answer
    }
}
