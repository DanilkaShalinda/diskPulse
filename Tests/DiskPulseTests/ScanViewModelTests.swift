import DiskPulseCore
import Foundation
import Testing

@testable import DiskPulse

private struct FakeScanner: Scanning {
    let result: ScanResult

    func scan(progress: @escaping @Sendable (Double) -> Void) async -> ScanResult {
        progress(1)
        return result
    }
}

private final class FakeRemover: FileRemoving, @unchecked Sendable {
    private let lock = NSLock()
    private var urls: [URL] = []

    var removed: [URL] {
        lock.withLock { urls }
    }

    func moveToTrash(_ url: URL) throws -> URL? {
        lock.withLock { urls.append(url) }
        return URL(filePath: "/Trash/" + url.lastPathComponent)
    }
}

/// The apps "running" during a test. Tests change it to simulate apps opening and quitting.
private final class FakeApps: @unchecked Sendable {
    private let lock = NSLock()
    private var apps: [RunningApp] = []

    var current: [RunningApp] {
        get { lock.withLock { apps } }
        set { lock.withLock { apps = newValue } }
    }
}

@MainActor
@Suite("Main window state")
struct ScanViewModelTests {
    private let home: URL
    private let remover = FakeRemover()
    private let apps = FakeApps()
    private let history = InMemoryHistoryStore()
    private let chrome = RunningApp(name: "Google Chrome", bundleID: "com.google.Chrome", processID: 7)
    private let safe: ScanItem
    private let risky: ScanItem
    private let protected: ScanItem
    private let chromeCache: ScanItem

    init() throws {
        let home = FileManager.default.temporaryDirectory
            .appending(path: "DiskPulseVM-\(UUID().uuidString)", directoryHint: .isDirectory)
        self.home = home
        safe = try Self.make(home, "Library/Caches/safe", .safe, size: 500)
        risky = try Self.make(home, "Library/Application Support/risky", .risky, size: 300)
        protected = try Self.make(home, "Library/Containers/protected", .protected, size: 900)
        chromeCache = try Self.make(
            home,
            "Library/Caches/Google",
            .safe,
            size: 100,
            matcher: AppMatcher(bundleIDs: [], entryName: "Google")
        )
    }

    private static func make(
        _ home: URL,
        _ path: String,
        _ risk: RiskLevel,
        size: Int64,
        matcher: AppMatcher = .none
    ) throws -> ScanItem {
        let url = home.appending(path: path, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return ScanItem(
            url: url,
            name: url.lastPathComponent,
            owner: "Test",
            kind: .cache,
            risk: risk,
            whatItIs: "",
            ifDeleted: "",
            size: size,
            lastModified: nil,
            ruleID: "test",
            appMatcher: matcher
        )
    }

    private func makeModel(chromeOpen: Bool = false) -> ScanViewModel {
        let runningApps = apps
        runningApps.current = chromeOpen ? [chrome] : []
        let pathGuard = PathGuard(home: home)
        let items = [protected, safe, risky, chromeCache].map { $0.checkingUsage(by: runningApps.current) }
        return ScanViewModel(
            scanner: FakeScanner(result: ScanResult(items: items, unreadable: [])),
            cleaner: Cleaner(remover: remover, pathGuard: pathGuard),
            pathGuard: pathGuard,
            historyStore: history,
            runningApps: { runningApps.current },
            volumeProvider: { VolumeInfo(total: 1_000, available: 100) }
        )
    }

    @Test("A scan never selects anything for the user")
    func scanSelectsNothing() async {
        let model = makeModel()
        await model.scan()

        #expect(model.phase == .ready)
        #expect(model.items.count == 4)
        #expect(model.selection.isEmpty)
    }

    @Test("Protected items and items of open apps can't be selected")
    func cannotSelectLocked() async {
        let model = makeModel(chromeOpen: true)
        await model.scan()

        model.toggle(protected)
        model.toggle(chromeCache)
        #expect(model.selection.isEmpty)
        #expect(model.lockedCount == 2)

        model.toggle(safe)
        #expect(model.selectedSize == 500)
    }

    @Test("Quitting the app unlocks its items without scanning again")
    func unlocksWhenAppQuits() async {
        let model = makeModel(chromeOpen: true)
        await model.scan()
        #expect(model.items.first { $0.id == chromeCache.id }?.lockReason == .appOpen(chrome))

        apps.current = []
        model.refreshUsage()

        let item = model.items.first { $0.id == chromeCache.id }
        #expect(item?.isSelectable == true)
        model.toggle(chromeCache)
        #expect(model.selection == [chromeCache.id])
    }

    @Test("Opening the app deselects and locks its items")
    func locksWhenAppOpens() async {
        let model = makeModel()
        await model.scan()
        model.toggle(chromeCache)

        apps.current = [chrome]
        model.refreshUsage()

        #expect(model.selection.isEmpty)
        #expect(model.items.first { $0.id == chromeCache.id }?.isSelectable == false)
    }

    @Test("Risky items need the extra confirmation before a request can be made")
    func riskyNeedsConfirmation() async throws {
        let model = makeModel()
        await model.scan()
        model.toggle(risky)

        #expect(throws: DeletionRequest.Problem.riskyNotAcknowledged) {
            try model.makeRequest(acknowledgedRisky: false)
        }
        #expect(try model.makeRequest(acknowledgedRisky: true).items == [risky])
    }

    @Test("Cleaning moves only the confirmed items and logs them in the history")
    func cleansAndLogs() async throws {
        let model = makeModel()
        await model.scan()
        model.toggle(safe)

        await model.clean(try model.makeRequest(acknowledgedRisky: false))

        #expect(remover.removed == [safe.url])
        #expect(!model.items.contains { $0.id == safe.id })
        #expect(model.selection.isEmpty)
        #expect(model.lastReport?.movedSize == 500)
        #expect(model.history.count == 1)
        #expect(model.history.first?.entries.first?.outcome == .movedToTrash(trashPath: "/Trash/safe"))
    }

    @Test("An item whose app opened after the review is skipped and reported, not deleted")
    func skipsItemsLockedAfterReview() async throws {
        let model = makeModel()
        await model.scan()
        model.toggle(safe)
        model.toggle(chromeCache)
        let request = try model.makeRequest(acknowledgedRisky: false)

        apps.current = [chrome]
        await model.clean(request)

        #expect(remover.removed == [safe.url])
        #expect(model.lastReport?.failed.map(\.item.id) == [chromeCache.id])
        #expect(model.history.first?.failedCount == 1)
    }

    @Test("Clearing the history removes the log only")
    func clearsHistory() async throws {
        let model = makeModel()
        await model.scan()
        model.toggle(safe)
        await model.clean(try model.makeRequest(acknowledgedRisky: false))

        await model.clearHistory()

        #expect(model.history.isEmpty)
        #expect(remover.removed == [safe.url])
    }

    @Test("Filters by risk level, category and search, and sorts")
    func filtersAndSorts() async {
        let model = makeModel()
        await model.scan()

        #expect(model.visibleItems.map(\.size) == [900, 500, 300, 100])
        model.sortOrder = .name
        #expect(model.visibleItems.map(\.name) == ["Google", "protected", "risky", "safe"])

        model.visibleRisks = [.safe]
        #expect(Set(model.visibleItems.map(\.id)) == [safe.id, chromeCache.id])
        model.searchText = "goo"
        #expect(model.visibleItems.map(\.id) == [chromeCache.id])
        model.sidebar = .kind(.log)
        #expect(model.visibleItems.isEmpty)
    }
}

@Suite("Review screen messages")
struct ProblemMessageTests {
    @Test("Explains why a selection can't be deleted")
    func explainsProblems() {
        let url = URL(filePath: "/Users/you/Library/Caches/gone")
        #expect(DeletionRequest.Problem.unsafePath(url, .missing).message == "gone no longer exists. Scan again.")
        #expect(DeletionRequest.Problem.notSelectable(url).message?.contains("can't be deleted") == true)
        #expect(
            DeletionRequest.Problem.unsafePath(url, .systemLocation).message?.contains("because of where it is") == true
        )
    }

    @Test("Leaves the Risky confirmation to its own checkbox")
    func riskyHasNoExtraMessage() {
        #expect(DeletionRequest.Problem.riskyNotAcknowledged.message == nil)
    }
}
