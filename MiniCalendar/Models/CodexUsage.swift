import Foundation

struct CodexRateWindow: Decodable {
    let usedPercent: Double
    let windowDurationMins: Int?
    let resetsAt: TimeInterval?

    var remainingPercent: Double { max(0, min(100, 100 - usedPercent)) }

    var title: String {
        guard let minutes = windowDurationMins, minutes > 0 else { return "额度剩余" }
        if minutes == 10080 { return "周额度剩余" }
        if minutes % 1440 == 0 { return "\(minutes / 1440) 天额度剩余" }
        if minutes % 60 == 0 { return "\(minutes / 60) 小时额度剩余" }
        return "\(minutes) 分钟额度剩余"
    }
}

struct CodexRateSnapshot: Decodable {
    let primary: CodexRateWindow?
    let secondary: CodexRateWindow?
    let limitId: String?
}

struct CodexRateResponse: Decodable {
    let rateLimits: CodexRateSnapshot
    let rateLimitsByLimitId: [String: CodexRateSnapshot]?

    // Never substitute a model-specific quota for the main Codex quota.
    var codex: CodexRateSnapshot? {
        if let buckets = rateLimitsByLimitId, let main = buckets["codex"] { return main }
        guard rateLimits.limitId == nil || rateLimits.limitId == "codex" else { return nil }
        return rateLimits
    }
}

struct CodexTokenResponse: Decodable {
    struct DailyBucket: Decodable {
        let startDate: String
        let tokens: Int64
    }

    let dailyUsageBuckets: [DailyBucket]?

    func tokens(for date: Date) -> Int64? {
        let key = date.dateString
        // A missing bucket means unavailable, not zero. Dates follow the server's daily buckets.
        return dailyUsageBuckets?.first { $0.startDate == key && $0.tokens >= 0 }?.tokens
    }
}

struct CodexUsageSnapshot {
    var windows: [CodexRateWindow] = []
    var todayTokens: Int64?
    var usesLocalEstimate = false
    var updatedAt: Date?
    var quotaUnavailable = false
    var tokenDate = Date()
}

struct ClaudeCodeUsageSnapshot {
    var todayTokens: Int64?
    var updatedAt: Date?
    var tokenDate = Date()
}
