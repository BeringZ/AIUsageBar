import Foundation

/// All providers convert their platform-specific data into a ProviderSnapshot.
/// Providers never touch SwiftUI views; views never touch networking.
protocol UsageProvider {
    var id: ProviderID { get }
    func isConfigured() -> Bool
    func refresh() async -> ProviderSnapshot
}
