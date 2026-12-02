import AppKit
import DiskPulseCore
import SwiftUI

/// Everything about the focused item: what it is, what deleting it means, and why it's locked.
struct ItemInspector: View {
    let model: ScanViewModel

    var body: some View {
        if let item = model.focusedItem {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header(item)
                    if let reason = item.lockReason {
                        LockCard(reason: reason)
                    }
                    InspectorSection(title: "What it is", text: item.whatItIs)
                    InspectorSection(title: "If you delete it", text: item.ifDeleted)
                    InspectorSection(title: "Risk: \(item.risk.title)", text: item.risk.summary)
                    details(item)
                    if item.isSelectable {
                        Toggle(
                            "Select for deletion",
                            isOn: Binding(get: { model.isSelected(item) }, set: { _ in model.toggle(item) })
                        )
                        .toggleStyle(.switch)
                    }
                }
                .padding(20)
            }
        } else {
            ContentUnavailableView(
                "No Item Selected",
                systemImage: "sidebar.trailing",
                description: Text("Click an item to see what it is and whether it's safe to delete.")
            )
        }
    }

    private func header(_ item: ScanItem) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            IconTile(symbol: item.kind.symbol + ".fill", tint: item.kind.tint, size: 44)
            Text(item.name)
                .font(.title2.weight(.semibold))
                .textSelection(.enabled)
            HStack {
                RiskTag(risk: item.risk)
                Spacer()
                Text(ByteFormat.string(item.size))
                    .font(.title3.monospacedDigit().weight(.medium))
            }
        }
    }

    private func details(_ item: ScanItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Details")
                .font(.headline)
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
                DetailRow(label: "Type", value: item.kind.title)
                DetailRow(label: "Belongs to", value: item.owner)
                if let date = item.lastModified {
                    DetailRow(label: "Last changed", value: date.formatted(date: .abbreviated, time: .shortened))
                }
                DetailRow(label: "Location", value: item.url.path)
            }
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
                .secondaryButtonStyle()
                .controlSize(.small)
        }
    }
}

/// Explains a lock and, when an app is the cause, offers to quit it.
private struct LockCard: View {
    let reason: LockReason

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(reason.title, systemImage: "lock.fill")
                .font(.headline)
            Text(reason.explanation)
                .fixedSize(horizontal: false, vertical: true)
            if let resolution = reason.resolution {
                Text(resolution)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if case let .appOpen(app) = reason {
                Button("Quit \(app.name)") { RunningApps.quit(app) }
                    .secondaryButtonStyle()
                    .help("Asks \(app.name) to quit, like choosing Quit in its menu. It may ask you to save first.")
            }
        }
        .font(.callout)
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.1), in: .rect(cornerRadius: 12))
    }
}

private struct InspectorSection: View {
    let title: String
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.headline)
            Text(text)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct DetailRow: View {
    let label: String
    let value: String

    var body: some View {
        GridRow(alignment: .firstTextBaseline) {
            Text(label)
                .foregroundStyle(.secondary)
            Text(value)
                .textSelection(.enabled)
                .lineLimit(3)
                .truncationMode(.middle)
        }
        .font(.callout)
    }
}
