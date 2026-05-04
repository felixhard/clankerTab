import Foundation

struct UsageRecord: Hashable {
    let timestamp: Date
    let model: String
    let inputTokens: Int
    let outputTokens: Int
    let cacheReadTokens: Int
    let cacheCreationTokens: Int
    let sessionId: String
}

struct UserPromptRecord: Hashable {
    let timestamp: Date
    let sessionId: String
}

struct ModelTotals: Hashable {
    var messages: Int = 0
    var inputTokens: Int = 0
    var outputTokens: Int = 0
    var cacheReadTokens: Int = 0
    var cacheCreationTokens: Int = 0
    var costUSD: Double = 0

    var totalTokens: Int {
        inputTokens + outputTokens + cacheReadTokens + cacheCreationTokens
    }
}

struct WindowUsage: Hashable {
    /// Assistant API calls in window (one per JSONL assistant line, includes tool-use cycles).
    var messages: Int = 0
    /// Real user prompts in window (typed text — excludes tool-result auto-messages).
    /// This is what Anthropic's plan limits roughly correspond to.
    var userPrompts: Int = 0
    var inputTokens: Int = 0
    var outputTokens: Int = 0
    var cacheReadTokens: Int = 0
    var cacheCreationTokens: Int = 0
    var costUSD: Double = 0
    var perModel: [String: ModelTotals] = [:]
    var sessionIds: Set<String> = []
    var oldestTimestamp: Date?

    var totalTokens: Int {
        inputTokens + outputTokens + cacheReadTokens + cacheCreationTokens
    }

    var sessions: Int { sessionIds.count }

    mutating func addUserPrompt(timestamp: Date) {
        userPrompts += 1
        if oldestTimestamp == nil || timestamp < oldestTimestamp! {
            oldestTimestamp = timestamp
        }
    }

    mutating func add(_ r: UsageRecord) {
        messages += 1
        inputTokens += r.inputTokens
        outputTokens += r.outputTokens
        cacheReadTokens += r.cacheReadTokens
        cacheCreationTokens += r.cacheCreationTokens
        costUSD += Pricing.cost(for: r)
        sessionIds.insert(r.sessionId)
        if oldestTimestamp == nil || r.timestamp < oldestTimestamp! {
            oldestTimestamp = r.timestamp
        }
        var m = perModel[r.model] ?? ModelTotals()
        m.messages += 1
        m.inputTokens += r.inputTokens
        m.outputTokens += r.outputTokens
        m.cacheReadTokens += r.cacheReadTokens
        m.cacheCreationTokens += r.cacheCreationTokens
        m.costUSD += Pricing.cost(for: r)
        perModel[r.model] = m
    }
}

struct SessionSummary: Hashable, Identifiable {
    let id: String
    var firstMessage: Date
    var lastMessage: Date
    var messages: Int
    var costUSD: Double
    var primaryModel: String
    var totalTokens: Int
}

struct UsageSnapshot {
    var last5h = WindowUsage()
    var today = WindowUsage()
    var thisWeek = WindowUsage()
    var last30d = WindowUsage()
    var recentSessions: [SessionSummary] = []
    var totalMessages: Int = 0
    var totalSessions: Int = 0
    var firstSessionDate: Date?
    var lastUpdated: Date = .distantPast
    var loadError: String?
    var web: WebUsageData?
    var webStatus: WebStatus = .notFetched

    static let empty = UsageSnapshot()
}

struct CodexQuotaData: Hashable {
    var percentUsed: Double
    var resetsAt: Date?
    var windowMinutes: Int?
}

struct CodexUsageData: Hashable {
    var primary: CodexQuotaData?
    var secondary: CodexQuotaData?
    var planLabel: String?
    var fetchedAt: Date
}

struct CodexUsageSnapshot {
    var usage: CodexUsageData?
    var status: CodexStatus = .notFetched
    var lastUpdated: Date = .distantPast

    static let empty = CodexUsageSnapshot()
}

enum CodexStatus: Equatable {
    case notFetched
    case ok(source: String)
    case noData
    case error(String)

    var summary: String {
        switch self {
        case .notFetched: return "Not fetched"
        case .ok(let source):
            return "\(source) · Codex"
        case .noData:     return "No Codex limit data"
        case .error(let message):
            return message
        }
    }
}

enum WebStatus: Equatable {
    case notFetched
    case ok(sourceBrowser: String)
    case unauthorized
    case noCookie
    case error(String)

    var summary: String {
        switch self {
        case .notFetched:           return "Not fetched"
        case .ok(let b):            return "Live · \(b)"
        case .unauthorized:         return "Log in to claude.ai"
        case .noCookie:             return "No browser cookie"
        case .error(let m):         return m
        }
    }
}

struct WebUsageData {
    var sessionPercentUsed: Double?
    var sessionResetsAt: Date?
    var weeklyPercentUsed: Double?
    var weeklyResetsAt: Date?
    var designPercentUsed: Double?
    var designResetsAt: Date?
    var designAvailable: Bool = false
    var planLabel: String?
    var sourceBrowser: String?
    var fetchedAt: Date
}

struct StatsCache: Decodable {
    var totalSessions: Int?
    var totalMessages: Int?
    var firstSessionDate: String?
}
