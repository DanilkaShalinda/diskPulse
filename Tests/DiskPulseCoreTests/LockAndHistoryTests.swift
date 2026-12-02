import Foundation
import Testing

@testable import DiskPulseCore

@Suite("Locks")
struct LockTests {
    private let chrome = RunningApp(name: "Google Chrome", bundleID: "com.google.Chrome", processID: 42)

    @Test("Matches apps by bundle ID, folder name, or a bundle ID that starts with the folder name")
    func matchesApps() {
        let xcode = RunningApp(name: "Xcode", bundleID: "com.apple.dt.Xcode")
        let spotify = RunningApp(name: "Spotify", bundleID: "com.spotify.client")
        let apps = [chrome, xcode, spotify]

        #expect(AppMatcher(bundleIDs: ["com.apple.dt.Xcode"], entryName: nil).match(in: apps) == xcode)
        #expect(AppMatcher(bundleIDs: [], entryName: "com.spotify.client").match(in: apps) == spotify)
        #expect(AppMatcher(bundleIDs: [], entryName: "Google").match(in: apps) == chrome)
        #expect(AppMatcher(bundleIDs: [], entryName: "Slack").match(in: apps) == nil)
        #expect(AppMatcher.none.match(in: apps) == nil)
    }

    @Test("An item unlocks as soon as its app quits, without scanning again")
    func unlocksWhenAppQuits() {
        let item = ScanItem.fixture(url: URL(filePath: "/u/Library/Caches/Google"))
        let tracked = ScanItem(
            url: item.url,
            name: "Google",
            owner: "Google",
            kind: .cache,
            risk: .safe,
            whatItIs: "",
            ifDeleted: "",
            size: 1,
            lastModified: nil,
            ruleID: "caches.apps",
            appMatcher: AppMatcher(bundleIDs: [], entryName: "Google")
        )

        let whileOpen = tracked.checkingUsage(by: [chrome])
        #expect(whileOpen.lockReason == .appOpen(chrome))
        #expect(!whileOpen.isSelectable)

        let afterQuit = whileOpen.checkingUsage(by: [])
        #expect(afterQuit.lockReason == nil)
        #expect(afterQuit.isSelectable)
    }

    @Test("A Protected item stays locked whatever is running")
    func protectedStaysLocked() {
        let item = ScanItem.fixture(url: URL(filePath: "/x"), risk: .protected).checkingUsage(by: [])
        #expect(item.lockReason == .protected)
        #expect(LockReason.protected.resolution == nil)
    }

    @Test("Explains an app lock and how to resolve it")
    func explainsAppLock() {
        let reason = LockReason.appOpen(chrome)
        #expect(reason.title == "Google Chrome is open")
        #expect(reason.explanation.contains("Google Chrome is using these files"))
        #expect(reason.resolution?.contains("Quit Google Chrome") == true)
    }
}

@Suite("Cleanup history")
struct HistoryTests {
    private func report() -> CleanupReport {
        let moved = ScanItem.fixture(url: URL(filePath: "/u/Library/Caches/a"), size: 300)
        let failed = ScanItem.fixture(url: URL(filePath: "/u/Library/Caches/b"), risk: .risky, size: 700)
        return CleanupReport(
            date: Date(timeIntervalSince1970: 1_800_000_000),
            moved: [.init(item: moved, trashURL: URL(filePath: "/u/.Trash/a"))],
            failed: [.init(item: failed, reason: "Permission denied, try again")]
        )
    }

    @Test("A record keeps every item, where it went and why anything failed")
    func recordsReport() {
        let record = CleanupRecord(report: report())

        #expect(record.entries.count == 2)
        #expect(record.movedCount == 1)
        #expect(record.failedCount == 1)
        #expect(record.movedSize == 300)
        #expect(record.entries[0].outcome == .movedToTrash(trashPath: "/u/.Trash/a"))
        #expect(record.entries[0].originalPath == "/u/Library/Caches/a")
        #expect(record.entries[1].outcome == .failed(reason: "Permission denied, try again"))
    }

    @Test("The cleaner records where each item went in the Trash")
    func cleanerRecordsTrashLocation() async throws {
        let home = try TemporaryHome()
        let pathGuard = PathGuard(home: home.url)
        let url = try home.folder("Library/Caches/a")
        let request = try DeletionRequest(items: [.fixture(url: url)], acknowledgedRisky: false, pathGuard: pathGuard)

        let report = await Cleaner(remover: RecordingRemover(), pathGuard: pathGuard).perform(request)

        #expect(report.moved.first?.trashURL == URL(filePath: "/Trash/a"))
    }

    @Test("The file store keeps records across launches, newest first, and can be cleared")
    func fileStoreRoundTrip() async throws {
        let home = try TemporaryHome()
        let store = FileHistoryStore(url: home.url.appending(path: "nested/history.json"))
        let older = CleanupRecord(date: Date(timeIntervalSince1970: 1_000), entries: [])
        let newer = CleanupRecord(report: report())

        try await store.append(older)
        try await store.append(newer)

        let reopened = FileHistoryStore(url: home.url.appending(path: "nested/history.json"))
        #expect(try await reopened.load() == [newer, older])

        try await reopened.clear()
        #expect(try await store.load().isEmpty)
    }

    @Test("An empty history loads as empty")
    func emptyStore() async throws {
        let home = try TemporaryHome()
        #expect(try await FileHistoryStore(url: home.url.appending(path: "none.json")).load().isEmpty)
    }

    @Test("The CSV report has one row per item and escapes commas and quotes")
    func csvReport() {
        let csv = HistoryReport.csv([CleanupRecord(report: report())])
        let lines = csv.split(separator: "\n")

        #expect(lines.count == 3)
        #expect(lines[0].hasPrefix("Date,Item,Owner,Type,Risk"))
        #expect(lines[1].contains("Moved to Trash"))
        #expect(lines[1].contains("/u/.Trash/a"))
        #expect(lines[2].contains("\"Permission denied, try again\""))
    }

    @Test("The text report sums up every cleanup")
    func textReport() {
        let text = HistoryReport.text([CleanupRecord(report: report())])

        #expect(text.contains("1 cleanup, 300 bytes moved to the Trash in total"))
        #expect(text.contains("1 moved (300 bytes), 1 failed"))
        #expect(text.contains("Not moved"))
    }
}
