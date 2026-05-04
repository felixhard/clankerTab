import Foundation

enum ClaudeData {
    static var homeDir: URL {
        URL(fileURLWithPath: NSHomeDirectory())
    }

    static var claudeDir: URL {
        homeDir.appendingPathComponent(".claude")
    }

    static var projectsDir: URL {
        claudeDir.appendingPathComponent("projects")
    }

    static var statsCacheURL: URL {
        claudeDir.appendingPathComponent("stats-cache.json")
    }
}

enum StatsCacheReader {
    static func read() -> StatsCache? {
        guard let data = try? Data(contentsOf: ClaudeData.statsCacheURL) else { return nil }
        return try? JSONDecoder().decode(StatsCache.self, from: data)
    }
}

enum JSONLScanner {
    private static let isoFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static let isoFormatterNoFrac: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    static func parseTimestamp(_ s: String) -> Date? {
        isoFormatter.date(from: s) ?? isoFormatterNoFrac.date(from: s)
    }

    /// Scan JSONL session files in ~/.claude/projects/, returning assistant API
    /// records (for tokens/cost) and real user prompts (for quota counting).
    /// Files are pre-filtered by mtime for speed.
    static func scan(since: Date) -> (assistants: [UsageRecord], prompts: [UserPromptRecord]) {
        let fm = FileManager.default
        let projects = ClaudeData.projectsDir
        guard let projectDirs = try? fm.contentsOfDirectory(
            at: projects,
            includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey]
        ) else { return ([], []) }

        var assistants: [UsageRecord] = []
        var prompts: [UserPromptRecord] = []
        assistants.reserveCapacity(2048)
        prompts.reserveCapacity(512)

        for projectDir in projectDirs {
            let isDir = (try? projectDir.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            guard isDir else { continue }
            guard let files = try? fm.contentsOfDirectory(
                at: projectDir,
                includingPropertiesForKeys: [.contentModificationDateKey]
            ) else { continue }

            for file in files where file.pathExtension == "jsonl" {
                let mtime = (try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                if mtime < since { continue }
                let (a, p) = parseFile(at: file, since: since)
                assistants.append(contentsOf: a)
                prompts.append(contentsOf: p)
            }
        }
        return (assistants, prompts)
    }

    /// Parse one file inside its own autoreleasepool so Foundation's intermediate
    /// NSData/NSString/NSDictionary allocations are released between files.
    private static func parseFile(at url: URL, since: Date) -> ([UsageRecord], [UserPromptRecord]) {
        autoreleasepool {
            var assistants: [UsageRecord] = []
            var prompts: [UserPromptRecord] = []
            appendRecords(from: url, since: since, assistants: &assistants, prompts: &prompts)
            return (assistants, prompts)
        }
    }

    private static func appendRecords(from url: URL,
                                      since: Date,
                                      assistants: inout [UsageRecord],
                                      prompts: inout [UserPromptRecord]) {
        guard let data = try? Data(contentsOf: url),
              let str = String(data: data, encoding: .utf8) else { return }

        for line in str.split(separator: "\n", omittingEmptySubsequences: true) {
            // Cheap pre-filter
            let isAssistant = line.contains("\"type\":\"assistant\"")
            let isUser = !isAssistant && line.contains("\"type\":\"user\"")
            guard isAssistant || isUser else { continue }
            guard let lineData = line.data(using: .utf8) else { continue }
            guard let obj = (try? JSONSerialization.jsonObject(with: lineData)) as? [String: Any] else { continue }
            guard let tsString = obj["timestamp"] as? String,
                  let ts = parseTimestamp(tsString),
                  ts >= since else { continue }
            let sessionId = (obj["sessionId"] as? String) ?? ""

            if isAssistant {
                guard let message = obj["message"] as? [String: Any],
                      let model = message["model"] as? String,
                      let usage = message["usage"] as? [String: Any] else { continue }
                assistants.append(UsageRecord(
                    timestamp: ts,
                    model: model,
                    inputTokens:         (usage["input_tokens"]                as? Int) ?? 0,
                    outputTokens:        (usage["output_tokens"]               as? Int) ?? 0,
                    cacheReadTokens:     (usage["cache_read_input_tokens"]     as? Int) ?? 0,
                    cacheCreationTokens: (usage["cache_creation_input_tokens"] as? Int) ?? 0,
                    sessionId: sessionId
                ))
            } else {
                // Real user prompt iff content is a string OR a list with a non-tool_result block.
                guard let message = obj["message"] as? [String: Any] else { continue }
                let content = message["content"]
                let isRealPrompt: Bool
                if content is String {
                    isRealPrompt = true
                } else if let blocks = content as? [[String: Any]] {
                    isRealPrompt = blocks.contains { ($0["type"] as? String) != "tool_result" }
                } else {
                    isRealPrompt = false
                }
                if isRealPrompt {
                    prompts.append(UserPromptRecord(timestamp: ts, sessionId: sessionId))
                }
            }
        }
    }
}
