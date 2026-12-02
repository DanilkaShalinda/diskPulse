import AppKit
import DiskPulseCore
import SwiftUI

struct ContentView: View {
    @Bindable var model: ScanViewModel
    @State private var showReview = false
    @State private var showInspector = false

    var body: some View {
        NavigationSplitView {
            Sidebar(model: model)
                .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 280)
        } detail: {
            if model.sidebar == .history {
                HistoryView(model: model)
            } else {
                // The inspector belongs to this screen only. Swapping screens with a collapsing inspector
                // attached to both crashes AppKit's split view.
                ItemsScreen(model: model, showReview: $showReview, showInspector: $showInspector)
                    .inspector(isPresented: $showInspector) {
                        ItemInspector(model: model)
                            .inspectorColumnWidth(min: 280, ideal: 320, max: 400)
                    }
            }
        }
        .searchable(text: $model.searchText, placement: .toolbar, prompt: "Search items or apps")
        .toolbar { toolbar }
        .sheet(isPresented: $showReview) {
            ReviewSheet(model: model)
        }
        .sheet(item: reportBinding) { report in
            ReportSheet(report: report.value) {
                model.dismissReport()
            } showHistory: {
                model.dismissReport()
                model.sidebar = .history
            }
        }
        .onChange(of: model.phase) { old, new in
            // Open the details panel once the first results are in.
            if old != .ready, new == .ready, !model.items.isEmpty { showInspector = true }
        }
        .task { await model.loadHistory() }
        .task {
            for await _ in RunningApps.changes() {
                model.refreshUsage()
            }
        }
        #if DEBUG
            .task { await runDemoIfRequested() }
        #endif
    }

    private var reportBinding: Binding<Identified<CleanupReport>?> {
        Binding(
            get: { model.lastReport.map(Identified.init) },
            set: { if $0 == nil { model.dismissReport() } }
        )
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Button {
                Task { await model.scan() }
            } label: {
                Label(model.items.isEmpty ? "Scan" : "Scan Again", systemImage: "arrow.clockwise")
            }
            .disabled(model.isBusy)
            .help("Measure what's using space. Scanning only reads; it doesn't change anything.")
        }
        if model.sidebar != .history {
            itemToolbar
        }
    }

    @ToolbarContentBuilder private var itemToolbar: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Menu {
                Picker("Sort by", selection: $model.sortOrder) {
                    ForEach(SortOrder.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.inline)
            } label: {
                Label("Sort", systemImage: "arrow.up.arrow.down")
            }
            .help("Sort items")
            .disabled(model.items.isEmpty)
        }
        ToolbarItem(placement: .primaryAction) {
            Button {
                showInspector.toggle()
            } label: {
                Label("Details", systemImage: "sidebar.trailing")
            }
            .help(showInspector ? "Hide details" : "Show details")
            .disabled(model.items.isEmpty)
        }
    }

    #if DEBUG
        /// Screenshot setup. `-demo` scans sample data, selects three items and shows one locked item.
        /// `-demo-review` opens the review, `-demo-history` the history.
        private func runDemoIfRequested() async {
            guard DemoScanner.isRequested else { return }
            await model.scan()
            await model.loadHistory()
            let picks: Set = ["JetBrains", "Xcode DerivedData", "iPhone backup (2025)"]
            for item in model.items where picks.contains(item.name) {
                model.toggle(item)
            }
            model.focusedItemID = model.items.first { $0.name == "Google" }?.id
            let arguments = ProcessInfo.processInfo.arguments
            if arguments.contains("-demo-history") { model.sidebar = .history }
            showReview = arguments.contains("-demo-review")
            if let index = arguments.firstIndex(of: "-demo-snapshot"), index + 1 < arguments.count {
                try? await Task.sleep(for: .seconds(2))
                DemoSnapshot.save(to: URL(filePath: arguments[index + 1]), sheet: showReview)
                exit(0)  // A sheet can block a normal quit; this is a debug-only screenshot run.
            }
        }
    #endif
}

/// Wraps a value without an identity so it can drive `sheet(item:)`.
struct Identified<Value>: Identifiable {
    let id = UUID()
    let value: Value
}

// MARK: - Sidebar

private struct Sidebar: View {
    @Bindable var model: ScanViewModel

    var body: some View {
        List(selection: $model.sidebar) {
            Section("Storage") {
                SidebarRow(
                    title: "Everything",
                    symbol: "square.grid.2x2.fill",
                    tint: .accentColor,
                    detail: model.items.isEmpty ? nil : ByteFormat.string(model.totalFound)
                )
                .tag(SidebarSelection.everything)
                ForEach(model.kindTotals, id: \.kind) { entry in
                    SidebarRow(
                        title: entry.kind.title,
                        symbol: entry.kind.symbol + ".fill",
                        tint: entry.kind.tint,
                        detail: ByteFormat.string(entry.size)
                    )
                    .tag(SidebarSelection.kind(entry.kind))
                }
            }
            Section("Activity") {
                SidebarRow(
                    title: "History",
                    symbol: "clock.fill",
                    tint: .gray,
                    detail: model.history.isEmpty ? nil : "\(model.history.count)"
                )
                .tag(SidebarSelection.history)
            }
        }
        .listStyle(.sidebar)
    }
}

private struct SidebarRow: View {
    let title: String
    let symbol: String
    let tint: Color
    let detail: String?

    var body: some View {
        Label {
            HStack {
                Text(title)
                Spacer()
                if let detail {
                    Text(detail)
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
        } icon: {
            IconTile(symbol: symbol, tint: tint, size: 20)
        }
    }
}

// MARK: - Items

private struct ItemsScreen: View {
    let model: ScanViewModel
    @Binding var showReview: Bool
    @Binding var showInspector: Bool

    var body: some View {
        switch model.phase {
        case .idle:
            WelcomeView(model: model)
        case let .scanning(progress):
            VStack(spacing: 14) {
                ProgressView(value: progress)
                    .progressViewStyle(.circular)
                    .controlSize(.large)
                Text("Measuring folders…")
                    .font(.title3)
                Text("Scanning only reads. Nothing is changed.")
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .ready, .cleaning:
            itemList
        }
    }

    private var itemList: some View {
        @Bindable var model = model
        return List(selection: $model.focusedItemID) {
            Section {
                StorageSummary(model: model)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 12, trailing: 0))
                    .selectionDisabled()
            }
            Section {
                if model.visibleItems.isEmpty {
                    ContentUnavailableView.search(text: model.searchText)
                        .selectionDisabled()
                } else {
                    ForEach(model.visibleItems) { item in
                        ItemRow(item: item, model: model) {
                            model.focusedItemID = item.id
                            showInspector = true
                        }
                        .tag(item.id)
                    }
                }
            } header: {
                Text(header)
            }
        }
        .listStyle(.inset)
        .scrollContentBackground(.hidden)
        .safeAreaInset(edge: .bottom) {
            if !model.selection.isEmpty || model.phase == .cleaning {
                SelectionBar(model: model, showReview: $showReview)
                    .padding(.bottom, 14)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: model.selection.isEmpty)
    }

    private var header: String {
        let count = model.visibleItems.count
        let locked = model.visibleItems.filter { !$0.isSelectable }.count
        var text = "\(count) \(count == 1 ? "item" : "items")"
        if locked > 0 { text += " · \(locked) locked" }
        return text
    }
}

private struct WelcomeView: View {
    let model: ScanViewModel

    var body: some View {
        ContentUnavailableView {
            Label {
                Text("See what's using your disk")
            } icon: {
                IconTile(symbol: "internaldrive.fill", tint: .teal, size: 72)
            }
        } description: {
            Text(
                "DiskPulse measures caches, logs, developer files and more, and explains what each one is "
                    + "and how risky it is to delete. Scanning doesn't change anything, "
                    + "and nothing is deleted unless you choose it."
            )
        } actions: {
            Button {
                Task { await model.scan() }
            } label: {
                Text("Scan").frame(minWidth: 120)
            }
            .prominentButtonStyle()
            .controlSize(.extraLarge)
            .keyboardShortcut(.defaultAction)
        }
    }
}

/// Disk capacity, and what DiskPulse found split by risk level. The risk chips filter the list.
private struct StorageSummary: View {
    let model: ScanViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let volume = model.volume {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(ByteFormat.string(volume.available))
                            .font(.system(size: 30, weight: .semibold, design: .rounded))
                        Text("free of \(ByteFormat.string(volume.total))")
                            .foregroundStyle(.secondary)
                    }
                    Text("DiskPulse can explain \(ByteFormat.string(model.totalFound)) of the used space")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                RiskBar(model: model, volume: volume)
            }
            HStack(spacing: 8) {
                ForEach(RiskLevel.allCases, id: \.self) { risk in
                    RiskChip(model: model, risk: risk)
                }
            }
            if !model.unreadable.isEmpty {
                FullDiskAccessNote(count: model.unreadable.count)
            }
        }
        .card()
    }
}

/// The disk as one bar: found space per risk level, other used space, and free space.
private struct RiskBar: View {
    let model: ScanViewModel
    let volume: VolumeInfo

    var body: some View {
        GeometryReader { proxy in
            let total = max(Double(volume.total), 1)
            HStack(spacing: 2) {
                ForEach(RiskLevel.allCases, id: \.self) { risk in
                    let size = model.total(for: risk)
                    if size > 0 {
                        risk.color.frame(width: proxy.size.width * Double(size) / total)
                    }
                }
                Color.secondary.opacity(0.35)
                    .frame(width: proxy.size.width * Double(max(volume.used - model.totalFound, 0)) / total)
                Color.secondary.opacity(0.12)
            }
            .clipShape(.capsule)
        }
        .frame(height: 10)
        .accessibilityElement()
        .accessibilityLabel("Disk \(Int(volume.usedFraction * 100)) percent full")
    }
}

private struct RiskChip: View {
    let model: ScanViewModel
    let risk: RiskLevel

    var body: some View {
        let isOn = model.visibleRisks.contains(risk)
        Button {
            if isOn {
                model.visibleRisks.remove(risk)
            } else {
                model.visibleRisks.insert(risk)
            }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Circle().fill(risk.color).frame(width: 8, height: 8)
                    Text(risk.title)
                        .font(.callout.weight(.medium))
                }
                Text(ByteFormat.string(model.total(for: risk)))
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(isOn ? risk.color.opacity(0.14) : .clear, in: .rect(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(isOn ? .clear : Color.secondary.opacity(0.3)))
            .opacity(isOn ? 1 : 0.55)
            .contentShape(.rect(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .help(isOn ? "Hide \(risk.title) items" : "Show \(risk.title) items")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

private struct FullDiskAccessNote: View {
    let count: Int

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "lock.shield.fill").foregroundStyle(.orange)
            Text(
                "\(count) \(count == 1 ? "folder is" : "folders are") protected by macOS. "
                    + "Allow Full Disk Access to include them."
            )
            .font(.callout)
            Spacer()
            Button("Open Settings") {
                if let url = SystemLinks.fullDiskAccess { NSWorkspace.shared.open(url) }
            }
            .controlSize(.small)
        }
    }
}

private struct SelectionBar: View {
    let model: ScanViewModel
    @Binding var showReview: Bool

    var body: some View {
        HStack(spacing: 14) {
            if model.phase == .cleaning {
                ProgressView().controlSize(.small)
                Text("Moving to the Trash…")
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    Text("\(model.selection.count) selected")
                        .font(.headline)
                    Text(ByteFormat.string(model.selectedSize))
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Button("Clear") { model.clearSelection() }
                    .secondaryButtonStyle()
                Button("Review and Delete…") { showReview = true }
                    .prominentButtonStyle()
                    .keyboardShortcut(.delete, modifiers: .command)
            }
        }
        .padding(.leading, 20)
        .padding(.trailing, 8)
        .padding(.vertical, 8)
        .glassBackground()
    }
}
