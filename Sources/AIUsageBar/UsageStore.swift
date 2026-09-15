import Foundation
import SwiftUI

@MainActor
final class UsageStore: ObservableObject {
    // MARK: - Published state

    @Published var snapshots: [ProviderID: ProviderSnapshot] = [:]
    @Published var menuText: String = "AI Usage"
    @Published var lastRefreshAllAt: Date?

    @Published var rotationEnabled: Bool {
        didSet { UserDefaults.standard.set(rotationEnabled, forKey: "rotationEnabled"); rescheduleRotation() }
    }
    @Published var rotationInterval: Double {
        didSet { UserDefaults.standard.set(rotationInterval, forKey: "rotationInterval"); rescheduleRotation() }
    }
    @Published var refreshInterval: Double {
        didSet { UserDefaults.standard.set(refreshInterval, forKey: "refreshInterval"); rescheduleRefresh() }
    }
    @Published var demoMode: Bool {
        didSet {
            UserDefaults.standard.set(demoMode, forKey: "demoMode")
            Task { await refreshAll(manual: false) }
        }
    }
    @Published var compactMenuBar: Bool {
        didSet {
            UserDefaults.standard.set(compactMenuBar, forKey: "compactMenuBar")
            rotateNow()
        }
    }
    @Published var enabledOrder: [ProviderID] {
        didSet {
            if let data = try? JSONEncoder().encode(enabledOrder.map(\.rawValue)) {
                UserDefaults.standard.set(data, forKey: "enabledOrder")
            }
            rotateNow()
        }
    }

    // MARK: - Private

    private let providers: [ProviderID: UsageProvider]
    private var rotationTimer: Timer?
    private var refreshTimer: Timer?
    private var rotationIndex = 0
    private var inFlight: Set<ProviderID> = []

    // MARK: - Init

    init() {
        let defaults = UserDefaults.standard
        rotationEnabled = defaults.object(forKey: "rotationEnabled") as? Bool ?? true
        rotationInterval = defaults.object(forKey: "rotationInterval") as? Double ?? 4
        refreshInterval = defaults.object(forKey: "refreshInterval") as? Double ?? 300
        demoMode = defaults.object(forKey: "demoMode") as? Bool ?? false
        compactMenuBar = defaults.object(forKey: "compactMenuBar") as? Bool ?? true
        if let data = defaults.data(forKey: "enabledOrder"),
           let raw = try? JSONDecoder().decode([String].self, from: data) {
            let ids = raw.compactMap { ProviderID(rawValue: $0) }
            if ids.count == ProviderID.allCases.count {
                enabledOrder = ids
            } else {
                enabledOrder = ProviderID.allCases
            }
        } else {
            enabledOrder = ProviderID.allCases // MM, DS, GPT, GLM
        }

        providers = [
            .minimax: MiniMaxProvider(),
            .deepseek: DeepSeekProvider(),
            .chatgpt: ChatGPTProvider(),
            .glm: GLMProvider(),
        ]
        for id in ProviderID.allCases {
            snapshots[id] = ProviderSnapshot.simple(id, .loading)
        }

        rescheduleRotation()
        rescheduleRefresh()
        Task { await refreshAll(manual: false) }
    }

    // MARK: - Displayed providers

    var enabledIDs: [ProviderID] {
        enabledOrder
    }

    func moveUp(_ id: ProviderID) {
        guard let index = enabledOrder.firstIndex(of: id), index > 0 else { return }
        enabledOrder.swapAt(index, index - 1)
    }

    func moveDown(_ id: ProviderID) {
        guard let index = enabledOrder.firstIndex(of: id), index < enabledOrder.count - 1 else { return }
        enabledOrder.swapAt(index, index + 1)
    }

    // MARK: - Rotation (UI only; never hits the network)

    private func rescheduleRotation() {
        rotationTimer?.invalidate()
        rotationTimer = nil
        guard rotationEnabled else { return }
        rotationTimer = Timer.scheduledTimer(withTimeInterval: rotationInterval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.rotateNow() }
        }
    }

    func rotateNow() {
        let ids = enabledIDs
        guard !ids.isEmpty else {
            menuText = "AI Usage"
            return
        }
        rotationIndex = rotationIndex % ids.count
        let id = ids[rotationIndex]
        let snap = snapshots[id]
        var text = compactMenuBar ? id.compactShortName : id.shortName
        if snap?.status == .available, let primary = snap?.primary {
            text += " " + UsageFormatter.menuText(primary)
        } else if snap?.status == .unavailable {
            text += " !"
        } else {
            text += " –"
        }
        menuText = text
        rotationIndex = (rotationIndex + 1) % ids.count
    }

    // MARK: - Refresh (network)

    private func rescheduleRefresh() {
        refreshTimer?.invalidate()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: refreshInterval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in await self?.refreshAll(manual: false) }
        }
    }

    func refreshAll(manual: Bool) async {
        await withTaskGroup(of: Void.self) { group in
            for id in enabledIDs {
                group.addTask { [weak self] in
                    await self?.refresh(id, manual: manual)
                }
            }
        }
        lastRefreshAllAt = Date()
        rotateNow()
    }

    func refresh(_ id: ProviderID, manual: Bool = false) async {
        guard let provider = providers[id] else { return }
        guard !inFlight.contains(id) else { return }
        inFlight.insert(id)
        defer { inFlight.remove(id) }

        var snapshot: ProviderSnapshot
        if demoMode {
            snapshot = Self.demoSnapshot(for: id)
        } else if !provider.isConfigured() {
            snapshot = ProviderSnapshot.simple(id, .notConfigured, "Not configured")
        } else {
            snapshot = await provider.refresh()
        }

        var existing = snapshots[id]
        switch snapshot.status {
        case .available:
            snapshots[id] = snapshot
        case .loading, .notConfigured, .unsupported:
            // structural states replace old data
            if existing?.status == .available && !manual {
                break // keep last known value
            }
            snapshots[id] = snapshot
        case .unavailable:
            // keep last successful value, flag stale
            if existing?.status == .available {
                existing?.isStale = true
                existing?.message = snapshot.message ?? "Unable to refresh"
                snapshots[id] = existing
            } else {
                snapshots[id] = snapshot
            }
        }
        rotateNow()
    }

    // MARK: - Demo data (Task 3 mock verification)

    static func demoSnapshot(for id: ProviderID) -> ProviderSnapshot {
        var snap = ProviderSnapshot(providerID: id, status: .available, updatedAt: Date())
        switch id {
        case .minimax:
            snap.primary = .percentage(63)
            snap.secondary = [.text("5h window · resets 09-15 15:00"), .text("Weekly  74% remaining")]
        case .deepseek:
            snap.primary = .money(amount: 18.42, currency: "CNY")
            snap.secondary = [.text("Topped up ¥15.00"), .text("Granted ¥3.42")]
        case .chatgpt:
            snap.primary = .percentage(81)
            snap.secondary = [.text("5h window · resets 09-15 19:29"), .text("Plus plan (Codex quota)")]
        case .glm:
            snap.primary = .percentage(74)
            snap.secondary = [
                .text("5h window · resets 09-15 19:29"),
                .text("Weekly  81% remaining"),
                .text("Lite plan (GLM Coding Plan)"),
            ]
        }
        return snap
    }
}
