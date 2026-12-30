import SwiftUI
import ViaduktKit

extension AppModel {
    /// The state in two or three words.
    var stateTitle: String {
        if isWaitingForApproval { return String(localized: "Approval Needed") }
        return switch state {
        case .disconnected: profile == nil ? String(localized: "Not Set Up") : String(localized: "Not Connected")
        case .connecting: String(localized: "Connecting…")
        case .connected: String(localized: "Connected")
        case .noAnswer: String(localized: "No Answer")
        }
    }

    func latencyText(_ peer: Peer) -> String? {
        guard let address = peer.ipv4, let entry = latencies[address] else { return nil }
        guard let time = entry else { return String(localized: "no reply") }
        let value = time / .milliseconds(1)
        return Measurement(value: value, unit: UnitDuration.milliseconds)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(value < 10 ? 1 : 0))))
    }

    func pathText(_ peer: Peer) -> String {
        switch peer.path {
        case .direct(let remote): String(localized: "Direct, \(remote)")
        case .relayed(let relays):
            String(localized: "Through \(relays.map { relay in status.peers.first { $0.addresses.contains(relay) }?.name ?? relay }.formatted())")
        case .unknown: String(localized: "Path unknown")
        }
    }
}
