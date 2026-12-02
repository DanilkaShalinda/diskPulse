import DiskPulseCore
import Foundation
import Observation

/// What the sidebar shows.
enum SidebarSelection: Hashable {
    case everything
    case kind(ItemKind)
    case history
}

enum SortOrder: String, CaseIterable, Identifiable {
    case size = "Size"
    case name = "Name"
    case risk = "Risk"
    case lastModified = "Last changed"

    var id: Self { self }
}

/// State for the main window. Nothing is ever selected or deleted unless the user does it:
/// a scan starts with an empty selection, and cleaning needs a confirmed `DeletionRequest`.
@MainActor
@Observable
final class ScanViewModel {
    enum Phase: Equatable {
        case idle
        case scanning(progress: Double)
        case ready
        case cleaning
    }

    private(set) var phase: Phase = .idle
    private(set) var items: [ScanItem] = []
    private(set) var unreadable: [URL] = []
    private(set) var volume: VolumeInfo?
    private(set) var selection: Set<ScanItem.ID> = []
    /// The latest cleanup, shown as a summary until dismissed.
    private(set) var lastReport: CleanupReport?
    /// Past cleanups, newest first.
    private(set) var history: [CleanupRecord] = []
    /// Set when the history can't be read or written.
    private(set) var historyError: String?

    var sidebar: SidebarSelection = .everything
    var visibleRisks: Set<RiskLevel> = Set(RiskLevel.allCases)
    var searchText = ""
    var sortOrder: SortOrder = .size
    /// The item shown in the inspector.
    var focusedItemID: ScanItem.ID?

    private let scanner: any Scanning
    private let cleaner: Cleaner
    private let pathGuard: PathGuard
    private let historyStore: any HistoryStoring
    private let runningApps: @Sendable () -> [RunningApp]
    private let volumeProvider: @Sendable () -> VolumeInfo?

    init(
        scanner: any Scanning,
        cleaner: Cleaner,
        pathGuard: PathGuard,
        historyStore: any HistoryStoring,
        runningApps: @escaping @Sendable () -> [RunningApp],
        volumeProvider: @escaping @Sendable () -> VolumeInfo? = { VolumeInfo.current() }
    ) {
        self.scanner = scanner
        self.cleaner = cleaner
        self.pathGuard = pathGuard
        self.historyStore = historyStore
        self.runningApps = runningApps
        self.volumeProvider = volumeProvider
        volume = volumeProvider()
    }

    // MARK: Derived state

    var visibleItems: [ScanItem] {
        let query = searchText.trimmingCharacters(in: .whitespaces)
        let filtered = items.filter { item in
            guard visibleRisks.contains(item.risk) else { return false }
            if case let .kind(kind) = sidebar, item.kind != kind { return false }
            guard !query.isEmpty else { return true }
            return item.name.localizedCaseInsensitiveContains(query)
                || item.owner.localizedCaseInsensitiveContains(query)
        }
        return filtered.sorted(by: sortOrder)
    }

    /// Kinds that have at least one item, with their total size, for the sidebar.
    var kindTotals: [(kind: ItemKind, size: Int64)] {
        ItemKind.allCases.compactMap { kind in
            let size = items.filter { $0.kind == kind }.reduce(0) { $0 + $1.size }
            return size > 0 ? (kind, size) : nil
        }
    }

    var totalFound: Int64 {
        items.reduce(0) { $0 + $1.size }
    }

    func total(for risk: RiskLevel) -> Int64 {
        items.filter { $0.risk == risk }.reduce(0) { $0 + $1.size }
    }

    var lockedCount: Int {
        items.filter { !$0.isSelectable }.count
    }

    var selectedItems: [ScanItem] {
        items.filter { selection.contains($0.id) }
    }

    var selectedSize: Int64 {
        selectedItems.reduce(0) { $0 + $1.size }
    }

    var focusedItem: ScanItem? {
        focusedItemID.flatMap { id in items.first { $0.id == id } }
    }

    var isBusy: Bool {
        switch phase {
        case .scanning, .cleaning: true
        default: false
        }
    }

    // MARK: Scanning

    func scan() async {
        guard !isBusy else { return }
        phase = .scanning(progress: 0)
        selection = []
        focusedItemID = nil
        let result = await scanner.scan { [weak self] value in
            Task { @MainActor in
                guard let self, case .scanning = self.phase else { return }
                self.phase = .scanning(progress: value)
            }
        }
        items = result.items
        unreadable = result.unreadable
        volume = volumeProvider()
        phase = .ready
    }

    /// Works out again which items are in use. Called when apps launch or quit, so that items unlock
    /// as soon as their app quits, without scanning again.
    func refreshUsage() {
        let apps = runningApps()
        items = items.map { $0.checkingUsage(by: apps) }
        let locked = Set(items.filter { !$0.isSelectable }.map(\.id))
        selection.subtract(locked)
    }

    // MARK: Selection

    func isSelected(_ item: ScanItem) -> Bool {
        selection.contains(item.id)
    }

    /// Selects or deselects one item. Locked items are ignored.
    func toggle(_ item: ScanItem) {
        guard !isBusy, let current = items.first(where: { $0.id == item.id }), current.isSelectable else { return }
        if selection.contains(item.id) {
            selection.remove(item.id)
        } else {
            selection.insert(item.id)
        }
    }

    func clearSelection() {
        selection = []
    }

    // MARK: Cleaning

    /// Builds the checked request shown on the confirmation screen.
    func makeRequest(acknowledgedRisky: Bool) throws(DeletionRequest.Problem) -> DeletionRequest {
        try DeletionRequest(items: selectedItems, acknowledgedRisky: acknowledgedRisky, pathGuard: pathGuard)
    }

    /// Runs a request the user confirmed, then logs it.
    func clean(_ request: DeletionRequest) async {
        guard !isBusy else { return }
        phase = .cleaning
        let report = await perform(request)
        let movedIDs = Set(report.moved.map(\.item.id))
        items.removeAll { movedIDs.contains($0.id) }
        selection.subtract(movedIDs)
        if let focusedItemID, movedIDs.contains(focusedItemID) { self.focusedItemID = nil }
        volume = volumeProvider()
        lastReport = report
        phase = .ready
        await record(report)
    }

    /// Skips items that got locked after the review, for example because their app was opened,
    /// and reports them as not moved.
    private func perform(_ request: DeletionRequest) async -> CleanupReport {
        refreshUsage()
        let current = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let skipped = request.items.compactMap { item -> CleanupReport.Failure? in
            guard let reason = current[item.id]?.lockReason else { return nil }
            return CleanupReport.Failure(item: item, reason: "Skipped because it became locked: \(reason.title).")
        }
        let allowed = request.items.filter { current[$0.id]?.isSelectable == true }
        guard !allowed.isEmpty,
            let stillValid = try? DeletionRequest(items: allowed, acknowledgedRisky: true, pathGuard: pathGuard)
        else { return CleanupReport(date: .now, moved: [], failed: skipped) }
        let report = await cleaner.perform(stillValid)
        return CleanupReport(date: report.date, moved: report.moved, failed: report.failed + skipped)
    }

    func dismissReport() {
        lastReport = nil
    }

    // MARK: History

    func loadHistory() async {
        do {
            history = try await historyStore.load()
            historyError = nil
        } catch {
            historyError = "The cleanup history couldn't be read: \(error.localizedDescription)"
        }
    }

    /// Deletes the log only. The items in the Trash are not touched.
    func clearHistory() async {
        do {
            try await historyStore.clear()
            history = []
            historyError = nil
        } catch {
            historyError = "The cleanup history couldn't be cleared: \(error.localizedDescription)"
        }
    }

    private func record(_ report: CleanupReport) async {
        guard !report.moved.isEmpty || !report.failed.isEmpty else { return }
        do {
            try await historyStore.append(CleanupRecord(report: report))
            await loadHistory()
        } catch {
            historyError = "This cleanup couldn't be saved to the history: \(error.localizedDescription)"
        }
    }
}

extension Array where Element == ScanItem {
    func sorted(by order: SortOrder) -> [ScanItem] {
        sorted { lhs, rhs in
            switch order {
            case .size: (lhs.size, rhs.name) > (rhs.size, lhs.name)
            case .name: lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            case .risk: (lhs.risk, rhs.size) < (rhs.risk, lhs.size)
            case .lastModified: (lhs.lastModified ?? .distantPast) > (rhs.lastModified ?? .distantPast)
            }
        }
    }
}
