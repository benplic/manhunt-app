import Foundation

/// Thin REST client. First request of a session waits up to 60 s so a sleeping
/// Azure replica (Phase 2) or a slow home Docker boot can finish waking.
final class APIClient: @unchecked Sendable {
    /// `baseURL` and `token` are written on the main actor and read from request tasks on other
    /// executors. The lock keeps each read to a whole value. An unlocked read of a URL that is
    /// being replaced crashed the iOS suite inside `URL(string:relativeTo:)`.
    private let stateLock = NSLock()
    private var _baseURL: URL
    private var _token: String?
    var baseURL: URL {
        get { stateLock.withLock { _baseURL } }
        set { stateLock.withLock { _baseURL = newValue } }
    }
    var token: String? {
        get { stateLock.withLock { _token } }
        set { stateLock.withLock { _token = newValue } }
    }
    /// Party secret for POST /v1/auth/dev. Empty on local servers that do not require it.
    var devAuthSecret: String?
    /// Called once per request on 401. Return after rotating access_token.
    var refreshAccessToken: (() async throws -> Void)?
    private let session: URLSession
    private var hasCompletedFirstRequest = false

    init(baseURL: URL, session: URLSession = .shared) {
        self._baseURL = baseURL
        self.session = session
    }

    func get<T: Decodable>(_ path: String) async throws -> T {
        try await send(method: "GET", path: path, body: Optional<EmptyBody>.none)
    }

    func post<T: Decodable, B: Encodable>(_ path: String, body: B) async throws -> T {
        try await send(method: "POST", path: path, body: body)
    }

    func postEmpty<T: Decodable>(_ path: String) async throws -> T {
        try await send(method: "POST", path: path, body: Optional<EmptyBody>.none)
    }

    func put<T: Decodable, B: Encodable>(_ path: String, body: B) async throws -> T {
        try await send(method: "PUT", path: path, body: body)
    }

    func delete(_ path: String) async throws {
        let _: EmptyBody = try await send(method: "DELETE", path: path, body: Optional<EmptyBody>.none)
    }

    private func send<T: Decodable, B: Encodable>(method: String, path: String, body: B?) async throws -> T {
        let deadline = hasCompletedFirstRequest
            ? Date().addingTimeInterval(15)
            : Date().addingTimeInterval(60)
        var lastError: Error = ServiceError(code: .internal, message: "No request was sent.")
        var delay: TimeInterval = 1
        var didRefresh = false
        while Date() < deadline {
            do {
                let value: T = try await once(method: method, path: path, body: body)
                hasCompletedFirstRequest = true
                return value
            } catch let error as ServiceError {
                lastError = error
                if error.code == .unauthorized {
                    // Rotate once, then retry. Never refresh the refresh call itself.
                    if !didRefresh,
                       !path.contains("/auth/"),
                       let refreshAccessToken
                    {
                        didRefresh = true
                        try await refreshAccessToken()
                        continue
                    }
                    throw error
                }
                // Auth and rule errors will not recover by waiting.
                if ![ErrorCode.internal, .rateLimited].contains(error.code) {
                    throw error
                }
            } catch {
                lastError = error
            }
            try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            delay = min(delay * 2, 8)
        }
        if let service = lastError as? ServiceError { throw service }
        throw ServiceError(
            code: .internal,
            message: "Is the home server running? Could not reach \(baseURL.absoluteString)."
        )
    }

    private func once<T: Decodable, B: Encodable>(method: String, path: String, body: B?) async throws -> T {
        guard let url = URL(string: path, relativeTo: baseURL) else {
            throw ServiceError(code: .internal, message: "Bad path \(path).")
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if path.contains("/v1/auth/dev"), let devAuthSecret, !devAuthSecret.isEmpty {
            request.setValue(devAuthSecret, forHTTPHeaderField: "X-Manhunt-Dev-Secret")
        }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(body)
        }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw ServiceError(code: .internal, message: "Is the home server running?")
        }
        if (200..<300).contains(http.statusCode) {
            if T.self == EmptyBody.self {
                return EmptyBody() as! T
            }
            if data.isEmpty, T.self == EmptyBody.self {
                return EmptyBody() as! T
            }
            do {
                return try JSONDecoder().decode(T.self, from: data)
            } catch {
                throw ServiceError(code: .internal, message: "The server sent a body this build cannot read.")
            }
        }
        if let body = try? JSONDecoder().decode(APIErrorBody.self, from: data) {
            throw ServiceError(code: body.error.code, message: body.error.message, issues: body.error.issues)
        }
        throw ServiceError(code: .internal, message: "HTTP \(http.statusCode)")
    }
}

struct EmptyBody: Codable {}

struct CreateGameBody: Encodable {
    var arenaId: UUID
    var presetId: String
    var overrides: [String: [String: RuleValue]]

    enum CodingKeys: String, CodingKey {
        case arenaId = "arena_id"
        case presetId = "preset_id"
        case overrides
    }
}

struct JoinBody: Encodable {
    var joinCode: String
    enum CodingKeys: String, CodingKey { case joinCode = "join_code" }
}

struct RoleRandomBody: Encodable {
    var mode = "random"
    var seekerCount: Int
    enum CodingKeys: String, CodingKey {
        case mode
        case seekerCount = "seeker_count"
    }
}

struct RoleManualBody: Encodable {
    var mode = "manual"
    var assignments: [String: String]
}

struct LobbyRulesBody: Encodable {
    var overrides: [String: [String: RuleValue]]
}

struct LobbyRadiusBody: Encodable {
    var radiusM: Double
    enum CodingKeys: String, CodingKey {
        case radiusM = "radius_m"
    }
}

struct QRBody: Encodable {
    var token: String
}

struct PulseCandidateBody: Encodable {
    var playerId: UUID
    var rangeM: Double

    enum CodingKeys: String, CodingKey {
        case playerId = "player_id"
        case rangeM = "range_m"
    }
}

struct PulseBody: Encodable {
    var candidates: [PulseCandidateBody]
    var windupS: Double?
    var headingDeg: Double?

    enum CodingKeys: String, CodingKey {
        case candidates
        case windupS = "windup_s"
        case headingDeg = "heading_deg"
    }
}

struct DevAuthBody: Encodable {
    var displayName: String
    var installationId: String
    var age: Int
    var deviceSecret: String?
    enum CodingKeys: String, CodingKey {
        case displayName = "display_name"
        case installationId = "installation_id"
        case age
        case deviceSecret = "device_secret"
    }
}

struct AppleAuthBody: Encodable {
    var identityToken: String
    var displayName: String?
    var nonce: String
    var age: Int?
    enum CodingKeys: String, CodingKey {
        case identityToken = "identity_token"
        case displayName = "display_name"
        case nonce
        case age
    }
}

struct GameCreatedDTO: Codable {
    var id: UUID
    var joinCode: String
    var status: String
    enum CodingKeys: String, CodingKey {
        case id
        case joinCode = "join_code"
        case status
    }
}
