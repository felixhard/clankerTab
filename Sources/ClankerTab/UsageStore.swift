import Foundation
import Combine

@MainActor
final class UsageStore: ObservableObject {
    @Published private(set) var snapshot: UsageSnapshot = .empty
    @Published private(set) var codexSnapshot: CodexUsageSnapshot = .empty
    @Published private(set) var isRefreshing = false

    private var timer: Timer?
    private var refreshIntervalSeconds: TimeInterval = 60

    init() {}

    func start(intervalSeconds: TimeInterval) {
        refreshIntervalSeconds = intervalSeconds
        scheduleTimer()
        Task { await refresh() }
    }

    func updateInterval(_ seconds: TimeInterval) {
        guard seconds != refreshIntervalSeconds else { return }
        refreshIntervalSeconds = seconds
        scheduleTimer()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func scheduleTimer() {
        timer?.invalidate()
        let t = Timer(timeInterval: refreshIntervalSeconds, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.refresh() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func refresh() async {
        isRefreshing = true
        defer { isRefreshing = false }

        let now = Date()

        // Fetch web data first — when it succeeds, we don't need to scan Claude
        // JSONLs at all (the web API powers every visible Claude bar). Saves
        // peak memory and CPU.
        async let webTask = Self.fetchWebData()
        async let codexTask = Self.fetchCodexData(now: now)
        let web = await webTask
        let codex = await codexTask

        var snap = UsageSnapshot()
        snap.web = web.data
        snap.webStatus = web.status
        snap.lastUpdated = now

        if web.data == nil {
            // Fallback: scan local JSONLs so the cells have *something* to render.
            await Self.populateLocalFallback(into: &snap, now: now)
        }

        self.snapshot = snap
        self.codexSnapshot = codex
    }

    nonisolated private static func populateLocalFallback(into snap: inout UsageSnapshot, now: Date) async {
        let cal = Calendar(identifier: .gregorian)
        let cutoff30d = now.addingTimeInterval(-30 * 24 * 3600)
        let cutoff5h  = now.addingTimeInterval(-5 * 3600)
        let startOfToday = cal.startOfDay(for: now)
        let cutoffWeek = now.addingTimeInterval(-7 * 24 * 3600)

        let scan = await Task.detached(priority: .userInitiated) {
            JSONLScanner.scan(since: cutoff30d)
        }.value

        autoreleasepool {
            for p in scan.prompts {
                if p.timestamp >= cutoff30d   { snap.last30d.addUserPrompt(timestamp: p.timestamp) }
                if p.timestamp >= cutoffWeek  { snap.thisWeek.addUserPrompt(timestamp: p.timestamp) }
                if p.timestamp >= startOfToday { snap.today.addUserPrompt(timestamp: p.timestamp) }
                if p.timestamp >= cutoff5h    { snap.last5h.addUserPrompt(timestamp: p.timestamp) }
            }
            for r in scan.assistants {
                if r.timestamp >= cutoff30d { snap.last30d.add(r) }
                if r.timestamp >= cutoffWeek { snap.thisWeek.add(r) }
                if r.timestamp >= startOfToday { snap.today.add(r) }
                if r.timestamp >= cutoff5h    { snap.last5h.add(r) }
            }
        }
    }

    nonisolated private static func fetchWebData() async -> (data: WebUsageData?, status: WebStatus) {
        // 1. Try cached cookie first (no Keychain prompt).
        if let cached = CookieCache.load() {
            CTLog.write("fetchWebData: trying cached cookie from \(cached.sourceBrowser)")
            do {
                let data = try await ClaudeAPI.fetchUsage(
                    sessionKey: cached.value,
                    sourceBrowser: cached.sourceBrowser)
                CTLog.write("fetchWebData: cache hit ok — session=\(data.sessionPercentUsed ?? -1)% weekly=\(data.weeklyPercentUsed ?? -1)% design=\(data.designPercentUsed ?? -1)%")
                return (data, .ok(sourceBrowser: cached.sourceBrowser))
            } catch ClaudeAPIError.unauthorized {
                CTLog.write("fetchWebData: cached cookie expired, falling back to browser extraction")
                CookieCache.clear()
                // Fall through to fresh extraction.
            } catch {
                CTLog.write("fetchWebData: API error with cached cookie: \(error). Returning error (cookie not invalidated).")
                return (nil, .error(error.localizedDescription))
            }
        }

        // 2. Fresh extraction from a browser keychain.
        let cookie: (value: String, sourceBrowser: String)
        do {
            cookie = try BrowserCookies.sessionKey()
        } catch BrowserCookieError.cookieDBNotFound {
            CTLog.write("fetchWebData: no Chromium cookie DB found")
            return (nil, .noCookie)
        } catch let e as BrowserCookieError {
            CTLog.write("fetchWebData: BrowserCookieError \(e)")
            return (nil, .error(e.errorDescription ?? "cookie error"))
        } catch {
            CTLog.write("fetchWebData: cookie error \(error)")
            return (nil, .error("Cookie: \(error.localizedDescription)"))
        }
        CTLog.write("fetchWebData: cookie ok from \(cookie.sourceBrowser), len=\(cookie.value.count)")

        do {
            CTLog.write("fetchWebData: calling claude.ai API...")
            let data = try await ClaudeAPI.fetchUsage(
                sessionKey: cookie.value,
                sourceBrowser: cookie.sourceBrowser)
            CTLog.write("fetchWebData: API ok — session=\(data.sessionPercentUsed ?? -1)% weekly=\(data.weeklyPercentUsed ?? -1)% design=\(data.designPercentUsed ?? -1)%")
            // Persist for next launch (and next rebuild — avoids the Keychain re-prompt).
            CookieCache.store(cookie.value, sourceBrowser: cookie.sourceBrowser)
            return (data, .ok(sourceBrowser: cookie.sourceBrowser))
        } catch ClaudeAPIError.unauthorized {
            CTLog.write("fetchWebData: API unauthorized")
            return (nil, .unauthorized)
        } catch {
            CTLog.write("fetchWebData: API error: \(error)")
            return (nil, .error(error.localizedDescription))
        }
    }

    nonisolated private static func fetchCodexData(now: Date) async -> CodexUsageSnapshot {
        do {
            let usage = try await CodexUsageAPI.fetchUsage()
            return CodexUsageSnapshot(usage: usage, status: .ok(source: "OAuth"), lastUpdated: usage.fetchedAt)
        } catch {
            CTLog.write("fetchCodexData: OAuth usage unavailable: \(error)")
        }

        return await Task.detached(priority: .utility) {
            CodexUsageScanner.latestRateLimits(now: now)
        }.value
    }
}
