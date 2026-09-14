import Foundation

/// DeepSeek balance via official API.
/// GET https://api.deepseek.com/user/balance  (Authorization: Bearer <key>)
struct DeepSeekProvider: UsageProvider {
    let id: ProviderID = .deepseek
    static let keychainAccount = "deepseek_api_key"
    private let baseURL = URL(string: "https://api.deepseek.com")!

    func isConfigured() -> Bool {
        KeychainService.readString(account: Self.keychainAccount) != nil
    }

    func refresh() async -> ProviderSnapshot {
        guard let key = KeychainService.readString(account: Self.keychainAccount), !key.isEmpty else {
            return .simple(.deepseek, .notConfigured, "No API key")
        }

        var request = URLRequest(url: baseURL.appendingPathComponent("user/balance"))
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 15

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                return .simple(.deepseek, .unavailable, "Bad response")
            }
            if http.statusCode == 401 {
                return .simple(.deepseek, .unavailable, "Authentication failed")
            }
            guard http.statusCode == 200 else {
                return .simple(.deepseek, .unavailable, "HTTP \(http.statusCode)")
            }

            let decoded = try JSONDecoder().decode(BalanceResponse.self, from: data)
            guard let info = decoded.balance_infos?.first else {
                return .simple(.deepseek, .unavailable, "No balance info")
            }
            let currency = info.currency ?? "CNY"
            var snap = ProviderSnapshot(providerID: .deepseek, status: .available, updatedAt: Date())
            snap.primary = .money(amount: Double(info.total_balance ?? "0") ?? 0, currency: currency)
            var secondary: [UsageValue] = []
            if let topup = info.topped_up_balance, let v = Double(topup), v > 0 {
                secondary.append(.money(amount: v, currency: currency))
            }
            if let granted = info.granted_balance, let v = Double(granted), v > 0 {
                secondary.append(.money(amount: v, currency: currency))
            }
            if !(decoded.is_available ?? true) {
                secondary.append(.text("Balance insufficient"))
            }
            snap.secondary = secondary
            snap.message = nil
            return snap
        } catch {
            return .simple(.deepseek, .unavailable, "Network error: \(error.localizedDescription)")
        }
    }

    private struct BalanceResponse: Decodable {
        let is_available: Bool?
        let balance_infos: [BalanceInfo]?
    }
    private struct BalanceInfo: Decodable {
        let currency: String?
        let total_balance: String?
        let granted_balance: String?
        let topped_up_balance: String?
    }
}
