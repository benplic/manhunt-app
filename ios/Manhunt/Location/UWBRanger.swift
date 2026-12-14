import Foundation
#if canImport(NearbyInteraction)
import NearbyInteraction
#endif

/// One opponent the ranger may measure. Token is an archived `NIDiscoveryToken` when present.
struct UWBPeer: Equatable, Identifiable {
    var id: UUID
    var name: String
    var token: String
}

protocol UWBRanging: AnyObject {
    var onDistance: ((UUID, Double) -> Void)? { get set }
    func setPeers(_ peers: [UWBPeer])
    func localToken() -> String?
    func stop()
}

enum UWBRangers {
    /// Precise distance needs U1/U2 hardware. The simulator reports false.
    static var rangingAvailable: Bool {
        #if canImport(NearbyInteraction)
        return NISession.deviceCapabilities.supportsPreciseDistanceMeasurement
        #else
        return false
        #endif
    }

    /// `enabled` is false for the fake service and for any device where UWB is missing.
    static func make(enabled: Bool) -> UWBRanging {
        if enabled, rangingAvailable {
            return NearbyUWBRanger()
        }
        return IdleUWBRanger()
    }
}

/// Simulator, tests, and pre-UWB phones. Pulse still posts when distances are injected.
final class IdleUWBRanger: UWBRanging {
    var onDistance: ((UUID, Double) -> Void)?

    func setPeers(_ peers: [UWBPeer]) {}

    func localToken() -> String? { nil }

    func stop() {}
}

/// Unit tests inject distances without Nearby Interaction hardware.
final class FakeUWBRanger: UWBRanging {
    var onDistance: ((UUID, Double) -> Void)?
    private var peers: [UWBPeer] = []
    private var injected: [UUID: Double] = [:]

    func setPeers(_ peers: [UWBPeer]) {
        self.peers = peers
        for peer in peers {
            if let meters = injected[peer.id] {
                onDistance?(peer.id, meters)
            }
        }
    }

    /// Test hook: pretend NI measured this peer at `meters`.
    func injectDistance(id: UUID, meters: Double) {
        injected[id] = meters
        if peers.contains(where: { $0.id == id }) {
            onDistance?(id, meters)
        }
    }

    func localToken() -> String? { "fake-uwb-token" }

    func stop() {
        peers = []
        injected = [:]
    }
}

#if canImport(NearbyInteraction)
/// One NISession per peer. Discovery stays on a separate session so invalidation
/// does not rotate the published token.
final class NearbyUWBRanger: NSObject, UWBRanging, NISessionDelegate {
    static let maxPeers = 5

    var onDistance: ((UUID, Double) -> Void)?

    private var sessions: [UUID: NISession] = [:]
    private var discovery: NISession?
    private var hitLimit = false

    func localToken() -> String? {
        guard UWBRangers.rangingAvailable else { return nil }
        if discovery == nil {
            let session = NISession()
            session.delegate = self
            discovery = session
        }
        guard let token = discovery?.discoveryToken else { return nil }
        return Self.encode(token)
    }

    func setPeers(_ peers: [UWBPeer]) {
        let wanted = Array(peers.prefix(Self.maxPeers))
        let keep = Set(wanted.map(\.id))
        for (id, session) in sessions where !keep.contains(id) {
            session.invalidate()
            sessions.removeValue(forKey: id)
        }
        guard UWBRangers.rangingAvailable, !hitLimit else { return }
        for peer in wanted where sessions[peer.id] == nil {
            guard let token = Self.decode(peer.token) else { continue }
            let session = NISession()
            session.delegate = self
            sessions[peer.id] = session
            session.run(NINearbyPeerConfiguration(peerToken: token))
        }
    }

    func stop() {
        discovery?.invalidate()
        discovery = nil
        for session in sessions.values {
            session.invalidate()
        }
        sessions.removeAll()
        hitLimit = false
    }

    func session(_ session: NISession, didUpdate nearbyObjects: [NINearbyObject]) {
        guard let id = sessions.first(where: { $0.value === session })?.key,
              let distance = nearbyObjects.first?.distance
        else { return }
        onDistance?(id, Double(distance))
    }

    func session(_ session: NISession, didInvalidateWith error: Error) {
        if session === discovery {
            discovery = nil
            return
        }
        if let ni = error as? NIError, ni.code == .activeSessionsLimitExceeded {
            hitLimit = true
            for item in sessions.values {
                item.invalidate()
            }
            sessions.removeAll()
            return
        }
        sessions = sessions.filter { $0.value !== session }
    }

    private static func encode(_ token: NIDiscoveryToken) -> String? {
        guard let data = try? NSKeyedArchiver.archivedData(
            withRootObject: token,
            requiringSecureCoding: true
        ) else { return nil }
        return data.base64EncodedString()
    }

    private static func decode(_ encoded: String) -> NIDiscoveryToken? {
        guard !encoded.isEmpty,
              let data = Data(base64Encoded: encoded)
        else { return nil }
        return try? NSKeyedUnarchiver.unarchivedObject(ofClass: NIDiscoveryToken.self, from: data)
    }
}
#endif