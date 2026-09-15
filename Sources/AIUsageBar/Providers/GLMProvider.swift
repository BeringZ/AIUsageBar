import Foundation

/// GLM (Zhipu) Coding Plan quota.
/// GET {site}/api/monitor/usage/quota/limit  (Authorization: <raw key>)
///
/// Wire facts (cross-checked against cc-switch, dsh-quota-panel and
/// glm-plan-usage2 real-world samples; the endpoint is not officially documented):
/// - CN (open.bigmodel.cn) and international (api.z.ai) share path + shape.
/// - Auth carries the RAW API key, no "Bearer" prefix (cc-switch production
///   behavior); the backend also accepts Bearer, so a 401 is retried once with it.
/// - Envelope: {code, msg, success, data:{level, limits[]}}.
/// - limits[].percentage is the USED percent (0-100) — converted to remaining
///   here to match this app's .percentage semantics.
/// - limits[].type: TOKENS_LIMIT (unit 3 = 5h window, 6 = weekly),
///   TIME_LIMIT (MCP tool-call counts: usage/currentValue/remaining),
///   CREDIT_LIMIT (credit-package plans, percentage like TOKENS).
/// - nextResetTime is epoch MILLISECONDS.
struct GLMProvider: UsageProvider {
    let id: ProviderID = .glm
    static let keychainAccount = "glm_api_key"

    var site: String {
        UserDefaults.standard.string(forKey: "glm_site") ?? "cn"
    }

    private var baseURL: URL {
        site == "intl" ? URL(string: "https://api.z.ai")! : URL(string: "https://open.bigmodel.cn")!
    }

    func isConfigured() -> Bool {
        KeychainService.readString(account: Self.keychainAccount) != nil
    }

    func refresh() async -> ProviderSnapshot {
        guard let key = KeychainService.readString(account: Self.keychainAccount), !key.isEmpty else {
            return .simple(.glm, .notConfigured, "No API key")
        }

        let body: Data
        do {
            body = try await fetchQuotaBody(key: key)
        } catch let error as FetchError {
            switch error {
            case .authFailed: return .simple(.glm, .unavailable, "Authentication failed")
            case .accessDenied: return .simple(.glm, .unavailable, "Authentication failed (or no Coding Plan)")
            case .http(let code): return .simple(.glm, .unavailable, "HTTP \(code)")
            case .badResponse: return .simple(.glm, .unavailable, "Bad response")
            }
        } catch {
            return .simple(.glm, .unavailable, "Network error: \(error.localizedDescription)")
        }

        let envelope: QuotaEnvelope
        do {
            envelope = try JSONDecoder().decode(QuotaEnvelope.self, from: body)
        } catch is DecodingError {
            return .simple(.glm, .unavailable, "Schema mismatch (check key/site)")
        } catch {
            return .simple(.glm, .unavailable, "Bad response")
        }
        if envelope.success == false {
            return .simple(.glm, .unavailable, "API error: \(envelope.msg ?? "unknown")")
        }
        if let code = envelope.code, code != 200, envelope.success == nil {
            return .simple(.glm, .unavailable, "API error \(code)")
        }
        guard let quota = envelope.data, let limits = quota.limits, !limits.isEmpty else {
            return .simple(.glm, .unavailable, "No quota windows returned")
        }

        // Token/credit windows drive the menu bar; the MCP tool lane is a side row.
        var windows: [(label: String, remaining: Double, reset: Date?)] = []
        var toolLine: String?
        for limit in limits {
            switch (limit.type ?? "").uppercased() {
            case "TOKENS_LIMIT", "CREDIT_LIMIT":
                guard let used = Self.usedPercent(limit) else { continue }
                windows.append((Self.label(for: limit), 100 - used, Self.resetDate(limit)))
            case "TIME_LIMIT":
                if let total = limit.usage, total > 0, let used = limit.currentValue {
                    var line = "MCP Tools \(UsageFormatter.trim(used)) / \(UsageFormatter.trim(total)) used"
                    if let reset = Self.resetDate(limit) {
                        line += " · resets " + UsageFormatter.dateShort(reset)
                    }
                    toolLine = line
                }
            default:
                continue // unknown lanes are skipped, like cc-switch does
            }
        }
        // Menu bar shows the most constrained window's remaining %.
        let sorted = windows.sorted { $0.remaining < $1.remaining }
        guard let headline = sorted.first else {
            return .simple(.glm, .unavailable, "No quota windows returned")
        }

        var snap = ProviderSnapshot(providerID: .glm, status: .available, updatedAt: Date())
        snap.primary = .percentage(headline.remaining)
        // The headline row only names its window: repeating the percentage the big
        // line already shows would just be noise.
        var secondary: [UsageValue] = sorted.enumerated().map { index, window in
            let reset = window.reset.map { " · resets " + UsageFormatter.dateShort($0) } ?? ""
            if index == 0 {
                return .text("\(window.label) window\(reset)")
            }
            return .text("\(window.label)  \(Int(window.remaining.rounded()))% remaining\(reset)")
        }
        snap.resetAt = windows.compactMap(\.reset).min()
        if let toolLine {
            secondary.append(.text(toolLine))
        }
        if let level = quota.level, !level.isEmpty {
            secondary.append(.text(level.capitalized + " plan (GLM Coding Plan)"))
        }
        if let prepaid = await fetchPrepaidBalance(key: key) {
            secondary.append(.text(prepaid))
        }
        snap.secondary = secondary
        return snap
    }

    // MARK: - Networking

    private enum FetchError: Error {
        case authFailed
        case accessDenied
        case http(Int)
        case badResponse
    }

    private func fetchQuotaBody(key: String) async throws -> Data {
        let url = baseURL.appendingPathComponent("api/monitor/usage/quota/limit")
        do {
            return try await get(url: url, auth: key)
        } catch FetchError.authFailed {
            return try await get(url: url, auth: "Bearer \(key)")
        }
    }

    private func get(url: URL, auth: String) async throws -> Data {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(auth, forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 15
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw FetchError.badResponse }
        switch http.statusCode {
        case 200: return data
        case 401: throw FetchError.authFailed
        case 403: throw FetchError.accessDenied
        default: throw FetchError.http(http.statusCode)
        }
    }

    /// Pay-as-you-go balance, best effort only: the endpoint is not officially
    /// documented, so any failure here is silently skipped.
    private func fetchPrepaidBalance(key: String) async -> String? {
        let url = baseURL.appendingPathComponent("api/paas/v4/users/me/balance")
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 15
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse, http.statusCode == 200,
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        else { return nil }
        // Some deployments wrap the balance in "data", others return it top-level.
        let container = (object["data"] as? [String: Any]) ?? object
        guard let total = Self.number(container, keys: "totalBalance", "total_balance") else { return nil }
        let symbol = UsageFormatter.currencySymbol(site == "intl" ? "USD" : "CNY")
        var line = "Prepaid \(symbol)\(UsageFormatter.trim(total))"
        if let voucher = Self.number(container, keys: "voucherBalance", "voucher_balance"), voucher > 0 {
            line += " (granted \(symbol)\(UsageFormatter.trim(voucher))"
            if let cash = Self.number(container, keys: "cashBalance", "cash_balance"), cash > 0 {
                line += ", cash \(symbol)\(UsageFormatter.trim(cash))"
            }
            line += ")"
        }
        return line
    }

    // MARK: - Mapping helpers

    private static func usedPercent(_ limit: QuotaLimit) -> Double? {
        if let p = limit.percentage { return min(max(p, 0), 100) }
        // Lanes without percentage: derive from the count triplet.
        if let total = limit.usage, total > 0, let current = limit.currentValue {
            return min(max(current / total * 100, 0), 100)
        }
        return nil
    }

    private static func label(for limit: QuotaLimit) -> String {
        if (limit.type ?? "").uppercased() == "CREDIT_LIMIT" { return "Credits" }
        switch limit.unit {
        case 3: return "5h"
        case 6: return "Weekly"
        default: return "Window"
        }
    }

    private static func resetDate(_ limit: QuotaLimit) -> Date? {
        limit.nextResetTime.map { Date(timeIntervalSince1970: Double($0) / 1000) }
    }

    private static func number(_ container: [String: Any], keys: String...) -> Double? {
        for key in keys {
            if let value = container[key] {
                if let n = value as? NSNumber { return n.doubleValue }
                if let s = value as? String, let n = Double(s) { return n }
            }
        }
        return nil
    }

    // MARK: - Wire types

    private struct QuotaEnvelope: Decodable {
        let code: Int?
        let msg: String?
        let success: Bool?
        let data: QuotaData?
    }
    private struct QuotaData: Decodable {
        let level: String?
        let limits: [QuotaLimit]?
    }
    private struct QuotaLimit: Decodable {
        let type: String?
        let unit: Int?
        let number: Int?
        let percentage: Double?
        let remaining: Double?
        let usage: Double?
        let currentValue: Double?
        let nextResetTime: Int64? // epoch milliseconds
    }
}
