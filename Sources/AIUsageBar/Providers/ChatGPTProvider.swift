import Foundation

/// ChatGPT / Codex provider — reads the ChatGPT (Codex) subscription quota via
/// the official Codex App Server JSON-RPC interface:
///   `codex app-server --stdio`  →  account/rateLimits/read
///
/// What this measures: the **Codex** usage windows (5-hour / weekly) of the
/// logged-in ChatGPT account — NOT general ChatGPT chat, Deep Research, image
/// or voice allowances (those have no public API).
///
/// Requirements: Codex CLI installed and signed in with ChatGPT
/// (`codex` → "Sign in with ChatGPT"). No OpenAI API key involved.
/// Auth is handled entirely by the CLI.
struct ChatGPTProvider: UsageProvider {
    let id: ProviderID = .chatgpt

    func isConfigured() -> Bool {
        // Always "configured": the provider owns the verdict (CLI present?
        // signed in? network reachable?) and reports it via refresh().
        return true
    }

    func refresh() async -> ProviderSnapshot {
        guard CodexAppServerClient.codexBinaryPath() != nil else {
            var snap = ProviderSnapshot.simple(
                .chatgpt, .notConfigured,
                "Codex CLI required (brew install --cask codex / npm install -g @openai/codex)"
            )
            snap.primary = .text("–")
            return snap
        }

        do {
            let limits = try await CodexAppServerClient.readRateLimits()
            let labeled = limits.windows.map { ($0, Self.label(forMinutes: $0.windowMinutes)) }
            // Menu bar shows the most constrained window's remaining %.
            guard let worst = labeled.min(by: { $0.0.remainingPercent < $1.0.remainingPercent }) else {
                return .simple(.chatgpt, .unavailable, "No quota windows returned")
            }

            var snap = ProviderSnapshot(providerID: .chatgpt, status: .available, updatedAt: Date())
            snap.primary = .percentage(worst.0.remainingPercent)
            var secondary: [UsageValue] = labeled.map { window, label in
                .text("\(label)  \(Int(window.remainingPercent.rounded()))% remaining · resets \(Self.resetShort(window.resetsAt))")
            }
            if let plan = limits.planType {
                secondary.append(.text(plan.capitalized + " plan (Codex quota)"))
            }
            snap.secondary = secondary
            return snap
        } catch let error as CodexError {
            return .simple(.chatgpt, .unavailable, error.localizedDescription)
        } catch {
            return .simple(.chatgpt, .unavailable, "Codex error: \(error.localizedDescription)")
        }
    }

    /// Window label derives from duration, never from primary/secondary order —
    /// the backend may return a single bucket (e.g. weekly-only for Plus).
    static func label(forMinutes minutes: Int) -> String {
        switch minutes {
        case 300: return "5h"
        case 1440: return "24h"
        case 10080: return "Weekly"
        default:
            return minutes < 1440 ? "\(max(minutes / 60, 1))h" : "\(minutes / 1440)d"
        }
    }

    static func resetShort(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.dateFormat = "MM-dd HH:mm"
        return fmt.string(from: date)
    }
}
