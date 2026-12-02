import DiskPulseCore
import Foundation
import Observation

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
        case finished(CleanupReport)
    }

    private(set) var phase: Phase = .idle
    private(set) var items: [ScanItem] = []
    private(set) var unreadable: [URL] = []
    private(set) var volume: VolumeInfo?
    private(set) var selection: Set<ScanItem.ID> = []

    /// Which risk levels are shown. All are shown by default.
    var visibleRisks: Set<RiskLevel> = Set(RiskLevel.allCases)
    /// The category picked in the sidebar, or `nil` for all.
    var kindFilter: ItemKind?

    private let scanner: any Scanning
    private let cleaner: Cleaner
    private let pathGuard: PathGuard
    private let volumeProvider: @Sendable () -> VolumeInfo?

    init(
        scanner: any Scanning,
        cleaner: Cleaner,
        pathGuard: PathGuard,
        volumeProvider: @escaping @Sendable () -> VolumeInfo? = { VolumeInfo.current() }
    ) {
        self.scanner = scanner
        self.cleaner = cleaner
        self.pathGuard = pathGuard
        self.volumeProvider = volumeProvider
        volume = volumeProvider()
    }

    // MARK: Derived state

    var visibleItems: [ScanItem] {
        items.filter { visibleRisks.contains($0.risk) && (kindFilter == nil || $0.kind == kindFilter) }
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

    var selectedItems: [ScanItem] {
        items.filter { selection.contains($0.id) }
    }

    var selectedSize: Int64 {
        selectedItems.reduce(0) { $0 + $1.size }
    }

    var isBusy: Bool {
        switch phase {
        case .scanning, .cleaning: true
        default: false
        }
    }

    // MARK: Actions

    func scan() async {
        guard !isBusy else { return }
        phase = .scanning(progress: 0)
        selection = []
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

    func isSelected(_ item: ScanItem) -> Bool {
        selection.contains(item.id)
    }

    /// Selects or deselects one item. Items that can't be deleted are ignored.
    func toggle(_ item: ScanItem) {
        guard item.isSelectable, !isBusy else { return }
        if selection.contains(item.id) {
            selection.remove(item.id)
        } else {
            selection.insert(item.id)
        }
    }

    func clearSelection() {
        selection = []
    }

    /// Builds the checked request shown on the confirmation screen.
    func makeRequest(acknowledgedRisky: Bool) throws(DeletionRequest.Problem) -> DeletionRequest {
        try DeletionRequest(items: selectedItems, acknowledgedRisky: acknowledgedRisky, pathGuard: pathGuard)
    }

    /// Runs a request the user confirmed.
    func clean(_ request: DeletionRequest) async {
        guard !isBusy else { return }
        phase = .cleaning
        let report = await cleaner.perform(request)
        let movedIDs = Set(report.moved.map(\.id))
        items.removeAll { movedIDs.contains($0.id) }
        selection.subtract(movedIDs)
        volume = volumeProvider()
        phase = .finished(report)
    }

    func dismissReport() {
        if case .finished = phase { phase = .ready }
    }
}
