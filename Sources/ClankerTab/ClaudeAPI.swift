import Foundation

enum ClaudeAPIError: Error, LocalizedError {
    case unauthorized
    case noOrganization
    case parseFailed
    case http(Int)

    var errorDescription: String? {
        switch self {
        case .unauthorized:    return "Session expired — log in to claude.ai again"
        case .noOrganization:  return "No organization found on account"
        case .parseFailed:     return "Could not parse claude.ai response"
        case .http(let code):  return "claude.ai returned HTTP \(code)"
        }
    }
}

enum ClaudeAPI {
    private static let baseURL = "https://claude.ai/api"

    static func fetchUsage(sessionKey: String, sourceBrowser: String) async throws -> WebUsageData {
        let org = try await fetchOrganization(sessionKey: sessionKey)
        let usage = try await fetchUsageBlob(orgId: org.id, sessionKey: sessionKey)
        var data = parse(json: usage)
        data.sourceBrowser = sourceBrowser
        data.planLabel = data.planLabel ?? prettyPlan(org.capabilities, name: org.name)
        return data
    }

    // MARK: - /organizations

    private struct OrgInfo { let id: String; let name: String?; let capabilities: [String] }

    private static func fetchOrganization(sessionKey: String) async throws -> OrgInfo {
        let url = URL(string: "\(baseURL)/organizations")!
        let data = try await get(url: url, sessionKey: sessionKey)
        guard let arr = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else {
            throw ClaudeAPIError.parseFailed
        }
        // Prefer a personal/individual org if multiple exist; otherwise first.
        let chosen = arr.first { (($0["organization_type"] as? String)?.contains("personal") ?? false) } ?? arr.first
        guard let dict = chosen, let id = dict["uuid"] as? String else {
            throw ClaudeAPIError.noOrganization
        }
        let name = dict["name"] as? String
        let caps = (dict["capabilities"] as? [String]) ?? []
        return OrgInfo(id: id, name: name, capabilities: caps)
    }

    // MARK: - /organizations/{id}/usage

    private static func fetchUsageBlob(orgId: String, sessionKey: String) async throws -> [String: Any] {
        let url = URL(string: "\(baseURL)/organizations/\(orgId)/usage")!
        let data = try await get(url: url, sessionKey: sessionKey)
        guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw ClaudeAPIError.parseFailed
        }
        return json
    }

    // MARK: - HTTP

    private static func get(url: URL, sessionKey: String) async throws -> Data {
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue("sessionKey=\(sessionKey)", forHTTPHeaderField: "Cookie")
        req.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")
        req.setValue("ClankerTab/0.1", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 15
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse else { throw ClaudeAPIError.parseFailed }
        switch http.statusCode {
        case 200:        return data
        case 401, 403:   throw ClaudeAPIError.unauthorized
        default:         throw ClaudeAPIError.http(http.statusCode)
        }
    }

    // MARK: - Parse usage JSON

    private static func parse(json: [String: Any]) -> WebUsageData {
        var w = WebUsageData(fetchedAt: Date())

        if let five = json["five_hour"] as? [String: Any] {
            w.sessionPercentUsed = doubleValue(five["utilization"])
            w.sessionResetsAt    = parseISO(five["resets_at"])
        }
        if let seven = json["seven_day"] as? [String: Any] {
            w.weeklyPercentUsed = doubleValue(seven["utilization"])
            w.weeklyResetsAt    = parseISO(seven["resets_at"])
        }

        // Designs alternate keys (Anthropic has shipped this under several names).
        let designKeys = [
            "seven_day_design", "seven_day_claude_design",
            "claude_design", "design",
            "seven_day_omelette", "omelette", "omelette_promotional"
        ]
        if let bucket = firstDict(in: json, keys: designKeys) {
            w.designPercentUsed = doubleValue(bucket["utilization"]) ?? 0
            w.designResetsAt    = parseISO(bucket["resets_at"])
            w.designAvailable   = true
        } else if firstKey(in: json, keys: designKeys) != nil {
            // Key exists with null payload — render an empty bar.
            w.designPercentUsed = 0
            w.designAvailable   = true
        }

        if let plan = (json["plan_type"] as? String) ?? (json["subscription_plan"] as? String) {
            w.planLabel = prettyPlan(plan)
        }

        return w
    }

    private static func firstDict(in json: [String: Any], keys: [String]) -> [String: Any]? {
        for k in keys { if let d = json[k] as? [String: Any] { return d } }
        return nil
    }
    private static func firstKey(in json: [String: Any], keys: [String]) -> String? {
        for k in keys where json.keys.contains(k) { return k }
        return nil
    }

    private static func doubleValue(_ any: Any?) -> Double? {
        if let i = any as? Int    { return Double(i) }
        if let d = any as? Double { return d }
        if let s = any as? String { return Double(s) }
        return nil
    }

    private static func parseISO(_ any: Any?) -> Date? {
        guard let s = any as? String else { return nil }
        return JSONLScanner.parseTimestamp(s)
    }

    // MARK: - Plan label

    private static func prettyPlan(_ raw: String) -> String {
        let s = raw.lowercased()
        if s.contains("max") && s.contains("20") { return "Max (20×)" }
        if s.contains("max") && s.contains("5")  { return "Max (5×)" }
        if s.contains("max")                     { return "Max" }
        if s.contains("pro")                     { return "Pro" }
        if s.contains("team")                    { return "Team" }
        if s.contains("free")                    { return "Free" }
        return raw
    }

    private static func prettyPlan(_ capabilities: [String], name: String?) -> String? {
        for cap in capabilities {
            let s = cap.lowercased()
            if s.contains("max20x") || (s.contains("max") && s.contains("20")) { return "Max (20×)" }
            if s.contains("max5x")  || (s.contains("max") && s.contains("5"))  { return "Max (5×)" }
            if s.contains("pro")    { return "Pro" }
        }
        return nil
    }
}
