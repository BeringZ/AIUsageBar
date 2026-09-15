import Foundation

/// MiniMax Token Plan quota.
/// GET {host}/v1/token_plan/remains  (Authorization: Bearer <Subscription Key>)
///
/// Wire facts (confirmed against official FAQ + observed schema):
/// - HTTP is ALWAYS 200; auth failures carry status in base_resp.status_code
///   (1004 = no key, 2049 = invalid key for this host).
/// - Percentages are what REMAINS, not what was consumed.
/// - Timestamps are epoch MILLISECONDS.
/// - Each model bucket carries its own rolling window + weekly window.
struct MiniMaxProvider: UsageProvider {
    let id: ProviderID = .minimax
    static let keychainAccount = "minimax_api_key"

    var host: String {
        let saved = UserDefaults.standard.string(forKey: "minimax_host") ?? ""
        return saved.isEmpty ? "https://www.minimaxi.com" : saved
    }

    func isConfigured() -> Bool {
        KeychainService.readString(account: Self.keychainAccount) != nil
    }

    func refresh() async -> ProviderSnapshot {
        guard let key = KeychainService.readString(account: Self.keychainAccount), !key.isEmpty else {
            return .simple(.minimax, .notConfigured, "No API key")
        }

        var request = URLRequest(url: URL(string: host + "/v1/token_plan/remains")!)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 15

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                return .simple(.minimax, .unavailable, "Bad response")
            }
            guard http.statusCode == 200 else {
                return .simple(.minimax, .unavailable, "HTTP \(http.statusCode)")
            }
            let envelope = try JSONDecoder().decode(RemainsEnvelope.self, from: data)

            // Auth failures arrive as HTTP 200 — check the envelope.
            switch envelope.base_resp?.status_code {
            case 1004, 2049:
                return .simple(.minimax, .unavailable, "Authentication failed")
            case .some(let code) where code != 0 && code != 200:
                return .simple(.minimax, .unavailable, "API error \(code)")
            default:
                break
            }

            let rows = envelope.model_remains ?? []
            guard let row = rows.first(where: { ($0.model_name ?? "").lowercased().contains("general") }) ?? rows.first else {
                // Valid key, but the account has no Token Plan buckets.
                return .simple(.minimax, .unavailable, "Not available for this account")
            }

            var snap = ProviderSnapshot(providerID: .minimax, status: .available, updatedAt: Date())
            if let intervalPct = row.current_interval_remaining_percent {
                snap.primary = .percentage(Double(intervalPct))
            }
            // The headline percentage is the 5h bucket, so that row only names the
            // window and its reset; bare percentages left the two buckets
            // indistinguishable in the dropdown.
            var secondary: [UsageValue] = []
            if let end = row.end_time {
                let reset = Date(timeIntervalSince1970: Double(end) / 1000)
                snap.resetAt = reset
                secondary.append(.text("5h window · resets " + UsageFormatter.dateShort(reset)))
            } else {
                secondary.append(.text("5h window"))
            }
            if let weeklyPct = row.current_weekly_remaining_percent {
                secondary.append(.text("Weekly  \(Int(weeklyPct))% remaining"))
            }
            snap.secondary = secondary
            return snap
        } catch is DecodingError {
            return .simple(.minimax, .unavailable, "Schema mismatch (check key/host)")
        } catch {
            return .simple(.minimax, .unavailable, "Network error: \(error.localizedDescription)")
        }
    }

    private struct RemainsEnvelope: Decodable {
        let base_resp: BaseResp?
        let model_remains: [ModelRemains]?
    }
    private struct BaseResp: Decodable {
        let status_code: Int?
        let status_msg: String?
    }
    private struct ModelRemains: Decodable {
        let model_name: String?
        let start_time: Int64?
        let end_time: Int64?
        let current_interval_remaining_percent: Int64?
        let weekly_start_time: Int64?
        let weekly_end_time: Int64?
        let current_weekly_remaining_percent: Int64?
    }
}
