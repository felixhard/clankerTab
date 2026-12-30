import Foundation

@MainActor
final class UsageStore {
    private(set) var snapshot: UsageSnapshot = .empty
    private(set) var codexSnapshot: CodexUsageSnapshot = .empty
    private var isRefreshing = false
    private var refreshPending = false

    private var timer: Timer?
    private var refreshIntervalSeconds: TimeInterval = 60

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
        guard !isRefreshing else {
            refreshPending = true
            return
        }
        isRefreshing = true
        repeat {
            refreshPending = false
            await refreshOnce()
        } while refreshPending
        isRefreshing = false
    }

    private func refreshOnce() async {
        let now = Date()

        if !AppSettings.isProductVisible(.claude) {
            codexSnapshot = await Self.fetchCodexData(now: now)
            return
        }

        let showCodex = AppSettings.isProductVisible(.codex)
        async let codexTask = showCodex ? Self.fetchCodexData(now: now) : CodexUsageSnapshot.empty
        let web = await ClaudeSession.fetchUsage()
        var snap = UsageSnapshot()
        snap.web = web.data
        snap.webStatus = web.status
        snap.claudePlan = web.plan
        snap.lastUpdated = web.data?.fetchedAt ?? now

        if web.data == nil {
            // Fallback: scan local JSONLs so the cells have *something* to render.
            await Self.populateLocalFallback(into: &snap, now: now)
        }

        self.snapshot = snap
        self.codexSnapshot = await codexTask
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
