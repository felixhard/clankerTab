import Foundation

enum ClaudeSession {
    struct Auth: Decodable {
        let loggedIn: Bool
        let authMethod: String?
        let subscriptionType: String?
        let planTier: String?

        var plan: String? {
            switch planTier?.lowercased() {
            case "max_5x": return "Max (5×)"
            case "max_20x": return "Max (20×)"
            default: return subscriptionType?.capitalized
            }
        }
    }

    static var executable: URL? {
        let home = NSHomeDirectory()
        let paths = ["\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin",
                     "\(home)/.npm-global/bin", "\(home)/.volta/bin", "\(home)/.bun/bin"]
            + (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map(String.init)
        return paths.filter { $0.hasPrefix("/") }.map { URL(fileURLWithPath: $0).appending(path: "claude") }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    static func run(_ cli: URL, login: Bool) async throws -> Data {
        try await Task.detached {
            let process = Process()
            process.executableURL = cli
            process.arguments = login ? ["auth", "login"] : ["auth", "status", "--json"]
            process.currentDirectoryURL = URL.homeDirectory
            var env = ProcessInfo.processInfo.environment
            env["PATH"] = cli.deletingLastPathComponent().path + ":/opt/homebrew/bin:/usr/local/bin:" + (env["PATH"] ?? "/usr/bin:/bin")
            process.environment = env
            let pipe = Pipe()
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = pipe
            process.standardError = FileHandle.nullDevice
            try process.run()
            DispatchQueue.global().asyncAfter(deadline: .now() + (login ? 300 : 10)) {
                if process.isRunning { process.terminate() }
            }
            let output = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            if login && process.terminationStatus != 0 { throw CocoaError(.executableRuntimeMismatch) }
            return output
        }.value
    }

    static func fetchUsage() async -> (data: WebUsageData?, status: WebStatus, plan: String?) {
        guard let cli = executable else { return (nil, .missingCLI, nil) }
        guard let raw = try? await run(cli, login: false),
              let auth = try? JSONDecoder().decode(Auth.self, from: raw) else {
            return (nil, .error("Couldn’t check Claude Code"), nil)
        }
        guard auth.loggedIn, auth.authMethod == "claude.ai" else {
            return (nil, .unauthorized, nil)
        }
        guard let input = try? Data(contentsOf: ClaudeUsageCache.file),
              let usage = ClaudeUsageCache.read(input, now: Date()) else {
            return (nil, .waiting, auth.plan)
        }
        return (usage, .ok, auth.plan)
    }
}
