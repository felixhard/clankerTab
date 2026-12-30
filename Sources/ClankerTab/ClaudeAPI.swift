import Foundation

/// Claude Code caches the last account reading shown by /usage. Decode only
/// the two quota windows and the identifiers needed to reject another account.
struct ClaudeUsageCache: Decodable {
    private struct Account: Decodable { let accountUuid: String }
    private struct Reading: Decodable {
        let fetchedAtMs: Double
        let accountUuid: String
        let utilization: Limits
    }
    private struct Limits: Decodable {
        let five_hour: Window?
        let seven_day: Window?
    }
    private struct Window: Decodable {
        let utilization: Double?
        let resets_at: String?

        func active(now: Date, fetched: Date, duration: TimeInterval) -> (Double, Date?)? {
            guard let utilization, utilization >= 0,
                  now.timeIntervalSince(fetched) < duration else { return nil }
            if let resets_at {
                guard let reset = JSONLScanner.parseTimestamp(resets_at), reset > now else { return nil }
                return (utilization, reset)
            }
            // An unused window has no scheduled reset yet.
            return utilization == 0 ? (0, nil) : nil
        }
    }

    private let oauthAccount: Account
    private let cachedUsageUtilization: Reading

    static var file: URL {
        if let path = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"], path.hasPrefix("/") {
            return ClaudeData.claudeDir.appending(path: ".claude.json")
        }
        return ClaudeData.homeDir.appending(path: ".claude.json")
    }

    static func read(_ data: Data, now: Date) -> WebUsageData? {
        guard let cache = try? JSONDecoder().decode(Self.self, from: data) else { return nil }
        let reading = cache.cachedUsageUtilization
        guard !reading.accountUuid.isEmpty, cache.oauthAccount.accountUuid == reading.accountUuid else { return nil }
        let fetched = Date(timeIntervalSince1970: reading.fetchedAtMs / 1000)
        guard fetched <= now else { return nil }
        let session = reading.utilization.five_hour?.active(now: now, fetched: fetched, duration: 5 * 3600)
        let week = reading.utilization.seven_day?.active(now: now, fetched: fetched, duration: 7 * 86400)
        guard session != nil || week != nil else { return nil }
        return WebUsageData(sessionPercentUsed: session?.0, sessionResetsAt: session?.1,
                            weeklyPercentUsed: week?.0, weeklyResetsAt: week?.1, fetchedAt: fetched)
    }
}
