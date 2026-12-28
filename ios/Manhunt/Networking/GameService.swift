import Foundation

/// Client contract for REST game actions. Fake and live implementations share it.
protocol GameService: AnyObject {
    var joinCalls: Int { get }

    func signIn(displayName: String, installationId: String, age: Int) async throws -> AuthOut
    func signInWithApple(
        identityToken: String,
        displayName: String?,
        nonce: String,
        age: Int
    ) async throws -> AuthOut
    func logout(refreshToken: String?) async throws
    func me() async throws -> UserDTO
    func deleteAccount() async throws
    func registerDeviceToken(_ token: String) async throws
    func arenas() async throws -> [Arena]
    func createArena(_ arena: Arena) async throws -> Arena
    func updateArena(_ arena: Arena) async throws -> Arena
    func deleteArena(id: UUID) async throws
    func createGame(arenaID: UUID, presetID: String, overrides: [String: [String: RuleValue]]) async throws -> PlayerViewDTO
    func timeline(gameID: UUID) async throws -> [TimelineEventDTO]
    func join(code: String) async throws -> PlayerViewDTO
    func randomizeRoles(gameID: UUID, seekerCount: Int) async throws -> PlayerViewDTO
    func setRole(gameID: UUID, playerID: UUID, role: PlayerRole) async throws -> PlayerViewDTO
    /// Host-only, lobby-only. Server answers NOT_HOST or WRONG_PHASE otherwise.
    func updateRules(gameID: UUID, overrides: [String: [String: RuleValue]]) async throws -> PlayerViewDTO
    /// Host-only, lobby-only. Resizes the play circle (the server caps it at 3,000 m).
    func setLobbyRadius(gameID: UUID, radiusM: Double) async throws -> PlayerViewDTO
    func start(gameID: UUID) async throws -> PlayerViewDTO
    func pause(gameID: UUID) async throws -> PlayerViewDTO
    func resume(gameID: UUID) async throws -> PlayerViewDTO
    func end(gameID: UUID) async throws -> PlayerViewDTO
    func rematch(gameID: UUID) async throws -> PlayerViewDTO
    func leave(gameID: UUID) async throws
    func removePlayer(gameID: UUID, playerID: UUID) async throws -> PlayerViewDTO
    func undoTag(gameID: UUID) async throws -> PlayerViewDTO
    func ackSafety(gameID: UUID) async throws -> PlayerViewDTO
    func taunt(gameID: UUID) async throws -> PlayerViewDTO
    func view(gameID: UUID) async throws -> PlayerViewDTO
    func claimQR(gameID: UUID, token: String) async throws -> PlayerViewDTO
    func claimPulse(
        gameID: UUID,
        candidates: [(UUID, Double)],
        windupS: Double?,
        headingDeg: Double?
    ) async throws -> PlayerViewDTO
    func purchase(
        gameID: UUID,
        powerID: String,
        extra: [String: Double],
        targetPlayerId: String?,
        zoneId: String?
    ) async throws -> PlayerViewDTO
    func demo(gameID: UUID, action: String, params: [String: RuleValue]) async throws -> PlayerViewDTO
    func listBuiltInPresets() async throws -> [BuiltInPresetDTO]
    func fetchModules() async throws -> [VisualModule]
    func savePreset(name: String, modules: [String: [String: RuleValue]]) async throws -> SavedPresetDTO
    func updatePreset(id: String, name: String, modules: [String: [String: RuleValue]]) async throws -> SavedPresetDTO
    func deletePreset(id: String) async throws
    func savedPresets() async throws -> [SavedPresetDTO]
    func refresh(refreshToken: String) async throws -> AuthOut
    func blockPlayer(playerID: UUID) async throws
}

/// Row from `GET /v1/presets` (classic, incognito, …).
struct BuiltInPresetDTO: Codable, Equatable, Identifiable {
    var id: String
    var name: String
    var blurb: String?
    var family: String?
    var modules: [String: [String: RuleValue]]
}

struct SavedPresetDTO: Codable, Equatable, Identifiable {
    var id: String
    var name: String
    var modules: [String: [String: RuleValue]]
}

struct SavePresetBody: Encodable {
    var name: String
    var modules: [String: [String: RuleValue]]
}
