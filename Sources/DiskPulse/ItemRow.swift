import AppKit
import DiskPulseCore
import SwiftUI

/// One found item: a checkbox, what it is, its risk level and size. Click the row to see details.
struct ItemRow: View {
    let item: ScanItem
    let model: ScanViewModel
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Toggle(isOn: selectionBinding) { EmptyView() }
                    .toggleStyle(.checkbox)
                    .labelsHidden()
                    .disabled(!item.isSelectable)
                    .help(item.notSelectableReason ?? "Select to delete")
                    .accessibilityLabel("Select \(item.name)")

                Image(systemName: item.isSelectable ? item.kind.symbol : "lock.fill")
                    .foregroundStyle(.secondary)
                    .frame(width: 20)

                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name)
                        .font(.body.weight(.medium))
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                if let app = item.inUseBy {
                    Text("\(app) is open")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                RiskTag(risk: item.risk)
                Text(ByteFormat.string(item.size))
                    .font(.body.monospacedDigit())
                    .frame(minWidth: 80, alignment: .trailing)
                Image(systemName: "chevron.right")
                    .rotationEffect(.degrees(expanded ? 90 : 0))
                    .foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
            .onTapGesture { withAnimation(.snappy) { expanded.toggle() } }

            if expanded {
                details
                    .padding(.leading, 58)
                    .transition(.opacity)
            }
        }
        .padding(.vertical, 4)
    }

    private var subtitle: String {
        var parts = [item.kind.title, item.owner]
        if let date = item.lastModified {
            parts.append("changed \(date.formatted(.relative(presentation: .named)))")
        }
        return parts.joined(separator: " · ")
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 6) {
            DetailLine(title: "What it is", text: item.whatItIs)
            DetailLine(title: "If you delete it", text: item.ifDeleted)
            DetailLine(title: "Risk", text: item.risk.summary)
            if let reason = item.notSelectableReason, item.risk.allowsDeletion {
                DetailLine(title: "Can't select", text: reason)
            }
            HStack {
                Text(item.url.path)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Button("Show in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([item.url])
                }
                .buttonStyle(.link)
                .font(.caption)
            }
        }
    }

    private var selectionBinding: Binding<Bool> {
        Binding(get: { model.isSelected(item) }, set: { _ in model.toggle(item) })
    }
}

private struct DetailLine: View {
    let title: String
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(width: 100, alignment: .leading)
            Text(text)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
