import Foundation

enum CodexData {
    static var homeDir: URL {
        URL(fileURLWithPath: NSHomeDirectory())
    }

    static var codexDir: URL {
        if let codexHome = ProcessInfo.processInfo.environment["CODEX_HOME"],
           !codexHome.isEmpty {
            return URL(fileURLWithPath: codexHome, isDirectory: true)
        }
        return homeDir.appendingPathComponent(".codex")
    }

    static var sessionsDir: URL {
        codexDir.appendingPathComponent("sessions")
    }

    static var authURL: URL {
        codexDir.appendingPathComponent("auth.json")
    }
}

enum CodexUsageAPIError: Error, LocalizedError {
    case noAuth
    case unauthorized
    case parseFailed
    case http(Int)

    var errorDescription: String? {
        switch self {
        case .noAuth:       return "No Codex auth"
        case .unauthorized: return "Codex auth expired"
        case .parseFailed:  return "Could not parse Codex usage"
        case .http(let code):
            return "Codex usage returned HTTP \(code)"
        }
    }
}

enum CodexUsageAPI {
    private static let usageURL = URL(string: "https://chatgpt.com/backend-api/wham/usage")!

    static func fetchUsage() async throws -> CodexUsageData {
        let request = try usageRequest(authFile: CodexData.authURL)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw CodexUsageAPIError.parseFailed
        }
        switch http.statusCode {
        case 200:
            guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
                throw CodexUsageAPIError.parseFailed
            }
            return try parseUsage(json)
        case 401, 403:
            throw CodexUsageAPIError.unauthorized
        default:
            throw CodexUsageAPIError.http(http.statusCode)
        }
    }

    static func usageRequest(authFile: URL) throws -> URLRequest {
        guard let data = try? Data(contentsOf: authFile),
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let tokens = json["tokens"] as? [String: Any],
              let token = tokens["access_token"] as? String,
              !token.isEmpty else {
            throw CodexUsageAPIError.noAuth
        }
        var request = URLRequest(url: usageURL, timeoutInterval: 6)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("ClankerTab/0.1", forHTTPHeaderField: "User-Agent")
        if let accountID = tokens["account_id"] as? String, !accountID.isEmpty {
            request.setValue(accountID, forHTTPHeaderField: "ChatGPT-Account-Id")
        }
        return request
    }

    private static func parseUsage(_ json: [String: Any]) throws -> CodexUsageData {
        guard let rateLimit = json["rate_limit"] as? [String: Any] else {
            throw CodexUsageAPIError.parseFailed
        }

        let windows = CodexQuotaNormalizer.normalize(
            primary: parseWindow(rateLimit["primary_window"]),
            secondary: parseWindow(rateLimit["secondary_window"])
        )

        return CodexUsageData(
            primary: windows.primary,
            secondary: windows.secondary,
            planLabel: prettyPlan(json["plan_type"] as? String),
            fetchedAt: Date()
        )
    }

    private static func parseWindow(_ any: Any?) -> CodexQuotaData? {
        guard let dict = any as? [String: Any],
              let percent = doubleValue(dict["used_percent"]) else {
            return nil
        }

        let windowSeconds = intValue(dict["limit_window_seconds"])
        return CodexQuotaData(
            percentUsed: percent,
            resetsAt: parseEpoch(dict["reset_at"]),
            windowMinutes: windowSeconds.map { $0 / 60 }
        )
    }

    private static func prettyPlan(_ raw: String?) -> String? {
        CodexUsageScanner.prettyPlan(raw)
    }

    private static func parseEpoch(_ any: Any?) -> Date? {
        CodexUsageScanner.parseEpoch(any)
    }

    private static func intValue(_ any: Any?) -> Int? {
        CodexUsageScanner.intValue(any)
    }

    private static func doubleValue(_ any: Any?) -> Double? {
        CodexUsageScanner.doubleValue(any)
    }
}

enum CodexUsageScanner {
    static func latestRateLimits(now: Date = Date()) -> CodexUsageSnapshot {
        let since = now.addingTimeInterval(-8 * 24 * 3600)
        let fm = FileManager.default
        guard let files = sessionFiles(since: since, fileManager: fm) else {
            return CodexUsageSnapshot(usage: nil, status: .noData, lastUpdated: now)
        }

        var latest: CodexUsageData?
        var latestTimestamp = Date.distantPast

        for file in files {
            guard let candidate = parseLatestRateLimitEvent(in: file),
                  candidate.fetchedAt > latestTimestamp else {
                continue
            }
            latest = candidate
            latestTimestamp = candidate.fetchedAt
        }

        guard let latest else {
            return CodexUsageSnapshot(usage: nil, status: .noData, lastUpdated: now)
        }

        return CodexUsageSnapshot(usage: latest, status: .ok(source: "Local"), lastUpdated: latest.fetchedAt)
    }

    private static func sessionFiles(since: Date, fileManager fm: FileManager) -> [URL]? {
        guard let enumerator = fm.enumerator(
            at: CodexData.sessionsDir,
            includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return nil
        }

        var files: [URL] = []
        for case let url as URL in enumerator where url.pathExtension == "jsonl" {
            let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey])
            guard values?.isRegularFile != false else { continue }
            if let mtime = values?.contentModificationDate, mtime < since { continue }
            files.append(url)
        }
        return files
    }

    private static func parseLatestRateLimitEvent(in url: URL) -> CodexUsageData? {
        guard let data = try? Data(contentsOf: url),
              let contents = String(data: data, encoding: .utf8) else {
            return nil
        }

        var latest: CodexUsageData?
        var latestTimestamp = Date.distantPast

        for line in contents.split(separator: "\n", omittingEmptySubsequences: true) {
            guard line.contains("\"rate_limits\""),
                  let lineData = line.data(using: .utf8),
                  let obj = (try? JSONSerialization.jsonObject(with: lineData)) as? [String: Any],
                  let timestampString = obj["timestamp"] as? String,
                  let timestamp = JSONLScanner.parseTimestamp(timestampString),
                  timestamp > latestTimestamp,
                  let payload = obj["payload"] as? [String: Any],
                  let rateLimits = payload["rate_limits"] as? [String: Any],
                  (rateLimits["limit_id"] as? String) == "codex" else {
                continue
            }

            let windows = CodexQuotaNormalizer.normalize(
                primary: parseQuota(rateLimits["primary"]),
                secondary: parseQuota(rateLimits["secondary"])
            )
            latest = CodexUsageData(
                primary: windows.primary,
                secondary: windows.secondary,
                planLabel: prettyPlan(rateLimits["plan_type"] as? String),
                fetchedAt: timestamp
            )
            latestTimestamp = timestamp
        }

        return latest
    }

    private static func parseQuota(_ any: Any?) -> CodexQuotaData? {
        guard let dict = any as? [String: Any],
              let percent = doubleValue(dict["used_percent"]) else {
            return nil
        }
        return CodexQuotaData(
            percentUsed: percent,
            resetsAt: parseEpoch(dict["resets_at"]),
            windowMinutes: intValue(dict["window_minutes"])
        )
    }

    static func prettyPlan(_ raw: String?) -> String? {
        guard let raw, !raw.isEmpty else { return nil }
        let identifier = raw.lowercased().filter { $0.isLetter || $0.isNumber }
        switch identifier {
        case "plus":       return "Plus"
        case "pro":        return "Pro"
        case "prolite", "pro5x", "pro100": return "Pro 100"
        case "pro20x", "pro200": return "Pro 200"
        case "pro500": return "Pro 500"
        case "team": return "Business"
        case "business":   return "Business"
        case "enterprise": return "Enterprise"
        case "edu":        return "Edu"
        case "free":       return "Free"
        case "go":         return "Go"
        default:           return raw
        }
    }

    static func parseEpoch(_ any: Any?) -> Date? {
        guard var seconds = doubleValue(any) else { return nil }
        if seconds > 10_000_000_000 {
            seconds /= 1000
        }
        return Date(timeIntervalSince1970: seconds)
    }

    static func intValue(_ any: Any?) -> Int? {
        if let i = any as? Int { return i }
        if let d = any as? Double { return Int(d) }
        if let s = any as? String { return Int(s) }
        return nil
    }

    static func doubleValue(_ any: Any?) -> Double? {
        if let i = any as? Int { return Double(i) }
        if let d = any as? Double { return d }
        if let s = any as? String { return Double(s) }
        return nil
    }
}

enum CodexQuotaNormalizer {
    static func normalize(
        primary: CodexQuotaData?,
        secondary: CodexQuotaData?)
        -> (primary: CodexQuotaData?, secondary: CodexQuotaData?)
    {
        switch (primary, secondary) {
        case let (.some(primaryWindow), .some(secondaryWindow)):
            switch (role(for: primaryWindow), role(for: secondaryWindow)) {
            case (.session, .weekly), (.session, .unknown), (.unknown, .weekly):
                return (primaryWindow, secondaryWindow)
            case (.weekly, .session), (.weekly, .unknown):
                return (secondaryWindow, primaryWindow)
            default:
                return (primaryWindow, secondaryWindow)
            }
        case let (.some(primaryWindow), .none):
            switch role(for: primaryWindow) {
            case .weekly:
                return (nil, primaryWindow)
            case .session, .unknown:
                return (primaryWindow, nil)
            }
        case let (.none, .some(secondaryWindow)):
            switch role(for: secondaryWindow) {
            case .session, .unknown:
                return (secondaryWindow, nil)
            case .weekly:
                return (nil, secondaryWindow)
            }
        case (.none, .none):
            return (nil, nil)
        }
    }

    private enum WindowRole {
        case session
        case weekly
        case unknown
    }

    private static func role(for quota: CodexQuotaData) -> WindowRole {
        switch quota.windowMinutes {
        case 300:
            return .session
        case 10_080:
            return .weekly
        default:
            return .unknown
        }
    }
}
