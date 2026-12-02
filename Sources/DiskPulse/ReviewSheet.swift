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

        VStack(alignment: .leading, spacing: 14) {
            Text("Move \(items.count) \(items.count == 1 ? "item" : "items") to the Trash?")
                .font(.title2.weight(.semibold))
            Text(
                "Total: \(ByteFormat.string(model.selectedSize)). You can put items back from the Trash "
                    + "until you empty it. The space is freed when you empty the Trash."
            )
            .foregroundStyle(.secondary)

            List(items) { item in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.name).font(.body.weight(.medium))
                        Text(item.ifDeleted)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    RiskTag(risk: item.risk)
                    Text(ByteFormat.string(item.size))
                        .font(.body.monospacedDigit())
                        .frame(minWidth: 70, alignment: .trailing)
                }
            }
            .listStyle(.bordered)
            .frame(height: min(CGFloat(items.count) * 54 + 12, 320))

            if hasRisky {
                Toggle(isOn: $acknowledgedRisky) {
                    Text("I checked the **Risky** items and want to delete them.")
                }
                .toggleStyle(.checkbox)
            }

            if let problem = blockingProblem {
                Label(problem, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            }

            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Move to Trash", role: .destructive) {
                    guard let request else { return }
                    dismiss()
                    Task { await model.clean(request) }
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .disabled(request == nil)
            }
        }
        .padding(20)
        .frame(width: 600)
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

/// Shown after cleaning: what was moved and what failed.
struct ReportSheet: View {
    let report: CleanupReport
    let onDone: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(
                "Moved \(ByteFormat.string(report.movedSize)) to the Trash",
                systemImage: "trash"
            )
            .font(.title2.weight(.semibold))
            Text("Empty the Trash in Finder to free the space. Until then you can put any item back.")
                .foregroundStyle(.secondary)

            if !report.failed.isEmpty {
                Text("\(report.failed.count) couldn't be moved:")
                    .font(.headline)
                List(report.failed, id: \.item.id) { failure in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(failure.item.name).font(.body.weight(.medium))
                        Text(failure.reason).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .listStyle(.bordered)
                .frame(minHeight: 120)
            }

            HStack {
                Button("Open Trash") { NSWorkspace.shared.open(SystemLinks.trash) }
                Spacer()
                Button("Done", action: onDone)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 480)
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
