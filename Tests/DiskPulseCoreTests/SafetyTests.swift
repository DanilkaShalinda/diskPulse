import Foundation
import Testing

@testable import DiskPulseCore

@Suite("Risk levels")
struct RiskLevelTests {
    @Test("Only Protected items can never be deleted")
    func onlyProtectedIsBlocked() {
        #expect(RiskLevel.allCases.filter { !$0.allowsDeletion } == [.protected])
    }

    @Test("Levels are ordered from least to most risky")
    func ordering() {
        #expect(RiskLevel.allCases.sorted() == [.safe, .caution, .risky, .protected])
    }

    @Test(
        "A Protected item or an item in use can't be selected",
        arguments: [
            (RiskLevel.protected, nil as RunningApp?),
            (RiskLevel.safe, RunningApp(name: "Xcode", bundleID: "com.apple.dt.Xcode")),
        ]
    )
    func notSelectable(risk: RiskLevel, usedBy: RunningApp?) {
        let item = ScanItem.fixture(url: URL(filePath: "/tmp/x"), risk: risk, usedBy: usedBy)
        #expect(!item.isSelectable)
        #expect(item.lockReason != nil)
    }
}

@Suite("Path guard")
struct PathGuardTests {
    @Test("Allows a real item inside the home folder")
    func allowsHomeItem() throws {
        let home = try TemporaryHome()
        let cache = try home.folder("Library/Caches/com.example.app")
        try PathGuard(home: home.url).check(cache)
    }

    @Test(
        "Refuses top-level folders that must never be deleted whole",
        arguments: [
            "", "Library", "Library/Caches", "Library/Application Support", "Documents", "Downloads", ".Trash",
        ]
    )
    func refusesWholeFolders(path: String) throws {
        let home = try TemporaryHome()
        let url = path.isEmpty ? home.url : try home.folder(path)
        #expect(throws: PathGuard.Rejection.wholeFolder) { try PathGuard(home: home.url).check(url) }
    }

    @Test(
        "Refuses system locations",
        arguments: [
            "/System/Library/CoreServices", "/usr/bin", "/bin", "/Library/Preferences", "/private/var/db",
            "/Applications/Utilities/Terminal.app",
        ]
    )
    func refusesSystem(path: String) throws {
        let home = try TemporaryHome()
        #expect(throws: PathGuard.Rejection.systemLocation) {
            try PathGuard(home: home.url).check(URL(filePath: path))
        }
    }

    @Test("Refuses / and /Applications themselves, and places outside home and /Applications")
    func refusesOtherPlaces() throws {
        let home = try TemporaryHome()
        let pathGuard = PathGuard(home: home.url)
        #expect(throws: PathGuard.Rejection.wholeFolder) { try pathGuard.check(URL(filePath: "/")) }
        #expect(throws: PathGuard.Rejection.wholeFolder) { try pathGuard.check(URL(filePath: "/Applications")) }
        #expect(throws: PathGuard.Rejection.outsideAllowedAreas) {
            try pathGuard.check(URL(filePath: "/Volumes/External/file"))
        }
    }

    @Test("Refuses symbolic links and missing files")
    func refusesLinksAndMissing() throws {
        let home = try TemporaryHome()
        let target = try home.folder("Precious")
        let link = home.url.appending(path: "Library/Caches/link")
        try home.folder("Library/Caches")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        let pathGuard = PathGuard(home: home.url)

        #expect(throws: PathGuard.Rejection.symbolicLink) { try pathGuard.check(link) }
        #expect(throws: PathGuard.Rejection.missing) {
            try pathGuard.check(home.url.appending(path: "Library/Caches/gone"))
        }
    }

    @Test("Path tricks with .. can't escape into a protected folder")
    func refusesDotDot() throws {
        let home = try TemporaryHome()
        try home.folder("Library/Caches")
        let sneaky = home.url.appending(path: "Library/Caches/../..")
        #expect(throws: PathGuard.Rejection.wholeFolder) { try PathGuard(home: home.url).check(sneaky) }
    }
}

@Suite("Deletion request")
struct DeletionRequestTests {
    @Test("Needs at least one item")
    func needsItems() throws {
        let home = try TemporaryHome()
        #expect(throws: DeletionRequest.Problem.nothingSelected) {
            try DeletionRequest(items: [], acknowledgedRisky: true, pathGuard: PathGuard(home: home.url))
        }
    }

    @Test("Refuses Protected items and items in use, even if they reach it")
    func refusesUnselectable() throws {
        let home = try TemporaryHome()
        let url = try home.folder("Library/Caches/thing")
        for item in [
            ScanItem.fixture(url: url, risk: .protected),
            .fixture(url: url, usedBy: RunningApp(name: "Xcode", bundleID: nil)),
        ] {
            #expect(throws: DeletionRequest.Problem.notSelectable(url)) {
                try DeletionRequest(items: [item], acknowledgedRisky: true, pathGuard: PathGuard(home: home.url))
            }
        }
    }

    @Test("Risky items need the user's extra confirmation")
    func riskyNeedsAcknowledgement() throws {
        let home = try TemporaryHome()
        let item = ScanItem.fixture(url: try home.folder("Library/Application Support/App"), risk: .risky)
        let pathGuard = PathGuard(home: home.url)

        #expect(throws: DeletionRequest.Problem.riskyNotAcknowledged) {
            try DeletionRequest(items: [item], acknowledgedRisky: false, pathGuard: pathGuard)
        }
        let request = try DeletionRequest(items: [item], acknowledgedRisky: true, pathGuard: pathGuard)
        #expect(request.containsRisky)
    }

    @Test("Refuses an unsafe path even when its risk level says Safe")
    func refusesUnsafePath() throws {
        let home = try TemporaryHome()
        let item = ScanItem.fixture(url: URL(filePath: "/System/Library"), risk: .safe)
        #expect(throws: DeletionRequest.Problem.unsafePath(item.url, .systemLocation)) {
            try DeletionRequest(items: [item], acknowledgedRisky: true, pathGuard: PathGuard(home: home.url))
        }
    }

    @Test("Adds up the size of every item")
    func totalSize() throws {
        let home = try TemporaryHome()
        let items = [
            ScanItem.fixture(url: try home.folder("Library/Caches/a"), size: 300),
            ScanItem.fixture(url: try home.folder("Library/Caches/b"), size: 700),
        ]
        let request = try DeletionRequest(items: items, acknowledgedRisky: false, pathGuard: PathGuard(home: home.url))
        #expect(request.totalSize == 1_000)
    }
}

@Suite("Cleaner")
struct CleanerTests {
    @Test("Moves every confirmed item and reports the total")
    func movesItems() async throws {
        let home = try TemporaryHome()
        let pathGuard = PathGuard(home: home.url)
        let items = [
            ScanItem.fixture(url: try home.folder("Library/Caches/a"), size: 300),
            ScanItem.fixture(url: try home.folder("Library/Caches/b"), size: 700),
        ]
        let remover = RecordingRemover()
        let request = try DeletionRequest(items: items, acknowledgedRisky: false, pathGuard: pathGuard)

        let report = await Cleaner(remover: remover, pathGuard: pathGuard).perform(request)

        #expect(remover.removed == items.map(\.url))
        #expect(report.movedSize == 1_000)
        #expect(report.failed.isEmpty)
    }

    @Test("Skips an item that changed after the user reviewed it, and keeps going")
    func rechecksBeforeMoving() async throws {
        let home = try TemporaryHome()
        let pathGuard = PathGuard(home: home.url)
        let gone = try home.folder("Library/Caches/gone")
        let kept = try home.folder("Library/Caches/kept")
        let request = try DeletionRequest(
            items: [.fixture(url: gone), .fixture(url: kept)],
            acknowledgedRisky: false,
            pathGuard: pathGuard
        )
        try FileManager.default.removeItem(at: gone)
        let remover = RecordingRemover()

        let report = await Cleaner(remover: remover, pathGuard: pathGuard).perform(request)

        #expect(remover.removed == [kept])
        #expect(report.failed.map(\.item.url) == [gone])
        #expect(report.failed.first?.reason == "It no longer exists.")
    }

    @Test("Reports items macOS refused to move")
    func reportsFailures() async throws {
        let home = try TemporaryHome()
        let pathGuard = PathGuard(home: home.url)
        let url = try home.folder("Library/Caches/locked")
        let request = try DeletionRequest(items: [.fixture(url: url)], acknowledgedRisky: false, pathGuard: pathGuard)

        let report = await Cleaner(remover: RecordingRemover(failing: [url]), pathGuard: pathGuard).perform(request)

        #expect(report.moved.isEmpty)
        #expect(report.failed.count == 1)
    }
}

@Suite("Rule catalog")
struct RuleCatalogTests {
    @Test("Every rule has a unique ID and plain-language explanations")
    func rulesAreDescribed() {
        let ids = RuleCatalog.all.map(\.id)
        #expect(Set(ids).count == ids.count)
        for rule in RuleCatalog.all {
            #expect(!rule.whatItIs.isEmpty, "\(rule.id)")
            #expect(!rule.ifDeleted.isEmpty, "\(rule.id)")
        }
    }

    @Test("Swap files and Docker's disk are Protected")
    func knownProtected() {
        let protected = Set(RuleCatalog.all.filter { $0.risk == .protected }.map(\.id))
        #expect(protected.isSuperset(of: ["system.swap", "docker.disk"]))
    }

    @Test("Personal data such as backups, downloads and app data is never labelled Safe")
    func personalDataIsRisky() {
        for rule in RuleCatalog.all where [.backup, .userFile, .appData].contains(rule.kind) {
            #expect(rule.risk >= .risky, "\(rule.id)")
        }
    }

    @Test("No folder rule targets a folder that must never be deleted whole")
    func folderRulesAreSpecific() throws {
        let home = try TemporaryHome()
        let pathGuard = PathGuard(home: home.url)
        for rule in RuleCatalog.homeOnly {
            guard case let .folder(path) = rule.target else { continue }
            let url = path.expandingTilde(home: home.url)
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            #expect(throws: Never.self, "\(rule.id)") { try pathGuard.check(url) }
        }
    }
}
