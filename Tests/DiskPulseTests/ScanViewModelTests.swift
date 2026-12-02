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

    func moveToTrash(_ url: URL) throws {
        lock.withLock { urls.append(url) }
    }
}

@MainActor
@Suite("Main window state")
struct ScanViewModelTests {
    private let home: URL
    private let remover = FakeRemover()
    private let safe: ScanItem
    private let risky: ScanItem
    private let protected: ScanItem
    private let inUse: ScanItem

    init() throws {
        let home = FileManager.default.temporaryDirectory
            .appending(path: "DiskPulseVM-\(UUID().uuidString)", directoryHint: .isDirectory)
        self.home = home
        safe = try Self.make(home, "Library/Caches/safe", .safe, size: 500)
        risky = try Self.make(home, "Library/Application Support/risky", .risky, size: 300)
        protected = try Self.make(home, "Library/Containers/protected", .protected, size: 900)
        inUse = try Self.make(home, "Library/Caches/inuse", .safe, size: 100, inUseBy: "Xcode")
    }

    private static func make(
        _ home: URL,
        _ path: String,
        _ risk: RiskLevel,
        size: Int64,
        inUseBy: String? = nil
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
            inUseBy: inUseBy
        )
    }

    private func makeModel() -> ScanViewModel {
        let pathGuard = PathGuard(home: home)
        return ScanViewModel(
            scanner: FakeScanner(result: ScanResult(items: [protected, safe, risky, inUse], unreadable: [])),
            cleaner: Cleaner(remover: remover, pathGuard: pathGuard),
            pathGuard: pathGuard,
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

    @Test("Protected items and items in use can't be selected")
    func cannotSelectBlocked() async {
        let model = makeModel()
        await model.scan()

        model.toggle(protected)
        model.toggle(inUse)
        #expect(model.selection.isEmpty)

        model.toggle(safe)
        #expect(model.selectedSize == 500)
        model.toggle(safe)
        #expect(model.selection.isEmpty)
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

    @Test("Cleaning moves only the confirmed items and removes them from the list")
    func cleansConfirmedItems() async throws {
        let model = makeModel()
        await model.scan()
        model.toggle(safe)

        await model.clean(try model.makeRequest(acknowledgedRisky: false))

        #expect(remover.removed == [safe.url])
        #expect(!model.items.contains(safe))
        #expect(model.selection.isEmpty)
        guard case let .finished(report) = model.phase else {
            Issue.record("Expected a report")
            return
        }
        #expect(report.movedSize == 500)
    }

    @Test("Filters by risk level and category")
    func filters() async {
        let model = makeModel()
        await model.scan()

        model.visibleRisks = [.safe]
        #expect(Set(model.visibleItems) == [safe, inUse])
        model.kindFilter = .log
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
