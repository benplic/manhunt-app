import CoreLocation
import Foundation
import SwiftUI
import UIKit

enum AppScreen: String, Equatable {
    case signedOut
    case home
    case createGame
    case lobby
    case live
    case results
    case arenaEditor
    case preset
}

enum AppError: Equatable {
    case missingArena
    case needBothRoles
    case invalidFormat
    case notFound
    case unreachable
    case service(ErrorCode)
}

struct Session: Equatable {
    var displayName: String
    var token: String
}

struct MatchHandle {
    var snapshot: PlayerViewDTO
    var qrToken: String?
    var clockAnchorAt = Date()
}

struct PingPulse: Equatable {
    var id = UUID()
    var role: PlayerRole
}

@MainActor
@Observable
final class AppStore {
    var screen: AppScreen = .signedOut
    var session: Session?
    var match: MatchHandle?
    var lastError: AppError?
    var arenas: [Arena] = []
    var presets: [(id: String, name: String)] = [
        ("classic", "Classic manhunt"),
        ("incognito", "Incognito"),
    ]
    var homeRoute: HomeRoute = .shortTermSubmodes
    /// Built-in preset id chosen on the home submode list; used when opening the lobby.
    var createPresetID = HomeSubmode.classic.presetID
    var displayName = ""
    /// Fake sign-in and launch-screen seeding only; not prefilled on the sign-in form.
    static let previewDisplayName = "Morgan Reed"
    var serverURL: String
    /// Shared house key for the home server's dev sign-in. Not a per-player password.
    var devAuthSecret: String
    /// Whole years, entered at sign-in and sent on dev auth.
    var ageYears = ""
    /// Keep session tokens across app relaunches until the player taps Sign out.
    var rememberSignIn = true
    var joinDraft = ""
    /// Code from an opened invite link. It lives only in memory and survives
    /// sign-in and session restore because neither path resets `joinDraft`.
    private(set) var pendingInviteCode: String?
    var joinMessage: String?
    var note: String?
    var seekerCount = 1
    var editor = ArenaEditorModel()
    var situation: LiveSituation = .active
    /// Manual floor pick sent on WebSocket `location` when the arena lists floors.
    var reportedFloorId: String?
    /// Map-target purchase step (decoy / create_safe / move_safe): pan and drop before POST.
    var decoyPicking = false
    /// Which power-up opened `decoyPicking` (`decoy`, `create_safe`, or `move_safe`).
    var mapPickPowerID: String?
    /// Zone chosen for `move_safe` before the map drop.
    var moveSafeZoneId: String?
    /// Shows the Rescue target chooser (tagged seekers with `convertedFromHider`).
    var showRescuePicker = false
    /// Shows the Move-safe zone chooser when more than one circle safe exists.
    var showMoveSafePicker = false
    /// Demo walk target picker: pan the map and drop a destination for `move_me`.
    var demoPicking = false
    /// First-hunt safety disclaimer; set when `enterLive()` is gated.
    var showSafetyModal = false
    var tool: ArenaTool = .playArea
    var draftBoundary: [VisualPoint] = []
    var draftBoundaryCircle: CircleBoundary?
    var draftZones: [VisualZone] = []
    var draftPending: [VisualPoint] = []
    var draftCircleCenter: VisualPoint?
    var draftCrosshair: VisualPoint?
    var draftHighlightedEdge: (VisualPoint, VisualPoint)?
    var editorHomeCoordinate: CLLocationCoordinate2D?
    /// Incremented once so HuntMap reframes after the permission sheet, not on every GPS tick.
    var editorFrameID = 0
    private var awaitingEditorFrame = false
    /// Cancels stale `loadCreatePresetModules` when the host flips Classic ↔ Incognito quickly.
    private var createModuleLoadGeneration = 0
    var editingPresetID: String?
    /// When false, PresetEditorView hides rename/new/saved-list chrome (All rules path).
    var presetManagementEnabled = true
    var arenaID = SamplePark.riverside.id
    var paused = false
    var modules: [VisualModule] = SamplePark.classicModules()
    var presetName = "Park night"
    var savedPresets: [SavedPresetDTO] = []
    var locationAccuracy: LocationReporter.Accuracy = .notDetermined
    var pasteToken = ""
    var tagMessage: String?
    /// The one visible live alert and the priority queue behind it. Lower-priority alerts
    /// wait here while a higher one shows; they are never dropped for that reason.
    let alerts = AlertPresenter()
    /// Snapshot banner ids already alerted, so a banner that stays in the view alerts once.
    private var seenBannerIDs: Set<UUID> = []
    private var sceneWasBackground = false
    /// When the foreground check last had to restart a silent location stream. For the
    /// background-location manual test and diagnostics.
    private(set) var lastLocationRestartAt: Date?
    var tagAnnouncement: TagAnnouncement?
    /// Lobby banner after the server reshuffles roles. Visible to host and players alike.
    var rolesShuffleNotice: RolesShuffleNotice?
    private var rolesShuffleExpiryTask: Task<Void, Never>?
    /// Full-screen hunt peak (start / role / end). Replaced on each new peak — no queue.
    var peakAnnouncement: PeakAnnouncement?

    func presentRolesShuffle(_ notice: RolesShuffleNotice, ttlSeconds: Double = 5) {
        rolesShuffleNotice = notice
        rolesShuffleExpiryTask?.cancel()
        rolesShuffleExpiryTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(ttlSeconds))
            guard !Task.isCancelled, let self else { return }
            if self.rolesShuffleNotice?.seq == notice.seq {
                self.rolesShuffleNotice = nil
            }
        }
    }

    func clearRolesShuffleNotice() {
        rolesShuffleExpiryTask?.cancel()
        rolesShuffleNotice = nil
    }

    func clearPeakAnnouncement() {
        peakAnnouncement = nil
    }

    private func peakTriggerInput(
        screen: AppScreen? = nil,
        phase: MatchPhase? = nil,
        role: PlayerRole? = nil
    ) -> PeakTriggerInput {
        PeakTriggerInput(
            screen: screen ?? self.screen,
            phase: phase ?? match?.snapshot.phase ?? .lobby,
            role: role ?? match?.snapshot.you.role ?? .unassigned
        )
    }

    private func considerPeaks(from: PeakTriggerInput, to: PeakTriggerInput) {
        guard let kind = PeakTrigger.peak(from: from, to: to) else { return }
        presentPeak(kind: kind, role: to.role)
    }

    private func presentPeak(kind: PeakKind, role: PlayerRole) {
        let winner = match?.snapshot.result?.winner
        switch kind {
        case .start:
            peakAnnouncement = PeakAnnouncement(
                id: UUID(),
                kind: .start,
                title: PeakCopy.startTitle(presetId: createPresetID),
                subtitle: nil,
                accent: .signal
            )
        case .roleReveal:
            peakAnnouncement = PeakAnnouncement(
                id: UUID(),
                kind: .roleReveal,
                title: PeakCopy.roleTitle(role: role),
                subtitle: PeakCopy.roleDutyHint(role: role),
                accent: role == .hider ? .hider : .seeker
            )
        case .end:
            peakAnnouncement = PeakAnnouncement(
                id: UUID(),
                kind: .end,
                title: PeakCopy.endTitle(winner: winner),
                subtitle: "Results",
                accent: peakEndAccent(winner: winner)
            )
        }
    }

    private func peakEndAccent(winner: String?) -> PeakAccent {
        switch winner?.lowercased() {
        case "hiders", "hider": return .hider
        case "seekers", "seeker": return .seeker
        default: return .neutral
        }
    }
    private(set) var pendingTagAnnouncements: [TagAnnouncement] = []
    var pingPulse: PingPulse?
    var flashlightOn = false
    var timeline: [TimelineEventDTO] = []
    var uwbPeers: [UWBPeer] = []
    var uwbDistance: [UUID: Double] = [:]
    private var scopePulseWindupTask: Task<Void, Never>?
    /// 0…1 while the seeker holds Pulse with Scope active.
    private(set) var scopePulseHoldProgress: Double = 0
    private var tagAnnouncementExpiryTask: Task<Void, Never>?
    private var tagAnnouncementStartedAt: Date?
    private var seenTagAnnouncementSequences: Set<Int> = []
    private var noteExpiryTask: Task<Void, Never>?
    private var presetReturn: AppScreen = .home
    private var sentLowBattery = false
    private var lastSentLocation: CLLocation?
    /// Module overrides applied at create and in the lobby (includes hidden `tag_policy`).
    private(set) var hostLobbyOverrides: [String: [String: RuleValue]] = [:]
    private var pulseHeadingDeg: Double?
    /// Cone volume: aim is fixed for Scope windup once the hold starts.
    private var scopePulseFrozenHeading: Double?

    private let service: GameService
    private let fake: FakeGameService?
    private let live: LiveGameService?
    private let ranger: UWBRanging
    private let keychain = KeychainStore()
    private let location = LocationReporter()
    private let defaults: UserDefaults
    private let torch: TorchControlling
    /// Game we already uploaded an NI discovery token for.
    private var uwbTokenFor: UUID?
    /// APNs device token waiting for auth, then PUT /v1/me/device-token.
    private var pendingDeviceToken: String?
    /// Consecutive WebSocket send failures. Hiccup toast needs ≥2.
    private var consecutiveSendFailures = 0
    /// When continuous reconnecting started; toast after `hiccupDebounceSeconds`.
    private var reconnectingSince: Date?
    private var hiccupDebounceTask: Task<Void, Never>?
    /// Tests shorten this so debounce coverage stays fast.
    var hiccupDebounceSeconds: TimeInterval = 3
    static let connectionHiccupNote = "Connection hiccup. Retrying…"
    static let removedFromLobbyNote = "You were removed from the lobby."

    static let serverURLKey = "manhunt.serverURL"
    static let devAuthSecretKey = "manhunt.devAuthSecret"
    static let ageYearsKey = "manhunt.ageYears"
    /// When true, access/refresh tokens stay in the Keychain across launches until Sign out.
    static let rememberSignInKey = "manhunt.rememberSignIn"
    static let tooYoungNote = "TagSprint is not available for people under 13."
    static let nameBlockedNote = "That display name is not allowed."
    static let safetyAcknowledgedKey = "manhunt.hasAcknowledgedSafety"
    static let safetyDisclaimerCopy =
        "Play only where it is legal and safe. You are responsible for your surroundings. "
        + "TagSprint is not for reckless use on public roads or anywhere you could hurt yourself or others."

    var hasAcknowledgedSafety: Bool {
        defaults.bool(forKey: Self.safetyAcknowledgedKey)
    }

    private var blockList: PlayerBlockList { PlayerBlockList(defaults: defaults) }
    private var pendingEnterLive = false

    init(
        service: GameService,
        serverURL: String = AppStore.defaultServerURL(),
        defaults: UserDefaults = .standard,
        torch: TorchControlling = DeviceTorch(),
        ranger: UWBRanging? = nil
    ) {
        self.service = service
        self.fake = service as? FakeGameService
        let liveService = service as? LiveGameService
        self.live = liveService
        if let ranger {
            self.ranger = ranger
        } else {
            self.ranger = UWBRangers.make(enabled: liveService != nil)
        }
        self.defaults = defaults
        self.torch = torch
        #if DEBUG
        if let stored = defaults.string(forKey: Self.serverURLKey), !stored.isEmpty {
            self.serverURL = stored
        } else {
            self.serverURL = serverURL
        }
        #else
        // Release always uses the baked-in API origin. A Debug install can leave a tunnel
        // URL in UserDefaults and would otherwise strand App Store builds on a dead host.
        self.serverURL = AppStore.defaultServerURL()
        #endif
        self.devAuthSecret = Self.loadHomeSecret(keychain: keychain, defaults: defaults)
        if let storedAge = defaults.string(forKey: Self.ageYearsKey), !storedAge.isEmpty {
            ageYears = storedAge
        }
        // Default true when the key was never written (first install).
        if defaults.object(forKey: Self.rememberSignInKey) == nil {
            rememberSignIn = true
            defaults.set(true, forKey: Self.rememberSignInKey)
        } else {
            rememberSignIn = defaults.bool(forKey: Self.rememberSignInKey)
        }
        // Align the live client with the last-used URL/key before any restore call.
        live?.updateBaseURL(URL(string: self.serverURL) ?? URL(string: "http://localhost:8000")!)
        live?.devAuthSecret = self.devAuthSecret
        if let fake {
            arenas = fake.storedArenas
        }
        self.ranger.onDistance = { [weak self] id, meters in
            self?.noteUWBDistance(id: id, meters: meters)
        }
        // The ping flash plays when its alert takes the slot, so it waits behind a tag
        // or out-of-bounds alert instead of flashing over it.
        alerts.onShow = { [weak self] alert in
            if case let .ping(role) = alert.kind {
                self?.pingPulse = PingPulse(role: role)
            }
        }
        location.onUpdate = { [weak self] loc in
            guard let self else { return }
            sendFix(from: loc, isFinal: false)
            receiveEditorFix(loc.coordinate)
        }
        location.onAccuracy = { [weak self] accuracy in
            self?.locationAccuracy = accuracy
        }
        location.onAuthorizationChange = { [weak self] accuracy in
            self?.noteLocationAuthorization(accuracy)
        }
        live?.onView = { [weak self] view in
            Self.deliverLiveCallback {
                self?.apply(view)
            }
        }
        live?.onQR = { [weak self] token in
            Self.deliverLiveCallback {
                self?.match?.qrToken = token
            }
        }
        live?.onEvent = { [weak self] event in
            Self.deliverLiveCallback {
                guard let self else { return }
                // A toast from a hunt that already ended must not land on Home.
                guard self.match != nil, self.screen == .live || self.screen == .lobby else { return }
                self.recordLiveEvent(event)
            }
        }
        live?.onReconnect = { [weak self] reconnecting in
            Self.deliverLiveCallback {
                self?.handleReconnect(reconnecting)
            }
        }
        live?.onRemoved = { [weak self] in
            Self.deliverLiveCallback {
                self?.handleRemovedFromLobby()
            }
        }
        live?.onSendFailure = { [weak self] _ in
            Self.deliverLiveCallback {
                self?.handleSendFailure()
            }
        }
        live?.onRefreshFailed = { [weak self] in
            Self.deliverLiveCallback {
                self?.signOut()
                self?.note = "Session expired. Sign in again."
            }
        }
        live?.onTokensRotated = { [weak self] auth in
            Self.deliverLiveCallback {
                self?.persistSessionTokens(access: auth.accessToken, refresh: auth.refreshToken)
                if let session = self?.session {
                    self?.session = Session(
                        displayName: session.displayName,
                        token: auth.accessToken
                    )
                }
            }
        }
        // Cold start: only restore when the player opted to stay signed in.
        if rememberSignIn {
            if let live, let storedRefresh = keychain.readRefreshToken() {
                live.refreshToken = storedRefresh
            }
            if let live, let storedAccess = keychain.readToken() {
                live.token = storedAccess
                // Pull display_name from /v1/me so Home reflects the signed-in user.
                Task { await restoreSessionFromStoredToken() }
            }
        } else {
            keychain.deleteToken()
            live?.token = nil
            live?.refreshToken = nil
        }
        location.onStreamFailure = { [weak self] in
            self?.situation = .reconnecting
            self?.note = "Location stream dropped. Reconnecting…"
        }
        let seeded = ProcessInfo.processInfo.environment["MANHUNT_SCREEN"]
        if let seeded, let mapped = AppScreen.fromLaunch(seeded) {
            screen = mapped
            if mapped != .signedOut {
                session = Session(displayName: Self.previewDisplayName, token: "preview")
            }
        }
    }

    /// GameSocket invokes callbacks in receive order. Main queue FIFO preserves
    /// that order while crossing to AppStore's actor; callbacks already on main
    /// execute inline so one cannot be deferred behind the next message.
    private nonisolated static func deliverLiveCallback(
        _ operation: @escaping @MainActor @Sendable () -> Void
    ) {
        let work: @Sendable () -> Void = {
            MainActor.assumeIsolated {
                operation()
            }
        }
        if Thread.isMainThread {
            work()
        } else {
            DispatchQueue.main.async(execute: work)
        }
    }

    static func makePreview() -> AppStore {
        let store = AppStore(service: FakeGameService())
        store.defaults.set(true, forKey: Self.safetyAcknowledgedKey)
        return store
    }

    static func makeForLaunch() -> AppStore {
        if ProcessInfo.processInfo.environment["MANHUNT_SCREEN"] != nil {
            return makePreview()
        }
        return makeLive()
    }

    static func makeLive() -> AppStore {
        let url = URL(string: AppStore.defaultServerURL()) ?? URL(string: "http://localhost:8000")!
        return AppStore(service: LiveGameService(baseURL: url), serverURL: url.absoluteString)
    }

    nonisolated static func defaultServerURL() -> String {
        Bundle.main.object(forInfoDictionaryKey: "ManhuntAPIBaseURL") as? String
            ?? "http://localhost:8000"
    }

    static func privacyPolicyURL() -> URL? {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: "ManhuntPrivacyPolicyURL") as? String,
              let url = URL(string: raw)
        else { return nil }
        return url
    }

    static func termsURL() -> URL? {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: "ManhuntTermsURL") as? String,
              let url = URL(string: raw)
        else { return nil }
        return url
    }

    static func supportEmail() -> String? {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: "ManhuntSupportEmail") as? String else {
            return nil
        }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    static func supportMailURL() -> URL? {
        guard let email = supportEmail() else { return nil }
        return URL(string: "mailto:\(email)")
    }

    private static func loadHomeSecret(keychain: KeychainStore, defaults: UserDefaults) -> String {
        if let existing = keychain.readHomeSecret(), !existing.isEmpty {
            return existing
        }
        if let legacy = defaults.string(forKey: devAuthSecretKey), !legacy.isEmpty {
            try? keychain.saveHomeSecret(legacy)
            defaults.removeObject(forKey: devAuthSecretKey)
            return legacy
        }
        return ""
    }

    private static func parseAgeYears(_ text: String) -> Int? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value = Int(trimmed), (0...120).contains(value) else { return nil }
        return value
    }

    private func resolvedAgeForAuth() -> Int? {
        if let fromField = Self.parseAgeYears(ageYears) {
            return fromField
        }
        if let stored = defaults.string(forKey: Self.ageYearsKey) {
            return Self.parseAgeYears(stored)
        }
        return nil
    }

    private func persistStoredAge(_ age: Int) {
        let text = String(age)
        ageYears = text
        defaults.set(text, forKey: Self.ageYearsKey)
    }

    var isHost: Bool { match?.snapshot.you.isHost ?? false }
    var isDemoGame: Bool { match?.snapshot.demo != nil }

    /// Active hiders the host can pick for Force tag in sample lobbies.
    var demoForceTagCandidates: [PlayerDTO] {
        guard let players = match?.snapshot.players else { return [] }
        return players.filter { $0.role == .hider && $0.status == .active }
    }
    var demoControlsEnabled: Bool { match?.snapshot.demo?.controlsEnabled == true }
    var joinCode: String { match?.snapshot.joinCode ?? "" }
    var lobbyPlayerCount: Int { match?.snapshot.playerCount ?? players.count }
    var hostName: String {
        guard let host = match?.snapshot.players.first(where: \.isHost) else {
            return "The host"
        }
        return blockList.displayName(for: host.playerId.uuidString, fallback: host.displayName)
    }

    /// Avatar colors for the whole roster. Same-initial players never share a color while the
    /// palette has one left. See `AvatarStyle` for the exact rule.
    var avatarStyles: [String: AvatarStyle.Style] {
        AvatarStyle.assign(players: players.map { (id: $0.id, name: $0.name) })
    }

    var players: [VisualPlayer] {
        guard let match else { return SamplePark.players }
        let list = blockList
        return match.snapshot.players.map { player in
            let point: VisualPoint
            if let loc = player.location {
                point = VisualPoint(latitude: loc.lat, longitude: loc.lon)
            } else {
                point = VisualPoint(latitude: 40.6616, longitude: -73.9688)
            }
            let spendable = player.points
                ?? (player.playerId == match.snapshot.you.playerId ? match.snapshot.you.points : 0)
            let earned = player.pointsEarned ?? spendable
            let id = player.playerId.uuidString
            return VisualPlayer(
                id: id,
                name: list.displayName(for: id, fallback: player.displayName),
                role: visualRole(player.role),
                isYou: player.playerId == match.snapshot.you.playerId,
                isHost: player.isHost,
                point: point,
                points: spendable,
                earned: earned,
                status: player.status,
                fixAt: player.location.flatMap { FixFreshness.parse($0.at) },
                fixKind: player.location?.kind
            )
        }
    }

    /// An unassigned viewer is not a seeker. Mapping them to seeker showed Scan tag, and every
    /// scan then failed with "Only seekers can tag."
    var viewingRole: VisualRole {
        switch match?.snapshot.you.role {
        case .hider: return .hider
        case .unassigned: return .unassigned
        case .seeker, nil: return .seeker
        }
    }

    var shownPoints: Int { match?.snapshot.you.points ?? 0 }

    /// True while the server radar effect is live on `you.effects`.
    var radarShowsSeekers: Bool {
        match?.snapshot.you.effects?.contains("radar") == true
    }

    /// Hider map: radar effect, or any seeker location the filtered view already sent
    /// (out-of-bounds reveal). Never invents pins from a rejected purchase.
    var shouldShowSeekerPins: Bool {
        if radarShowsSeekers { return true }
        return livePeople.contains { $0.role == .seeker && !$0.isYou }
    }

    /// Boundary and zones for the hunt on screen. The server snapshot wins.
    var mapArena: VisualArena {
        MatchMap.arena(snapshot: match?.snapshot.arena, local: arena)
    }

    var arena: VisualArena {
        if let selected = arenas.first(where: { $0.id.uuidString == arenaID }) {
            return selected.asVisual(place: selected.name)
        }
        if let match, let found = arenas.first(where: { $0.id == match.snapshot.gameId }) {
            return found.asVisual()
        }
        return SamplePark.riverside
    }

    var liveZones: [VisualZone] {
        mapArena.zones
    }

    var liveReveals: [MapReveal] {
        guard let reveals = match?.snapshot.reveals else { return [] }
        let list = blockList
        return reveals.map { pin in
            let id = pin.playerId.uuidString
            let fallback: String = {
                if let displayName = pin.displayName, !displayName.isEmpty {
                    return displayName
                }
                return "Player"
            }()
            return MapReveal(
                id: pin.revealId.uuidString,
                name: list.displayName(for: id, fallback: fallback),
                playerID: id,
                colorIndex: RevealPalette.index(for: pin.playerId),
                center: VisualPoint(latitude: pin.lat, longitude: pin.lon),
                radiusMeters: pin.radiusM
            )
        }
    }

    var livePeople: [VisualPlayer] {
        guard let match else { return [] }
        let base = players.filter { player in
            player.isYou || match.snapshot.players.first(where: { $0.playerId.uuidString == player.id })?.location != nil
        }
        if match.snapshot.you.status == .eliminated {
            return base.filter(\.isYou)
        }
        return base
    }

    var zoneShrinkClock: ZoneShrinkClock? {
        guard let match, let zone = match.snapshot.timers?.zone, match.snapshot.phase != .ended else { return nil }
        return ZoneShrinkClock(
            zone: zone,
            anchoredAt: match.clockAnchorAt,
            rate: ClockLead.rate(snapshot: match.snapshot, paused: paused)
        )
    }

    /// One orange line: the latest editor notice, otherwise the first blocking issue.
    var editorWarning: String? {
        if let notice = editor.notice, !notice.isEmpty { return notice }
        return editorIssues.first
    }

    var isSavingArena = false
    var isSavingPreset = false

    var editorIssues: [String] {
        editor.issues.map { issue in
            switch issue {
            case .playAreaTooSmall: return "Play area needs at least three points."
            case .playAreaRadiusInvalid: return ArenaValidator.radiusRangeMessage
            case let .selfIntersection(name): return "\(name) crosses itself."
            case let .outsidePlayArea(name): return "\(name) leaves the play area."
            }
        }
    }

    func signInPreview() {
        let name = Self.previewDisplayName
        fake?.signInSync(name)
        session = Session(displayName: name, token: "preview")
        displayName = name
        homeRoute = .shortTermSubmodes
        screen = .home
        Task { await registerPendingDeviceTokenIfNeeded() }
    }

    /// Persist the stay-signed-in checkbox from the sign-in form.
    func setRememberSignIn(_ value: Bool) {
        rememberSignIn = value
        defaults.set(value, forKey: Self.rememberSignInKey)
        if !value {
            keychain.deleteToken()
            live?.refreshToken = nil
            // Keep an in-memory session for this launch only.
        }
    }

    func signIn() {
        lastError = nil
        note = nil
        #if DEBUG
        defaults.set(serverURL, forKey: Self.serverURLKey)
        #endif
        defaults.set(rememberSignIn, forKey: Self.rememberSignInKey)
        try? keychain.saveHomeSecret(devAuthSecret)
        guard let age = Self.parseAgeYears(ageYears) else {
            note = "Enter your age as a number."
            return
        }
        if age < 13 {
            note = Self.tooYoungNote
            return
        }
        if !DisplayNameRules.isAllowed(displayName) {
            note = Self.nameBlockedNote
            return
        }
        persistStoredAge(age)
        if fake == nil {
            note = WakeCopy.message
        }
        Task { await finishSignInAfterStoreAge(kind: .dev) }
    }

    func signInWithApple(identityToken: String, nonce: String) {
        lastError = nil
        note = nil
        #if DEBUG
        defaults.set(serverURL, forKey: Self.serverURLKey)
        #endif
        defaults.set(rememberSignIn, forKey: Self.rememberSignInKey)
        guard let age = Self.parseAgeYears(ageYears) else {
            note = "Enter your age as a number."
            return
        }
        if age < 13 {
            note = Self.tooYoungNote
            return
        }
        if !DisplayNameRules.isAllowed(displayName) {
            note = Self.nameBlockedNote
            return
        }
        persistStoredAge(age)
        if fake == nil {
            note = WakeCopy.message
        }
        Task { await finishSignInAfterStoreAge(kind: .apple(identityToken, nonce)) }
    }

    private enum PendingSignIn {
        case dev
        case apple(String, String)
    }

    /// Store age category wins over typed age when the App Store shares it.
    private func finishSignInAfterStoreAge(kind: PendingSignIn) async {
        if fake == nil {
            switch await StoreAgeRange.evaluate() {
            case .under13:
                note = Self.tooYoungNote
                return
            case .sharingRequired:
                note = "Share your App Store age range to play. TagSprint is 13+."
                return
            case .allow, .unavailable:
                break
            }
        }
        switch kind {
        case .dev:
            if let fake {
                fake.signInSync(displayName)
                session = Session(displayName: displayName, token: "fake")
                homeRoute = .shortTermSubmodes
                withAnimation(.snappy(duration: 0.35)) {
                    screen = .home
                }
                Task { await registerPendingDeviceTokenIfNeeded() }
                return
            }
            note = WakeCopy.message
            await signInRemote()
        case let .apple(identityToken, nonce):
            if let fake {
                let age = Self.parseAgeYears(ageYears) ?? 0
                _ = try? await fake.signInWithApple(
                    identityToken: identityToken,
                    displayName: displayName,
                    nonce: nonce,
                    age: age
                )
                await registerPendingDeviceTokenIfNeeded()
                session = Session(displayName: displayName, token: "fake")
                withAnimation(.snappy(duration: 0.35)) {
                    screen = .home
                }
                return
            }
            note = WakeCopy.message
            await signInRemoteApple(identityToken: identityToken, nonce: nonce)
        }
    }

    /// Best-effort last ping when the hunt is backgrounded or the host ends it.
    func handleScenePhase(isBackground: Bool) {
        // .inactive -> .active (Control Center, a call banner) is not a return from the
        // background, so only restart the alert clock after a real background stay.
        if !isBackground, sceneWasBackground {
            // Back from the background: nothing was seen, so nothing was dropped. The
            // showing alert restarts its 4 s and the queue carries on in priority order.
            alerts.setBackgrounded(false)
            // A locked phone can leave the location stream silent. Restart it once, here.
            if screen == .live, location.restartIfStale() {
                lastLocationRestartAt = Date()
            }
            if screen == .live {
                live?.reconnectIfSilent()
            }
        }
        sceneWasBackground = isBackground
        if isBackground {
            // The alert clock stops while nobody can look. Alerts keep queueing.
            alerts.setBackgrounded(true)
            turnOffFlashlight()
            if screen == .live {
                sendFinalPing()
            }
        }
    }

    func toggleFlashlight() {
        let target = !flashlightOn
        do {
            try torch.setOn(target)
            flashlightOn = target
        } catch let error as TorchError {
            flashlightOn = false
            note = error.localizedDescription
        } catch {
            flashlightOn = false
            note = "Could not toggle flashlight."
        }
    }

    func turnOffFlashlight() {
        guard flashlightOn else { return }
        flashlightOn = false
        do {
            try torch.setOn(false)
        } catch let error as TorchError {
            note = error.localizedDescription
        } catch {
            note = "Could not turn off flashlight."
        }
    }

    func sendFix(from location: CLLocation, isFinal: Bool, battery: Float? = nil) {
        if match?.snapshot.demo != nil { return }
        lastSentLocation = location
        if location.course >= 0 {
            pulseHeadingDeg = location.course
        }
        let level = battery ?? UIDevice.current.batteryLevel
        let choice = LocationFlag.choose(battery: level, isFinal: isFinal, wasLow: sentLowBattery)
        sentLowBattery = choice.nowLow
        live?.sendLocation(
            lat: location.coordinate.latitude,
            lon: location.coordinate.longitude,
            accuracyM: location.horizontalAccuracy,
            flag: choice.flag,
            battery: level >= 0 ? level : nil,
            floorId: reportedFloorId
        )
        fake?.recordLocationFlag(choice.flag)
    }

    func sendFinalPing() {
        guard let fix = lastSentLocation ?? location.lastFix else { return }
        sendFix(from: fix, isFinal: true)
    }

    /// Player-selected floor for multi-floor arenas. Re-sends the latest fix so the server updates immediately.
    func setReportedFloorId(_ id: String?) {
        reportedFloorId = id
        guard match?.snapshot.demo == nil else { return }
        if let fix = lastSentLocation ?? location.lastFix {
            sendFix(from: fix, isFinal: false)
        }
    }

    private func syncReportedFloorIfNeeded(from view: PlayerViewDTO) {
        guard !mapArena.floors.isEmpty else {
            reportedFloorId = nil
            return
        }
        if reportedFloorId == nil {
            reportedFloorId = view.you.floorId
                ?? mapArena.defaultFloorId
                ?? mapArena.floors.first?.id
        }
    }

    func recordLiveEvent(_ event: LiveEventDTO, now: Date = Date()) {
        if screen == .live,
           let announcement = TagAnnouncement(event: event, blockList: blockList),
           seenTagAnnouncementSequences.insert(event.seq).inserted
        {
            enqueueTagAnnouncement(announcement, now: now)
        }

        // Safety net: the server already withholds your own "sent a last fix" event.
        // Matched on ids, never on text.
        if event.type == "final_ping", let sender = event.playerId,
           sender == match?.snapshot.you.playerId {
            return
        }

        guard PauseChrome.shouldToast(eventTitle: event.type) else { return }
        let ignored: Set<String> = ["started", "player_joined", "location"]
        let trimmed = event.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !ignored.contains(event.type), !trimmed.isEmpty else { return }
        alerts.enqueue(
            LiveAlert(
                text: trimmed,
                tone: event.tone,
                priority: Self.alertPriority(forEventType: event.type),
                subjectKey: Self.alertSubjectKey(
                    forEventType: event.type,
                    playerID: event.playerId,
                    seq: event.seq
                ),
                createdAt: now
            ),
            now: now
        )
    }

    /// Subject plus type. A player going dark arrives as both a `signal_lost` event and a
    /// safety banner, so both use `dark:<player id>` and collapse into one alert. Events
    /// with no player id use the event's own sequence so two of them never merge.
    static func alertSubjectKey(forEventType type: String, playerID: UUID?, seq: Int? = nil) -> String {
        let subject = playerID?.uuidString ?? "game"
        if type == "signal_lost" {
            return "dark:\(subject)"
        }
        if playerID == nil, let seq {
            return "\(type):\(seq)"
        }
        return "\(type):\(subject)"
    }

    /// Tag and out-of-bounds outrank a player going dark, which outranks everything else.
    static func alertPriority(forEventType type: String) -> AlertPriority {
        switch type {
        case "tag", "out_of_bounds", "wrong_floor": return .tagOrBounds
        case "signal_lost", "signal_loss_penalty", "final_ping": return .safety
        default: return .update
        }
    }

    private func enqueueTagAnnouncement(_ announcement: TagAnnouncement, now: Date) {
        guard tagAnnouncement != nil else {
            tagAnnouncement = announcement
            tagAnnouncementStartedAt = now
            scheduleTagAnnouncementExpiry(id: announcement.id)
            return
        }
        pendingTagAnnouncements.append(announcement)
    }

    func clearExpiredTagAnnouncement(now: Date = Date()) {
        guard tagAnnouncement != nil,
              let startedAt = tagAnnouncementStartedAt,
              now.timeIntervalSince(startedAt) >= 2
        else { return }
        tagAnnouncementExpiryTask?.cancel()
        if pendingTagAnnouncements.isEmpty {
            tagAnnouncement = nil
            tagAnnouncementStartedAt = nil
        } else {
            let next = pendingTagAnnouncements.removeFirst()
            tagAnnouncement = next
            tagAnnouncementStartedAt = now
            scheduleTagAnnouncementExpiry(id: next.id)
        }
    }

    private func scheduleTagAnnouncementExpiry(id: Int) {
        tagAnnouncementExpiryTask?.cancel()
        tagAnnouncementExpiryTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, let self, self.tagAnnouncement?.id == id else { return }
            self.clearExpiredTagAnnouncement()
        }
    }

    private func clearTagAnnouncements() {
        tagAnnouncementExpiryTask?.cancel()
        tagAnnouncementExpiryTask = nil
        tagAnnouncement = nil
        tagAnnouncementStartedAt = nil
        pendingTagAnnouncements = []
        seenTagAnnouncementSequences = []
    }

    /// Safety banners ("went dark") alert once per banner id and collapse per player, so a
    /// flapping signal cannot flood the queue. Other banners stay in the top column.
    private func enqueueNewSafetyBanners(in view: PlayerViewDTO, now: Date) {
        let current = Set(view.banners.map(\.bannerId))
        defer { seenBannerIDs = current }
        for banner in view.banners where banner.tone == "safety" && !seenBannerIDs.contains(banner.bannerId) {
            alerts.enqueue(
                LiveAlert(
                    text: banner.detail.isEmpty ? banner.title : "\(banner.title). \(banner.detail)",
                    tone: banner.tone,
                    priority: .safety,
                    // Same key as the `signal_lost` event for this player: one event, one alert.
                    subjectKey: Self.alertSubjectKey(
                        forEventType: "signal_lost",
                        playerID: banner.playerId
                    ),
                    createdAt: now
                ),
                now: now
            )
        }
    }

    /// Ends the visible alert after its 4 seconds and shows the next queued one.
    func clearExpiredLiveUpdate(now: Date = Date()) {
        alerts.advance(now: now)
    }

    /// Short-lived toast for demo/errors. Snapshot banners stay on their own UI.
    func presentNote(_ text: String?, ttlSeconds: Double = 4) {
        note = text
        noteExpiryTask?.cancel()
        guard let text else { return }
        noteExpiryTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(ttlSeconds))
            guard !Task.isCancelled, let self else { return }
            if self.note == text {
                self.note = nil
            }
        }
    }

    func deleteAccount() async {
        do {
            try await service.deleteAccount()
            signOut()
        } catch {
            note = "Could not delete your account. Try again or email support."
        }
    }

    func signOut() {
        turnOffFlashlight()
        decoyPicking = false
        moveSafeZoneId = nil
        showRescuePicker = false
        showMoveSafePicker = false
        mapPickPowerID = nil
        demoPicking = false
        live?.disconnect()
        let refresh = live?.refreshToken ?? keychain.readRefreshToken()
        live?.refreshToken = nil
        location.stop()
        stopUWB()
        // Best-effort revoke. A down server still clears the local session.
        Task { try? await service.logout(refreshToken: refresh) }
        keychain.deleteToken()
        session = nil
        match = nil
        pingPulse = nil
        clearConnectionHiccup(restoreSituation: true)
        withAnimation(.snappy(duration: 0.35)) {
            screen = .signedOut
        }
        joinDraft = ""
        pendingInviteCode = nil
        joinMessage = nil
        note = nil
        homeRoute = .shortTermSubmodes
        alerts.reset()
        seenBannerIDs = []
        clearTagAnnouncements()
        noteExpiryTask?.cancel()
    }

    /// Leave the current lobby/hunt (POST /leave) then return home.
    func goHome() {
        leaveMatchThenHome()
    }

    func leaveMatchThenHome() {
        let gameID = match?.snapshot.gameId
        turnOffFlashlight()
        decoyPicking = false
        moveSafeZoneId = nil
        showRescuePicker = false
        showMoveSafePicker = false
        mapPickPowerID = nil
        demoPicking = false
        location.stop()
        live?.disconnect()
        stopUWB()
        match = nil
        hostLobbyOverrides = [:]
        reportedFloorId = nil
        pulseHeadingDeg = nil
        scopePulseFrozenHeading = nil
        pingPulse = nil
        screen = .home
        homeRoute = .shortTermSubmodes
        note = nil
        alerts.reset()
        seenBannerIDs = []
        clearTagAnnouncements()
        noteExpiryTask?.cancel()
        guard let gameID else { return }
        Task {
            try? await service.leave(gameID: gameID)
        }
    }
    func openHomeFamilies() {
        homeRoute = .shortTermSubmodes
    }

    func openShortTermFamily() {
        homeRoute = .shortTermSubmodes
    }

    /// Short-term submode → arena + ruleset create screen.
    func beginCreate(submode: HomeSubmode) {
        createPresetID = submode.presetID
        note = nil
        lastError = nil
        createModuleLoadGeneration += 1
        let generation = createModuleLoadGeneration
        Task {
            await loadCreatePresetModules(expectedGeneration: generation)
            guard generation == createModuleLoadGeneration else { return }
            screen = .createGame
        }
    }

    /// Incognito create → All rules shows the stealth kit, not Classic chase modules.
    var incognitoPackRulesEditorOnly: Bool {
        !presetManagementEnabled && createPresetID == "incognito"
    }

    func backFromCreate() {
        screen = .home
    }

    /// Legacy entry; defaults to Classic short-term create.
    func openCreate() {
        homeRoute = .shortTermSubmodes
        beginCreate(submode: .classic)
    }
    func openPreset() {
        presetManagementEnabled = true
        presetReturn = screen == .preset ? presetReturn : screen
        // Load the schema before the form appears. Replacing `modules` under a
        // visible segmented picker crashes SwiftUI with an index-out-of-range trap.
        Task {
            await refreshPresetEditor()
            screen = .preset
        }
    }

    /// Opens the current in-memory modules as a rules editor without preset management.
    func openCurrentRules() {
        presetManagementEnabled = false
        presetReturn = screen == .preset ? presetReturn : screen
        Task {
            await refreshPresetEditor()
            screen = .preset
        }
    }

    func openNewPreset() {
        beginNewPreset()
        openPreset()
    }

    func refreshPresetEditor() async {
        // Keep the host's in-memory edits. Replacing wholesale wiped them every
        // time the editor reopened.
        if let remote = try? await service.fetchModules(), !remote.isEmpty {
            let current = PresetOverrides.from(modules: modules)
            modules = ModuleForm.apply(current, to: remote)
        }
        if let saved = try? await service.savedPresets() {
            savedPresets = saved
        }
    }

    /// Fresh schema plus built-in preset defaults for the create screen.
    func loadCreatePresetModules(expectedGeneration: Int? = nil) async {
        if let expectedGeneration, expectedGeneration != createModuleLoadGeneration {
            return
        }
        editingPresetID = nil
        guard let schema = try? await service.fetchModules(), !schema.isEmpty else {
            if createPresetID == "incognito" {
                note = "Could not load rules from the server. Check the home server URL."
            }
            return
        }
        let presetModules = await builtInPresetModules(for: createPresetID)
        modules = ModuleForm.apply(presetModules, to: schema)
        if let saved = try? await service.savedPresets() {
            savedPresets = saved
        }
        if let expectedGeneration, expectedGeneration != createModuleLoadGeneration {
            return
        }
    }

    private func builtInPresetModules(for presetID: String) async -> [String: [String: RuleValue]] {
        if let presets = try? await service.listBuiltInPresets(),
           let match = presets.first(where: { $0.id == presetID }),
           !match.modules.isEmpty || presetID == "classic" {
            return match.modules
        }
        return BuiltInPreset.moduleOverrides(presetID: presetID)
    }

    /// Built-in preset fields the form cannot represent still ship on create (e.g. Dark `location_mode: off`).
    static func createOverrides(
        modules: [VisualModule],
        arena: Arena?,
        presetID: String
    ) -> [String: [String: RuleValue]] {
        var overrides = PresetOverrides.from(modules: modules, arena: arena)
        let presetFields = BuiltInPreset.moduleOverrides(presetID: presetID)
        for (moduleID, fields) in presetFields {
            var merged = overrides[moduleID] ?? [:]
            for (key, value) in fields {
                let hostEditableIncognito =
                    presetID == "incognito"
                    && (
                        (moduleID == "roles" && key == "hunt_structure")
                        || (moduleID == "map_mode" && key == "mode")
                    )
                if hostEditableIncognito {
                    if merged[key] == nil {
                        merged[key] = value
                    }
                } else {
                    merged[key] = value
                }
            }
            overrides[moduleID] = merged
        }
        var filtered = PresetPackFilter.filter(overrides, presetID: presetID)
        // Hidden tag card is not on the form. Pin the pack method so create cannot
        // POST Classic `qr` into an Incognito lobby (or the reverse).
        var tagPolicy = filtered["tag_policy"] ?? [:]
        tagPolicy["method"] = .string(presetID == "incognito" ? "uwb_pulse" : "qr")
        filtered["tag_policy"] = tagPolicy
        return filtered
    }

    func savePreset() async {
        if isSavingPreset { return }
        isSavingPreset = true
        defer { isSavingPreset = false }
        let name = presetName.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = name.isEmpty ? "Custom" : name
        let overrides = PresetOverrides.from(modules: modules)
        do {
            let saved: SavedPresetDTO
            if let editingPresetID {
                saved = try await service.updatePreset(
                    id: editingPresetID,
                    name: title,
                    modules: overrides
                )
            } else {
                saved = try await service.savePreset(name: title, modules: overrides)
            }
            savedPresets.removeAll { $0.id == saved.id }
            savedPresets.insert(saved, at: 0)
            editingPresetID = saved.id
            note = "Saved \(saved.name)."
        } catch let error as ServiceError {
            note = error.message
        } catch {
            note = "Could not save the preset."
        }
    }

    func applySavedPreset(_ preset: SavedPresetDTO) {
        modules = ModuleForm.apply(preset.modules, to: modules)
        presetName = preset.name
        editingPresetID = preset.id
        note = "Loaded \(preset.name)."
    }

    func loadPreset(_ preset: SavedPresetDTO) {
        applySavedPreset(preset)
    }

    func beginNewPreset() {
        editingPresetID = nil
        presetName = ""
        modules = ModuleForm.offlineModules()
        note = nil
        presetManagementEnabled = true
    }

    func renamePreset(id: String, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let preset = savedPresets.first(where: { $0.id == id }) else { return }
        Task {
            do {
                let saved = try await service.updatePreset(id: id, name: trimmed, modules: preset.modules)
                if let index = savedPresets.firstIndex(where: { $0.id == id }) {
                    savedPresets[index] = saved
                }
                if editingPresetID == id {
                    presetName = saved.name
                }
                note = "Renamed \(saved.name)."
            } catch {
                note = "Could not rename the preset."
            }
        }
    }

    func deletePreset(id: String) {
        Task {
            do {
                try await service.deletePreset(id: id)
                savedPresets.removeAll { $0.id == id }
                if editingPresetID == id {
                    beginNewPreset()
                }
                note = "Preset deleted."
            } catch {
                note = "Could not delete the preset."
            }
        }
    }

    var showsPendingInvite: Bool { pendingInviteCode != nil }

    /// Invite links fill the join field and leave joining to the player.
    /// While signed out the code waits here and shows up on Home after sign-in.
    @discardableResult
    func open(url: URL) -> AppError? {
        // The web banner's bare "Open app" link only brings the app forward.
        if InviteLink.isLaunchOnly(url) { return nil }
        guard let code = InviteLink.joinCode(from: url) else {
            lastError = .invalidFormat
            joinMessage = "That link is not a hunt invite."
            return .invalidFormat
        }
        if code == joinCode { return nil }
        lastError = nil
        joinMessage = nil
        joinDraft = code
        pendingInviteCode = code
        switch screen {
        case .createGame, .preset:
            // presetReturn can point back into a lobby mid-match; stay put then.
            if match == nil { screen = .home }
        case .lobby, .live:
            presentNote("Leave this game to join \(code).")
        case .signedOut, .home, .results, .arenaEditor:
            // Never drop an unsaved arena or a finished match's results for a link.
            break
        }
        return nil
    }

    func openInvite(_ payload: String) {
        guard let code = InviteLink.joinCode(fromQR: payload) else {
            lastError = .invalidFormat
            joinMessage = "That code is not a hunt invite."
            return
        }
        _ = join(code: code)
    }

    var inviteURL: URL? {
        let code = joinCode
        guard JoinCode.isValid(code) else { return nil }
        return InviteLink.url(joinCode: code)
    }

    func closePreset() {
        screen = presetReturn == .preset ? .home : presetReturn
    }

    func openLobbyAsHost() {
        let id = selectedArenaID() ?? arenas.first?.id
        guard let id else {
            lastError = .missingArena
            note = "Pick an arena from your account, or create one in the arena editor."
            return
        }
        createMatch(arenaID: id, presetID: createPresetID)
    }

    func createMatch(arenaID: UUID, presetID: String) {
        clearTagAnnouncements()
        lastError = nil
        guard let selected = arenas.first(where: { $0.id == arenaID }) else {
            lastError = .missingArena
            note = "Pick an arena from your account, or create one in the arena editor."
            return
        }
        // Keep the live map boundary in sync with the arena used for create.
        self.arenaID = arenaID.uuidString
        let overrides = Self.createOverrides(
            modules: modules,
            arena: selected,
            presetID: presetID
        )
        hostLobbyOverrides = overrides
        guard let fake else {
            Task {
                guard await syncDisplayNameBeforeMatchIfNeeded() else { return }
                await createMatchRemote(arenaID: arenaID, presetID: presetID, overrides: overrides)
            }
            return
        }
        syncDisplayNameBeforeMatchIfNeededSync()
        do {
            let view = try fake.createGameSync(
                arenaID: arenaID,
                presetID: presetID,
                overrides: overrides
            )
            apply(view)
            screen = .lobby
        } catch {
            lastError = .missingArena
        }
    }

    var selectedArena: Arena? {
        guard let id = selectedArenaID() else { return arenas.first }
        return arenas.first(where: { $0.id == id })
    }

    func applyRulePreset(_ preset: RulePreset) {
        var updated = modules
        preset.apply(to: &updated)
        modules = updated
        editingPresetID = nil
    }

    func join() {
        _ = join(code: joinDraft)
    }

    @discardableResult
    func join(code: String) -> AppError? {
        clearTagAnnouncements()
        lastError = nil
        note = nil
        let normalized = JoinCode.normalize(code)
        guard JoinCode.isValid(normalized) else {
            lastError = .invalidFormat
            joinMessage = "Codes are 6 characters."
            return .invalidFormat
        }
        guard let fake else {
            joinDraft = normalized
            Task {
                guard await syncDisplayNameBeforeMatchIfNeeded() else { return }
                await joinRemote(normalized)
            }
            return nil
        }
        syncDisplayNameBeforeMatchIfNeededSync()
        do {
            let view = try fake.joinSync(code: normalized)
            apply(view)
            screen = .lobby
            joinMessage = nil
            pendingInviteCode = nil
            return nil
        } catch let error as ServiceError {
            lastError = error.code == .gameNotFound ? .notFound : .service(error.code)
            joinMessage = error.message
            return error.code == .gameNotFound ? .notFound : .service(error.code)
        } catch {
            lastError = .notFound
            joinMessage = "No game is using \(normalized)."
            return .notFound
        }
    }

    func randomizeRoles() {
        randomizeRoles(seekerCount: seekerCount)
    }

    func randomizeRoles(seekerCount: Int) {
        guard let id = match?.snapshot.gameId else { return }
        if let fake, let view = try? fake.randomizeRolesSync(gameID: id, seekerCount: seekerCount) {
            apply(view)
            return
        }
        Task {
            if let view = try? await service.randomizeRoles(gameID: id, seekerCount: seekerCount) {
                apply(view)
            }
        }
    }

    func cycleRole(_ id: String) {
        guard isHost, let uuid = UUID(uuidString: id), var snapshot = match?.snapshot,
              let index = snapshot.players.firstIndex(where: { $0.playerId == uuid }),
              let gameID = match?.snapshot.gameId
        else { return }
        // The server sends a null role when it hides that player's team (Incognito). Guessing
        // "hider" for a blank row would silently overwrite a role the host cannot see.
        guard let currentRole = snapshot.players[index].role else {
            presentNote("Roles are hidden in this mode. Use Randomize roles.")
            return
        }
        // Open / unassigned is no longer assignable from the lobby.
        let next: PlayerRole
        switch currentRole {
        case .hider: next = .seeker
        case .seeker: next = .hider
        case .unassigned: next = .hider
        }
        // Optimistic pill update; the service call is what the server starts from.
        snapshot.players[index].role = next
        match?.snapshot = snapshot
        lastError = nil
        note = nil
        if let fake {
            if let view = try? fake.setRoleSync(gameID: gameID, playerID: uuid, role: next) {
                apply(view)
            }
            return
        }
        Task {
            do {
                let view = try await service.setRole(gameID: gameID, playerID: uuid, role: next)
                apply(view)
            } catch {
                note = "Could not update that role. Try again."
                lastError = .service(.internal)
            }
        }
    }

    @discardableResult
    func startMatch() -> AppError? {
        guard let id = match?.snapshot.gameId else { return .service(.gameNotFound) }
        guard let fake else {
            Task { await startRemote() }
            return nil
        }
        do {
            let view = try fake.startSync(gameID: id)
            apply(view)
            enterLive()
            return nil
        } catch let error as ServiceError where error.code == .needBothRoles {
            lastError = .needBothRoles
            note = Self.needBothRolesCopy
            return .needBothRoles
        } catch {
            lastError = .service(.internal)
            note = "Could not start the hunt."
            return .service(.internal)
        }
    }

    func startLive() { _ = startMatch() }

    static let needBothRolesCopy = "Assign at least one hider and one seeker before starting."

    func endMatch() {
        let peakFrom = peakTriggerInput()
        if let fake, let id = match?.snapshot.gameId, let view = try? fake.endSync(gameID: id) {
            apply(view)
        } else if let id = match?.snapshot.gameId {
            Task {
                if let view = try? await service.end(gameID: id) { apply(view) }
            }
        }
        sendFinalPing()
        location.stop()
        live?.disconnect()
        if screen != .results {
            screen = .results
            considerPeaks(from: peakFrom, to: peakTriggerInput())
        }
        Task { await loadTimeline() }
    }

    func endLive() { endMatch() }

    func pauseOrResume() {
        paused.toggle()
        guard let id = match?.snapshot.gameId, live != nil else { return }
        Task {
            if paused {
                if let view = try? await service.pause(gameID: id) { apply(view) }
            } else {
                if let view = try? await service.resume(gameID: id) { apply(view) }
            }
        }
    }

    func undoLastTag() {
        guard isHost, let id = match?.snapshot.gameId else { return }
        Task {
            do {
                let view = try await service.undoTag(gameID: id)
                apply(view)
                note = "Last tag undone."
            } catch {
                note = "Could not undo the tag."
            }
        }
    }

    func acknowledgeSafety() {
        guard isHost, let id = match?.snapshot.gameId else { return }
        Task {
            do {
                let view = try await service.ackSafety(gameID: id)
                apply(view)
                note = "Safety alert acknowledged."
            } catch {
                note = "Could not acknowledge the safety alert."
            }
        }
    }

    /// Host edits the timers from the lobby. Returns true when the server accepted the change.
    /// Roles and players are never touched. Everyone else sees the new rules on the next view.
    /// Host toggles Incognito Blind Lobby. Enable only while alone in the lobby.
    @discardableResult
    func setBlindLobby(enabled: Bool) async -> Bool {
        let accepted = await updateLobbyRules(["blind_lobby": ["enabled": .bool(enabled)]])
        if accepted, enabled {
            HuntPeakAudio.play(resourceName: "blind_lobby_on")
        }
        return accepted
    }

    @discardableResult
    func updateLobbyRules(_ overrides: [String: [String: RuleValue]]) async -> Bool {
        guard isHost, let gameID = match?.snapshot.gameId else { return false }
        do {
            let view = try await service.updateRules(gameID: gameID, overrides: overrides)
            apply(view)
            mergeHostLobbyOverrides(overrides)
            syncModules(from: overrides)
            note = "Rules updated."
            return true
        } catch let error as ServiceError {
            note = Self.lobbyEditCopy(for: error)
        } catch {
            // TODO: tell the player whether this was offline or a server fault once the
            // connection-health work exposes that distinction here.
            note = "Could not update the rules."
        }
        return false
    }

    /// Host resizes the play circle from the lobby. Same contract as `updateLobbyRules`.
    @discardableResult
    func setLobbyRadius(_ radiusM: Double) async -> Bool {
        guard isHost, let gameID = match?.snapshot.gameId else { return false }
        guard ArenaValidator.isValidPlayRadius(radiusM) else {
            note = ArenaValidator.radiusRangeMessage
            return false
        }
        do {
            let view = try await service.setLobbyRadius(gameID: gameID, radiusM: radiusM)
            apply(view)
            note = "Play area updated."
            return true
        } catch let error as ServiceError {
            note = Self.lobbyEditCopy(for: error)
        } catch {
            note = "Could not update the play area."
        }
        return false
    }

    /// Keep the host rules form aligned with lobby POST overrides.
    private func syncModules(from overrides: [String: [String: RuleValue]]) {
        modules = ModuleForm.apply(overrides, to: modules)
    }

    private func mergeHostLobbyOverrides(_ overrides: [String: [String: RuleValue]]) {
        for (moduleID, fields) in overrides {
            var module = hostLobbyOverrides[moduleID] ?? [:]
            for (key, value) in fields {
                module[key] = value
            }
            hostLobbyOverrides[moduleID] = module
        }
    }

    private var incognitoPulseVolume: String {
        LobbyRuleDraft.pulseVolume(from: hostLobbyOverrides)
    }

    private func pulseHeadingForClaim() -> Double? {
        guard incognitoPulseVolume == "cone" else { return nil }
        return scopePulseFrozenHeading ?? pulseHeadingDeg
    }

    private static func lobbyEditCopy(for error: ServiceError) -> String {
        switch error.code {
        case .notHost: return "Only the host can change the rules."
        case .wrongPhase: return "Rules can only change in the lobby."
        case .lobbyNotEmpty: return "Blind Lobby can only be turned on before anyone joins."
        default: return error.message.isEmpty ? "The change did not go through." : error.message
        }
    }

    func removeLobbyPlayer(_ id: String) {
        guard isHost, let gameID = match?.snapshot.gameId, let playerID = UUID(uuidString: id) else { return }
        Task {
            do {
                let view = try await service.removePlayer(gameID: gameID, playerID: playerID)
                apply(view)
                note = "Player removed."
            } catch {
                note = "Could not remove that player."
            }
        }
    }

    func taunt() {
        guard let id = match?.snapshot.gameId else { return }
        guard match?.snapshot.you.role == .hider, match?.snapshot.phase == .active else {
            note = "Taunt is only for hiders during the hunt."
            return
        }
        Task {
            do {
                let view = try await service.taunt(gameID: id)
                // No success note: the server's taunt event is the one announcement, for everyone.
                apply(view)
            } catch let error as ServiceError {
                note = Self.copy(for: error.code)
            } catch {
                note = "Could not taunt."
            }
        }
    }

    /// Stash an APNs device token until after sign-in, then register it.
    func setPendingDeviceToken(_ token: String) {
        pendingDeviceToken = token
        Task { await registerPendingDeviceTokenIfNeeded() }
    }

    func leaveResults() {
        clearTagAnnouncements()
        clearPeakAnnouncement()
        match = nil
        note = nil
        screen = .home
    }

    func rematch() {
        clearTagAnnouncements()
        clearPeakAnnouncement()
        guard let snapshot = match?.snapshot else { return }
        let id = snapshot.gameId
        let sampleCodes: Set<String> = ["PARK42", "MERC42"]
        if isDemoGame, snapshot.you.isHost, sampleCodes.contains(snapshot.joinCode) {
            lastError = nil
            if let err = join(code: snapshot.joinCode) {
                lastError = err
                note = "Could not restart the sample lobby."
            }
            return
        }
        lastError = nil
        if let fake {
            do {
                let view = try fake.rematchSync(gameID: id)
                timeline = []
                note = nil
                apply(view)
                screen = .lobby
            } catch let error as ServiceError {
                lastError = .service(error.code)
                note = error.message
            } catch {
                lastError = .service(.internal)
                note = "Could not start a rematch."
            }
            return
        }
        Task { await rematchRemote(gameID: id) }
    }

    private func rematchRemote(gameID: UUID) async {
        do {
            let view = try await service.rematch(gameID: gameID)
            timeline = []
            note = nil
            apply(view)
            screen = .lobby
            live?.connect(gameID: view.gameId)
        } catch let error as ServiceError {
            lastError = .service(error.code)
            note = error.message
        } catch {
            lastError = .unreachable
            note = "Is the home server running?"
        }
    }

    func editArena(_ id: String) {
        arenaID = id
        if let uuid = UUID(uuidString: id), let arena = arenas.first(where: { $0.id == uuid }) {
            loadEditor(from: arena)
            editorHomeCoordinate = CLLocationCoordinate2D(
                latitude: EditorCamera.snapTarget(user: userGeoPoint).latitude,
                longitude: EditorCamera.snapTarget(user: userGeoPoint).longitude
            )
        } else if let sample = SamplePark.arenas.first(where: { $0.id == id }) {
            draftBoundary = sample.boundary
            draftBoundaryCircle = sample.boundaryCircle
            draftZones = sample.zones
        }
        screen = .arenaEditor
    }

    func beginNewArena() {
        arenaID = "new"
        editor = ArenaEditorModel()
        tool = .playArea
        draftCrosshair = nil
        draftBoundary = []
        draftZones = []
        refreshDraftsFromEditor()
        let snap = EditorCamera.snapTarget(user: userGeoPoint)
        editorHomeCoordinate = CLLocationCoordinate2D(latitude: snap.latitude, longitude: snap.longitude)
        if live != nil {
            location.requestFix()
        }
        awaitingEditorFrame = true
        screen = .arenaEditor
    }

    /// Permission sheet answered. Frame immediately when a fix is already in hand.
    func noteLocationAuthorization(_ accuracy: LocationReporter.Accuracy) {
        locationAccuracy = accuracy
        guard screen == .arenaEditor, awaitingEditorFrame else { return }
        let decision = EditorFraming.afterAuthorization(
            accuracy: accuracy,
            hasFix: location.lastFix != nil,
            boundaryCount: editor.boundary.vertices.count
        )
        if accuracy == .denied {
            awaitingEditorFrame = false
            return
        }
        if decision.frameNow, let fix = location.lastFix {
            receiveEditorFix(fix.coordinate)
        }
    }

    /// First fix for a new arena moves the camera once. Later fixes only update the home pin.
    func receiveEditorFix(_ coordinate: CLLocationCoordinate2D) {
        guard screen == .arenaEditor, editor.boundary.vertices.count < 3 else { return }
        editorHomeCoordinate = coordinate
        guard awaitingEditorFrame else { return }
        editorFrameID += 1
        awaitingEditorFrame = false
    }

    func updateEditorCrosshair(_ point: VisualPoint) {
        draftCrosshair = point
        let geo = GeoPoint(latitude: point.latitude, longitude: point.longitude)
        if let edge = editor.previewEdge(near: geo) {
            draftHighlightedEdge = (
                VisualPoint(latitude: edge.0.latitude, longitude: edge.0.longitude),
                VisualPoint(latitude: edge.1.latitude, longitude: edge.1.longitude)
            )
        } else {
            draftHighlightedEdge = nil
        }
    }

    func clearPlayArea() {
        editor.clearPlayArea()
        refreshDraftsFromEditor()
    }

    func drop(at point: VisualPoint) {
        editor.tool = editorTool(from: tool)
        editor.addMapPoint(GeoPoint(latitude: point.latitude, longitude: point.longitude))
        refreshDraftsFromEditor()
    }

    func selectPlayEdge(_ index: Int) {
        editor.selectEdge(index)
    }

    func selectPlayVertex(_ index: Int) {
        editor.selectVertex(index)
    }

    func deletePlayVertex(_ index: Int) {
        editor.deleteVertex(at: index)
        refreshDraftsFromEditor()
    }

    func beginNewZoneShape() {
        editor.beginNewShape()
        refreshDraftsFromEditor()
    }

    func renameZone(id: UUID, to name: String) {
        editor.renameZone(id: id, to: name)
        refreshDraftsFromEditor()
    }

    func deleteZone(id: UUID) {
        editor.deleteZone(id: id)
        refreshDraftsFromEditor()
    }

    /// Layers sheet: keep editing this polygon. Safe circles stay rename-and-delete only.
    func editZoneShape(id: UUID) {
        editor.editZone(id)
        tool = arenaTool(from: editor.tool)
    }

    func undoDrop() {
        editor.undo()
        refreshDraftsFromEditor()
    }

    func saveArena() {
        if isSavingArena { return }
        let trimmed = editor.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = trimmed.isEmpty ? "New arena" : trimmed
        if !DisplayNameRules.isAllowed(name) {
            let text = Self.nameBlockedNote
            editor.notice = text
            note = text
            return
        }
        let prepared = editor.preparedForSave()
        if !prepared.blocking.isEmpty {
            let text = issueCopy(prepared.blocking[0])
            editor.notice = text
            note = text
            return
        }
        // Editing an existing arena must PUT the same id. Creating always POSTs a new one.
        let existingID = UUID(uuidString: arenaID)
        let isUpdate = arenaID != "new"
            && existingID != nil
            && arenas.contains(where: { $0.id == existingID })
        var arena = prepared.arena
        arena.id = isUpdate ? existingID! : UUID()
        arena.name = name
        let warnings = prepared.warnings
        isSavingArena = true
        Task {
            defer { isSavingArena = false }
            do {
                let saved: Arena
                if isUpdate {
                    saved = try await service.updateArena(arena)
                    if let index = arenas.firstIndex(where: { $0.id == saved.id }) {
                        arenas[index] = saved
                    } else {
                        arenas.append(saved)
                    }
                } else {
                    saved = try await service.createArena(arena)
                    arenas.append(saved)
                }
                arenaID = saved.id.uuidString
                if warnings.isEmpty {
                    note = "Arena saved."
                } else {
                    note = warnings.joined(separator: " ") + " Arena saved."
                }
                screen = .home
            } catch let error as ServiceError {
                let text = arenaFailureText(error)
                editor.notice = text
                note = text
            } catch {
                let text = "Could not save the arena. Is the home server running?"
                editor.notice = text
                note = text
            }
        }
    }

    private func arenaFailureText(_ error: ServiceError) -> String {
        guard error.code == .arenaInvalid, let issue = error.issues.first else {
            return error.message
        }
        switch issue.code {
        case "self_intersection":
            return "\(issue.name ?? "A shape") crosses itself."
        case "outside_play_area":
            return "\(issue.name ?? "A zone") leaves the play area."
        case "too_many_zones":
            return "An arena can have at most 30 zones."
        case "play_area_too_small":
            return "Play area needs at least three points."
        case "play_area_radius_invalid":
            return ArenaValidator.radiusRangeMessage
        default:
            return error.message
        }
    }

    func renameArena(id: UUID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, var arena = arenas.first(where: { $0.id == id }) else { return }
        guard DisplayNameRules.isAllowed(trimmed) else {
            note = Self.nameBlockedNote
            return
        }
        arena.name = trimmed
        Task {
            do {
                let saved = try await service.updateArena(arena)
                if let index = arenas.firstIndex(where: { $0.id == saved.id }) {
                    arenas[index] = saved
                }
                note = "Arena renamed."
            } catch {
                note = "Could not rename the arena."
            }
        }
    }

    func deleteArena(id: UUID) {
        Task {
            do {
                try await service.deleteArena(id: id)
                arenas.removeAll { $0.id == id }
                note = "Arena deleted."
            } catch {
                note = "Could not delete the arena."
            }
        }
    }

    private static func visualRole(_ role: PlayerRole?) -> VisualRole {
        switch role {
        case .hider: .hider
        case .seeker: .seeker
        case .unassigned, nil: .unassigned
        }
    }

    func dockPowerChips() -> [PowerChip] {
        guard let snapshot = match?.snapshot else {
            return SamplePark.powerUps.filter { $0.role == viewingRole }
        }
        guard let serverList = snapshot.powerUps else {
            return SamplePark.powerUps.filter { $0.role == viewingRole }
        }
        // Classic and Incognito both define `shield` with different detail copy.
        // Prefer Incognito chrome when the server dock includes an Incognito-only id.
        let classicByID = Dictionary(uniqueKeysWithValues: SamplePark.powerUps.map { ($0.id, $0) })
        let incognitoByID = Dictionary(uniqueKeysWithValues: SamplePark.incognitoKit.map { ($0.id, $0) })
        let serverIDs = Set(serverList.map(\.id))
        let incognitoOnly = Set(incognitoByID.keys).subtracting(classicByID.keys)
        let preferIncognito = !serverIDs.isDisjoint(with: incognitoOnly)
        return serverList.compactMap { dto in
            let visual = Self.visualRole(dto.role)
            guard visual == viewingRole else { return nil }
            let known = preferIncognito
                ? (incognitoByID[dto.id] ?? classicByID[dto.id])
                : (classicByID[dto.id] ?? incognitoByID[dto.id])
            return PowerChip(
                id: dto.id,
                title: dto.title,
                detail: known?.detail ?? "",
                cost: dto.cost,
                role: visual,
                systemImage: known?.systemImage ?? "bolt.fill",
                available: dto.available ?? true
            )
        }
    }

    func purchaseRequest(
        for chip: PowerChip,
        hasTarget: Bool = false,
        targetInsidePlayArea: Bool = true
    ) -> PurchaseRequest? {
        guard let snapshot = match?.snapshot else { return nil }
        return PurchaseRequest(
            balance: snapshot.you.points,
            cost: chip.cost,
            cooldownRemaining: snapshot.you.cooldowns?[chip.id] ?? 0,
            phase: snapshot.phase,
            role: snapshot.you.role,
            requiredRole: chip.role == .hider ? .hider : .seeker,
            status: snapshot.you.status,
            requiresTarget: PowerUpRules.requiresTarget(powerID: chip.id),
            hasTarget: hasTarget,
            targetInsidePlayArea: targetInsidePlayArea,
            available: chip.available
        )
    }

    func powerChipDecision(
        for chip: PowerChip,
        hasTarget: Bool = false,
        targetInsidePlayArea: Bool = true
    ) -> PurchaseDecision? {
        guard let request = purchaseRequest(
            for: chip,
            hasTarget: hasTarget,
            targetInsidePlayArea: targetInsidePlayArea
        ) else { return nil }
        return PowerUpRules.decide(request)
    }

    func chipIsTappable(_ chip: PowerChip) -> Bool {
        guard let request = purchaseRequest(for: chip) else { return false }
        return PowerUpRules.chipIsTappable(request)
    }

    func buyPower(_ chip: PowerChip) {
        guard let request = purchaseRequest(for: chip) else { return }
        let decision = PowerUpRules.decide(request)
        if case .denied(.unavailable) = decision {
            note = denialNote(for: decision)
            return
        }
        guard PowerUpRules.chipIsTappable(request) else { return }
        if chip.id == "decoy" || chip.id == "create_safe" || chip.id == "tripwire" {
            beginMapPick(powerID: chip.id)
            switch chip.id {
            case "decoy":
                note = "Pan the map, then drop a decoy inside the play area."
            case "tripwire":
                note = "Pan the map, then drop a tripwire band inside the play area."
            default:
                note = "Pan the map, then drop a safe zone inside the play area."
            }
            return
        }
        if chip.id == "rescue" {
            let targets = rescueablePlayers
            if targets.isEmpty {
                note = "No tagged seekers to rescue."
                return
            }
            if targets.count == 1 {
                confirmRescue(playerID: targets[0].playerId.uuidString)
                return
            }
            showRescuePicker = true
            note = "Pick a tagged seeker to rescue."
            return
        }
        if chip.id == "move_safe" {
            let zones = movableSafeZones
            if zones.isEmpty {
                note = "No circle safe zones to move."
                return
            }
            if zones.count == 1 {
                beginMoveSafe(zoneID: zones[0].id)
                return
            }
            showMoveSafePicker = true
            note = "Pick a safe zone, then a new spot on the map."
            return
        }
        guard decision == .allowed else {
            note = denialNote(for: decision)
            return
        }
        submitPurchase(chip, extra: [:])
    }

    /// Seekers who were converted from hiders and can be rescued.
    /// Blocked players stay eligible — rescue UI shows their anonymized name via `players`.
    /// Converted seekers still hunting, and eliminated hiders. Matches `_rescuable` on the server.
    var rescueablePlayers: [PlayerDTO] {
        guard let match else { return [] }
        let me = match.snapshot.you.playerId
        return match.snapshot.players.filter {
            guard $0.playerId != me else { return false }
            return ($0.role == .seeker && $0.status == .active && $0.convertedFromHider)
                || ($0.role == .hider && $0.status == .eliminated)
        }
    }

    var blockedPlayers: [BlockedPlayerEntry] { blockList.entries }

    func anonymizedBlockedName(for playerID: String) -> String? {
        blockList.anonymizedName(for: playerID)
    }

    func reportMailURL(playerID: String, displayName: String) -> URL? {
        guard let gameID = match?.snapshot.gameId,
              let id = UUID(uuidString: playerID)
        else { return nil }
        return PlayerReportMail.url(
            gameID: gameID,
            playerID: id,
            displayName: displayName,
            supportEmail: Self.supportEmail()
        )
    }

    func blockPlayer(_ playerID: String, displayName: String? = nil) {
        let realName = match?.snapshot.players
            .first { $0.playerId.uuidString == playerID }?
            .displayName
        let fromSnapshot = realName.flatMap { $0.isEmpty ? nil : $0 }
        let fromArg = displayName.flatMap { $0.isEmpty ? nil : $0 }
        var list = blockList
        list.block(playerID, displayName: fromSnapshot ?? fromArg ?? "Player")
        if fake == nil, let playerUUID = UUID(uuidString: playerID) {
            Task {
                try? await service.blockPlayer(playerID: playerUUID)
            }
        }
        note = "Player blocked on this device and on the server."
    }

    func unblockPlayer(_ playerID: String) {
        var list = blockList
        list.unblock(playerID)
        note = "Player unblocked."
    }

    /// One-time first-hunt safety disclaimer (UserDefaults). In-game banner ack is `acknowledgeSafety()`.
    func acknowledgeSafetyDisclaimer() {
        defaults.set(true, forKey: Self.safetyAcknowledgedKey)
        showSafetyModal = false
        if pendingEnterLive {
            pendingEnterLive = false
            performEnterLive()
        }
    }

    /// Circle safe zones the seeker can relocate with Move safe.
    var movableSafeZones: [VisualZone] {
        liveZones.filter { $0.kind == .safe && $0.radiusMeters != nil }
    }

    func confirmRescue(playerID: String) {
        showRescuePicker = false
        guard let chip = dockPowerChips().first(where: { $0.id == "rescue" }) else { return }
        let decision = powerChipDecision(for: chip, hasTarget: true)
        guard decision == .allowed else {
            note = denialNote(for: decision)
            return
        }
        submitPurchase(chip, extra: [:], targetPlayerId: playerID)
    }

    func beginMoveSafe(zoneID: String) {
        showMoveSafePicker = false
        moveSafeZoneId = zoneID
        beginMapPick(powerID: "move_safe")
        let name = movableSafeZones.first(where: { $0.id == zoneID })?.name ?? "safe zone"
        note = "Pan the map, then drop a new spot for \(name)."
    }

    func cancelRescuePicker() {
        showRescuePicker = false
        if note == "Pick a tagged seeker to rescue." { note = nil }
    }

    func cancelMoveSafePicker() {
        showMoveSafePicker = false
        moveSafeZoneId = nil
        if note == "Pick a safe zone, then a new spot on the map." { note = nil }
    }

    private func beginMapPick(powerID: String) {
        demoPicking = false
        showRescuePicker = false
        showMoveSafePicker = false
        decoyPicking = true
        mapPickPowerID = powerID
    }

    func cancelDecoyPick() {
        decoyPicking = false
        mapPickPowerID = nil
        moveSafeZoneId = nil
        note = nil
    }

    func dropDecoy(at point: VisualPoint) {
        let powerID = mapPickPowerID ?? "decoy"
        guard let chip = dockPowerChips().first(where: { $0.id == powerID }) else { return }
        // Deny outside the yellow play area before POST. Server still re-checks
        // the session arena boundary; this keeps lat/lon off the wire when the
        // map the player sees already says the point is outside.
        let geo = GeoPoint(latitude: point.latitude, longitude: point.longitude)
        let inside = ArenaGeometry.contains(geo, in: playAreaPolygon())
        let decision = powerChipDecision(
            for: chip,
            hasTarget: true,
            targetInsidePlayArea: inside
        )
        guard decision == .allowed else {
            note = denialNote(for: decision)
            return
        }
        if powerID == "move_safe" {
            guard let zoneId = moveSafeZoneId else {
                note = "Pick a safe zone first."
                return
            }
            submitPurchase(
                chip,
                extra: ["lat": point.latitude, "lon": point.longitude],
                clearingDecoyPick: true,
                zoneId: zoneId
            )
            return
        }
        submitPurchase(chip, extra: ["lat": point.latitude, "lon": point.longitude], clearingDecoyPick: true)
    }

    /// Play area drawn on the live map (`HuntMap` boundary).
    private func playAreaPolygon() -> Polygon {
        Polygon(
            vertices: mapArena.boundary.map {
                GeoPoint(latitude: $0.latitude, longitude: $0.longitude)
            }
        )
    }

    private func submitPurchase(
        _ chip: PowerChip,
        extra: [String: Double],
        clearingDecoyPick: Bool = false,
        targetPlayerId: String? = nil,
        zoneId: String? = nil
    ) {
        guard let id = match?.snapshot.gameId else { return }
        Task {
            do {
                let view = try await service.purchase(
                    gameID: id,
                    powerID: chip.id,
                    extra: extra,
                    targetPlayerId: targetPlayerId,
                    zoneId: zoneId
                )
                apply(view)
                if clearingDecoyPick {
                    decoyPicking = false
                    mapPickPowerID = nil
                    moveSafeZoneId = nil
                }
                // No success note: the server's purchase event announces it, so it is not shown twice.
                note = nil
            } catch let error as ServiceError {
                // Stay in pick mode on TARGET_OUTSIDE so the player can drop again.
                // Prefer the server message (Tracker mode denial, disabled power, etc.).
                note = Self.purchaseCopy(for: error)
            } catch {
                note = "Could not buy \(chip.title)."
            }
        }
    }

    private func denialNote(for decision: PurchaseDecision?) -> String? {
        guard case let .denied(reason) = decision else { return nil }
        switch reason {
        case .insufficientPoints: return "Not enough points."
        case .coolingDown: return "That power-up is still cooling down."
        case .wrongPhase: return "Power-ups are only available during the hunt."
        case .wrongRole: return "Wrong role for that power-up."
        case .eliminated: return "You are out of this round."
        case .needsTarget: return "Pick a spot on the map first."
        case .targetOutside: return "Decoy has to sit inside the play area."
        case .unavailable:
            return "Tracker needs timed Fuzzy or Precise location (not Hot/cold or Persistent)."
        }
    }

    static func purchaseCopy(for error: ServiceError) -> String {
        if !error.message.isEmpty, error.message != error.code.rawValue {
            return error.message
        }
        return purchaseCopy(for: error.code)
    }

    static func purchaseCopy(for code: ErrorCode) -> String {
        switch code {
        case .insufficientPoints: return "Not enough points."
        case .coolingDown: return "That power-up is still cooling down."
        case .wrongPhase: return "Power-ups are only available during the hunt."
        case .wrongRole: return "Wrong role for that power-up."
        case .eliminated: return "You are out of this round."
        case .needsTarget: return "Pick a spot on the map first."
        case .targetOutside: return "Decoy has to sit inside the play area."
        default: return "Purchase did not go through (\(code.rawValue))."
        }
    }

    /// Host changed reveal mode: turn Tracker off when it would conflict.
    func syncTrackerAvailability() {
        TrackerAvailability.syncEnabled(in: &modules)
    }

    var scopeEffectActive: Bool {
        match?.snapshot.you.effects?.contains("scope") == true
    }

    /// Incognito demo only: blown cover is not part of Classic/PARK42.
    var demoBlownCoverAvailable: Bool {
        TagChrome.usesPulseTagging(tagMethod: match?.snapshot.tagMethod)
    }

    /// Seeker cone overlay while Scope is armed.
    var scopeAimOverlay: ScopeAimOverlay? {
        guard scopeEffectActive,
              match?.snapshot.you.role == .seeker,
              let you = livePeople.first(where: \.isYou)
        else { return nil }
        let radius = scopePulseRadiusM()
        let halfAngle = scopeConeHalfAngleDeg()
        let heading = pulseHeadingForClaim()
        return ScopeAimOverlay(
            center: you.point,
            headingDeg: heading,
            radiusM: radius,
            halfAngleDeg: halfAngle
        )
    }

    private func scopePulseRadiusM() -> Double {
        if let value = hostLobbyOverrides["power_ups"]?["scope_radius_m"], case .int(let meters) = value {
            return Double(meters)
        }
        return PulseTagRules.scopeBubbleRadiusM
    }

    private func scopeConeHalfAngleDeg() -> Double {
        if let value = hostLobbyOverrides["tag_policy"]?["cone_half_angle_deg"], case .int(let deg) = value {
            return Double(deg)
        }
        return 30
    }

    private func pulseBubbleRadiusM() -> Double {
        PulseTagRules.bubbleRadiusM(scopeActive: scopeEffectActive)
    }

    /// Distances used for the pulse bubble. Demo bots have no Nearby Interaction
    /// radio, so MERC42 falls back to GPS between snapshot pins.
    private func pulseDistances() -> [UUID: Double] {
        var distances = uwbDistance
        guard isDemoGame, let match else { return distances }
        guard let you = match.snapshot.players.first(where: { $0.playerId == match.snapshot.you.playerId }),
              let youLoc = you.location
        else { return distances }
        let origin = GeoPoint(latitude: youLoc.lat, longitude: youLoc.lon)
        for player in match.snapshot.players where player.playerId != you.playerId {
            if distances[player.playerId] != nil { continue }
            guard player.status == .active, let loc = player.location else { continue }
            distances[player.playerId] = ArenaGeometry.meters(
                from: origin,
                to: GeoPoint(latitude: loc.lat, longitude: loc.lon)
            )
        }
        return distances
    }

    /// True when Incognito pulse has at least one hider inside the UWB bubble.
    var pulseTagEnabled: Bool {
        guard TagChrome.usesPulseTagging(tagMethod: match?.snapshot.tagMethod),
              match?.snapshot.you.role == .seeker,
              match?.snapshot.phase == .active
        else { return false }
        return PulseTagRules.pulseEnabled(
            distances: pulseDistances(),
            radiusM: pulseBubbleRadiusM()
        )
    }

    func pulseCandidates() -> [(UUID, Double)] {
        PulseTagRules.inBubbleCandidates(
            distances: pulseDistances(),
            radiusM: pulseBubbleRadiusM()
        )
    }

    /// Seeker pulse control in Incognito (`tag_method` `uwb_pulse`).
    func pulseTag(windupS: Double? = nil) {
        tagMessage = nil
        guard let id = match?.snapshot.gameId else { return }
        if scopeEffectActive, windupS == nil {
            tagMessage = "Hold Pulse about a second for extended range."
            return
        }
        let candidates = pulseCandidates()
        guard !candidates.isEmpty else {
            tagMessage = "No one in pulse range."
            return
        }
        let windup = windupS ?? (scopeEffectActive ? PulseTagRules.scopeWindupMinimumS : nil)
        Task {
            do {
                let view = try await service.claimPulse(
                    gameID: id,
                    candidates: candidates,
                    windupS: windup,
                    headingDeg: pulseHeadingForClaim()
                )
                apply(view)
                tagMessage = "Tag accepted."
            } catch let error as ServiceError {
                tagMessage = Self.copy(for: error)
            } catch {
                tagMessage = "Could not send the tag."
            }
        }
    }

    /// Hold-to-pulse while Scope is active. Cancels when range drops or the finger lifts early.
    func beginScopePulseHold() {
        guard scopeEffectActive, scopePulseWindupTask == nil else { return }
        guard pulseTagEnabled else {
            tagMessage = "No one in pulse range."
            return
        }
        if incognitoPulseVolume == "cone" {
            scopePulseFrozenHeading = pulseHeadingDeg ?? lastSentLocation.flatMap {
                $0.course >= 0 ? $0.course : nil
            }
        }
        scopePulseHoldProgress = 0
        scopePulseWindupTask = Task { @MainActor in
            let windup = PulseTagRules.scopeWindupMinimumS
            let started = Date()
            var lastHapticStep = -1
            while !Task.isCancelled {
                if !pulseTagEnabled {
                    tagMessage = "No one in pulse range."
                    cancelScopePulseHold()
                    return
                }
                let elapsed = Date().timeIntervalSince(started)
                scopePulseHoldProgress = min(1, elapsed / windup)
                let step = Int(scopePulseHoldProgress * 10)
                if step > lastHapticStep {
                    lastHapticStep = step
                    let generator = UIImpactFeedbackGenerator(style: .light)
                    generator.prepare()
                    generator.impactOccurred(intensity: CGFloat(0.25 + 0.75 * scopePulseHoldProgress))
                }
                if elapsed >= windup {
                    scopePulseWindupTask = nil
                    scopePulseHoldProgress = 0
                    UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
                    pulseTag(windupS: windup)
                    return
                }
                try? await Task.sleep(for: .milliseconds(50))
            }
        }
    }

    func cancelScopePulseHold() {
        scopePulseWindupTask?.cancel()
        scopePulseWindupTask = nil
        scopePulseFrozenHeading = nil
        scopePulseHoldProgress = 0
    }

    func noteUWBDistance(id: UUID, meters: Double) {
        uwbDistance[id] = meters
    }

    private func refreshUWBRanging(from view: PlayerViewDTO) {
        let usesPulse = TagChrome.usesPulseTagging(tagMethod: view.tagMethod)
        let pulsePhase = view.phase == .active || view.phase == .headStart
        guard usesPulse, pulsePhase else {
            stopUWB()
            return
        }
        publishUWBTokenIfNeeded(gameID: view.gameId, tagMethod: view.tagMethod)
        guard view.you.role == .seeker else {
            ranger.stop()
            uwbPeers = []
            uwbDistance = [:]
            return
        }
        let peers: [UWBPeer]
        if let relayed = view.uwbPeers, !relayed.isEmpty {
            peers = relayed.map {
                UWBPeer(id: $0.playerId, name: $0.displayName, token: $0.token)
            }
        } else {
            // Until NI tokens arrive from the server, keep roster rows for simulator tests.
            peers = view.players
                .filter { $0.role == .hider && $0.status == .active }
                .map { UWBPeer(id: $0.playerId, name: $0.displayName, token: "") }
        }
        let ids = Set(peers.map(\.id))
        uwbDistance = uwbDistance.filter { ids.contains($0.key) }
        uwbPeers = peers
        ranger.setPeers(peers)
    }

    private func publishUWBTokenIfNeeded(gameID: UUID, tagMethod: String?) {
        guard TagChrome.usesPulseTagging(tagMethod: tagMethod),
              live != nil,
              uwbTokenFor != gameID,
              let token = ranger.localToken()
        else { return }
        live?.sendUWBToken(token)
        uwbTokenFor = gameID
    }

    private func stopUWB() {
        ranger.stop()
        uwbPeers = []
        uwbDistance = [:]
        uwbTokenFor = nil
    }

    func submitQR(_ token: String) {
        tagMessage = nil
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let id = match?.snapshot.gameId else { return }
        Task {
            do {
                let view = try await service.claimQR(gameID: id, token: trimmed)
                apply(view)
                tagMessage = "Tag accepted."
            } catch let error as ServiceError {
                // Prefer server copy so web GPS "fuzzy" vs "too far" stays honest on iOS.
                tagMessage = Self.copy(for: error)
            } catch {
                tagMessage = "Could not send the tag."
            }
        }
    }

    static func copy(for error: ServiceError) -> String {
        if !error.message.isEmpty, error.message != error.code.rawValue {
            return error.message
        }
        return copy(for: error.code)
    }

    static func copy(for code: ErrorCode) -> String {
        switch code {
        case .notInPairingRange: return "Get closer. GPS says you are too far to tag."
        case .targetShielded: return "That hider has a shield up."
        case .targetInSafeZone: return "They are in a safe zone."
        case .tokenInvalid, .tokenExpired: return "That code is stale. Scan again."
        case .coolingDown: return "Taunt is still cooling down."
        case .wrongRole: return "Only seekers can tag."
        case .eliminated, .targetNotActive: return "That player is already out."
        case .wrongPhase: return "Tags are closed during this phase."
        case .needsTarget: return "No target."
        case .windupIncomplete: return "Hold Pulse for a full second while Scope is active."
        default: return "The tag did not go through (\(code.rawValue))."
        }
    }

    func apply(_ view: PlayerViewDTO, now: Date = Date()) {
        clearConnectionHiccup(restoreSituation: true)
        if PingDetector.didPing(previous: match?.snapshot, next: view) {
            // Priority 3. `alerts.onShow` starts the flash once this alert has the slot.
            let isHider = view.you.role == .hider
            alerts.enqueue(
                LiveAlert(
                    text: isHider ? "PINGED" : "PING",
                    tone: "warning",
                    priority: .ping,
                    subjectKey: "ping:\(view.you.role.rawValue)",
                    createdAt: now,
                    kind: .ping(view.you.role)
                ),
                now: now
            )
        }
        enqueueNewSafetyBanners(in: view, now: now)
        // Once per elimination, not every snapshot, like web's youStatus effect.
        if view.you.status == .eliminated, match?.snapshot.you.status != .eliminated {
            alerts.enqueue(
                LiveAlert(
                    text: "You're out — A seeker tagged you. Stay safe and wait for the hunt to end.",
                    tone: "danger",
                    priority: .tagOrBounds,
                    subjectKey: "out:self",
                    createdAt: now
                ),
                now: now
            )
        }
        let previousSnapshot = match?.snapshot
        if let notice = RolesShuffleNotice.make(previous: previousSnapshot, next: view) {
            presentRolesShuffle(notice)
        } else if view.phase != .lobby {
            clearRolesShuffleNotice()
        }
        let anchor = ClockLead.anchor(
            previous: match?.snapshot,
            previousAnchor: match?.clockAnchorAt,
            next: view,
            now: now
        )
        match = MatchHandle(snapshot: view, qrToken: match?.qrToken, clockAnchorAt: anchor)
        if screen == .lobby,
           let previousSnapshot,
           previousSnapshot.you.role != view.you.role {
            considerPeaks(
                from: PeakTriggerInput(
                    screen: .lobby,
                    phase: previousSnapshot.phase,
                    role: previousSnapshot.you.role
                ),
                to: PeakTriggerInput(screen: .lobby, phase: view.phase, role: view.you.role)
            )
        }
        switch view.phase {
        case .ended:
            pingPulse = nil
            stopUWB()
            turnOffFlashlight()
            decoyPicking = false
            moveSafeZoneId = nil
            showRescuePicker = false
            showMoveSafePicker = false
            mapPickPowerID = nil
            demoPicking = false
            location.stop()
            live?.disconnect()
            note = nil
            alerts.reset()
            noteExpiryTask?.cancel()
            let peakFrom = peakTriggerInput()
            let resultsShownBeforeEndedView = screen == .results
            screen = .results
            considerPeaks(from: peakFrom, to: peakTriggerInput())
            // Host `endMatch` on the live service sets results before `apply` includes `result.winner`.
            if resultsShownBeforeEndedView {
                presentPeak(kind: .end, role: view.you.role)
            }
            Task { await loadTimeline() }
        case .headStart:
            situation = .headStart
            paused = false
        case .paused:
            paused = true
            situation = .active
        case .active:
            paused = false
            if view.you.bounds.phase != "inside" {
                situation = .outOfBounds
            } else if view.you.floor.showsWrongFloorBanner {
                situation = .wrongFloor
            } else if view.you.status == .signalLost {
                situation = .signalLost
            } else if situation == .reconnecting {
                situation = .active
            } else {
                situation = .active
            }
            // A start event that landed before this rule existed should not
            // sit under the map once seekers are released.
            if note == "The hunt is on." {
                note = nil
            }
        case .lobby:
            break
        }
        if screen == .lobby, view.phase == .headStart || view.phase == .active || view.phase == .paused {
            enterLive()
        }
        syncReportedFloorIfNeeded(from: view)
        if view.you.bounds.phase != "inside", view.phase == .active || view.phase == .headStart {
            situation = .outOfBounds
        } else if view.you.floor.showsWrongFloorBanner,
                  view.phase == .active || view.phase == .headStart {
            situation = .wrongFloor
        }
        // Snapshot banners render in LiveGameView only. Ephemeral toasts use
        // presentNote() with its own TTL — do not mirror banners into `note`.
        refreshUWBRanging(from: view)
    }

    private func enterLive() {
        guard hasAcknowledgedSafety else {
            pendingEnterLive = true
            showSafetyModal = true
            return
        }
        performEnterLive()
    }

    private func performEnterLive() {
        let peakFrom = peakTriggerInput()
        screen = .live
        considerPeaks(from: peakFrom, to: peakTriggerInput())
        // FakeGameService UI tests must not touch CoreLocation; demo games use virtual movement.
        if live != nil, match?.snapshot.demo == nil {
            location.start()
        }
        if let id = match?.snapshot.gameId {
            live?.connect(gameID: id)
        }
    }

    // MARK: - Demo lobby controls

    func setDemoSpeed(_ speed: Int) {
        Task { await performDemoAction("set_speed", params: ["speed": .int(speed)], note: "Speed set to \(speed)x.") }
    }

    func demoSkipMinute() {
        Task { await performDemoAction("skip", params: ["seconds": .int(60)], note: "Skipped 1 minute.") }
    }

    func demoForceTag(hiderID: UUID? = nil) {
        var params: [String: RuleValue] = [:]
        if let hiderID { params["hider_id"] = .string(hiderID.uuidString) }
        Task { await performDemoAction("force_tag", params: params, note: "Forced tag.") }
    }

    func demoSwitchTeam(_ role: PlayerRole? = nil) {
        var params: [String: RuleValue] = [:]
        if let role { params["role"] = .string(role.rawValue) }
        Task { await performDemoAction("switch_team", params: params, note: "Switched team.") }
    }

    func demoEndPhase() {
        Task { await performDemoAction("end_phase", params: [:]) }
    }

    func demoForceReveal() {
        Task { await performDemoAction("force_reveal", params: [:], note: "Reveal triggered.") }
    }

    func demoAddPoints(_ amount: Int = 100) {
        Task { await performDemoAction("add_points", params: ["amount": .int(amount)], note: "Added \(amount) pts.") }
    }

    func demoToggleBotDark(botID: UUID? = nil, dark: Bool) {
        var params: [String: RuleValue] = ["dark": .bool(dark)]
        if let botID { params["bot_id"] = .string(botID.uuidString) }
        Task {
            await performDemoAction(
                "bot_go_dark",
                params: params,
                note: dark ? "Bot went dark." : "Bot signal restored."
            )
        }
    }

    func demoToggleBotOOB(botID: UUID? = nil, oob: Bool) {
        var params: [String: RuleValue] = ["oob": .bool(oob)]
        if let botID { params["bot_id"] = .string(botID.uuidString) }
        Task {
            await performDemoAction(
                "bot_oob",
                params: params,
                note: oob ? "Bot walking out of bounds." : "Bot returning inside."
            )
        }
    }

    func demoToggleLobbyHold() {
        let current = match?.snapshot.demo?.lobbyHold ?? false
        Task {
            await performDemoAction(
                "lobby_hold",
                params: ["hold": .bool(!current)],
                note: !current ? "Countdown paused." : "Countdown resumed."
            )
        }
    }

    func demoSetSeekerLock(_ mode: String) {
        Task { await performDemoAction("set_seeker_lock", params: ["mode": .string(mode)]) }
    }

    func demoGoToBot(botID: UUID) {
        Task {
            await performDemoAction(
                "go_to_bot",
                params: ["bot_id": .string(botID.uuidString)],
                note: "Moved next to bot."
            )
        }
    }

    func demoFreezeBots(_ frozen: Bool) {
        Task {
            await performDemoAction(
                "freeze_bots",
                params: ["frozen": .bool(frozen)],
                note: frozen ? "Bots frozen." : "Bots moving."
            )
        }
    }

    func demoSeekerTag() {
        Task { await performDemoAction("demo_seeker_tag", params: [:], note: "Tag sent.") }
    }

    func demoBlowCover(playerID: UUID? = nil) {
        var params: [String: RuleValue] = [:]
        if let playerID { params["player_id"] = .string(playerID.uuidString) }
        Task { await performDemoAction("blow_cover", params: params, note: "Blown cover.") }
    }

    func beginDemoMovePick() {
        decoyPicking = false
        moveSafeZoneId = nil
        showRescuePicker = false
        showMoveSafePicker = false
        mapPickPowerID = nil
        demoPicking = true
        note = "Pan the map, then drop where you want to walk."
    }

    func cancelDemoMovePick() {
        demoPicking = false
        note = nil
    }

    func dropDemoMove(at point: VisualPoint) {
        demoPicking = false
        Task {
            await performDemoAction(
                "move_me",
                params: ["lat": .double(point.latitude), "lon": .double(point.longitude)],
                note: "Walking there…"
            )
        }
    }

    @discardableResult
    func performDemoAction(
        _ action: String,
        params: [String: RuleValue],
        note successNote: String? = nil
    ) async -> Bool {
        guard let id = match?.snapshot.gameId else { return false }
        do {
            let view = try await service.demo(gameID: id, action: action, params: params)
            apply(view)
            if let successNote, view.banners.isEmpty {
                presentNote(successNote)
            }
            return true
        } catch let error as ServiceError {
            presentNote(error.message)
            return false
        } catch {
            presentNote("Demo action failed.")
            return false
        }
    }

    /// One failed ping must not toast; show after ≥2 send failures or continuous reconnect debounce.
    func handleSendFailure(_ reason: String = "") {
        _ = reason
        consecutiveSendFailures += 1
        situation = .reconnecting
        if consecutiveSendFailures >= 2 {
            presentHiccupNote()
        }
    }

    /// Health of this phone's own socket for the meter. Nil without a live socket
    /// (previews and the fake service), which hides the meter.
    func socketHealth() -> SocketHealth? {
        live?.socketHealth()
    }

    /// Tap on the meter: a short explanation through the shared alert queue, never a
    /// separate banner. One subject key, so repeated taps refresh a single entry.
    func explainConnection(now: Date = Date()) {
        guard let health = socketHealth() else { return }
        alerts.enqueue(
            LiveAlert(
                text: SocketMeter.explanation(for: health, now: now),
                tone: "info",
                priority: .update,
                subjectKey: "socket:meter",
                createdAt: now
            ),
            now: now
        )
    }

    func handleReconnect(_ reconnecting: Bool) {
        guard reconnecting else { return }
        situation = .reconnecting
        if reconnectingSince == nil {
            reconnectingSince = Date()
        }
        scheduleHiccupDebounceIfNeeded()
    }

    /// Kick / removed WS path: stop reconnect UX and return home.
    func handleRemovedFromLobby() {
        clearConnectionHiccup(restoreSituation: true)
        turnOffFlashlight()
        decoyPicking = false
        moveSafeZoneId = nil
        showRescuePicker = false
        showMoveSafePicker = false
        mapPickPowerID = nil
        demoPicking = false
        location.stop()
        live?.disconnect()
        match = nil
        pingPulse = nil
        alerts.reset()
        seenBannerIDs = []
        clearTagAnnouncements()
        withAnimation(.snappy(duration: 0.35)) {
            screen = .home
        }
        presentNote(Self.removedFromLobbyNote)
    }

    private func presentHiccupNote() {
        note = Self.connectionHiccupNote
        noteExpiryTask?.cancel()
    }

    private func scheduleHiccupDebounceIfNeeded() {
        guard hiccupDebounceTask == nil else { return }
        let delay = hiccupDebounceSeconds
        hiccupDebounceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self else { return }
            self.hiccupDebounceTask = nil
            guard self.situation == .reconnecting, self.reconnectingSince != nil else { return }
            self.presentHiccupNote()
        }
    }

    private func clearConnectionHiccup(restoreSituation: Bool) {
        let wasHiccup = note == Self.connectionHiccupNote
        consecutiveSendFailures = 0
        reconnectingSince = nil
        hiccupDebounceTask?.cancel()
        hiccupDebounceTask = nil
        if wasHiccup {
            note = nil
            noteExpiryTask?.cancel()
        }
        if restoreSituation, situation == .reconnecting {
            situation = .active
        }
    }

    /// Before create/join: if the field text differs from the session name, re-auth (same install id).
    private func syncDisplayNameBeforeMatchIfNeededSync() {
        let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard session?.displayName != trimmed else { return }
        guard let fake else { return }
        guard DisplayNameRules.isAllowed(trimmed) else {
            note = Self.nameBlockedNote
            return
        }
        fake.signInSync(trimmed)
        session = Session(displayName: trimmed, token: session?.token ?? "fake")
        displayName = trimmed
    }

    @discardableResult
    private func syncDisplayNameBeforeMatchIfNeeded() async -> Bool {
        let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }
        guard session?.displayName != trimmed else { return true }
        guard DisplayNameRules.isAllowed(trimmed) else {
            note = Self.nameBlockedNote
            return false
        }
        if fake != nil {
            syncDisplayNameBeforeMatchIfNeededSync()
            return session?.displayName == trimmed
        }
        guard let age = resolvedAgeForAuth() else {
            note = "Enter your age on the sign-in screen before creating or joining a game."
            return false
        }
        if age < 13 {
            note = Self.tooYoungNote
            return false
        }
        live?.updateBaseURL(URL(string: serverURL) ?? URL(string: "http://localhost:8000")!)
        live?.devAuthSecret = devAuthSecret
        do {
            let auth = try await service.signIn(
                displayName: trimmed,
                installationId: InstallationID.current(keychain: keychain),
                age: age
            )
            persistSessionTokens(access: auth.accessToken, refresh: auth.refreshToken)
            persistStoredAge(age)
            session = Session(displayName: auth.user.displayName, token: auth.accessToken)
            displayName = auth.user.displayName
            return true
        } catch let error as ServiceError where error.code == .tooYoung || error.code == .nameBlocked {
            displayName = trimmed
            lastError = .service(error.code)
            note = error.message.isEmpty ? (error.code == .tooYoung ? Self.tooYoungNote : Self.nameBlockedNote) : error.message
            return false
        } catch {
            // Keep the typed name locally; create/join may still fail with the old token.
            displayName = trimmed
            lastError = .unreachable
            note = "Could not update your name. Is the home server running?"
            return false
        }
    }

    private func restoreSessionFromStoredToken() async {
        do {
            let user = try await service.me()
            let token = live?.token ?? keychain.readToken() ?? ""
            session = Session(displayName: user.displayName, token: token)
            displayName = user.displayName
            homeRoute = .shortTermSubmodes
            if screen == .signedOut {
                withAnimation(.snappy(duration: 0.35)) {
                    screen = .home
                }
            }
            if let loaded = try? await service.arenas() { arenas = loaded }
            await registerPendingDeviceTokenIfNeeded()
        } catch let error as ServiceError where error.code == .unauthorized {
            // Stale token: stay signed out rather than showing a stale placeholder name.
            keychain.deleteToken()
            live?.token = nil
            live?.refreshToken = nil
            session = nil
        } catch {
            // Network / wrong URL: keep tokens when Remember me is on so a later launch can retry.
            if !rememberSignIn {
                keychain.deleteToken()
                live?.token = nil
                live?.refreshToken = nil
            }
            session = nil
            note = "Could not restore your session. Check the server URL and try Play again."
        }
    }

    /// Writes JWTs only when Remember me is checked; otherwise clears the Keychain.
    private func persistSessionTokens(access: String, refresh: String?) {
        guard rememberSignIn else {
            keychain.deleteToken()
            live?.refreshToken = nil
            return
        }
        try? keychain.saveToken(access)
        if let refresh {
            try? keychain.saveRefreshToken(refresh)
            live?.refreshToken = refresh
        }
    }

    private func signInRemote() async {
        live?.updateBaseURL(URL(string: serverURL) ?? URL(string: "http://localhost:8000")!)
        live?.devAuthSecret = devAuthSecret
        guard let age = resolvedAgeForAuth() else {
            note = "Enter your age as a number."
            return
        }
        do {
            let auth = try await service.signIn(
                displayName: displayName,
                installationId: InstallationID.current(keychain: keychain),
                age: age
            )
            await finishRemoteAuth(auth)
        } catch let error as ServiceError where error.code == .tooYoung || error.code == .nameBlocked {
            lastError = .service(error.code)
            note = error.message
        } catch {
            lastError = .unreachable
            note = Self.unreachableServerNote(serverURL: serverURL)
        }
    }

    private func signInRemoteApple(identityToken: String, nonce: String) async {
        live?.updateBaseURL(URL(string: serverURL) ?? URL(string: "http://localhost:8000")!)
        do {
            guard let age = resolvedAgeForAuth() else {
                note = "Enter your age as a number."
                return
            }
            let auth = try await service.signInWithApple(
                identityToken: identityToken,
                displayName: displayName,
                nonce: nonce,
                age: age
            )
            await finishRemoteAuth(auth)
        } catch let error as ServiceError where error.code == .tooYoung || error.code == .nameBlocked {
            lastError = .service(error.code)
            note = error.message
        } catch {
            lastError = .unreachable
            note = Self.unreachableServerNote(serverURL: serverURL)
        }
    }

    private static func unreachableServerNote(serverURL: String) -> String {
        #if DEBUG
        return "Is the home server running? Could not reach \(serverURL)."
        #else
        return "Could not reach the TagSprint server. It may still be waking—wait a minute and try again."
        #endif
    }

    private func finishRemoteAuth(_ auth: AuthOut) async {
        persistSessionTokens(access: auth.accessToken, refresh: auth.refreshToken)
        if let age = resolvedAgeForAuth() {
            persistStoredAge(age)
        }
        session = Session(displayName: auth.user.displayName, token: auth.accessToken)
        displayName = auth.user.displayName
        homeRoute = .shortTermSubmodes
        note = nil
        if let loaded = try? await service.arenas() { arenas = loaded }
        withAnimation(.snappy(duration: 0.35)) {
            screen = .home
        }
        await registerPendingDeviceTokenIfNeeded()
    }

    private func registerPendingDeviceTokenIfNeeded() async {
        guard session != nil, let token = pendingDeviceToken else { return }
        do {
            try await service.registerDeviceToken(token)
            pendingDeviceToken = nil
        } catch {
            // Keep the pending token; a later auth or retry can send it.
            note = "Could not register for push yet."
        }
    }

    func loadTimeline() async {
        guard let id = match?.snapshot.gameId else { return }
        if let events = try? await service.timeline(gameID: id) {
            timeline = TimelineOrder.sorted(events)
        }
    }

    private func createMatchRemote(
        arenaID: UUID,
        presetID: String,
        overrides: [String: [String: RuleValue]]
    ) async {
        do {
            let view = try await service.createGame(arenaID: arenaID, presetID: presetID, overrides: overrides)
            apply(view)
            screen = .lobby
            live?.connect(gameID: view.gameId)
        } catch let error as ServiceError where error.code == .arenaNotFound {
            lastError = .missingArena
            note = "Pick an arena from your account, or create one in the arena editor."
        } catch let error as ServiceError where error.code == .presetNotFound {
            lastError = .service(.presetNotFound)
            note =
                "This server does not support the Incognito preset. Rebuild the home server (scripts/home-server.sh up)."
        } catch let error as ServiceError {
            lastError = .service(error.code)
            note = Self.copy(for: error)
        } catch {
            lastError = .unreachable
            note = "Is the home server running?"
        }
    }

    private func joinRemote(_ code: String) async {
        do {
            let view = try await service.join(code: code)
            apply(view)
            screen = .lobby
            joinMessage = nil
            pendingInviteCode = nil
            live?.connect(gameID: view.gameId)
        } catch let error as ServiceError {
            lastError = error.code == .gameNotFound ? .notFound : .service(error.code)
            joinMessage = error.message
        } catch {
            lastError = .notFound
            joinMessage = "No game is using \(code)."
        }
    }

    private func startRemote() async {
        guard let id = match?.snapshot.gameId else { return }
        do {
            let view = try await service.start(gameID: id)
            apply(view)
            enterLive()
        } catch let error as ServiceError where error.code == .needBothRoles {
            lastError = .needBothRoles
            note = Self.needBothRolesCopy
        } catch {
            lastError = .service(.internal)
            note = "Could not start the hunt."
        }
    }

    private func selectedArenaID() -> UUID? {
        if let uuid = UUID(uuidString: arenaID) { return uuid }
        if arenaID == SamplePark.riverside.id { return Arena.riversideID }
        if arenaID == SamplePark.schoolyard.id { return Arena.schoolyardID }
        return nil
    }

    private func loadEditor(from arena: Arena) {
        editor = ArenaEditorModel()
        editor.load(
            name: arena.name,
            boundary: arena.boundary,
            zones: arena.zones,
            boundaryCircle: arena.boundaryCircle
        )
        tool = arena.boundaryCircle != nil ? .playCircle : .playArea
        editor.tool = editorTool(from: tool)
        refreshDraftsFromEditor()
    }

    private func refreshDraftsFromEditor() {
        draftBoundary = editor.boundary.vertices.map {
            VisualPoint(latitude: $0.latitude, longitude: $0.longitude)
        }
        draftBoundaryCircle = editor.boundaryCircle
        draftZones = editor.zones.map { $0.asVisual() }
        draftPending = editor.pendingVertices.map {
            VisualPoint(latitude: $0.latitude, longitude: $0.longitude)
        }
        draftCircleCenter = editor.pendingCircleCenterForMap.map {
            VisualPoint(latitude: $0.latitude, longitude: $0.longitude)
        }
        if let notice = editor.notice {
            note = notice
        }
    }

    private var userGeoPoint: GeoPoint? {
        guard let fix = location.lastFix else { return nil }
        return GeoPoint(latitude: fix.coordinate.latitude, longitude: fix.coordinate.longitude)
    }

    private func issueCopy(_ issue: ArenaIssue) -> String {
        switch issue {
        case .playAreaTooSmall: return "Play area needs at least three points."
        case .playAreaRadiusInvalid: return ArenaValidator.radiusRangeMessage
        case let .selfIntersection(name): return "\(name) crosses itself."
        case let .outsidePlayArea(name): return "\(name) leaves the play area."
        }
    }

    private func editorTool(from tool: ArenaTool) -> EditorTool {
        switch tool {
        case .playArea: return .playArea
        case .playCircle: return .playCircle
        case .safe: return .safeCircle
        case .outOfBounds: return .outOfBounds
        case .spawn: return .seekerSpawn
        }
    }

    private func arenaTool(from tool: EditorTool) -> ArenaTool {
        switch tool {
        case .playArea: return .playArea
        case .playCircle: return .playCircle
        case .safeCircle: return .safe
        case .outOfBounds: return .outOfBounds
        case .seekerSpawn: return .spawn
        }
    }

    private func visualRole(_ role: PlayerRole?) -> VisualRole {
        switch role {
        case .hider: return .hider
        case .seeker: return .seeker
        case .unassigned, nil: return .unassigned
        }
    }
}

private extension AppScreen {
    static func fromLaunch(_ raw: String) -> AppScreen? {
        switch raw {
        case "signIn": return .signedOut
        case "home": return .home
        case "create": return .createGame
        case "lobby": return .lobby
        case "live": return .live
        case "results": return .results
        case "arena": return .arenaEditor
        case "preset": return .preset
        default: return AppScreen(rawValue: raw)
        }
    }
}
