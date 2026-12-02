import Foundation
import Testing

@testable import DiskPulseCore

@Suite("Scanner")
struct DiskScannerTests {
    private func scan(_ home: TemporaryHome, apps: [RunningApp] = []) async -> ScanResult {
        await DiskScanner(rules: RuleCatalog.homeOnly, home: home.url, runningApps: { apps }).scan { _ in }
    }

    @Test("Finds known locations and labels each with its rule's risk level")
    func labelsItems() async throws {
        let home = try TemporaryHome()
        try home.file("Library/Caches/com.example.app/data", bytes: 2_000_000)
        try home.file("Library/Caches/com.apple.feature/data", bytes: 2_000_000)
        try home.file("Library/Logs/ExampleApp/app.log", bytes: 2_000_000)
        try home.file("Library/Developer/Xcode/DerivedData/Proj/build.o")
        try home.file("Library/Developer/Xcode/Archives/1.0.xcarchive/app")

        let items = await scan(home).items
        let byName = Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0) })

        #expect(byName["com.example.app"]?.risk == .safe)
        #expect(byName["com.example.app"]?.owner == "com.example.app")
        #expect(byName["com.apple.feature"]?.risk == .caution)
        #expect(byName["ExampleApp"]?.kind == .log)
        #expect(byName["Xcode DerivedData"]?.risk == .safe)
        #expect(byName["Xcode archives"]?.risk == .risky)
    }

    @Test("Fills in the item's name in its explanation")
    func explanationsNameTheApp() async throws {
        let home = try TemporaryHome()
        try home.file("Library/Caches/com.example.app/data", bytes: 2_000_000)

        let item = try #require(await scan(home).items.first)
        #expect(item.whatItIs.contains("com.example.app"))
        #expect(!item.whatItIs.contains("{name}"))
    }

    @Test("Skips entries below the rule's minimum size, and empty folders")
    func skipsSmallEntries() async throws {
        let home = try TemporaryHome()
        try home.file("Library/Caches/tiny/data", bytes: 10)
        try home.folder("Library/Developer/Xcode/DerivedData")

        #expect(await scan(home).items.isEmpty)
    }

    @Test("Never follows symbolic links out of a scanned folder")
    func ignoresSymlinks() async throws {
        let home = try TemporaryHome()
        let outside = try home.folder("Precious")
        try home.file("Precious/photo.jpg", bytes: 3_000_000)
        try home.folder("Library/Caches")
        try FileManager.default.createSymbolicLink(
            at: home.url.appending(path: "Library/Caches/link"),
            withDestinationURL: outside
        )
        try FileManager.default.createSymbolicLink(
            at: home.url.appending(path: "Library/Logs"),
            withDestinationURL: outside
        )

        #expect(await scan(home).items.isEmpty)
    }

    @Test("Marks items of a running app as in use, so they can't be selected")
    func detectsRunningApps() async throws {
        let home = try TemporaryHome()
        try home.file("Library/Caches/com.example.app/data", bytes: 2_000_000)
        try home.file("Library/Caches/JetBrains/index", bytes: 2_000_000)
        try home.file("Library/Developer/Xcode/DerivedData/Proj/build.o")
        let apps = [
            RunningApp(name: "Example", bundleID: "com.example.app"),
            RunningApp(name: "IntelliJ IDEA", bundleID: "com.jetbrains.intellij"),
            RunningApp(name: "Xcode", bundleID: "com.apple.dt.Xcode"),
        ]

        let items = await scan(home, apps: apps).items
        #expect(items.count == 3)
        #expect(items.allSatisfy { $0.inUseBy != nil && !$0.isSelectable })
    }

    @Test("Sorts items largest first")
    func sortsBySize() async throws {
        let home = try TemporaryHome()
        try home.file("Library/Caches/small/data", bytes: 1_500_000)
        try home.file("Library/Caches/large/data", bytes: 5_000_000)

        #expect(await scan(home).items.map(\.name) == ["large", "small"])
    }

    @Test("An earlier rule wins when two rules find overlapping paths")
    func removesOverlaps() throws {
        let rule = RuleCatalog.homeOnly[0]
        func candidate(_ path: String) -> DiskScanner.Candidate {
            .init(url: URL(filePath: path), name: path, rule: rule, minimumSize: 1)
        }
        let kept = DiskScanner.removingOverlaps([
            candidate("/u/Library/Caches/A"),
            candidate("/u/Library/Caches/A/inner"),
            candidate("/u/Library/Caches"),
            candidate("/u/Library/Caches/B"),
            candidate("/u/Library/Caches/A"),
        ])
        #expect(kept.map(\.url.path) == ["/u/Library/Caches/A", "/u/Library/Caches/B"])
    }

    @Test("Measures the space used by all files inside a folder")
    func measuresNestedFiles() throws {
        let home = try TemporaryHome()
        try home.file("Box/a", bytes: 100_000)
        try home.file("Box/nested/b", bytes: 200_000)

        let measurement = FileProbe.measure(home.url.appending(path: "Box"))
        #expect(measurement.size >= 300_000)
        #expect(measurement.lastModified != nil)
    }
}
