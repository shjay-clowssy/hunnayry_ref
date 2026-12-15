import Foundation

enum Compartment: String, Codable, CaseIterable, Identifiable {
    case fridge
    case freezer1
    case freezer2

    var id: String { rawValue }

    var title: String {
        switch self {
        case .fridge: return "냉장실"
        case .freezer1: return "냉동실 1"
        case .freezer2: return "냉동실 2"
        }
    }
}

struct Ingredient: Identifiable, Codable, Equatable {
    var id: UUID
    var fridgeId: UUID?
    var name: String
    var expirationDate: String // YYYY-MM-DD
    var compartment: Compartment
    var createdAt: String?
    var updatedAt: String?
    var deletedAt: String?
    var version: Int
    var updatedBy: UUID?

    enum CodingKeys: String, CodingKey {
        case id
        case fridgeId = "fridge_id"
        case name
        case expirationDate = "expiration_date"
        case compartment
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case deletedAt = "deleted_at"
        case version
        case updatedBy = "updated_by"
    }

    init(
        id: UUID = UUID(),
        fridgeId: UUID? = nil,
        name: String,
        expirationDate: String,
        compartment: Compartment,
        createdAt: String? = nil,
        updatedAt: String? = nil,
        deletedAt: String? = nil,
        version: Int = 0,
        updatedBy: UUID? = nil
    ) {
        self.id = id
        self.fridgeId = fridgeId
        self.name = name
        self.expirationDate = expirationDate
        self.compartment = compartment
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
        self.version = version
        self.updatedBy = updatedBy
    }
}

struct PendingOperation: Identifiable, Codable, Equatable {
    enum Kind: String, Codable {
        case upsert
        case delete
    }

    var id: UUID
    var kind: Kind
    var ingredient: Ingredient
    var baseVersion: Int

    init(id: UUID = UUID(), kind: Kind, ingredient: Ingredient, baseVersion: Int) {
        self.id = id
        self.kind = kind
        self.ingredient = ingredient
        self.baseVersion = baseVersion
    }
}

enum Urgency: Int {
    case red = 0
    case orange = 1
    case clear = 2
}

enum DateRules {
    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul") ?? .current
        return calendar
    }

    static func string(from date: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 2000, parts.month ?? 1, parts.day ?? 1)
    }

    static func date(from string: String) -> Date? {
        let pieces = string.split(separator: "-").compactMap { Int($0) }
        guard pieces.count == 3 else { return nil }
        var components = DateComponents()
        components.year = pieces[0]
        components.month = pieces[1]
        components.day = pieces[2]
        components.hour = 12
        return calendar.date(from: components)
    }

    static func remainingDays(expirationDate: String, on date: Date = Date()) -> Int {
        guard let expiration = Self.date(from: expirationDate) else { return 999 }
        let todayParts = calendar.dateComponents([.year, .month, .day], from: date)
        var todayComponents = DateComponents()
        todayComponents.year = todayParts.year
        todayComponents.month = todayParts.month
        todayComponents.day = todayParts.day
        todayComponents.hour = 12
        guard let today = calendar.date(from: todayComponents) else { return 999 }
        return calendar.dateComponents([.day], from: today, to: expiration).day ?? 999
    }

    static func urgency(expirationDate: String, on date: Date = Date()) -> Urgency {
        let remaining = remainingDays(expirationDate: expirationDate, on: date)
        if remaining <= 1 { return .red }
        if remaining <= 5 { return .orange }
        return .clear
    }

    static func sorted(_ ingredients: [Ingredient], on date: Date = Date()) -> [Ingredient] {
        ingredients.sorted { lhs, rhs in
            let lhsUrgency = urgency(expirationDate: lhs.expirationDate, on: date).rawValue
            let rhsUrgency = urgency(expirationDate: rhs.expirationDate, on: date).rawValue
            if lhsUrgency != rhsUrgency { return lhsUrgency < rhsUrgency }
            if lhs.expirationDate != rhs.expirationDate { return lhs.expirationDate < rhs.expirationDate }
            return (lhs.createdAt ?? "") < (rhs.createdAt ?? "")
        }
    }

    static func remainingText(expirationDate: String, on date: Date = Date()) -> String {
        let remaining = remainingDays(expirationDate: expirationDate, on: date)
        if remaining == 0 { return "오늘까지 (D-0일)" }
        if remaining > 0 { return "D-\(remaining)일" }
        return "\(-remaining)일 지남 (D+\(-remaining)일)"
    }

    static func expiryText(_ expirationDate: String) -> String {
        let pieces = expirationDate.split(separator: "-").compactMap { Int($0) }
        guard pieces.count == 3 else { return expirationDate }
        return "\(pieces[0])년 \(pieces[1])월 \(pieces[2])일"
    }

    static func defaultExpirationDate() -> Date {
        calendar.date(byAdding: .day, value: 7, to: Date()) ?? Date()
    }
}
