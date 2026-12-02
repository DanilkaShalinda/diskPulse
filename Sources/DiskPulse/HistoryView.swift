import AppKit
import DiskPulseCore
import SwiftUI
import UniformTypeIdentifiers

/// Every cleanup the user confirmed, with what was moved, where it went, and what failed.
struct HistoryView: View {
    let model: ScanViewModel
    @State private var confirmClear = false
    @State private var exportError: String?

    var body: some View {
        Group {
            if model.history.isEmpty {
                ContentUnavailableView(
                    "No Cleanups Yet",
                    systemImage: "clock",
                    description: Text("Everything you move to the Trash with DiskPulse is recorded here.")
                )
            } else {
                list
            }
        }
        .navigationTitle("History")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button("Report (Text)…") { export(.text) }
                    Button("Spreadsheet (CSV)…") { export(.csv) }
                } label: {
                    Label("Export", systemImage: "square.and.arrow.up")
                }
                .help("Save a report of every cleanup")
                .disabled(model.history.isEmpty)
            }
            ToolbarItem(placement: .primaryAction) {
                Button {
                    confirmClear = true
                } label: {
                    Label("Clear History", systemImage: "xmark.bin")
                }
                .help("Clear the history")
                .disabled(model.history.isEmpty)
            }
        }
        .confirmationDialog("Clear the cleanup history?", isPresented: $confirmClear) {
            Button("Clear History", role: .destructive) { Task { await model.clearHistory() } }
        } message: {
            Text("Only the log is cleared. Items already in the Trash stay there.")
        }
        .alert("Export failed", isPresented: Binding(get: { exportError != nil }, set: { _ in exportError = nil })) {
        } message: {
            Text(exportError ?? "")
        }
    }

    private var list: some View {
        List {
            Section {
                HistorySummary(history: model.history)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 12, trailing: 0))
                if let error = model.historyError {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
            }
            ForEach(model.history) { record in
                Section {
                    ForEach(record.entries, id: \.originalPath) { entry in
                        HistoryEntryRow(entry: entry)
                    }
                } header: {
                    HStack {
                        Text(record.date.formatted(date: .complete, time: .shortened))
                        Spacer()
                        Text(summary(record))
                            .monospacedDigit()
                    }
                }
            }
        }
        .listStyle(.inset)
        .scrollContentBackground(.hidden)
    }

    private func summary(_ record: CleanupRecord) -> String {
        var text = "\(record.movedCount) moved · \(ByteFormat.string(record.movedSize))"
        if record.failedCount > 0 { text += " · \(record.failedCount) failed" }
        return text
    }

    private enum ExportFormat {
        case text, csv
    }

    private func export(_ format: ExportFormat) {
        let panel = NSSavePanel()
        let stamp = Date.now.formatted(.iso8601.year().month().day())
        switch format {
        case .text:
            panel.allowedContentTypes = [.plainText]
            panel.nameFieldStringValue = "DiskPulse report \(stamp).txt"
        case .csv:
            panel.allowedContentTypes = [.commaSeparatedText]
            panel.nameFieldStringValue = "DiskPulse report \(stamp).csv"
        }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let content = format == .text ? HistoryReport.text(model.history) : HistoryReport.csv(model.history)
        do {
            try content.write(to: url, atomically: true, encoding: .utf8)
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } catch {
            exportError = error.localizedDescription
        }
    }
}

private struct HistorySummary: View {
    let history: [CleanupRecord]

    var body: some View {
        let moved = history.reduce(Int64(0)) { $0 + $1.movedSize }
        let items = history.reduce(0) { $0 + $1.movedCount }
        HStack(spacing: 28) {
            Stat(value: ByteFormat.string(moved), label: "moved to the Trash")
            Stat(value: "\(items)", label: items == 1 ? "item" : "items")
            Stat(value: "\(history.count)", label: history.count == 1 ? "cleanup" : "cleanups")
            Spacer()
        }
        .card()
    }
}

private struct Stat: View {
    let value: String
    let label: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.system(size: 26, weight: .semibold, design: .rounded))
                .monospacedDigit()
            Text(label)
                .foregroundStyle(.secondary)
        }
    }
}

private struct HistoryEntryRow: View {
    let entry: CleanupRecord.Entry

    var body: some View {
        HStack(spacing: 12) {
            IconTile(
                symbol: entry.wasMoved ? "trash.fill" : "xmark",
                tint: entry.wasMoved ? entry.kind.tint : .orange,
                size: 24
            )
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name)
                    .font(.body.weight(.medium))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
            }
            Spacer()
            RiskTag(risk: entry.risk)
            Text(ByteFormat.string(entry.size))
                .font(.body.monospacedDigit())
                .frame(minWidth: 70, alignment: .trailing)
        }
        .padding(.vertical, 3)
        .contextMenu {
            if let trashURL, FileManager.default.fileExists(atPath: trashURL.path) {
                Button("Show in Trash") { NSWorkspace.shared.activateFileViewerSelecting([trashURL]) }
            }
            Button("Copy Original Location") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(entry.originalPath, forType: .string)
            }
        }
    }

    private var trashURL: URL? {
        if case let .movedToTrash(path?) = entry.outcome { return URL(filePath: path) }
        return nil
    }

    private var detail: String {
        switch entry.outcome {
        case .movedToTrash: "Moved to the Trash from \(entry.originalPath)"
        case let .failed(reason): "Not moved: \(reason)"
        }
    }
}
