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
            return try await readSnapshot()
        } catch let error as CodexError {
            if error.isTransient, let retried = try? await readSnapshot() {
                return retried
            }
            return .simple(.chatgpt, .unavailable, error.localizedDescription)
        } catch {
            return .simple(.chatgpt, .unavailable, "Codex error: \(error.localizedDescription)")
        }
    }

    private func readSnapshot() async throws -> ProviderSnapshot {
        let limits = try await CodexAppServerClient.readRateLimits()
        let labeled = limits.windows.map { ($0, Self.label(forMinutes: $0.windowMinutes)) }
        // Menu bar shows the most constrained window's remaining %.
        guard let worstIndex = labeled.indices.min(by: {
            labeled[$0].0.remainingPercent < labeled[$1].0.remainingPercent
        }) else {
            return .simple(.chatgpt, .unavailable, "No quota windows returned")
        }
        let worst = labeled[worstIndex]

        var snap = ProviderSnapshot(providerID: .chatgpt, status: .available, updatedAt: Date())
        snap.primary = .percentage(worst.0.remainingPercent)
        // The headline number already IS the worst window, so its row only names
        // the window and its reset — repeating the percentage is just noise.
        var secondary: [UsageValue] = labeled.enumerated().map { index, entry in
            if index == worstIndex {
                return .text("\(entry.1) window · resets \(Self.resetShort(entry.0.resetsAt))")
            }
            return .text("\(entry.1)  \(Int(entry.0.remainingPercent.rounded()))% remaining · resets \(Self.resetShort(entry.0.resetsAt))")
        }
        if let plan = limits.planType {
            secondary.append(.text(plan.capitalized + " plan (Codex quota)"))
        }
        snap.secondary = secondary
        return snap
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
