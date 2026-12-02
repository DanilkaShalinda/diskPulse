import DiskPulseCore
import SwiftUI

/// One found item: a checkbox (or a lock), what it is, its risk level and size.
struct ItemRow: View {
    let item: ScanItem
    let model: ScanViewModel
    /// Shows the item in the inspector, for example to explain a lock.
    let showDetails: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            selectionControl
                .frame(width: 20)

            IconTile(symbol: item.kind.symbol + ".fill", tint: item.isSelectable ? item.kind.tint : .gray)

            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                if case let .appOpen(app) = item.lockReason {
                    Label("\(app.name) is open", systemImage: "lock.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .lineLimit(1)
                } else {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 12)

            RiskTag(risk: item.risk)
            Text(ByteFormat.string(item.size))
                .font(.body.monospacedDigit())
                .frame(minWidth: 76, alignment: .trailing)
        }
        .padding(.vertical, 5)
        .opacity(item.isSelectable ? 1 : 0.75)
        .contextMenu {
            if item.isSelectable {
                Button(model.isSelected(item) ? "Deselect" : "Select for Deletion") { model.toggle(item) }
            }
            Button("Show Details") { showDetails() }
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
        }
    }

    @ViewBuilder private var selectionControl: some View {
        if let reason = item.lockReason {
            Button(action: showDetails) {
                Image(systemName: "lock.fill")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Locked: \(reason.title). Click to see why.")
            .accessibilityLabel("Locked: \(reason.title). Show why.")
        } else {
            Toggle(isOn: Binding(get: { model.isSelected(item) }, set: { _ in model.toggle(item) })) {
                EmptyView()
            }
            .toggleStyle(.checkbox)
            .labelsHidden()
            .help("Select to delete")
            .accessibilityLabel("Select \(item.name)")
        }
    }

    private var subtitle: String {
        var parts = [item.owner]
        if let date = item.lastModified {
            parts.append("changed \(date.formatted(.relative(presentation: .named)))")
        }
        return parts.joined(separator: " · ")
    }
}
