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

enum MenuBarFormat: String, CaseIterable, Identifiable {
    case messages5h
    case tokens5h
    case cost5h
    case costToday
    case messagesToday

    var id: String { rawValue }

    var label: String {
        switch self {
        case .messages5h:    return "Messages · 5h"
        case .tokens5h:      return "Tokens · 5h"
        case .cost5h:        return "Cost · 5h"
        case .costToday:     return "Cost · today"
        case .messagesToday: return "Messages · today"
        }
    }
}

enum AppSettings {
    static let refreshIntervalKey = "refreshIntervalSeconds"
    static let menuBarFormatKey   = "menuBarFormat"
    static let planTierKey        = "planTier"
    static let customLimitKey     = "customMessagesPer5h"
    static let selectedProductKey  = "selectedProduct"
    static let claudeVisibleKey    = "visibleProvider.claude"
    static let codexVisibleKey     = "visibleProvider.codex"

    static let refreshIntervalDefault: Int = 300
    static let menuBarFormatDefault: MenuBarFormat = .messages5h
    static let planTierDefault: PlanTier = .max20x
    static let customLimitDefault: Int = 200
    static let selectedProductDefault: UsageProduct = .claude
    static let providerVisibleDefault: Bool = true

    static func registerDefaults() {
        UserDefaults.standard.register(defaults: [
            refreshIntervalKey: refreshIntervalDefault,
            menuBarFormatKey: menuBarFormatDefault.rawValue,
            planTierKey: planTierDefault.rawValue,
            customLimitKey: customLimitDefault,
            selectedProductKey: selectedProductDefault.rawValue,
            claudeVisibleKey: providerVisibleDefault,
            codexVisibleKey: providerVisibleDefault
        ])
    }

    static var refreshInterval: Int {
        UserDefaults.standard.integer(forKey: refreshIntervalKey)
    }

    static var menuBarFormat: MenuBarFormat {
        let raw = UserDefaults.standard.string(forKey: menuBarFormatKey) ?? menuBarFormatDefault.rawValue
        return MenuBarFormat(rawValue: raw) ?? menuBarFormatDefault
    }

    static var planTier: PlanTier {
        let raw = UserDefaults.standard.string(forKey: planTierKey) ?? planTierDefault.rawValue
        return PlanTier(rawValue: raw) ?? planTierDefault
    }

    static var selectedProduct: UsageProduct {
        get {
            let raw = UserDefaults.standard.string(forKey: selectedProductKey) ?? selectedProductDefault.rawValue
            return UsageProduct(rawValue: raw) ?? selectedProductDefault
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: selectedProductKey)
        }
    }

    static var visibleProducts: [UsageProduct] {
        let products = rawVisibleProducts()
        return products.isEmpty ? [selectedProductDefault] : products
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

        let products = rawVisibleProducts()
        if products.isEmpty {
            UserDefaults.standard.set(true, forKey: visibleKey(for: selectedProductDefault))
            selectedProduct = selectedProductDefault
        } else if !products.contains(selectedProduct) {
            selectedProduct = products[0]
        }
    }

    static var messagesPer5hLimit: Int? {
        if planTier == .custom {
            let v = UserDefaults.standard.integer(forKey: customLimitKey)
            return v > 0 ? v : nil
        }
        return planTier.defaultMessagesPer5h
    }

    static var messagesPerWeekLimit: Int? {
        if planTier == .custom {
            guard let s = messagesPer5hLimit else { return nil }
            return s * 14
        }
        return planTier.defaultMessagesPerWeek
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
    private static let weekdayFormatter = makeFormatter("EEE")
    private static let monthDayFormatter = makeFormatter("MMM d")

    /// "Last update at 22:03"
    static func lastUpdateLabel(_ d: Date) -> String {
        "Last update at \(timeFormatter.string(from: d))"
    }

    /// "Resets today, 21:30" / "Resets tomorrow, 03:00" / "Resets Mon, 14:00".
    static func resetLabel(_ d: Date) -> String {
        let cal = Calendar.current
        let now = Date()
        let timeStr = timeFormatter.string(from: d)

        if cal.isDateInToday(d) { return "Resets today, \(timeStr)" }
        if cal.isDateInTomorrow(d) { return "Resets tomorrow, \(timeStr)" }
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: now), to: cal.startOfDay(for: d)).day ?? 0
        if days < 7 {
            return "Resets \(weekdayFormatter.string(from: d)), \(timeStr)"
        }
        return "Resets \(monthDayFormatter.string(from: d)), \(timeStr)"
    }
}
