import Foundation

struct UserDTO: Codable, Hashable {
    var id: UUID
    var displayName: String
    /// Present on the wire for future photo upload; always null for now.
    var avatarUrl: String?

    enum CodingKeys: String, CodingKey {
        case id
        case displayName = "display_name"
        case avatarUrl = "avatar_url"
    }
}

struct AuthOut: Codable {
    var accessToken: String
    var expiresAt: String
    var user: UserDTO
    var refreshToken: String?
    /// Present on the first Play tap and on a legacy bind. Nil on later taps.
    var deviceSecret: String? = nil

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case expiresAt = "expires_at"
        case user
        case refreshToken = "refresh_token"
        case deviceSecret = "device_secret"
    }
}

struct APIIssue: Codable, Equatable {
    var code: String
    var name: String?
}

struct APIErrorBody: Codable {
    var error: Payload

    struct Payload: Codable {
        var code: ErrorCode
        var message: String
        var issues: [APIIssue]

        enum CodingKeys: String, CodingKey {
            case code, message, details
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            code = try container.decode(ErrorCode.self, forKey: .code)
            message = try container.decode(String.self, forKey: .message)
            // details is sometimes {issues: [...]}, sometimes {field: "..."}.
            // A mismatch must not throw away the message.
            if let details = try? container.decode(Details.self, forKey: .details) {
                issues = details.issues
            } else {
                issues = []
            }
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(code, forKey: .code)
            try container.encode(message, forKey: .message)
        }
    }

    private struct Details: Decodable {
        var issues: [APIIssue]

        enum CodingKeys: String, CodingKey { case issues }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            if let objects = try? container.decode([APIIssue].self, forKey: .issues) {
                issues = objects
            } else if let codes = try? container.decode([String].self, forKey: .issues) {
                issues = codes.map { APIIssue(code: $0, name: nil) }
            } else {
                issues = []
            }
        }
    }
}

struct ZoneTimerDTO: Codable, Equatable {
    var radiusM: Double
    var nextRadiusM: Double?
    var shrinksInS: Int?
    var intervalS: Int? = nil

    enum CodingKeys: String, CodingKey {
        case radiusM = "radius_m"
        case nextRadiusM = "next_radius_m"
        case shrinksInS = "shrinks_in_s"
        case intervalS = "interval_s"
    }
}

struct PowerUpDTO: Codable, Equatable, Identifiable {
    var id: String
    var title: String
    var cost: Int
    var role: PlayerRole
    /// Nil on older servers means available. False greys the chip with a denial.
    var available: Bool? = nil

    enum CodingKeys: String, CodingKey {
        case id, title, cost, role, available
    }
}

struct TimersDTO: Codable, Equatable {
    var headStartS: Int
    var timeLimitS: Int
    var revealIntervalS: Int?
    var nextRevealInS: Int?
    /// Nil when Seeker reveal is Off or the server is older than that module.
    var seekerRevealIntervalS: Int?
    var nextSeekerRevealInS: Int?
    var zone: ZoneTimerDTO?

    init(
        headStartS: Int,
        timeLimitS: Int,
        revealIntervalS: Int?,
        nextRevealInS: Int?,
        zone: ZoneTimerDTO?,
        seekerRevealIntervalS: Int? = nil,
        nextSeekerRevealInS: Int? = nil
    ) {
        self.headStartS = headStartS
        self.timeLimitS = timeLimitS
        self.revealIntervalS = revealIntervalS
        self.nextRevealInS = nextRevealInS
        self.zone = zone
        self.seekerRevealIntervalS = seekerRevealIntervalS
        self.nextSeekerRevealInS = nextSeekerRevealInS
    }

    enum CodingKeys: String, CodingKey {
        case headStartS = "head_start_s"
        case timeLimitS = "time_limit_s"
        case revealIntervalS = "reveal_interval_s"
        case nextRevealInS = "next_reveal_in_s"
        case seekerRevealIntervalS = "seeker_reveal_interval_s"
        case nextSeekerRevealInS = "next_seeker_reveal_in_s"
        case zone
    }
}

struct ActiveEffectDTO: Codable, Equatable, Identifiable {
    var type: String
    var ownerId: UUID
    var displayName: String
    var remainingS: Int

    var id: String { "\(type)-\(ownerId.uuidString)" }

    enum CodingKeys: String, CodingKey {
        case type
        case ownerId = "owner_id"
        case displayName = "display_name"
        case remainingS = "remaining_s"
    }
}

struct UWBPeerDTO: Codable, Equatable {
    var playerId: UUID
    var displayName: String
    var token: String

    enum CodingKeys: String, CodingKey {
        case playerId = "player_id"
        case displayName = "display_name"
        case token
    }
}

struct PlayerViewDTO: Codable {
    var gameId: UUID
    var joinCode: String
    var phase: MatchPhase
    var phaseRemainingS: Int?
    var gameElapsedS: Int
    var timeLimitRemainingS: Int?
    var timers: TimersDTO? = nil
    var you: YouDTO
    var players: [PlayerDTO]
    var reveals: [RevealDTO]
    var banners: [BannerDTO]
    var result: ResultDTO?
    var tagMethod: String? = nil
    var seekerLock: String? = nil
    var spawnLock: SpawnLockDTO? = nil
    /// Seconds until a sample lobby starts. Nil for a normal game.
    var lobbyStartsInS: Int? = nil
    /// Play area for this game. Every phone draws this, not its local selection.
    var arena: Arena? = nil
    /// Demo lobby state and bot summary. Nil for normal games.
    var demo: DemoDTO? = nil
    /// Dock chips for the viewer. Nil on older servers (use SamplePark fallback).
    var powerUps: [PowerUpDTO]? = nil
    /// Public timed effects (shield, lockdown, …) with remaining seconds.
    var activeEffects: [ActiveEffectDTO]? = nil
    /// Incognito pulse only: closest opposite-role NI discovery tokens.
    var uwbPeers: [UWBPeerDTO]? = nil
    /// Roster size from the server. Always present on modern builds.
    var playerCount: Int? = nil
    /// Incognito Blind Lobby is hiding other players' names until a tag involves you.
    var blindLobby: Bool? = nil
    /// `teams`, `ffa`, or `assigned_targets`. Role labels are hidden unless `teams`.
    var huntStructure: String? = nil
    /// Incognito only: `periodic` or `dark`.
    var mapMode: String? = nil
    /// Bumps on every random role shuffle; clients announce a change while in the lobby.
    var rolesShuffleSeq: Int? = nil

    enum CodingKeys: String, CodingKey {
        case gameId = "game_id"
        case joinCode = "join_code"
        case phase
        case phaseRemainingS = "phase_remaining_s"
        case gameElapsedS = "game_elapsed_s"
        case timeLimitRemainingS = "time_limit_remaining_s"
        case timers
        case tagMethod = "tag_method"
        case seekerLock = "seeker_lock"
        case spawnLock = "spawn_lock"
        case you, players, reveals, banners, result
        case lobbyStartsInS = "lobby_starts_in_s"
        case arena
        case demo
        case powerUps = "power_ups"
        case activeEffects = "active_effects"
        case uwbPeers = "uwb_peers"
        case playerCount = "player_count"
        case blindLobby = "blind_lobby"
        case huntStructure = "hunt_structure"
        case mapMode = "map_mode"
        case rolesShuffleSeq = "roles_shuffle_seq"
    }
}

struct DemoBotDTO: Codable, Equatable, Identifiable {
    var playerId: UUID
    var displayName: String
    var role: PlayerRole
    var status: PlayerStatus
    var mode: String

    var id: UUID { playerId }

    enum CodingKeys: String, CodingKey {
        case playerId = "player_id"
        case displayName = "display_name"
        case role, status, mode
    }
}

struct DemoPointDTO: Codable, Equatable {
    var lat: Double
    var lon: Double
}

struct DemoDTO: Codable, Equatable {
    var speed: Int
    var lobbyHold: Bool
    var seekerLock: String
    var controlsEnabled: Bool
    var virtualLocation: DemoPointDTO?
    var botsFrozen: Bool? = nil
    var bots: [DemoBotDTO]

    enum CodingKeys: String, CodingKey {
        case speed
        case lobbyHold = "lobby_hold"
        case seekerLock = "seeker_lock"
        case controlsEnabled = "controls_enabled"
        case virtualLocation = "virtual_location"
        case botsFrozen = "bots_frozen"
        case bots
    }
}

struct YouDTO: Codable {
    var playerId: UUID
    var role: PlayerRole
    var status: PlayerStatus
    var isHost: Bool
    var bounds: BoundsDTO
    /// Player-reported floor from the arena list. Nil when the arena has no floors.
    var floorId: String? = nil
    var floor: FloorDTO = .inside
    var safeZone: SafeDTO?
    var points: Int
    /// Lifetime earned score; nil on older servers decodes as absent.
    var pointsEarned: Int? = nil
    var hint: HintDTO? = nil
    var effects: [String]? = nil
    /// Seconds left per effect type on you. Nil on older servers.
    var effectRemaining: [String: Int]? = nil
    var cooldowns: [String: Int]? = nil
    /// Seconds until this hider may taunt again. Nil on older servers.
    var tauntCooldownS: Int? = nil
    /// Host turned taunts off; nil on older servers decodes as absent (show button).
    var tauntEnabled: Bool? = nil
    /// Incognito lobby-only soft stigma when within ~5 m of another player.
    var proximityWarning: Bool? = nil
    /// Assigned Targets ring: who this player must pulse-tag. Nil when not in that structure.
    var currentTargetId: UUID? = nil
    /// Incognito Listen kit: count of opposite-role players in the listening band.
    var listenNearby: Int? = nil
    /// Incognito Tripwire: anonymous alert while someone crossed your wire.
    var tripwireAlert: TripwireAlertDTO? = nil
    /// Incognito Footprints: breadcrumb trail for the active purchase.
    var footprints: FootprintsDTO? = nil

    enum CodingKeys: String, CodingKey {
        case playerId = "player_id"
        case role, status
        case isHost = "is_host"
        case bounds
        case floorId = "floor_id"
        case floor
        case safeZone = "safe_zone"
        case points
        case pointsEarned = "points_earned"
        case hint, effects, cooldowns
        case effectRemaining = "effect_remaining"
        case tauntCooldownS = "taunt_cooldown_s"
        case tauntEnabled = "taunt_enabled"
        case proximityWarning = "proximity_warning"
        case currentTargetId = "current_target_id"
        case listenNearby = "listen_nearby"
        case tripwireAlert = "tripwire_alert"
        case footprints
    }

    init(
        playerId: UUID,
        role: PlayerRole,
        status: PlayerStatus,
        isHost: Bool,
        bounds: BoundsDTO,
        floorId: String? = nil,
        floor: FloorDTO = .inside,
        safeZone: SafeDTO? = nil,
        points: Int,
        pointsEarned: Int? = nil,
        hint: HintDTO? = nil,
        effects: [String]? = nil,
        effectRemaining: [String: Int]? = nil,
        cooldowns: [String: Int]? = nil,
        tauntCooldownS: Int? = nil,
        tauntEnabled: Bool? = nil,
        proximityWarning: Bool? = nil,
        currentTargetId: UUID? = nil
    ) {
        self.playerId = playerId
        self.role = role
        self.status = status
        self.isHost = isHost
        self.bounds = bounds
        self.floorId = floorId
        self.floor = floor
        self.safeZone = safeZone
        self.points = points
        self.pointsEarned = pointsEarned
        self.hint = hint
        self.effects = effects
        self.effectRemaining = effectRemaining
        self.cooldowns = cooldowns
        self.tauntCooldownS = tauntCooldownS
        self.tauntEnabled = tauntEnabled
        self.proximityWarning = proximityWarning
        self.currentTargetId = currentTargetId
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        playerId = try container.decode(UUID.self, forKey: .playerId)
        role = try container.decode(PlayerRole.self, forKey: .role)
        status = try container.decode(PlayerStatus.self, forKey: .status)
        isHost = try container.decode(Bool.self, forKey: .isHost)
        bounds = try container.decode(BoundsDTO.self, forKey: .bounds)
        floorId = try container.decodeIfPresent(String.self, forKey: .floorId)
        floor = try container.decodeIfPresent(FloorDTO.self, forKey: .floor) ?? .inside
        safeZone = try container.decodeIfPresent(SafeDTO.self, forKey: .safeZone)
        points = try container.decode(Int.self, forKey: .points)
        pointsEarned = try container.decodeIfPresent(Int.self, forKey: .pointsEarned)
        hint = try container.decodeIfPresent(HintDTO.self, forKey: .hint)
        effects = try container.decodeIfPresent([String].self, forKey: .effects)
        effectRemaining = try container.decodeIfPresent([String: Int].self, forKey: .effectRemaining)
        cooldowns = try container.decodeIfPresent([String: Int].self, forKey: .cooldowns)
        tauntCooldownS = try container.decodeIfPresent(Int.self, forKey: .tauntCooldownS)
        tauntEnabled = try container.decodeIfPresent(Bool.self, forKey: .tauntEnabled)
        proximityWarning = try container.decodeIfPresent(Bool.self, forKey: .proximityWarning)
        currentTargetId = try container.decodeIfPresent(UUID.self, forKey: .currentTargetId)
        listenNearby = try container.decodeIfPresent(Int.self, forKey: .listenNearby)
        tripwireAlert = try container.decodeIfPresent(TripwireAlertDTO.self, forKey: .tripwireAlert)
        footprints = try container.decodeIfPresent(FootprintsDTO.self, forKey: .footprints)
    }
}

struct TripwireAlertDTO: Codable, Equatable {
    var anonymous: Bool? = nil
}

struct FootprintPointDTO: Codable, Equatable {
    var lat: Double
    var lon: Double
    var ageS: Int? = nil

    enum CodingKeys: String, CodingKey {
        case lat, lon
        case ageS = "age_s"
    }
}

struct FootprintsDTO: Codable, Equatable {
    var targetName: String? = nil
    var points: [FootprintPointDTO] = []

    enum CodingKeys: String, CodingKey {
        case targetName = "target_name"
        case points
    }
}

struct HintDTO: Codable, Equatable {
    var band: String?
    var meters: Int?
    var name: String?
    var bearingDeg: Int?

    enum CodingKeys: String, CodingKey {
        case band, meters, name
        case bearingDeg = "bearing_deg"
    }
}

struct SpawnLockDTO: Codable, Equatable {
    var outside: Bool
    var zones: [ArenaZone]
    /// True while the head-start countdown is waiting for every seeker to be in spawn.
    var holding: Bool

    enum CodingKeys: String, CodingKey {
        case outside
        case zones
        case holding
    }

    init(outside: Bool, zones: [ArenaZone], holding: Bool = false) {
        self.outside = outside
        self.zones = zones
        self.holding = holding
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        outside = try container.decode(Bool.self, forKey: .outside)
        zones = try container.decode([ArenaZone].self, forKey: .zones)
        // Older views omit the flag. Missing means the countdown is running.
        holding = try container.decodeIfPresent(Bool.self, forKey: .holding) ?? false
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(outside, forKey: .outside)
        try container.encode(zones, forKey: .zones)
        try container.encode(holding, forKey: .holding)
    }
}

struct BoundsDTO: Codable {
    var phase: String
    var remainingS: Int?

    enum CodingKeys: String, CodingKey {
        case phase
        case remainingS = "remaining_s"
    }
}

/// Server `you.floor` — same phase machine as out-of-bounds.
struct FloorDTO: Codable, Equatable {
    var phase: String
    var remainingS: Int?

    enum CodingKeys: String, CodingKey {
        case phase
        case remainingS = "remaining_s"
    }

    static let inside = FloorDTO(phase: "inside", remainingS: nil)

    /// Live HUD shows the wrong-floor banner for these phases only.
    var showsWrongFloorBanner: Bool {
        switch phase {
        case "warning", "countdown", "penalized": return true
        default: return false
        }
    }
}

struct SafeDTO: Codable {
    var zoneId: UUID
    var remainingS: Int?

    enum CodingKeys: String, CodingKey {
        case zoneId = "zone_id"
        case remainingS = "remaining_s"
    }
}

struct PlayerDTO: Codable, Identifiable, Hashable {
    var playerId: UUID
    var displayName: String
    var avatarUrl: String? = nil
    /// Nil when the server hides another player's role (Incognito secrecy / blind lobby).
    var role: PlayerRole?
    var status: PlayerStatus
    var isHost: Bool
    var points: Int? = nil
    var pointsEarned: Int? = nil
    /// True after a convert-tag; Rescue can turn them back into a hider.
    /// Older servers omit the key — default false so views still decode.
    var convertedFromHider: Bool = false
    var location: LocationDTO?
    /// Visible on teammates when the server exposes pin metadata.
    var floorId: String? = nil

    var id: UUID { playerId }

    enum CodingKeys: String, CodingKey {
        case playerId = "player_id"
        case displayName = "display_name"
        case avatarUrl = "avatar_url"
        case role, status
        case isHost = "is_host"
        case points
        case pointsEarned = "points_earned"
        case convertedFromHider = "converted_from_hider"
        case location
        case floorId = "floor_id"
    }

    init(
        playerId: UUID,
        displayName: String,
        avatarUrl: String? = nil,
        role: PlayerRole?,
        status: PlayerStatus,
        isHost: Bool,
        points: Int? = nil,
        pointsEarned: Int? = nil,
        convertedFromHider: Bool = false,
        location: LocationDTO? = nil,
        floorId: String? = nil
    ) {
        self.playerId = playerId
        self.displayName = displayName
        self.avatarUrl = avatarUrl
        self.role = role
        self.status = status
        self.isHost = isHost
        self.points = points
        self.pointsEarned = pointsEarned
        self.convertedFromHider = convertedFromHider
        self.location = location
        self.floorId = floorId
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        playerId = try container.decode(UUID.self, forKey: .playerId)
        displayName = try container.decode(String.self, forKey: .displayName)
        avatarUrl = try container.decodeIfPresent(String.self, forKey: .avatarUrl)
        role = try container.decodeIfPresent(PlayerRole.self, forKey: .role)
        status = try container.decode(PlayerStatus.self, forKey: .status)
        isHost = try container.decode(Bool.self, forKey: .isHost)
        points = try container.decodeIfPresent(Int.self, forKey: .points)
        pointsEarned = try container.decodeIfPresent(Int.self, forKey: .pointsEarned)
        // Swift's synthesized Decodable still requires keys for non-Optional
        // properties even when they have defaults — tolerate pre-rescue servers.
        convertedFromHider = try container.decodeIfPresent(Bool.self, forKey: .convertedFromHider) ?? false
        location = try container.decodeIfPresent(LocationDTO.self, forKey: .location)
        floorId = try container.decodeIfPresent(String.self, forKey: .floorId)
    }
}

struct LocationDTO: Codable, Hashable {
    var lat: Double
    var lon: Double
    var accuracyM: Double
    var at: String
    var kind: String

    enum CodingKeys: String, CodingKey {
        case lat, lon, at, kind
        case accuracyM = "accuracy_m"
    }
}

struct RevealDTO: Codable, Identifiable {
    var revealId: UUID
    var playerId: UUID
    var lat: Double
    var lon: Double
    var radiusM: Double
    var expiresInS: Int
    var displayName: String? = nil
    var id: UUID { revealId }

    enum CodingKeys: String, CodingKey {
        case revealId = "reveal_id"
        case playerId = "player_id"
        case lat, lon
        case radiusM = "radius_m"
        case expiresInS = "expires_in_s"
        case displayName = "display_name"
    }
}

struct BannerDTO: Codable, Identifiable {
    var bannerId: UUID
    var tone: String
    var title: String
    var detail: String
    var playerId: UUID?
    var id: UUID { bannerId }

    enum CodingKeys: String, CodingKey {
        case bannerId = "banner_id"
        case tone, title, detail
        case playerId = "player_id"
    }
}

struct LiveEventDTO: Codable, Equatable, Identifiable {
    var seq: Int
    var type: String
    var text: String
    var tone: String
    var playerId: UUID?
    var announcement: String?
    var subjectName: String?

    var id: Int { seq }

    enum CodingKeys: String, CodingKey {
        case seq, type, text, tone, announcement
        case playerId = "player_id"
        case subjectName = "subject_name"
    }
}

struct ResultDTO: Codable {
    var winner: String
    var reason: String
    var endedAt: String?

    enum CodingKeys: String, CodingKey {
        case winner, reason
        case endedAt = "ended_at"
    }
}

struct TimelineEventDTO: Codable, Identifiable, Hashable {
    var seq: Int
    var type: String
    var payload: TimelinePayloadDTO
    var id: Int { seq }
}

struct TimelinePayloadDTO: Codable, Hashable {
    var text: String?
    var tone: String?
}

struct TimelineOut: Codable {
    var events: [TimelineEventDTO]
}

struct ServiceError: Error, Equatable {
    var code: ErrorCode
    var message: String
    var issues: [APIIssue] = []
}
