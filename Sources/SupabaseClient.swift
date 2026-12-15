import Foundation

enum SupabaseError: LocalizedError {
    case notConfigured
    case http(Int, String)
    case invalidResponse
    case conflict

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "Supabase 설정이 비어 있습니다."
        case .http(let status, let message):
            if message.contains("invalid_code") {
                return "초대 코드가 올바르지 않거나 만료됐습니다."
            }
            if message.contains("too_many_attempts") {
                return "시도가 너무 많습니다. 잠시 뒤 다시 시도하세요."
            }
            if message.contains("anonymous_provider_disabled") {
                return "Supabase에서 익명 로그인이 꺼져 있습니다. 대시보드에서 켜 주세요."
            }
            if message.contains("not_owner") {
                return "냉장고를 만든 사람만 할 수 있습니다."
            }
            if message.contains("not_a_member") {
                return "이 냉장고의 멤버가 아닙니다."
            }
            if message.contains("fridge_full") {
                return "이미 두 사람이 참여 중입니다. 냉장고를 만든 사람이 공유 초기화를 해야 합니다."
            }
            return "서버 오류 (\(status)): \(message)"
        case .invalidResponse:
            return "서버 응답을 읽을 수 없습니다."
        case .conflict:
            return "다른 사람이 먼저 수정했습니다."
        }
    }
}

struct AuthSession: Codable {
    var accessToken: String
    var refreshToken: String
    var userId: UUID
    var expiresAt: TimeInterval

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case refreshToken = "refresh_token"
        case userId = "user_id"
        case expiresAt = "expires_at"
    }
}

private struct AuthResponse: Decodable {
    struct User: Decodable {
        var id: UUID
    }

    var accessToken: String
    var refreshToken: String
    var expiresIn: Double
    var user: User

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case refreshToken = "refresh_token"
        case expiresIn = "expires_in"
        case user
    }
}

private struct IngredientPatch: Encodable {
    var name: String
    var expirationDate: String
    var compartment: Compartment
    var deletedAt: String?
    var updatedBy: UUID

    enum CodingKeys: String, CodingKey {
        case name
        case expirationDate = "expiration_date"
        case compartment
        case deletedAt = "deleted_at"
        case updatedBy = "updated_by"
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(name, forKey: .name)
        try container.encode(expirationDate, forKey: .expirationDate)
        try container.encode(compartment, forKey: .compartment)
        if let deletedAt {
            try container.encode(deletedAt, forKey: .deletedAt)
        } else {
            try container.encodeNil(forKey: .deletedAt)
        }
        try container.encode(updatedBy, forKey: .updatedBy)
    }
}

actor SupabaseClient {
    private(set) var session: AuthSession?
    private var sessionTask: Task<AuthSession, Error>?

    init() {
        if let raw = KeychainStore.load(account: "session"),
           let data = raw.data(using: .utf8) {
            session = try? JSONDecoder().decode(AuthSession.self, from: data)
        }
    }

    private var baseURLString: String {
        AppConfig.supabaseURLString.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
    }

    func ensureSession() async throws -> AuthSession {
        if let sessionTask {
            return try await sessionTask.value
        }
        let task = Task { try await performEnsureSession() }
        sessionTask = task
        defer { sessionTask = nil }
        return try await task.value
    }

    private func performEnsureSession() async throws -> AuthSession {
        guard AppConfig.isSupabaseConfigured else { throw SupabaseError.notConfigured }
        if let session, session.expiresAt > Date().timeIntervalSince1970 + 60 {
            return session
        }
        if let session {
            do {
                return try await refresh(session: session)
            } catch SupabaseError.http(let status, _) where status == 400 || status == 401 {
                // 토큰이 실제로 무효일 때만 새 익명 사용자로 교체한다.
                // 네트워크 오류에서는 세션을 유지해야 멤버십을 잃지 않는다.
                self.session = nil
                KeychainStore.delete(account: "session")
            }
        }
        return try await signInAnonymously()
    }

    private func forceRefresh() async throws {
        guard let session else {
            _ = try await ensureSession()
            return
        }
        _ = try await refresh(session: session)
    }

    private func signInAnonymously() async throws -> AuthSession {
        let data = try await send(path: "/auth/v1/signup", method: "POST", body: Data("{}".utf8), authenticated: false)
        return try storeSession(from: data)
    }

    private func refresh(session: AuthSession) async throws -> AuthSession {
        let body = try JSONEncoder().encode(["refresh_token": session.refreshToken])
        let data = try await send(
            path: "/auth/v1/token",
            method: "POST",
            body: body,
            query: [URLQueryItem(name: "grant_type", value: "refresh_token")],
            authenticated: false
        )
        return try storeSession(from: data)
    }

    private func storeSession(from data: Data) throws -> AuthSession {
        let response = try JSONDecoder().decode(AuthResponse.self, from: data)
        let session = AuthSession(
            accessToken: response.accessToken,
            refreshToken: response.refreshToken,
            userId: response.user.id,
            expiresAt: Date().timeIntervalSince1970 + response.expiresIn
        )
        self.session = session
        if let encoded = try? JSONEncoder().encode(session),
           let raw = String(data: encoded, encoding: .utf8) {
            KeychainStore.save(raw, account: "session")
        }
        return session
    }

    func rpc<T: Decodable>(_ name: String, params: [String: String] = [:]) async throws -> T {
        let body = try JSONEncoder().encode(params)
        let data = try await send(path: "/rest/v1/rpc/\(name)", method: "POST", body: body)
        return try JSONDecoder().decode(T.self, from: data)
    }

    func fetchIngredients(fridgeId: UUID) async throws -> [Ingredient] {
        let data = try await send(
            path: "/rest/v1/ingredients",
            method: "GET",
            body: nil,
            query: [
                URLQueryItem(name: "select", value: "*"),
                URLQueryItem(name: "fridge_id", value: "eq.\(fridgeId.uuidString)"),
                URLQueryItem(name: "deleted_at", value: "is.null"),
                URLQueryItem(name: "order", value: "created_at.asc")
            ]
        )
        return try JSONDecoder().decode([Ingredient].self, from: data)
    }

    func apply(_ operation: PendingOperation, fridgeId: UUID, userId: UUID) async throws -> Ingredient {
        var ingredient = operation.ingredient
        ingredient.fridgeId = fridgeId
        ingredient.updatedBy = userId
        if operation.kind == .delete, ingredient.deletedAt == nil {
            ingredient.deletedAt = ISO8601DateFormatter().string(from: Date())
        }

        if operation.baseVersion == 0 {
            var insert = ingredient
            insert.version = 1
            let body = try JSONEncoder().encode(insert)
            do {
                let data = try await send(path: "/rest/v1/ingredients", method: "POST", body: body, preferRepresentation: true)
                let rows = try JSONDecoder().decode([Ingredient].self, from: data)
                guard let row = rows.first else { throw SupabaseError.invalidResponse }
                return row
            } catch SupabaseError.http(let status, _) where status == 409 {
                // 같은 ID로 이미 들어간 경우(재전송)에는 기존 행을 성공으로 본다.
                let data = try await send(
                    path: "/rest/v1/ingredients",
                    method: "GET",
                    body: nil,
                    query: [
                        URLQueryItem(name: "select", value: "*"),
                        URLQueryItem(name: "id", value: "eq.\(ingredient.id.uuidString)")
                    ]
                )
                let rows = try JSONDecoder().decode([Ingredient].self, from: data)
                guard let row = rows.first else { throw SupabaseError.invalidResponse }
                if row.name == ingredient.name,
                   row.expirationDate == ingredient.expirationDate,
                   row.compartment == ingredient.compartment,
                   (row.deletedAt == nil) == (ingredient.deletedAt == nil) {
                    return row
                }
                // 응답만 유실된 사이 내용이 바뀐 경우, 기존 행 기준으로 다시 적용한다.
                var retry = operation
                retry.baseVersion = row.version
                return try await apply(retry, fridgeId: fridgeId, userId: userId)
            }
        }

        let patch = IngredientPatch(
            name: ingredient.name,
            expirationDate: ingredient.expirationDate,
            compartment: ingredient.compartment,
            deletedAt: ingredient.deletedAt,
            updatedBy: userId
        )
        let body = try JSONEncoder().encode(patch)
        let data = try await send(
            path: "/rest/v1/ingredients",
            method: "PATCH",
            body: body,
            query: [
                URLQueryItem(name: "id", value: "eq.\(ingredient.id.uuidString)"),
                URLQueryItem(name: "version", value: "eq.\(operation.baseVersion)")
            ],
            preferRepresentation: true
        )
        let rows = try JSONDecoder().decode([Ingredient].self, from: data)
        if let row = rows.first {
            return row
        }
        // PATCH 응답만 유실돼 재전송한 경우, 이미 적용됐으면 성공으로 본다.
        let checkData = try await send(
            path: "/rest/v1/ingredients",
            method: "GET",
            body: nil,
            query: [
                URLQueryItem(name: "select", value: "*"),
                URLQueryItem(name: "id", value: "eq.\(ingredient.id.uuidString)")
            ]
        )
        let current = try JSONDecoder().decode([Ingredient].self, from: checkData).first
        if let current,
           current.name == ingredient.name,
           current.expirationDate == ingredient.expirationDate,
           current.compartment == ingredient.compartment,
           (current.deletedAt == nil) == (ingredient.deletedAt == nil) {
            return current
        }
        throw SupabaseError.conflict
    }

    func fetchMyFridgeId(userId: UUID) async throws -> UUID? {
        struct Row: Decodable {
            var fridgeId: UUID
            enum CodingKeys: String, CodingKey { case fridgeId = "fridge_id" }
        }
        let data = try await send(
            path: "/rest/v1/fridge_members",
            method: "GET",
            body: nil,
            query: [
                URLQueryItem(name: "select", value: "fridge_id"),
                URLQueryItem(name: "user_id", value: "eq.\(userId.uuidString)"),
                URLQueryItem(name: "order", value: "joined_at.asc"),
                URLQueryItem(name: "limit", value: "1")
            ]
        )
        return try JSONDecoder().decode([Row].self, from: data).first?.fridgeId
    }

    func isMember(fridgeId: UUID, userId: UUID) async throws -> Bool {
        struct Row: Decodable {
            var fridgeId: UUID
            enum CodingKeys: String, CodingKey { case fridgeId = "fridge_id" }
        }
        let data = try await send(
            path: "/rest/v1/fridge_members",
            method: "GET",
            body: nil,
            query: [
                URLQueryItem(name: "select", value: "fridge_id"),
                URLQueryItem(name: "fridge_id", value: "eq.\(fridgeId.uuidString)"),
                URLQueryItem(name: "user_id", value: "eq.\(userId.uuidString)")
            ]
        )
        return try !JSONDecoder().decode([Row].self, from: data).isEmpty
    }

    private func send(
        path: String,
        method: String,
        body: Data?,
        query: [URLQueryItem] = [],
        authenticated: Bool = true,
        preferRepresentation: Bool = false,
        isRetry: Bool = false
    ) async throws -> Data {
        guard AppConfig.isSupabaseConfigured,
              var components = URLComponents(string: baseURLString + path) else {
            throw SupabaseError.notConfigured
        }
        if !query.isEmpty {
            components.queryItems = query
        }
        guard let url = components.url else { throw SupabaseError.invalidResponse }

        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 20
        request.setValue(AppConfig.supabasePublishableKey, forHTTPHeaderField: "apikey")
        if authenticated, let session {
            request.setValue("Bearer \(session.accessToken)", forHTTPHeaderField: "Authorization")
        }
        // publishable 키는 JWT가 아니므로 apikey 헤더에만 보낸다.
        if body != nil {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = body
        }
        if preferRepresentation {
            request.setValue("return=representation", forHTTPHeaderField: "Prefer")
        }

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw SupabaseError.invalidResponse
        }
        if http.statusCode == 401, authenticated, !isRetry {
            try await forceRefresh()
            return try await send(
                path: path,
                method: method,
                body: body,
                query: query,
                authenticated: authenticated,
                preferRepresentation: preferRepresentation,
                isRetry: true
            )
        }
        guard (200..<300).contains(http.statusCode) else {
            let message = String(data: data, encoding: .utf8) ?? ""
            throw SupabaseError.http(http.statusCode, message)
        }
        return data
    }
}
