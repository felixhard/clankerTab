import Foundation
import SwiftUI

enum UsageProduct: String, CaseIterable, Identifiable {
    case claude
    case codex

    var id: String { rawValue }

    var title: String {
        switch self {
        case .claude: return "Claude"
        case .codex:  return "Codex"
        }
    }
}

enum GaugeSelection: String {
    case session, weekly, both

    var showsSession: Bool { self != .weekly }
    var showsWeekly: Bool { self != .session }

    func codexWindows(_ usage: CodexUsageData?) -> [(title: String, quota: CodexQuotaData)] {
        var result: [(String, CodexQuotaData)] = []
        if showsSession, let quota = usage?.primary { result.append(("5-hour", quota)) }
        if showsWeekly, let quota = usage?.secondary { result.append(("Weekly", quota)) }
        return result
    }
}

enum AppSettings {
    static let refreshIntervalKey = "refreshIntervalSeconds"
    static let planTierKey        = "planTier"
    static let customLimitKey     = "customMessagesPer5h"
    static let claudeGaugesKey = "gauges.claude"
    static let codexGaugesKey = "gauges.codex"
    static let claudeVisibleKey    = "visibleProvider.claude"
    static let codexVisibleKey     = "visibleProvider.codex"

    static let refreshIntervalDefault: Int = 300
    static let planTierDefault: PlanTier = .max20x
    static let customLimitDefault: Int = 200
    static let providerVisibleDefault: Bool = true

    static func registerDefaults() {
        UserDefaults.standard.register(defaults: [
            refreshIntervalKey: refreshIntervalDefault,
            planTierKey: planTierDefault.rawValue,
            customLimitKey: customLimitDefault,
            claudeVisibleKey: providerVisibleDefault,
            codexVisibleKey: providerVisibleDefault
        ])
    }

    static var refreshInterval: Int {
        UserDefaults.standard.integer(forKey: refreshIntervalKey)
    }

    static var planTier: PlanTier {
        let raw = UserDefaults.standard.string(forKey: planTierKey) ?? planTierDefault.rawValue
        return PlanTier(rawValue: raw) ?? planTierDefault
    }

    static func menuSections(_ defaults: UserDefaults = .standard) -> [(product: UsageProduct, gauges: GaugeSelection)] {
        let visible = UsageProduct.allCases.filter { defaults.object(forKey: visibleKey(for: $0)) as? Bool ?? providerVisibleDefault }
        return (visible.isEmpty ? [.claude] : visible).map { product in
            let key = product == .claude ? claudeGaugesKey : codexGaugesKey
            let selection = defaults.string(forKey: key).flatMap(GaugeSelection.init) ?? .both
            return (product, selection)
        }
    }

    static func isProductVisible(_ product: UsageProduct) -> Bool {
        UserDefaults.standard.bool(forKey: visibleKey(for: product))
    }

    static func setProductVisible(_ isVisible: Bool, for product: UsageProduct) {
        let currentlyVisible = rawVisibleProducts()
        if !isVisible, currentlyVisible.count <= 1, currentlyVisible.contains(product) {
            return
        }

        UserDefaults.standard.set(isVisible, forKey: visibleKey(for: product))
    }

    static func estimatedSessionLimit(plan: String?, defaults: UserDefaults = .standard) -> Int? {
        if defaults.string(forKey: planTierKey) == PlanTier.custom.rawValue {
            let custom = defaults.integer(forKey: customLimitKey)
            return custom > 0 && custom <= Int.max / 14 ? custom : nil
        }
        switch plan {
        case "Pro": return PlanTier.pro.defaultMessagesPer5h
        case "Max (5×)": return PlanTier.max5x.defaultMessagesPer5h
        case "Max (20×)": return PlanTier.max20x.defaultMessagesPer5h
        default: return nil
        }
    }

    private static func rawVisibleProducts() -> [UsageProduct] {
        UsageProduct.allCases.filter { isProductVisible($0) }
    }

    private static func visibleKey(for product: UsageProduct) -> String {
        switch product {
        case .claude: return claudeVisibleKey
        case .codex:  return codexVisibleKey
        }
    }
}

enum Format {
    static func tokens(_ n: Int) -> String {
        let d = Double(n)
        if d >= 1_000_000_000 { return String(format: "%.1fB", d / 1_000_000_000) }
        if d >= 1_000_000     { return String(format: "%.1fM", d / 1_000_000) }
        if d >= 1_000         { return String(format: "%.0fK", d / 1_000) }
        return "\(n)"
    }

    static func usd(_ v: Double) -> String {
        if v >= 1000 { return String(format: "$%.0f", v) }
        if v >= 100  { return String(format: "$%.1f", v) }
        return String(format: "$%.2f", v)
    }

    static func count(_ n: Int) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        return f.string(from: NSNumber(value: n)) ?? "\(n)"
    }

    private static let posixLocale = Locale(identifier: "en_US_POSIX")

    private static func makeFormatter(_ pattern: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = posixLocale
        f.dateFormat = pattern
        return f
    }

    private static let timeFormatter = makeFormatter("HH:mm")
    private static let monthDayFormatter = makeFormatter("MMM d")

    /// "Last update at 22:03"
    static func lastUpdateLabel(_ d: Date) -> String {
        if !Calendar.current.isDateInToday(d) {
            return "Updated " + d.formatted(.dateTime.month(.abbreviated).day().hour().minute())
        }
        return "Last update at \(timeFormatter.string(from: d))"
    }

    /// "Resets today, 21:30" / "Resets tomorrow, 03:00" / "Resets May 18, 14:00".
    static func resetLabel(_ d: Date) -> String {
        let cal = Calendar.current
        let timeStr = timeFormatter.string(from: d)

        if cal.isDateInToday(d) { return "Resets today, \(timeStr)" }
        if cal.isDateInTomorrow(d) { return "Resets tomorrow, \(timeStr)" }
        return "Resets \(monthDayFormatter.string(from: d)), \(timeStr)"
    }
}
