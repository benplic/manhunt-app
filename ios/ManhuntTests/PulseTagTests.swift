import CoreLocation
import XCTest
@testable import Manhunt

final class PulseTagRulesTests: XCTestCase {
    func testInBubbleSortsNearestFirst() {
        let near = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
        let far = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        let sorted = PulseTagRules.inBubbleCandidates(distances: [far: 2.8, near: 1.2])
        XCTAssertEqual(sorted.map(\.0), [near, far])
        XCTAssertEqual(sorted.map(\.1), [1.2, 2.8])
    }

    func testOutOfBubbleExcluded() {
        let id = UUID()
        XCTAssertFalse(PulseTagRules.pulseEnabled(distances: [id: 3.5]))
        XCTAssertTrue(PulseTagRules.pulseEnabled(distances: [id: 3.0]))
    }

    func testScopeRadiusWidensBubble() {
        let id = UUID()
        let radius = PulseTagRules.bubbleRadiusM(scopeActive: true)
        XCTAssertEqual(radius, 8.0)
        XCTAssertFalse(PulseTagRules.pulseEnabled(distances: [id: 5.0]))
        XCTAssertTrue(
            PulseTagRules.pulseEnabled(distances: [id: 5.0], radiusM: radius)
        )
    }
}

@MainActor
final class PulseTagStoreTests: XCTestCase {
    private func incognitoSeekerStore(
        fake: FakeGameService,
        ranger: FakeUWBRanger,
        defaults: UserDefaults
    ) async throws -> (AppStore, UUID, UUID) {
        let store = AppStore(service: fake, defaults: defaults, ranger: ranger)
        store.signInPreview()
        store.createMatch(arenaID: Arena.sampleSquare().id, presetID: "incognito")
        let gameID = try XCTUnwrap(store.match?.snapshot.gameId)
        let hostID = try XCTUnwrap(fake.currentUser?.id)
        let hiderID = try XCTUnwrap(
            store.match?.snapshot.players.first { $0.playerId != hostID }?.playerId
        )
        _ = try fake.setRoleSync(gameID: gameID, playerID: hostID, role: .seeker)
        _ = try fake.setRoleSync(gameID: gameID, playerID: hiderID, role: .hider)
        store.apply(try await fake.view(gameID: gameID))
        _ = try fake.startSync(gameID: gameID)
        var active = try await fake.view(gameID: gameID)
        active.phase = MatchPhase.active
        store.apply(active)
        return (store, gameID, hiderID)
    }

    private func testDefaults() -> (UserDefaults, String) {
        let suite = "manhunt.tests.pulse.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.set(true, forKey: AppStore.safetyAcknowledgedKey)
        return (defaults, suite)
    }

    func testPulseDisabledWithoutInBubbleCandidates() async throws {
        let fake = FakeGameService()
        let ranger = FakeUWBRanger()
        let (defaults, suite) = testDefaults()
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        let (store, _, hiderID) = try await incognitoSeekerStore(
            fake: fake,
            ranger: ranger,
            defaults: defaults
        )
        ranger.injectDistance(id: hiderID, meters: 4.0)
        XCTAssertFalse(store.pulseTagEnabled)
    }

    func testConeVolumePulseSendsHeadingDeg() async throws {
        let fake = FakeGameService()
        let ranger = FakeUWBRanger()
        let (defaults, suite) = testDefaults()
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        let store = AppStore(service: fake, defaults: defaults, ranger: ranger)
        store.signInPreview()
        store.createMatch(arenaID: Arena.sampleSquare().id, presetID: "incognito")
        let coneAccepted = await store.updateLobbyRules(["tag_policy": ["volume": .string("cone")]])
        XCTAssertTrue(coneAccepted)
        let gameID = try XCTUnwrap(store.match?.snapshot.gameId)
        let hostID = try XCTUnwrap(fake.currentUser?.id)
        let hiderID = try XCTUnwrap(
            store.match?.snapshot.players.first { $0.playerId != hostID }?.playerId
        )
        _ = try fake.setRoleSync(gameID: gameID, playerID: hostID, role: .seeker)
        _ = try fake.setRoleSync(gameID: gameID, playerID: hiderID, role: .hider)
        store.apply(try await fake.view(gameID: gameID))
        _ = try fake.startSync(gameID: gameID)
        var active = try await fake.view(gameID: gameID)
        active.phase = MatchPhase.active
        store.apply(active)
        ranger.injectDistance(id: hiderID, meters: 2.0)
        let fix = CLLocation(
            coordinate: CLLocationCoordinate2D(latitude: 37.0, longitude: -122.0),
            altitude: 0,
            horizontalAccuracy: 5,
            verticalAccuracy: 5,
            course: 120,
            speed: 1,
            timestamp: Date()
        )
        store.sendFix(from: fix, isFinal: false)
        store.pulseTag()
        try await Task.sleep(nanoseconds: 80_000_000)
        XCTAssertEqual(try XCTUnwrap(fake.lastPulseHeadingDeg), 120, accuracy: 0.01)
    }

    func testBubbleVolumeOmitsHeadingDeg() async throws {
        let fake = FakeGameService()
        let ranger = FakeUWBRanger()
        let (defaults, suite) = testDefaults()
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        let (store, _, hiderID) = try await incognitoSeekerStore(
            fake: fake,
            ranger: ranger,
            defaults: defaults
        )
        ranger.injectDistance(id: hiderID, meters: 2.0)
        let fix = CLLocation(
            coordinate: CLLocationCoordinate2D(latitude: 37.0, longitude: -122.0),
            altitude: 0,
            horizontalAccuracy: 5,
            verticalAccuracy: 5,
            course: 120,
            speed: 1,
            timestamp: Date()
        )
        store.sendFix(from: fix, isFinal: false)
        store.pulseTag()
        try await Task.sleep(nanoseconds: 80_000_000)
        XCTAssertNil(fake.lastPulseHeadingDeg)
    }

    func testPulseClaimSendsInRangeCandidate() async throws {
        let fake = FakeGameService()
        let ranger = FakeUWBRanger()
        let (defaults, suite) = testDefaults()
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        let (store, _, hiderID) = try await incognitoSeekerStore(
            fake: fake,
            ranger: ranger,
            defaults: defaults
        )
        ranger.injectDistance(id: hiderID, meters: 2.0)
        XCTAssertTrue(store.pulseTagEnabled)
        store.pulseTag()
        try await Task.sleep(nanoseconds: 80_000_000)
        let sent = try XCTUnwrap(fake.lastPulseCandidates)
        XCTAssertEqual(sent.count, 1)
        XCTAssertEqual(sent[0].0, hiderID)
        XCTAssertEqual(sent[0].1, 2.0, accuracy: 0.001)
        XCTAssertEqual(store.tagMessage, "Tag accepted.")
        let hiderRow = store.match?.snapshot.players.first { $0.playerId == hiderID }
        XCTAssertEqual(hiderRow?.status, .eliminated)
    }

    func testNeedsTargetCopyForPulse() async throws {
        let fake = FakeGameService()
        let ranger = FakeUWBRanger()
        let (defaults, suite) = testDefaults()
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        let (store, gameID, hiderID) = try await incognitoSeekerStore(
            fake: fake,
            ranger: ranger,
            defaults: defaults
        )
        ranger.injectDistance(id: hiderID, meters: 2.0)
        fake.nextPulseError = ServiceError(code: .needsTarget, message: "No target.")
        store.pulseTag()
        try await Task.sleep(nanoseconds: 80_000_000)
        XCTAssertEqual(store.tagMessage, "No target.")
        _ = gameID
    }

    func testIncognitoViewFillsUWBRangerTokens() async throws {
        let fake = FakeGameService()
        let ranger = FakeUWBRanger()
        let (defaults, suite) = testDefaults()
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        let (store, _, hiderID) = try await incognitoSeekerStore(
            fake: fake,
            ranger: ranger,
            defaults: defaults
        )
        let token = String(repeating: "h", count: 20)
        var active = try await fake.view(gameID: try XCTUnwrap(store.match?.snapshot.gameId))
        active.uwbPeers = [
            UWBPeerDTO(playerId: hiderID, displayName: "Hider", token: token),
        ]
        store.apply(active)
        XCTAssertEqual(store.uwbPeers.count, 1)
        XCTAssertEqual(store.uwbPeers[0].token, token)
    }

    func testClassicTagMethodStopsRanger() throws {
        let fake = FakeGameService()
        let ranger = FakeUWBRanger()
        let (defaults, _) = testDefaults()
        let store = AppStore(service: fake, defaults: defaults, ranger: ranger)
        store.signInPreview()
        store.createMatch(arenaID: Arena.sampleSquare().id, presetID: "classic")
        var view = try XCTUnwrap(store.match?.snapshot)
        view.phase = MatchPhase.active
        view.tagMethod = "qr"
        store.apply(view)
        XCTAssertTrue(store.uwbPeers.isEmpty)
        XCTAssertTrue(store.uwbDistance.isEmpty)
    }
}