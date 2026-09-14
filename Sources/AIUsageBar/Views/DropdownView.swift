import SwiftUI
import AppKit

/// Dropdown panel shown when clicking the menu bar item.
struct DropdownView: View {
    @ObservedObject var store: UsageStore

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("AI Usage")
                .font(.headline)

            ForEach(store.enabledIDs) { id in
                ProviderRow(snapshot: store.snapshots[id] ?? ProviderSnapshot.simple(id, .loading))
            }

            Divider()

            Button {
                Task { await store.refreshAll(manual: true) }
            } label: {
                Label("Refresh Now", systemImage: "arrow.clockwise")
            }
            .buttonStyle(.plain)

            SettingsLink {
                Label("Settings", systemImage: "gearshape")
            }
            .buttonStyle(.plain)

            Button {
                NSApplication.shared.terminate(nil)
            } label: {
                Label("Quit", systemImage: "power")
            }
            .buttonStyle(.plain)

            if let last = store.lastRefreshAllAt {
                Text("Refreshed " + UsageFormatter.relative(last))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .frame(width: 280, alignment: .leading)
    }
}

struct ProviderRow: View {
    let snapshot: ProviderSnapshot

    var statusColor: Color {
        switch snapshot.status {
        case .available: return snapshot.isStale ? .orange : .green
        case .loading: return .gray
        case .notConfigured: return .gray
        case .unavailable: return .red
        case .unsupported: return .gray
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Circle().fill(statusColor).frame(width: 7, height: 7)
                Text(snapshot.providerID.displayName).font(.system(size: 13, weight: .semibold))
                Spacer()
                Text(snapshot.isStale ? "Offline" : snapshot.status.label)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            if snapshot.status == .available, let primary = snapshot.primary {
                Text(UsageFormatter.detail(primary))
                    .font(.system(size: 15, weight: .medium))
            } else if let message = snapshot.message {
                Text(message)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            ForEach(Array(snapshot.secondary.enumerated()), id: \.offset) { _, value in
                Text(UsageFormatter.detail(value))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Text("Updated " + UsageFormatter.relative(snapshot.updatedAt))
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
    }
}
