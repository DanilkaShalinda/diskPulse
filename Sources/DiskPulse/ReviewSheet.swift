import DiskPulseCore
import SwiftUI

/// The confirmation step. It lists exactly what will be moved to the Trash, and Risky items need an
/// extra tick. This is the only place in the app where deletion can start.
struct ReviewSheet: View {
    let model: ScanViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var acknowledgedRisky = false

    var body: some View {
        let items = model.selectedItems.sorted { ($0.risk, $1.size) > ($1.risk, $0.size) }
        let hasRisky = items.contains { $0.risk == .risky }

        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                IconTile(symbol: "trash.fill", tint: .red, size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Move \(items.count) \(items.count == 1 ? "item" : "items") to the Trash?")
                        .font(.title2.weight(.semibold))
                    Text("\(ByteFormat.string(model.selectedSize)) in total. Every item is recorded in History.")
                        .foregroundStyle(.secondary)
                }
            }

            VStack(spacing: 0) {
                ForEach(items) { item in
                    HStack(spacing: 12) {
                        IconTile(symbol: item.kind.symbol + ".fill", tint: item.kind.tint, size: 24)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name).font(.body.weight(.medium))
                            Text(item.ifDeleted)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer()
                        RiskTag(risk: item.risk)
                        Text(ByteFormat.string(item.size))
                            .font(.body.monospacedDigit())
                            .frame(minWidth: 70, alignment: .trailing)
                    }
                    .padding(.vertical, 8)
                    if item.id != items.last?.id { Divider() }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 4)
            .background(.background.secondary, in: .rect(cornerRadius: 12))

            Label(
                "Items go to the Trash, so you can put them back until you empty it. "
                    + "The space is freed when you empty the Trash.",
                systemImage: "arrow.uturn.backward.circle"
            )
            .font(.callout)
            .foregroundStyle(.secondary)

            if hasRisky {
                Toggle(isOn: $acknowledgedRisky) {
                    Text("I checked the **Risky** items and want to delete them.")
                }
                .toggleStyle(.checkbox)
            }

            if let problem = blockingProblem {
                Label(problem, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            }

            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .secondaryButtonStyle()
                Button("Move to Trash", role: .destructive) {
                    guard let request else { return }
                    dismiss()
                    Task { await model.clean(request) }
                }
                .prominentButtonStyle()
                .tint(.red)
                .disabled(request == nil)
            }
            .controlSize(.large)
        }
        .padding(24)
        .frame(width: 620)
    }

    private var result: Result<DeletionRequest, DeletionRequest.Problem> {
        Result { () throws(DeletionRequest.Problem) in try model.makeRequest(acknowledgedRisky: acknowledgedRisky) }
    }

    /// `nil` while the selection can't be deleted as it is, for example before Risky items are confirmed.
    private var request: DeletionRequest? {
        try? result.get()
    }

    /// Why the selection can't be deleted, except for the Risky checkbox, which explains itself.
    private var blockingProblem: String? {
        guard case let .failure(problem) = result else { return nil }
        return problem.message
    }
}

/// Shown after cleaning: what was moved and what failed. Everything is also saved to History.
struct ReportSheet: View {
    let report: CleanupReport
    let onDone: () -> Void
    let showHistory: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                IconTile(
                    symbol: report.failed.isEmpty ? "checkmark" : "exclamationmark",
                    tint: report.failed.isEmpty ? .green : .orange,
                    size: 44
                )
                VStack(alignment: .leading, spacing: 2) {
                    Text("Moved \(ByteFormat.string(report.movedSize)) to the Trash")
                        .font(.title2.weight(.semibold))
                    Text("Empty the Trash to free the space. Until then you can put any item back.")
                        .foregroundStyle(.secondary)
                }
            }

            if !report.failed.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("\(report.failed.count) couldn't be moved")
                        .font(.headline)
                    ForEach(report.failed, id: \.item.id) { failure in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(failure.item.name).font(.body.weight(.medium))
                            Text(failure.reason).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .card()
            }

            HStack {
                Button("Open Trash") { NSWorkspace.shared.open(SystemLinks.trash) }
                    .secondaryButtonStyle()
                Button("View History", action: showHistory)
                    .secondaryButtonStyle()
                Spacer()
                Button("Done", action: onDone)
                    .prominentButtonStyle()
                    .keyboardShortcut(.defaultAction)
            }
            .controlSize(.large)
        }
        .padding(24)
        .frame(width: 520)
    }
}

extension DeletionRequest.Problem {
    /// What to tell the user when the selection can't be deleted as it is. `nil` for the Risky
    /// confirmation, which has its own checkbox.
    var message: String? {
        switch self {
        case .riskyNotAcknowledged:
            nil
        case .nothingSelected:
            "Nothing is selected."
        case let .notSelectable(url):
            "\(url.lastPathComponent) can't be deleted. Remove it from the selection."
        case let .unsafePath(url, .missing):
            "\(url.lastPathComponent) no longer exists. Scan again."
        case let .unsafePath(url, _):
            "DiskPulse doesn't delete \(url.lastPathComponent) because of where it is. Remove it from the selection."
        }
    }
}
