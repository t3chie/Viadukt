import Foundation

public enum LocalNetwork {
    /// Name of the interface that already has one of these addresses. Then another Nebula or VPN is probably running.
    public static func interface(using addresses: [String]) -> String? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return nil }
        defer { freeifaddrs(list) }
        for entry in sequence(first: list, next: { $0?.pointee.ifa_next }) {
            guard let entry, let address = entry.pointee.ifa_addr, [AF_INET, AF_INET6].contains(Int32(address.pointee.sa_family)) else { continue }
            var text = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(address, socklen_t(address.pointee.sa_len), &text, socklen_t(text.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            let found = String(decoding: text.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
            if addresses.contains(String(found.prefix { $0 != "%" })) { return String(cString: entry.pointee.ifa_name) }
        }
        return nil
    }
}

public enum Ping {
    /// Round trip time to an IPv4 address, `nil` without an answer. macOS allows this without special rights.
    public static func roundTrip(to address: String, timeout: Duration = .seconds(2)) async -> Duration? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async { continuation.resume(returning: send(to: address, timeout: timeout)) }
        }
    }

    private static func send(to address: String, timeout: Duration) -> Duration? {
        var target = sockaddr_in()
        target.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        target.sin_family = sa_family_t(AF_INET)
        guard inet_pton(AF_INET, address, &target.sin_addr) == 1 else { return nil }
        let descriptor = socket(AF_INET, SOCK_DGRAM, IPPROTO_ICMP)
        guard descriptor >= 0 else { return nil }
        defer { close(descriptor) }

        // Echo request with a random payload, to tell our answer from those to other programs.
        let token = (0..<16).map { _ in UInt8.random(in: 0...255) }
        var packet: [UInt8] = [8, 0, 0, 0, token[0], token[1], 0, 1] + token
        let sum = checksum(packet)
        packet[2] = UInt8(sum >> 8)
        packet[3] = UInt8(sum & 0xff)

        let clock = ContinuousClock(), start = clock.now
        let sent = withUnsafePointer(to: &target) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { sendto(descriptor, packet, packet.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        guard sent == packet.count else { return nil }
        var buffer = [UInt8](repeating: 0, count: 1500)
        while true {
            let left = timeout - (clock.now - start)
            guard left > .zero else { return nil }
            var event = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
            guard poll(&event, 1, Int32(left / .milliseconds(1)) + 1) > 0 else { return nil }
            let count = recv(descriptor, &buffer, buffer.count, 0)
            guard count > 0 else { return nil }
            // The answer starts with the IP header, its length is in the lower half of the first byte.
            let header = Int(buffer[0] & 0x0f) * 4
            guard count >= header + packet.count, buffer[header] == 0 else { continue }
            if Array(buffer[(header + 8)..<(header + packet.count)]) == token { return clock.now - start }
        }
    }

    static func checksum(_ bytes: [UInt8]) -> UInt16 {
        var sum: UInt32 = 0
        for index in stride(from: 0, to: bytes.count, by: 2) {
            sum += UInt32(bytes[index]) << 8 | UInt32(index + 1 < bytes.count ? bytes[index + 1] : 0)
        }
        while sum > 0xffff { sum = (sum & 0xffff) + (sum >> 16) }
        return ~UInt16(sum)
    }
}
