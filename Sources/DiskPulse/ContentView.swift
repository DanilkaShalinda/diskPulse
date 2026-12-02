import AppKit
import DiskPulseCore
import SwiftUI

struct ContentView: View {
    @Bindable var model: ScanViewModel
    @State private var showReview = false

    var body: some View {
        NavigationSplitView {
            Sidebar(model: model)
                .navigationSplitViewColumnWidth(min: 190, ideal: 210)
        } detail: {
            VStack(spacing: 0) {
                DiskUsageHeader(model: model)
                if !model.unreadable.isEmpty {
                    FullDiskAccessBanner(count: model.unreadable.count)
                }
                Divider()
                content
                if !model.items.isEmpty {
                    Divider()
                    SelectionBar(model: model, showReview: $showReview)
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    Task { await model.scan() }
                } label: {
                    Label(model.items.isEmpty ? "Scan" : "Scan again", systemImage: "magnifyingglass")
                }
                .disabled(model.isBusy)
                .help("Measure what's using space. Scanning only reads; it doesn't change anything.")
            }
        }
        #if DEBUG
            .task { await runDemoIfRequested() }
        #endif
        .sheet(isPresented: $showReview) {
            ReviewSheet(model: model)
        }
        .sheet(isPresented: reportShown) {
            if case let .finished(report) = model.phase {
                ReportSheet(report: report) { model.dismissReport() }
            }
        }
    }

    #if DEBUG
        /// Screenshot setup: `-demo` scans sample data and selects three items; `-demo-review` also opens the review.
        private func runDemoIfRequested() async {
            guard DemoScanner.isRequested else { return }
            await model.scan()
            for item in model.items
            where ["JetBrains", "Xcode DerivedData", "iPhone backup (2025)"].contains(item.name) {
                model.toggle(item)
            }
            let arguments = ProcessInfo.processInfo.arguments
            showReview = arguments.contains("-demo-review")
            if let index = arguments.firstIndex(of: "-demo-snapshot"), index + 1 < arguments.count {
                try? await Task.sleep(for: .seconds(2))
                DemoSnapshot.save(to: URL(filePath: arguments[index + 1]), sheet: showReview)
                exit(0)  // A sheet can block a normal quit; this is a debug-only screenshot run.
            }
        }
    #endif

    private var reportShown: Binding<Bool> {
        Binding(
            get: {
                if case .finished = model.phase { return true }
                return false
            },
            set: { shown in
                if !shown { model.dismissReport() }
            }
        )
    }

    @ViewBuilder private var content: some View {
        switch model.phase {
        case .idle:
            ContentUnavailableView {
                Label("See what's using your disk", systemImage: "internaldrive")
            } description: {
                Text(
                    "DiskPulse measures caches, logs, developer files and more, and tells you what each one is "
                        + "and how risky it is to delete. Scanning doesn't change anything. "
                        + "Nothing is deleted unless you choose it and confirm."
                )
            } actions: {
                Button("Scan") { Task { await model.scan() } }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
            }
        case let .scanning(progress):
            VStack(spacing: 12) {
                ProgressView(value: progress)
                    .frame(maxWidth: 320)
                Text("Measuring folders…")
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .ready, .cleaning, .finished:
            if model.visibleItems.isEmpty {
                ContentUnavailableView(
                    "Nothing to show",
                    systemImage: "line.3.horizontal.decrease.circle",
                    description: Text("No items match the current filters.")
                )
            } else {
                List(model.visibleItems) { item in
                    ItemRow(item: item, model: model)
                }
                .listStyle(.inset)
            }
        }
    }
}

private struct Sidebar: View {
    @Bindable var model: ScanViewModel

    var body: some View {
        List(selection: $model.kindFilter) {
            Section("Categories") {
                SidebarRow(title: "Everything", symbol: "square.grid.2x2", size: model.totalFound)
                    .tag(ItemKind?.none)
                ForEach(model.kindTotals, id: \.kind) { entry in
                    SidebarRow(title: entry.kind.title, symbol: entry.kind.symbol, size: entry.size)
                        .tag(ItemKind?.some(entry.kind))
                }
            }
            Section("Risk levels") {
                ForEach(RiskLevel.allCases, id: \.self) { risk in
                    Toggle(isOn: riskBinding(risk)) {
                        HStack {
                            RiskTag(risk: risk)
                            Spacer()
                            Text(ByteFormat.string(model.total(for: risk)))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    .toggleStyle(.checkbox)
                }
            }
        }
        .listStyle(.sidebar)
    }

    private func riskBinding(_ risk: RiskLevel) -> Binding<Bool> {
        Binding(
            get: { model.visibleRisks.contains(risk) },
            set: { shown in
                if shown {
                    model.visibleRisks.insert(risk)
                } else {
                    model.visibleRisks.remove(risk)
                }
            }
        )
    }
}

private struct SidebarRow: View {
    let title: String
    let symbol: String
    let size: Int64

    var body: some View {
        HStack {
            Label(title, systemImage: symbol)
            Spacer()
            if size > 0 {
                Text(ByteFormat.string(size))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct DiskUsageHeader: View {
    let model: ScanViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let volume = model.volume {
                HStack(alignment: .firstTextBaseline) {
                    Text("\(ByteFormat.string(volume.available)) free")
                        .font(.title2.weight(.semibold))
                    Text("of \(ByteFormat.string(volume.total))")
                        .foregroundStyle(.secondary)
                    Spacer()
                    if model.totalFound > 0 {
                        Text("DiskPulse found \(ByteFormat.string(model.totalFound)) it can explain")
                            .foregroundStyle(.secondary)
                    }
                }
                ProgressView(value: volume.usedFraction)
                    .tint(volume.usedFraction > 0.9 ? .orange : .accentColor)
                    .accessibilityLabel("Disk \(Int(volume.usedFraction * 100)) percent full")
            }
        }
        .padding(16)
    }
}

private struct FullDiskAccessBanner: View {
    let count: Int

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "lock.shield")
                .foregroundStyle(.orange)
            Text(
                "\(count) \(count == 1 ? "folder" : "folders") couldn't be read. "
                    + "Give DiskPulse Full Disk Access to include them."
            )
            Spacer()
            Button("Open Privacy Settings") {
                if let url = SystemLinks.fullDiskAccess { NSWorkspace.shared.open(url) }
            }
        }
        .font(.callout)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.orange.opacity(0.08))
    }
}

private struct SelectionBar: View {
    let model: ScanViewModel
    @Binding var showReview: Bool

    var body: some View {
        HStack {
            if model.selection.isEmpty {
                Text("Tick the items you want to delete. Nothing is selected for you.")
                    .foregroundStyle(.secondary)
            } else {
                Text(
                    "\(model.selection.count) selected · \(ByteFormat.string(model.selectedSize))"
                )
                .font(.headline)
                Button("Clear") { model.clearSelection() }
                    .buttonStyle(.link)
            }
            Spacer()
            if model.phase == .cleaning {
                ProgressView().controlSize(.small)
            }
            Button("Review and Delete…") { showReview = true }
                .buttonStyle(.borderedProminent)
                .disabled(model.selection.isEmpty || model.isBusy)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }
}
