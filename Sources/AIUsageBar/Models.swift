import Foundation

// MARK: - Provider identity

enum ProviderID: String, CaseIterable, Codable, Identifiable {
    case minimax
    case deepseek
    case chatgpt
    case glm

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .minimax: return "MiniMax"
        case .deepseek: return "DeepSeek"
        case .chatgpt: return "ChatGPT / Codex"
        case .glm: return "GLM (Zhipu)"
        }
    }

    var shortName: String {
        switch self {
        case .minimax: return "MM"
        case .deepseek: return "DS"
        case .chatgpt: return "GPT"
        case .glm: return "GLM"
        }
    }

    /// Ultra-compact form for a crowded menu bar.
    var compactShortName: String {
        switch self {
        case .minimax: return "M"
        case .deepseek: return "D"
        case .chatgpt: return "G"
        case .glm: return "Z" // "G" is taken by GPT; Z for Zhipu/Z.ai
        }
    }
}

// MARK: - Status

enum ProviderStatus: String, Codable {
    case loading
    case available
    case notConfigured
    case unavailable
    case unsupported

    var label: String {
        switch self {
        case .loading: return "Loading"
        case .available: return "OK"
        case .notConfigured: return "Not configured"
        case .unavailable: return "Unavailable"
        case .unsupported: return "Unsupported"
        }
    }
}

// MARK: - Usage value

/// Unified quota representation. Different platforms expose quotas differently,
/// so we never force everything into a percentage.
enum UsageValue: Equatable {
    case money(amount: Double, currency: String)
    case percentage(Double)                      // remaining %
    case usedAndTotal(used: Double, total: Double)
    case remainingAndTotal(remaining: Double, total: Double)
    case resetTime(Date)
    case text(String)
}

// MARK: - Snapshot

struct ProviderSnapshot: Equatable {
    var providerID: ProviderID
    var primary: UsageValue?
    var secondary: [UsageValue] = []
    var status: ProviderStatus = .loading
    var message: String?
    var updatedAt: Date?
    var isStale: Bool = false
    var resetAt: Date?

    static func simple(_ id: ProviderID, _ status: ProviderStatus, _ message: String? = nil) -> ProviderSnapshot {
        ProviderSnapshot(providerID: id, status: status, message: message)
    }
}
