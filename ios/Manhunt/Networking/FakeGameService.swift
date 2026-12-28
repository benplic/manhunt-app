import Foundation

/// In-memory server for UI tests and screenshots. PARK42 is the Classic sample; MERC42 is Incognito.
@MainActor
final class FakeGameService: GameService {
    /// Reserved sample join codes (mirrors server); rematch must not reuse these.
    private static let reservedSampleCodes: Set<String> = ["PARK42", "MERC42"]
    private(set) var joinCalls = 0
    private(set) var leaveCalls = 0
    private(set) var lastLocationFlag: String?
    /// How many `final` fixes were sent. Tests use it to prove the last fix is not repeated.
    private(set) var finalFlagCount = 0
    private(set) var lastDeviceToken: String?
    private(set) var appleSignIns = 0
    private(set) var refreshCalls = 0
    private(set) var signInCalls = 0
    private(set) var deleteAccountCalls = 0
    private(set) var lastSignInDisplayName: String?
    /// Power ids the fake accepted, in order. Tests assert a purchase reached the service.
    private(set) var purchasedPowers: [String] = []
    private(set) var lastSignInAge: Int?
    private var signedIn: UserDTO?

    var currentUser: UserDTO? { signedIn }
    private(set) var storedArenas: [Arena]
    private var games: [UUID: FakeGame] = [:]
    private var presetsSaved: [SavedPresetDTO] = []
    private(set) var lastCreatePresetID: String?
    private(set) var lastCreateOverrides: [String: [String: RuleValue]]?
    private(set) var lastPulseCandidates: [(UUID, Double)]?
    private(set) var lastPulseWindupS: Double?
    private(set) var lastPulseHeadingDeg: Double?
    /// When set, the next pulse claim throws this error.
    var nextPulseError: ServiceError?
    private var issuedRefresh = "fake-refresh"
    /// The known park lobby, created on init so join("park42") works before create.
    private let park = UUID(uuidString: "00000000-0000-0000-0000-00000000ABCD")!
    /// Incognito mall sample lobby; join("merc42") works before create.
    private let merc = UUID(uuidString: "00000000-0000-0000-0000-00000000ABCE")!

    init(arenas: [Arena] = FakeGameService.seedArenas()) {
        storedArenas = arenas
        games[park] = FakeGame(
            id: park,
            joinCode: "PARK42",
            youAreHost: false,
            players: [
                FakePlayer(id: UUID(), name: "Jordan Blake", role: .seeker, isHost: true),
                FakePlayer(id: UUID(), name: "Quinn Adler", role: .hider, isHost: false),
            ],
            demoEnabled: true
        )
        games[merc] = FakeGame(
            id: merc,
            joinCode: "MERC42",
            youAreHost: false,
            players: [
                FakePlayer(id: UUID(), name: "Jordan Blake", role: .seeker, isHost: true),
                FakePlayer(id: UUID(), name: "Quinn Adler", role: .hider, isHost: false),
            ],
            tagMethod: "uwb_pulse",
            demoEnabled: true,
            virtualLocation: DemoPointDTO(lat: 40.7348, lon: -73.8688)
        )
    }

    nonisolated static func seedArenas() -> [Arena] {
        [Arena.sampleSquare(), Arena.riversideSample(), Arena.schoolyardSample()]
    }

    func signIn(displayName: String, installationId: String, age: Int) async throws -> AuthOut {
        _ = installationId
        lastSignInAge = age
        if age < 13 {
            throw ServiceError(
                code: .tooYoung,
                message: "TagSprint is not available for people under 13."
            )
        }
        if !DisplayNameRules.isAllowed(displayName) {
            throw ServiceError(code: .nameBlocked, message: "That display name is not allowed.")
        }
        return signInSync(displayName)
    }

    func signInWithApple(
        identityToken: String,
        displayName: String?,
        nonce: String,
        age: Int
    ) async throws -> AuthOut {
        if age < 13 {
            throw ServiceError(
                code: .tooYoung,
                message: "TagSprint is not available for people under 13."
            )
        }
        appleSignIns += 1
        _ = identityToken
        _ = nonce
        return signInSync(displayName ?? "")
    }

    func registerDeviceToken(_ token: String) async throws {
        lastDeviceToken = token
    }

    func recordLocationFlag(_ flag: String) {
        lastLocationFlag = flag
        if flag == "final" { finalFlagCount += 1 }
    }

    @discardableResult
    func signInSync(_ displayName: String) -> AuthOut {
        signInCalls += 1
        lastSignInDisplayName = displayName
        let user = UserDTO(id: signedIn?.id ?? UUID(), displayName: displayName)
        signedIn = user
        issuedRefresh = "fake-refresh-\(user.id.uuidString.prefix(8))"
        return AuthOut(
            accessToken: "fake",
            expiresAt: "2099-01-01T00:00:00Z",
            user: user,
            refreshToken: issuedRefresh
        )
    }

    func logout(refreshToken: String?) async throws {
        _ = refreshToken
    }

    func me() async throws -> UserDTO {
        guard let signedIn else {
            throw ServiceError(code: .unauthorized, message: "Not signed in.")
        }
        return signedIn
    }

    func deleteAccount() async throws {
        deleteAccountCalls += 1
        signedIn = nil
    }

    func blockPlayer(playerID: UUID) async throws {}

    func refresh(refreshToken: String) async throws -> AuthOut {
        refreshCalls += 1
        guard refreshToken == issuedRefresh, let user = signedIn else {
            throw ServiceError(code: .unauthorized, message: "Refresh rejected.")
        }
        issuedRefresh = "fake-refresh-rotated-\(refreshCalls)"
        return AuthOut(
            accessToken: "fake-rotated-\(refreshCalls)",
            expiresAt: "2099-01-01T00:00:00Z",
            user: user,
            refreshToken: issuedRefresh
        )
    }

    func arenas() async throws -> [Arena] { storedArenas }

    /// Next createArena throws this and then clears it. Tests use it for a visible save failure.
    var nextArenaError: ServiceError?

    func createArena(_ arena: Arena) async throws -> Arena {
        if let nextArenaError {
            self.nextArenaError = nil
            throw nextArenaError
        }
        storedArenas.append(arena)
        return arena
    }

    func updateArena(_ arena: Arena) async throws -> Arena {
        guard let index = storedArenas.firstIndex(where: { $0.id == arena.id }) else {
            throw ServiceError(code: .arenaNotFound, message: "Arena not found.")
        }
        storedArenas[index] = arena
        return arena
    }

    func deleteArena(id: UUID) async throws {
        guard storedArenas.contains(where: { $0.id == id }) else {
            throw ServiceError(code: .arenaNotFound, message: "Arena not found.")
        }
        storedArenas.removeAll { $0.id == id }
    }

    func createGame(
        arenaID: UUID,
        presetID: String,
        overrides: [String: [String: RuleValue]]
    ) async throws -> PlayerViewDTO {
        lastCreatePresetID = presetID
        lastCreateOverrides = overrides
        return try createGameSync(arenaID: arenaID, presetID: presetID, overrides: overrides)
    }

    func createGameSync(
        arenaID: UUID,
        presetID: String,
        overrides: [String: [String: RuleValue]] = [:]
    ) throws -> PlayerViewDTO {
        lastCreatePresetID = presetID
        lastCreateOverrides = overrides
        guard storedArenas.contains(where: { $0.id == arenaID }) else {
            throw ServiceError(code: .arenaNotFound, message: "Arena not found.")
        }
        let id = UUID()
        let you = signedIn?.displayName ?? "You"
        var game = FakeGame(
            id: id,
            joinCode: JoinCode.generate(using: &rng),
            youAreHost: true,
            players: [
                FakePlayer(id: signedIn?.id ?? UUID(), name: you, role: .unassigned, isHost: true),
                FakePlayer(id: UUID(), name: "Riley Chen", role: .unassigned, isHost: false),
            ]
        )
        if presetID == "incognito" {
            game.tagMethod = "uwb_pulse"
        }
        games[id] = game
        return game.view()
    }

    func join(code: String) async throws -> PlayerViewDTO {
        try joinSync(code: code)
    }

    func joinSync(code: String) throws -> PlayerViewDTO {
        joinCalls += 1
        let normalized = JoinCode.normalize(code)
        // A rematch lobby reuses the ended game's code, so prefer the live game.
        // Falling back to an ended one keeps the old lookup behavior for existing tests.
        let live = games.values.first(where: { $0.joinCode == normalized && $0.phase != .ended })
        guard let game = live ?? games.values.first(where: { $0.joinCode == normalized }) else {
            throw ServiceError(code: .gameNotFound, message: "No game is using that code.")
        }
        return game.view()
    }

    func randomizeRoles(gameID: UUID, seekerCount: Int) async throws -> PlayerViewDTO {
        try randomizeRolesSync(gameID: gameID, seekerCount: seekerCount)
    }

    func randomizeRolesSync(gameID: UUID, seekerCount: Int) throws -> PlayerViewDTO {
        guard var game = games[gameID] else { throw ServiceError(code: .gameNotFound, message: "") }
        let assigned = RoleAssigner.assign(
            playerIDs: game.players.map(\.id),
            seekerCount: seekerCount,
            using: &rng
        )
        for index in game.players.indices {
            game.players[index].role = assigned[game.players[index].id] ?? .unassigned
        }
        game.rolesShuffleSeq += 1
        games[gameID] = game
        return game.view()
    }

    func setRole(gameID: UUID, playerID: UUID, role: PlayerRole) async throws -> PlayerViewDTO {
        try setRoleSync(gameID: gameID, playerID: playerID, role: role)
    }

    func setRoleSync(gameID: UUID, playerID: UUID, role: PlayerRole) throws -> PlayerViewDTO {
        guard var game = games[gameID] else { throw ServiceError(code: .gameNotFound, message: "") }
        guard game.players.contains(where: { $0.isHost && $0.id == signedIn?.id }) else {
            throw ServiceError(code: .notHost, message: "Only the host can do that.")
        }
        guard role == .hider || role == .seeker else {
            throw ServiceError(code: .validationFailed, message: "Role must be hider or seeker.")
        }
        guard let index = game.players.firstIndex(where: { $0.id == playerID }) else {
            throw ServiceError(code: .notAMember, message: "")
        }
        game.players[index].role = role
        games[gameID] = game
        return game.view()
    }

    func start(gameID: UUID) async throws -> PlayerViewDTO {
        try startSync(gameID: gameID)
    }

    func startSync(gameID: UUID) throws -> PlayerViewDTO {
        guard var game = games[gameID] else { throw ServiceError(code: .gameNotFound, message: "") }
        let roles = Set(game.players.map(\.role))
        guard roles.contains(.hider), roles.contains(.seeker) else {
            throw ServiceError(code: .needBothRoles, message: "Need both roles.")
        }
        game.phase = .headStart
        games[gameID] = game
        return game.view()
    }

    func pause(gameID: UUID) async throws -> PlayerViewDTO {
        try mutate(gameID) { $0.phase = .paused }
    }

    func resume(gameID: UUID) async throws -> PlayerViewDTO {
        try mutate(gameID) { $0.phase = .active }
    }

    func end(gameID: UUID) async throws -> PlayerViewDTO {
        try endSync(gameID: gameID)
    }

    func endSync(gameID: UUID) throws -> PlayerViewDTO {
        try mutate(gameID) { $0.phase = .ended }
    }

    func rematch(gameID: UUID) async throws -> PlayerViewDTO {
        try rematchSync(gameID: gameID)
    }

    func rematchSync(gameID: UUID) throws -> PlayerViewDTO {
        guard var old = games[gameID] else {
            throw ServiceError(code: .gameNotFound, message: "Game not found.")
        }
        guard old.phase == .ended else {
            throw ServiceError(code: .wrongPhase, message: "Rematch is only available after the hunt ends.")
        }
        let you = signedIn
        let youAreHost = old.youAreHost
        if youAreHost {
            if let existing = old.rematchGameID, let lobby = games[existing] {
                return lobby.view()
            }
            let id = UUID()
            let hostID = you?.id ?? old.players.first(where: \.isHost)?.id ?? UUID()
            let hostName = you?.displayName ?? old.players.first(where: \.isHost)?.name ?? "You"
            // Same code as the ended game, like the server. Sample codes stay reserved.
            let rematchCode = Self.reservedSampleCodes.contains(old.joinCode)
                ? JoinCode.generate(using: &rng)
                : old.joinCode
            let game = FakeGame(
                id: id,
                joinCode: rematchCode,
                youAreHost: true,
                players: [
                    FakePlayer(id: hostID, name: hostName, role: .unassigned, isHost: true),
                ]
            )
            games[id] = game
            old.rematchGameID = id
            games[gameID] = old
            return game.view()
        }
        guard let rematchID = old.rematchGameID, var lobby = games[rematchID] else {
            throw ServiceError(
                code: .rematchNotReady,
                message: "Host hasn't started a rematch yet."
            )
        }
        let guestID = you?.id ?? UUID()
        let guestName = you?.displayName ?? "Guest"
        if !lobby.players.contains(where: { $0.id == guestID }) {
            lobby.players.append(
                FakePlayer(id: guestID, name: guestName, role: .unassigned, isHost: false)
            )
        }
        lobby.youAreHost = false
        games[rematchID] = lobby
        return lobby.view()
    }

    /// Test helper: mark PARK42 (or any id) ended so Results rematch can run as a guest.
    func markEnded(_ gameID: UUID) {
        games[gameID]?.phase = .ended
    }

    func forceEndedGuestView(gameID: UUID) throws -> PlayerViewDTO {
        guard var game = games[gameID] else {
            throw ServiceError(code: .gameNotFound, message: "Game not found.")
        }
        game.phase = .ended
        game.youAreHost = false
        games[gameID] = game
        return game.view()
    }

    /// Test helper: jump past head start so power-ups / taunt can fire.
    func advanceToActive(gameID: UUID) throws -> PlayerViewDTO {
        try mutate(gameID) { $0.phase = .active }
    }

    func setTagMethod(gameID: UUID, method: String) throws -> PlayerViewDTO {
        try mutate(gameID) { $0.tagMethod = method }
    }

    func leave(gameID: UUID) async throws {
        leaveCalls += 1
        guard var game = games[gameID], let you = signedIn else {
            throw ServiceError(code: .gameNotFound, message: "")
        }
        game.players.removeAll { $0.id == you.id }
        games[gameID] = game
    }

    func updateRules(gameID: UUID, overrides: [String: [String: RuleValue]]) async throws -> PlayerViewDTO {
        guard let game = games[gameID] else { throw ServiceError(code: .gameNotFound, message: "") }
        guard game.youAreHost else { throw ServiceError(code: .notHost, message: "") }
        guard game.phase == .lobby else { throw ServiceError(code: .wrongPhase, message: "") }
        return try mutate(gameID) { game in
            func number(_ value: RuleValue?) -> Int? {
                switch value {
                case let .int(whole): whole
                case let .double(real): Int(real)
                default: nil
                }
            }
            if let seconds = number(overrides["head_start"]?["duration"]) { game.headStartS = seconds }
            if let minutes = number(overrides["win"]?["time_limit"]) { game.timeLimitS = minutes * 60 }
            if let seconds = number(overrides["reveal_fuzzy"]?["interval"]) { game.revealIntervalS = seconds }
        }
    }

    func setLobbyRadius(gameID: UUID, radiusM: Double) async throws -> PlayerViewDTO {
        guard let game = games[gameID] else { throw ServiceError(code: .gameNotFound, message: "") }
        guard game.youAreHost else { throw ServiceError(code: .notHost, message: "") }
        guard game.phase == .lobby else { throw ServiceError(code: .wrongPhase, message: "") }
        // The fake snapshot carries no arena, so there is nothing to resize; accepting the call is enough.
        _ = radiusM
        return try mutate(gameID) { _ in }
    }

    func removePlayer(gameID: UUID, playerID: UUID) async throws -> PlayerViewDTO {
        try mutate(gameID) { game in
            game.players.removeAll { $0.id == playerID }
        }
    }

    func undoTag(gameID: UUID) async throws -> PlayerViewDTO {
        try mutate(gameID) { game in
            for index in game.players.indices where game.players[index].role == .hider {
                game.players[index].status = .active
            }
            game.undidTag = true
        }
    }

    func ackSafety(gameID: UUID) async throws -> PlayerViewDTO {
        try mutate(gameID) { $0.ackedSafety = true }
    }

    func taunt(gameID: UUID) async throws -> PlayerViewDTO {
        guard var game = games[gameID], let you = signedIn else {
            throw ServiceError(code: .gameNotFound, message: "")
        }
        guard let index = game.players.firstIndex(where: { $0.id == you.id }) else {
            throw ServiceError(code: .notAMember, message: "")
        }
        guard game.players[index].role == .hider, game.phase == .active else {
            throw ServiceError(code: .wrongPhase, message: "Taunt only during the hunt.")
        }
        game.players[index].points += 12
        game.players[index].pointsEarned += 12
        game.taunted = true
        games[gameID] = game
        return game.view()
    }

    func view(gameID: UUID) async throws -> PlayerViewDTO {
        guard let game = games[gameID] else { throw ServiceError(code: .gameNotFound, message: "") }
        return game.view()
    }

    func timeline(gameID: UUID) async throws -> [TimelineEventDTO] {
        guard games[gameID] != nil else { throw ServiceError(code: .gameNotFound, message: "") }
        return [
            TimelineEventDTO(seq: 1, type: "started", payload: TimelinePayloadDTO(text: "The hunt is on.", tone: "info")),
            TimelineEventDTO(seq: 2, type: "ended", payload: TimelinePayloadDTO(text: "Host ended.", tone: "info")),
        ]
    }

    func claimQR(gameID: UUID, token: String) async throws -> PlayerViewDTO {
        guard var game = games[gameID] else { throw ServiceError(code: .gameNotFound, message: "") }
        if token.isEmpty { throw ServiceError(code: .tokenInvalid, message: "Empty token.") }
        // Mark the first active hider eliminated so tests can assert the seeker view updates.
        if let index = game.players.firstIndex(where: { $0.role == .hider && $0.status == .active }) {
            game.players[index].status = .eliminated
            games[gameID] = game
        }
        return game.view()
    }

    func claimPulse(
        gameID: UUID,
        candidates: [(UUID, Double)],
        windupS: Double? = nil,
        headingDeg: Double? = nil
    ) async throws -> PlayerViewDTO {
        lastPulseCandidates = candidates
        lastPulseWindupS = windupS
        lastPulseHeadingDeg = headingDeg
        if let nextPulseError {
            defer { self.nextPulseError = nil }
            throw nextPulseError
        }
        guard var game = games[gameID] else { throw ServiceError(code: .gameNotFound, message: "") }
        guard game.tagMethod == "uwb_pulse" else {
            throw ServiceError(code: .wrongPhase, message: "Pulse is Incognito only.")
        }
        guard let nearest = candidates.min(by: {
            if $0.1 != $1.1 { return $0.1 < $1.1 }
            return $0.0.uuidString < $1.0.uuidString
        }) else {
            throw ServiceError(code: .needsTarget, message: "No target.")
        }
        if let index = game.players.firstIndex(where: {
            $0.id == nearest.0 && $0.role == .hider && $0.status == .active
        }) {
            game.players[index].status = .eliminated
            games[gameID] = game
            return game.view()
        }
        throw ServiceError(code: .needsTarget, message: "No target.")
    }

    /// Tests hold the preset screen closed until the schema fetch finishes.
    var moduleFetchDelay: Duration = .zero

    func listBuiltInPresets() async throws -> [BuiltInPresetDTO] {
        [
            BuiltInPresetDTO(id: "classic", name: "Classic manhunt", blurb: nil, family: "short_term", modules: [:]),
            BuiltInPresetDTO(
                id: "incognito",
                name: "Incognito",
                blurb: HomeCopy.incognitoBlurb,
                family: "short_term",
                modules: BuiltInPreset.moduleOverrides(presetID: "incognito")
            ),
        ]
    }

    func fetchModules() async throws -> [VisualModule] {
        if moduleFetchDelay > .zero {
            try await Task.sleep(for: moduleFetchDelay)
        }
        return ModuleForm.offlineModules()
    }

    func savePreset(name: String, modules: [String: [String: RuleValue]]) async throws -> SavedPresetDTO {
        let preset = SavedPresetDTO(id: UUID().uuidString, name: name, modules: modules)
        presetsSaved.insert(preset, at: 0)
        return preset
    }

    func updatePreset(
        id: String,
        name: String,
        modules: [String: [String: RuleValue]]
    ) async throws -> SavedPresetDTO {
        guard let index = presetsSaved.firstIndex(where: { $0.id == id }) else {
            throw ServiceError(code: .internal, message: "Preset not found.")
        }
        let preset = SavedPresetDTO(id: id, name: name, modules: modules)
        presetsSaved[index] = preset
        return preset
    }

    func deletePreset(id: String) async throws {
        guard presetsSaved.contains(where: { $0.id == id }) else {
            throw ServiceError(code: .internal, message: "Preset not found.")
        }
        presetsSaved.removeAll { $0.id == id }
    }

    func savedPresets() async throws -> [SavedPresetDTO] {
        presetsSaved
    }

    func purchase(
        gameID: UUID,
        powerID: String,
        extra: [String: Double],
        targetPlayerId: String?,
        zoneId: String?
    ) async throws -> PlayerViewDTO {
        guard let game = games[gameID] else { throw ServiceError(code: .gameNotFound, message: "") }
        // Mirror the server play-area gate so decoy UI tests can assert TARGET_OUTSIDE.
        if powerID == "decoy" || powerID == "create_safe" || powerID == "move_safe" {
            guard let lat = extra["lat"], let lon = extra["lon"] else {
                throw ServiceError(code: .needsTarget, message: "Needs a map point.")
            }
            if powerID == "move_safe", zoneId == nil {
                throw ServiceError(code: .needsTarget, message: "Move safe needs a zone.")
            }
            let point = GeoPoint(latitude: lat, longitude: lon)
            if !ArenaGeometry.contains(point, in: Arena.sampleSquare().boundary) {
                throw ServiceError(code: .targetOutside, message: "Outside play area.")
            }
        }
        if powerID == "rescue", targetPlayerId == nil {
            throw ServiceError(code: .needsTarget, message: "Rescue needs a player.")
        }
        purchasedPowers.append(powerID)
        return game.view()
    }

    /// Test helper: open a PARK42-style demo lobby as host with bots on both teams.
    func joinDemoAsHost() async throws -> PlayerViewDTO {
        joinDemoAsHostSync()
    }

    func joinDemoAsHostSync() -> PlayerViewDTO {
        let id = UUID()
        let youID = signedIn?.id ?? UUID()
        let youName = signedIn?.displayName ?? AppStore.previewDisplayName
        let game = FakeGame(
            id: id,
            joinCode: "PARK42",
            youAreHost: true,
            players: [
                FakePlayer(id: youID, name: youName, role: .seeker, isHost: true),
                FakePlayer(id: UUID(), name: "Riley Chen", role: .hider, isHost: false),
                FakePlayer(id: UUID(), name: "Jordan Blake", role: .hider, isHost: false),
                FakePlayer(id: UUID(), name: "Quinn Adler", role: .seeker, isHost: false),
            ],
            demoEnabled: true,
            lobbyStartsInS: 30
        )
        games[id] = game
        return game.view()
    }

    func demo(gameID: UUID, action: String, params: [String: RuleValue]) async throws -> PlayerViewDTO {
        try demoSync(gameID: gameID, action: action, params: params)
    }

    func demoSync(gameID: UUID, action: String, params: [String: RuleValue]) throws -> PlayerViewDTO {
        guard var game = games[gameID], game.demoEnabled else {
            throw ServiceError(code: .gameNotFound, message: "Demo controls are only available in the sample lobby.")
        }
        if action != "move_me", !game.youAreHost {
            throw ServiceError(code: .notHost, message: "Only the host can use demo controls.")
        }
        let youIndex = game.players.firstIndex(where: { $0.isHost == game.youAreHost }) ?? 0
        switch action {
        case "set_speed":
            guard case let .int(speed) = params["speed"], [1, 2, 5, 10].contains(speed) else {
                throw ServiceError(code: .validationFailed, message: "Invalid speed.")
            }
            game.demoSpeed = speed
        case "skip":
            guard game.phase == .headStart || game.phase == .active else {
                throw ServiceError(code: .wrongPhase, message: "Skip requires a live hunt.")
            }
            let seconds: Int
            if case let .int(val) = params["seconds"] { seconds = val } else { seconds = 60 }
            game.gameElapsedS += seconds
            game.timeLimitRemainingS = max(0, game.timeLimitRemainingS - seconds)
            if game.phase == .headStart, game.gameElapsedS >= 60 {
                game.phase = .active
            }
            if game.gameElapsedS >= 120 {
                game.zoneRadiusM = max(60, game.zoneRadiusM * 0.75)
            }
        case "force_tag":
            guard game.phase == .active else {
                throw ServiceError(code: .wrongPhase, message: "Force tag requires active phase.")
            }
            guard let targetIdx = game.players.firstIndex(where: { $0.role == .hider && $0.status == .active }) else {
                throw ServiceError(code: .targetNotActive, message: "No active hider.")
            }
            game.players[targetIdx].status = .eliminated
            if !game.players.contains(where: { $0.role == .hider && $0.status == .active }) {
                game.phase = .ended
            }
        case "switch_team":
            let nextRole: PlayerRole
            if case let .string(raw) = params["role"], let parsed = PlayerRole(rawValue: raw) {
                nextRole = parsed
            } else {
                nextRole = game.players[youIndex].role == .hider ? .seeker : .hider
            }
            game.players[youIndex].role = nextRole
            game.players[youIndex].status = .active
        case "end_phase":
            switch game.phase {
            case .lobby:
                game.phase = .headStart
                game.lobbyStartsInS = nil
            case .headStart:
                // Mirror server demo hard-advance: jump elapsed so timers match PARK42.
                game.gameElapsedS = max(game.gameElapsedS, 60)
                game.phase = .active
            case .active, .paused:
                game.phase = .ended
            case .ended:
                throw ServiceError(code: .wrongPhase, message: "Already ended.")
            }
        case "force_reveal":
            guard game.phase == .headStart || game.phase == .active else {
                throw ServiceError(code: .wrongPhase, message: "Reveal requires live hunt.")
            }
            if let hider = game.players.first(where: { $0.role == .hider && $0.status == .active }) {
                game.reveals = [
                    RevealDTO(
                        revealId: UUID(),
                        playerId: hider.id,
                        lat: 40.6620,
                        lon: -73.9690,
                        radiusM: 30,
                        expiresInS: 10
                    )
                ]
            }
        case "add_points":
            let amount: Int
            if case let .int(val) = params["amount"] { amount = val } else { amount = 100 }
            game.players[youIndex].points += amount
            game.players[youIndex].pointsEarned += amount
        case "bot_go_dark":
            let dark: Bool
            if case let .bool(val) = params["dark"] { dark = val } else { dark = true }
            if let botIdx = game.players.firstIndex(where: { $0.id != game.players[youIndex].id && $0.status != .eliminated }) {
                let botID = game.players[botIdx].id
                game.botModes[botID] = dark ? "go_dark" : "auto"
                game.players[botIdx].status = dark ? .signalLost : .active
            }
        case "bot_oob":
            let oob: Bool
            if case let .bool(val) = params["oob"] { oob = val } else { oob = true }
            if let botIdx = game.players.firstIndex(where: { $0.id != game.players[youIndex].id && $0.status != .eliminated }) {
                let botID = game.players[botIdx].id
                game.botModes[botID] = oob ? "oob" : "auto"
            }
        case "move_me":
            guard case let .double(lat) = params["lat"], case let .double(lon) = params["lon"] else {
                throw ServiceError(code: .validationFailed, message: "Coordinates required.")
            }
            game.virtualLocation = DemoPointDTO(lat: lat, lon: lon)
        case "lobby_hold":
            guard game.phase == .lobby else {
                throw ServiceError(code: .wrongPhase, message: "Hold only applies in lobby.")
            }
            if case let .bool(hold) = params["hold"] { game.lobbyHold = hold }
        case "set_seeker_lock":
            guard game.phase == .lobby else {
                throw ServiceError(code: .wrongPhase, message: "Seeker lock only changes in lobby.")
            }
            if case let .string(mode) = params["mode"] { game.demoSeekerLock = mode }
        default:
            throw ServiceError(code: .validationFailed, message: "Unknown action.")
        }
        games[gameID] = game
        return game.view()
    }

    /// Test helper: mark a player as a convert-tag seeker for Rescue picker coverage.
    func markEliminated(gameID: UUID, playerID: UUID) throws -> PlayerViewDTO {
        try mutate(gameID) { game in
            guard let index = game.players.firstIndex(where: { $0.id == playerID }) else { return }
            game.players[index].status = .eliminated
        }
    }

    func markConvertedFromHider(gameID: UUID, playerID: UUID) throws -> PlayerViewDTO {
        try mutate(gameID) { game in
            guard let index = game.players.firstIndex(where: { $0.id == playerID }) else { return }
            game.players[index].role = .seeker
            game.players[index].convertedFromHider = true
        }
    }

    /// Test helper: give the signed-in player enough points for expensive power-ups.
    func grantPoints(gameID: UUID, points: Int) throws -> PlayerViewDTO {
        try mutate(gameID) { game in
            guard let youID = signedIn?.id,
                  let index = game.players.firstIndex(where: { $0.id == youID })
            else { return }
            game.players[index].points = points
            game.players[index].pointsEarned = max(game.players[index].pointsEarned, points)
        }
    }

    private func mutate(_ gameID: UUID, _ body: (inout FakeGame) -> Void) throws -> PlayerViewDTO {
        guard var game = games[gameID] else { throw ServiceError(code: .gameNotFound, message: "") }
        body(&game)
        games[gameID] = game
        return game.view()
    }

    private var rng = SplitMix64(state: 7)
}

private struct FakePlayer {
    var id: UUID
    var name: String
    var role: PlayerRole
    var isHost: Bool
    var status: PlayerStatus = .active
    var points: Int = 0
    var pointsEarned: Int = 0
    /// Mirrors server `converted_from_hider` for Rescue picker tests.
    var convertedFromHider = false
}

private struct FakeGame {
    var id: UUID
    var joinCode: String
    var youAreHost: Bool
    var players: [FakePlayer]
    var phase: MatchPhase = .lobby
    var undidTag = false
    var ackedSafety = false
    var taunted = false
    var tagMethod: String = "qr"
    var demoEnabled = false
    var demoSpeed = 1
    var lobbyHold = false
    var demoSeekerLock = "spawn_zone"
    var lobbyStartsInS: Int? = nil
    var gameElapsedS = 0
    var timeLimitRemainingS = 1800
    var headStartS = 60
    var timeLimitS = 1800
    var revealIntervalS = 60
    var zoneRadiusM = 210.0
    var virtualLocation: DemoPointDTO? = DemoPointDTO(lat: 40.6617, lon: -73.9690)
    var botModes: [UUID: String] = [:]
    var reveals: [RevealDTO] = []
    var rematchGameID: UUID?
    var rolesShuffleSeq = 0

    func view() -> PlayerViewDTO {
        let you = players.first(where: { $0.isHost == youAreHost }) ?? players[0]
        let bots = players.filter { $0.id != you.id }.map {
            DemoBotDTO(
                playerId: $0.id,
                displayName: $0.name,
                role: $0.role,
                status: $0.status,
                mode: botModes[$0.id] ?? "auto"
            )
        }
        let demo: DemoDTO? = demoEnabled
            ? DemoDTO(
                speed: demoSpeed,
                lobbyHold: lobbyHold,
                seekerLock: demoSeekerLock,
                controlsEnabled: youAreHost,
                virtualLocation: virtualLocation,
                bots: bots
            )
            : nil
        return PlayerViewDTO(
            gameId: id,
            joinCode: joinCode,
            phase: phase,
            phaseRemainingS: phase == .headStart ? max(0, 60 - gameElapsedS) : nil,
            gameElapsedS: gameElapsedS,
            timeLimitRemainingS: timeLimitRemainingS,
            timers: TimersDTO(
                headStartS: headStartS,
                timeLimitS: timeLimitS,
                revealIntervalS: revealIntervalS,
                nextRevealInS: revealIntervalS,
                zone: demoEnabled
                    ? ZoneTimerDTO(
                        radiusM: zoneRadiusM,
                        nextRadiusM: max(60, zoneRadiusM * 0.75),
                        shrinksInS: 60,
                        intervalS: 60
                    )
                    : nil
            ),
            you: YouDTO(
                playerId: you.id,
                role: you.role,
                status: you.status,
                isHost: youAreHost,
                bounds: BoundsDTO(phase: "inside", remainingS: nil),
                safeZone: nil,
                points: you.points,
                pointsEarned: you.pointsEarned
            ),
            players: players.map {
                PlayerDTO(
                    playerId: $0.id,
                    displayName: $0.name,
                    role: $0.role,
                    status: $0.status,
                    isHost: $0.isHost,
                    points: $0.points,
                    pointsEarned: $0.pointsEarned,
                    convertedFromHider: $0.convertedFromHider,
                    location: nil
                )
            },
            reveals: reveals,
            banners: [],
            result: phase == .ended ? ResultDTO(winner: "seekers", reason: "Host ended.", endedAt: nil) : nil,
            tagMethod: tagMethod,
            seekerLock: demoEnabled ? demoSeekerLock : nil,
            lobbyStartsInS: lobbyStartsInS,
            demo: demo,
            rolesShuffleSeq: rolesShuffleSeq
        )
    }
}
