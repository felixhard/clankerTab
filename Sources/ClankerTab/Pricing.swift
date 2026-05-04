import Foundation

// Per-million-token prices in USD. Anthropic public list pricing (approximate).
// Cache read ≈ 10% of input. Cache write (5m ephemeral) ≈ 1.25× input.
// These are estimates for "what this would cost on the API" — actual subscription
// billing differs. User can override via Settings.
struct ModelPrice: Codable, Hashable {
    var inputPerMillion: Double
    var outputPerMillion: Double
    var cacheReadPerMillion: Double
    var cacheWritePerMillion: Double
}

enum Pricing {
    static let opus    = ModelPrice(inputPerMillion: 15.00, outputPerMillion: 75.00, cacheReadPerMillion: 1.50,  cacheWritePerMillion: 18.75)
    static let sonnet  = ModelPrice(inputPerMillion:  3.00, outputPerMillion: 15.00, cacheReadPerMillion: 0.30,  cacheWritePerMillion:  3.75)
    static let haiku   = ModelPrice(inputPerMillion:  1.00, outputPerMillion:  5.00, cacheReadPerMillion: 0.10,  cacheWritePerMillion:  1.25)

    static func price(for model: String) -> ModelPrice {
        let m = model.lowercased()
        if m.contains("opus")   { return opus }
        if m.contains("haiku")  { return haiku }
        return sonnet // sonnet is the safe default
    }

    static func cost(for r: UsageRecord) -> Double {
        let p = price(for: r.model)
        return Double(r.inputTokens)         / 1_000_000 * p.inputPerMillion
             + Double(r.outputTokens)        / 1_000_000 * p.outputPerMillion
             + Double(r.cacheReadTokens)     / 1_000_000 * p.cacheReadPerMillion
             + Double(r.cacheCreationTokens) / 1_000_000 * p.cacheWritePerMillion
    }
}

// Anthropic's published per-window message limits are approximate. Users can override.
enum PlanTier: String, CaseIterable, Identifiable {
    case free      = "Free / API"
    case pro       = "Pro"
    case max5x     = "Max 5×"
    case max20x    = "Max 20×"
    case custom    = "Custom"

    var id: String { rawValue }

    var defaultMessagesPer5h: Int? {
        switch self {
        case .free:   return nil
        case .pro:    return 45
        case .max5x:  return 225
        case .max20x: return 900
        case .custom: return nil
        }
    }

    /// Rough weekly cap; Anthropic publishes approximate ranges, so users may want to override.
    var defaultMessagesPerWeek: Int? {
        guard let s = defaultMessagesPer5h else { return nil }
        return s * 14 // ~2 full session windows per day × 7 days
    }

    var shortLabel: String {
        switch self {
        case .free:   return "Free"
        case .pro:    return "Pro"
        case .max5x:  return "Max 5×"
        case .max20x: return "Max"
        case .custom: return "Custom"
        }
    }
}
