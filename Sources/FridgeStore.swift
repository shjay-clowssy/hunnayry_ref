import Foundation

@MainActor
final class FridgeStore: ObservableObject {
    @Published private(set) var ingredients: [Ingredient] = []
    @Published private(set) var fridgeId: UUID?
    @Published private(set) var syncStatus: String = ""
    @Published var alertMessage: String?
    @Published private(set) var justCreatedCode: String?

    private let client = SupabaseClient()
    private var pending: [PendingOperation] = []
    private var pollingTask: Task<Void, Never>?
    private var isSyncing = false

    var isConfigured: Bool { AppConfig.isSupabaseConfigured }
    var needsOnboarding: Bool { isConfigured && (fridgeId == nil || justCreatedCode != nil) }

    init() {
        let state = LocalStore.load()
        fridgeId = state.fridgeId
        ingredients = state.ingredients
        pending = state.pending
        if !isConfigured {
            syncStatus = "로컬 모드"
        } else if fridgeId == nil {
            syncStatus = "참여 필요"
        } else {
            syncStatus = "동기화 대기"
        }
    }

    func visibleIngredients(in compartment: Compartment) -> [Ingredient] {
        DateRules.sorted(ingredients.filter { $0.compartment == compartment && $0.deletedAt == nil })
    }

    func start() {
        guard pollingTask == nil else { return }
        pollingTask = Task { [weak self] in
            await self?.bootstrap()
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                await self?.syncNow()
            }
        }
    }

    func refresh() {
        Task { await syncNow() }
    }

    private func bootstrap() async {
        guard isConfigured else { return }
        do {
            let session = try await client.ensureSession()
            if fridgeId == nil, let recovered = try await client.fetchMyFridgeId(userId: session.userId) {
                fridgeId = recovered
                persist()
            }
            if fridgeId != nil {
                await syncNow()
            }
        } catch {
            syncStatus = "연결 실패"
        }
    }

    // MARK: - 공유 시작/참여

    func createFridge() async throws -> String {
        _ = try await client.ensureSession()
        let newId: UUID = try await client.rpc("create_fridge")
        fridgeId = newId
        // 로컬 모드에서 쓰던 재료를 새 냉장고로 옮긴다.
        let local = ingredients.filter { $0.deletedAt == nil }
        ingredients = local.map { item in
            var copy = item
            copy.fridgeId = newId
            copy.version = 0
            return copy
        }
        pending = []
        for item in ingredients {
            enqueue(kind: .upsert, ingredient: item)
        }
        persist()
        let code = try await createInvite()
        justCreatedCode = code
        await syncNow()
        return code
    }

    func confirmCreatedCode() {
        justCreatedCode = nil
    }

    func joinFridge(code: String) async throws {
        _ = try await client.ensureSession()
        let normalized = code.uppercased().filter { $0.isLetter || $0.isNumber }
        struct JoinResult: Decodable {
            var ok: Bool
            var fridgeId: UUID?
            var error: String?
            enum CodingKeys: String, CodingKey {
                case ok
                case fridgeId = "fridge_id"
                case error
            }
        }
        let result: JoinResult = try await client.rpc("join_fridge", params: ["p_code": normalized])
        guard result.ok, let joinedId = result.fridgeId else {
            throw SupabaseError.http(400, result.error ?? "invalid_code")
        }
        fridgeId = joinedId
        // 이 기기에 있던 로컬 재료는 참여한 냉장고에 합친다.
        let local = ingredients.filter { $0.deletedAt == nil }
        ingredients = local.map { item in
            var copy = item
            copy.fridgeId = joinedId
            copy.version = 0
            return copy
        }
        pending = []
        for item in ingredients {
            enqueue(kind: .upsert, ingredient: item)
        }
        persist()
        await syncNow()
    }

    func createInvite() async throws -> String {
        guard let fridgeId else { throw SupabaseError.invalidResponse }
        _ = try await client.ensureSession()
        let code: String = try await client.rpc("create_invite", params: ["p_fridge_id": fridgeId.uuidString])
        return code
    }

    func resetSharing() async throws -> String {
        guard let fridgeId else { throw SupabaseError.invalidResponse }
        _ = try await client.ensureSession()
        let code: String = try await client.rpc("reset_sharing", params: ["p_fridge_id": fridgeId.uuidString])
        return code
    }

    func leaveFridge() async throws {
        if let fridgeId {
            _ = try await client.ensureSession()
            let _: Bool = try await client.rpc("leave_fridge", params: ["p_fridge_id": fridgeId.uuidString])
        }
        fridgeId = nil
        ingredients = []
        pending = []
        justCreatedCode = nil
        syncStatus = "참여 필요"
        persist()
    }

    // MARK: - 재료 변경

    func add(name: String, expirationDate: Date, compartment: Compartment) {
        let ingredient = Ingredient(
            fridgeId: fridgeId,
            name: String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(100)),
            expirationDate: DateRules.string(from: expirationDate),
            compartment: compartment,
            createdAt: ISO8601DateFormatter().string(from: Date())
        )
        ingredients.append(ingredient)
        enqueue(kind: .upsert, ingredient: ingredient)
        persist()
        refresh()
    }

    func update(_ ingredient: Ingredient, name: String, expirationDate: Date, compartment: Compartment) {
        guard let index = ingredients.firstIndex(where: { $0.id == ingredient.id }) else { return }
        ingredients[index].name = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(100))
        ingredients[index].expirationDate = DateRules.string(from: expirationDate)
        ingredients[index].compartment = compartment
        enqueue(kind: .upsert, ingredient: ingredients[index])
        persist()
        refresh()
    }

    func move(_ ingredient: Ingredient, to compartment: Compartment) {
        guard ingredient.compartment != compartment,
              let index = ingredients.firstIndex(where: { $0.id == ingredient.id }) else { return }
        ingredients[index].compartment = compartment
        enqueue(kind: .upsert, ingredient: ingredients[index])
        persist()
        refresh()
    }

    func delete(_ ingredient: Ingredient) {
        guard let index = ingredients.firstIndex(where: { $0.id == ingredient.id }) else { return }
        let existing = ingredients[index]
        if existing.version == 0 {
            // 아직 서버에 올라가지 않은 재료는 그냥 지운다.
            ingredients.remove(at: index)
            pending.removeAll { $0.ingredient.id == ingredient.id }
        } else {
            ingredients[index].deletedAt = ISO8601DateFormatter().string(from: Date())
            enqueue(kind: .delete, ingredient: ingredients[index])
        }
        persist()
        refresh()
    }

    private func enqueue(kind: PendingOperation.Kind, ingredient: Ingredient) {
        guard isConfigured, fridgeId != nil else { return }
        if let index = pending.firstIndex(where: { $0.ingredient.id == ingredient.id }) {
            pending[index].kind = kind
            pending[index].ingredient = ingredient
        } else {
            pending.append(PendingOperation(kind: kind, ingredient: ingredient, baseVersion: ingredient.version))
        }
    }

    // MARK: - 동기화

    func syncNow() async {
        guard isConfigured, let fridgeId, !isSyncing else { return }
        isSyncing = true
        defer { isSyncing = false }
        syncStatus = "동기화 중"

        do {
            let session = try await client.ensureSession()

            while let operation = pending.first {
                // 전송 중인 작업은 큐에서 분리한다. 그 사이 편집은 새 작업으로 쌓인다.
                pending.removeAll { $0.id == operation.id }
                do {
                    let saved = try await client.apply(operation, fridgeId: fridgeId, userId: session.userId)
                    if let pendingIndex = pending.firstIndex(where: { $0.ingredient.id == saved.id }) {
                        pending[pendingIndex].baseVersion = saved.version
                        if let index = ingredients.firstIndex(where: { $0.id == saved.id }) {
                            ingredients[index].version = saved.version
                            ingredients[index].fridgeId = saved.fridgeId
                        }
                    } else if let index = ingredients.firstIndex(where: { $0.id == saved.id }) {
                        ingredients[index] = saved
                    } else {
                        // 전송 중에 삭제된 재료는 서버에서도 지운다.
                        var deleted = saved
                        deleted.deletedAt = ISO8601DateFormatter().string(from: Date())
                        pending.append(PendingOperation(kind: .delete, ingredient: deleted, baseVersion: saved.version))
                    }
                    persist()
                } catch SupabaseError.conflict {
                    alertMessage = "다른 사람이 먼저 수정해서, 방금 변경은 적용되지 않았습니다."
                    persist()
                    break
                } catch SupabaseError.http(let status, _) where [400, 403, 409, 422].contains(status) {
                    // 영구 오류는 이 작업만 버리고 나머지와 목록 갱신을 계속한다.
                    alertMessage = "일부 변경이 서버에서 거부됐습니다. (\(status))"
                    persist()
                    continue
                } catch {
                    pending.insert(operation, at: 0)
                    throw error
                }
            }

            let hadVisible = ingredients.contains { $0.deletedAt == nil }
            let serverIngredients = try await client.fetchIngredients(fridgeId: fridgeId)
            if serverIngredients.isEmpty, hadVisible, pending.isEmpty,
               try await !client.isMember(fridgeId: fridgeId, userId: session.userId) {
                alertMessage = "공유 멤버에서 제외된 것 같습니다. 초대 코드를 다시 받아 참여하세요."
                self.fridgeId = nil
                ingredients = []
                syncStatus = "참여 필요"
                persist()
                return
            }
            merge(serverIngredients: serverIngredients)
            syncStatus = pending.isEmpty ? "동기화됨" : "전송 대기 \(pending.count)건"
            persist()
        } catch {
            syncStatus = pending.isEmpty ? "오프라인" : "오프라인 · 전송 대기 \(pending.count)건"
        }
    }

    private func merge(serverIngredients: [Ingredient]) {
        let pendingIds = Set(pending.map { $0.ingredient.id })
        var merged: [Ingredient] = []
        var seen = Set<UUID>()

        for server in serverIngredients {
            seen.insert(server.id)
            if pendingIds.contains(server.id),
               let local = ingredients.first(where: { $0.id == server.id }) {
                merged.append(local)
            } else {
                merged.append(server)
            }
        }
        for local in ingredients where !seen.contains(local.id) && pendingIds.contains(local.id) {
            merged.append(local)
        }
        ingredients = merged
    }

    private func persist() {
        LocalStore.save(PersistedState(fridgeId: fridgeId, ingredients: ingredients, pending: pending))
    }
}
