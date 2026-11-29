import Foundation

public struct Window: Codable, Sendable {
    public let usedPercent: Double
    public let resetsAt: Double?
    public var remaining: Double { max(0, min(100, 100 - usedPercent)) }
    public init(usedPercent: Double, resetsAt: Double?) {
        self.usedPercent = usedPercent
        self.resetsAt = resetsAt
    }
}
public struct Limits: Codable, Sendable {
    public let primary: Window?
    public let secondary: Window?
}
public struct Snapshot: Codable, Sendable {
    public let accountId: String?
    public let ordinaryUsageAllowed: Bool?
    public let rateLimits: Limits?
    public static func recovered(_ old: Snapshot?, _ new: Snapshot) -> Bool {
        guard let old, let account = old.accountId, !account.isEmpty,
              account == new.accountId else { return false }
        return old.ordinaryUsageAllowed == false && new.ordinaryUsageAllowed == true
    }
}
public struct ClaudeStatus: Decodable {
    public struct Entry: Decodable {
        public let used_percentage: Double
        public let resets_at: Double?
        public var window: Window { Window(usedPercent: used_percentage, resetsAt: resets_at) }
    }
    public struct Rates: Decodable {
        public let five_hour: Entry?
        public let seven_day: Entry?
    }
    public let rate_limits: Rates?
}
