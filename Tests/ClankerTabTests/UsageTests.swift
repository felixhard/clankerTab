import Foundation
import Testing
@testable import ClankerTab

@Test func parsesSessionTimestampsWithAndWithoutFractionalSeconds() throws {
    let wholeSeconds = try #require(JSONLScanner.parseTimestamp("2026-01-01T00:00:00Z"))
    let fraction = try #require(JSONLScanner.parseTimestamp("2026-01-01T01:00:00.125+01:00"))

    #expect(wholeSeconds.timeIntervalSince1970 == 1_767_225_600)
    #expect(fraction.timeIntervalSince(wholeSeconds) == 0.125)
    #expect(JSONLScanner.parseTimestamp("invalid") == nil)
}

@Test(arguments: [nil, "", "workspace-id"] as [String?])
func codexUsageRequestUsesAccountIDWhenPresent(accountID: String?) throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: directory) }
    let authFile = directory.appending(path: "auth.json")
    var tokens = ["access_token": "test-token"]
    tokens["account_id"] = accountID
    try JSONEncoder().encode(["tokens": tokens]).write(to: authFile)

    let request = try CodexUsageAPI.usageRequest(authFile: authFile)

    #expect(request.httpMethod == "GET")
    #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer test-token")
    #expect(request.value(forHTTPHeaderField: "ChatGPT-Account-Id") == (accountID == "" ? nil : accountID))
}

@Test func signedOutClaudeDoesNotReportZeroUsage() {
    var snapshot = UsageSnapshot()
    snapshot.webStatus = .unauthorized
    #expect(snapshot.webStatus.summary == "Sign in via Settings")
    #expect(!snapshot.hasClaudeUsage)
    snapshot.last5h.userPrompts = 1
    #expect(snapshot.hasClaudeUsage)
}

@Test func claudeCommandsUseSubscriptionLoginAndJSONStatus() async throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let cli = dir.appending(path: "claude")
    let script = """
    #!/bin/sh
    case "$*" in
      "auth login") echo login ;;
      "auth status --json") echo '{"loggedIn":true,"authMethod":"claude.ai","planTier":"max_5x"}' ;;
      *) exit 2 ;;
    esac
    """
    try Data(script.utf8).write(to: cli)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: cli.path)
    let login = try await ClaudeSession.run(cli, login: true)
    #expect(String(decoding: login, as: UTF8.self) == "login\n")
    let status = try await ClaudeSession.run(cli, login: false)
    let account = try JSONDecoder().decode(ClaudeSession.Auth.self, from: status)
    #expect(account.loggedIn)
    #expect(account.plan == "Max (5×)")
}

@Test func signedInClaudeReadsIdleSessionWithoutSendingAPrompt() throws {
    let json = Data(#"""
    {"oauthAccount":{"accountUuid":"a"},"cachedUsageUtilization":{
      "accountUuid":"a","fetchedAtMs":1767225600000,"utilization":{
        "five_hour":{"utilization":0,"resets_at":null},
        "seven_day":{"utilization":23.5,"resets_at":"2026-01-07T01:00:00+00:00"}
      }
    }}
    """#.utf8)
    let now = Date(timeIntervalSince1970: 1767225605)
    let usage = try #require(ClaudeUsageCache.read(json, now: now))
    #expect(usage.sessionPercentUsed == 0)
    #expect(usage.sessionResetsAt == nil)
    #expect(usage.weeklyPercentUsed == 23.5)
    #expect(usage.fetchedAt.timeIntervalSince1970 == 1767225600)
    #expect(ClaudeUsageCache.read(json, now: now.addingTimeInterval(604800)) == nil)
}

@Test func claudeCacheRejectsAccountMismatchAndExpiredWindows() {
    let input = #"{"oauthAccount":{"accountUuid":"a"},"cachedUsageUtilization":{"accountUuid":"b","fetchedAtMs":1767225600000,"utilization":{"five_hour":{"utilization":55,"resets_at":"2026-01-01T01:00:00Z"},"seven_day":{"utilization":45,"resets_at":"2026-01-06T01:00:00Z"}}}}"#
    let now = Date(timeIntervalSince1970: 1767232800)
    #expect(ClaudeUsageCache.read(Data(input.utf8), now: now) == nil)
    let same = input.replacingOccurrences(of: "\"b\"", with: "\"a\"")
    let usage = ClaudeUsageCache.read(Data(same.utf8), now: now)
    #expect(usage?.sessionPercentUsed == nil)
    #expect(usage?.weeklyPercentUsed == 45)
}

@Test func combinedMenuKeepsProviderOrderAndIndependentGaugeChoices() throws {
    let name = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    #expect(AppSettings.menuSections(defaults).map(\.product) == [.claude, .codex])
    #expect(AppSettings.menuSections(defaults).map(\.gauges) == [.both, .both])
    defaults.set("session", forKey: AppSettings.claudeGaugesKey)
    defaults.set("weekly", forKey: AppSettings.codexGaugesKey)
    #expect(AppSettings.menuSections(defaults).map(\.gauges) == [.session, .weekly])
    defaults.set(false, forKey: AppSettings.claudeVisibleKey)
    #expect(AppSettings.menuSections(defaults).map(\.product) == [.codex])
    defaults.set(true, forKey: AppSettings.claudeVisibleKey)
    defaults.set(false, forKey: AppSettings.codexVisibleKey)
    #expect(AppSettings.menuSections(defaults).map(\.gauges) == [.session])
}

@Test func weeklyOnlyCodexDoesNotBecomeSession() {
    let weekly = CodexQuotaData(percentUsed: 35, windowMinutes: 10080)
    let normalized = CodexQuotaNormalizer.normalize(primary: weekly, secondary: nil)
    let usage = CodexUsageData(primary: normalized.primary, secondary: normalized.secondary, fetchedAt: Date())
    #expect(GaugeSelection.session.codexWindows(usage).isEmpty)
    #expect(GaugeSelection.weekly.codexWindows(usage).map(\.quota) == [weekly])
    #expect(GaugeSelection.both.codexWindows(usage).map(\.title) == ["Weekly"])
}

@Test func localEstimatesFollowClaudeSubscription() throws {
    let name = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    #expect(AppSettings.estimatedSessionLimit(plan: "Pro", defaults: defaults) == 45)
    #expect(AppSettings.estimatedSessionLimit(plan: "Max (5×)", defaults: defaults) == 225)
    #expect(AppSettings.estimatedSessionLimit(plan: "Max (20×)", defaults: defaults) == 900)
    #expect(AppSettings.estimatedSessionLimit(plan: nil, defaults: defaults) == nil)
    defaults.set(PlanTier.custom.rawValue, forKey: AppSettings.planTierKey)
    defaults.set(60, forKey: AppSettings.customLimitKey)
    #expect(AppSettings.estimatedSessionLimit(plan: "Pro", defaults: defaults) == 60)
}
