#if DEBUG
    import AppKit
    import DiskPulseCore
    import Foundation

    /// Sample results for screenshots, so they never show anyone's real files.
    /// Debug builds only: launch with `-demo`. Release builds don't contain this code.
    struct DemoScanner: Scanning {
        static var isRequested: Bool {
            ProcessInfo.processInfo.arguments.contains("-demo")
        }

        /// A sample home folder in the temporary folder, so the demo never points at real files.
        static let home = FileManager.default.temporaryDirectory
            .appending(path: "DiskPulseDemo/you", directoryHint: .isDirectory)

        /// Sample disk numbers, so screenshots don't show the real disk.
        static let volume = VolumeInfo(total: 494_000_000_000, available: 41_300_000_000)

        /// Sample history, so screenshots never show real cleanups.
        static let historyStore = InMemoryHistoryStore(records: [
            CleanupRecord(
                date: Date(timeIntervalSinceNow: -2 * 86_400),
                entries: [
                    sampleEntry(
                        "Xcode DerivedData",
                        "Xcode",
                        .developer,
                        .safe,
                        6.3,
                        "Library/Developer/Xcode/DerivedData"
                    ),
                    sampleEntry("npm cache", "npm", .developer, .caution, 2.1, ".npm/_cacache"),
                ]
            ),
            CleanupRecord(
                date: Date(timeIntervalSinceNow: -9 * 86_400),
                entries: [
                    sampleEntry(
                        "com.spotify.client",
                        "com.spotify.client",
                        .cache,
                        .safe,
                        1.4,
                        "Library/Caches/com.spotify.client"
                    ),
                    sampleEntry(
                        "Old installer.dmg",
                        "You",
                        .userFile,
                        .risky,
                        0.9,
                        "Downloads/Old installer.dmg",
                        failure: "macOS didn't allow it. The file may belong to another user or app."
                    ),
                ]
            ),
        ])

        // swiftlint:disable:next function_parameter_count
        private static func sampleEntry(
            _ name: String,
            _ owner: String,
            _ kind: ItemKind,
            _ risk: RiskLevel,
            _ gigabytes: Double,
            _ path: String,
            failure: String? = nil
        ) -> CleanupRecord.Entry {
            CleanupRecord.Entry(
                name: name,
                owner: owner,
                kind: kind,
                risk: risk,
                size: Int64(gigabytes * 1_000_000_000),
                originalPath: "/Users/you/" + path,
                outcome: failure.map { .failed(reason: $0) }
                    ?? .movedToTrash(trashPath: "/Users/you/.Trash/" + (path as NSString).lastPathComponent)
            )
        }

        /// One sample item. Its kind, risk level and explanations come from the real rule.
        private struct Sample {
            let rule: String
            let path: String
            var name: String?
            let gigabytes: Double
            let daysAgo: Double
            var usedBy: String?
        }

        private static let samples = [
            Sample(
                rule: "appSupport.large",
                path: "Library/Application Support/Screen Recorder",
                gigabytes: 18.4,
                daysAgo: 3
            ),
            Sample(rule: "caches.apps", path: "Library/Caches/JetBrains", gigabytes: 15.9, daysAgo: 1),
            Sample(rule: "docker.disk", path: "Library/Containers/com.docker.docker", gigabytes: 12.1, daysAgo: 0.2),
            Sample(rule: "npm.cache", path: ".npm/_cacache", gigabytes: 7.8, daysAgo: 2),
            Sample(
                rule: "xcode.simulators",
                path: "Library/Developer/CoreSimulator/Devices",
                gigabytes: 5.6,
                daysAgo: 20
            ),
            Sample(
                rule: "caches.apps",
                path: "Library/Caches/Google",
                gigabytes: 4.9,
                daysAgo: 0.1,
                usedBy: "Google Chrome"
            ),
            Sample(rule: "xcode.derivedData", path: "Library/Developer/Xcode/DerivedData", gigabytes: 4.2, daysAgo: 6),
            Sample(
                rule: "ios.backups",
                path: "Library/Application Support/MobileSync/Backup/A1B2",
                name: "iPhone backup (2025)",
                gigabytes: 3.6,
                daysAgo: 310
            ),
            Sample(rule: "gradle.caches", path: ".gradle/caches", gigabytes: 3.0, daysAgo: 4),
            Sample(rule: "caches.apps", path: "Library/Caches/com.spotify.client", gigabytes: 1.7, daysAgo: 1),
            Sample(rule: "logs.user", path: "Library/Logs/DiagnosticReports", gigabytes: 1.2, daysAgo: 9),
        ]

        func scan(progress: @escaping @Sendable (Double) -> Void) async -> ScanResult {
            progress(1)
            let items = Self.samples.compactMap(Self.item)
            return ScanResult(items: items.sorted { $0.size > $1.size }, unreadable: [])
        }

        private static func item(_ sample: Sample) -> ScanItem? {
            guard let rule = RuleCatalog.all.first(where: { $0.id == sample.rule }) else { return nil }
            let url = home.appending(path: sample.path, directoryHint: .isDirectory)
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            let name = sample.name ?? (rule.owner == nil ? url.lastPathComponent : rule.name)
            return ScanItem(
                url: url,
                name: name,
                owner: rule.owner ?? name,
                kind: rule.kind,
                risk: rule.risk,
                whatItIs: rule.text(rule.whatItIs, name: name),
                ifDeleted: rule.text(rule.ifDeleted, name: name),
                size: Int64(sample.gigabytes * 1_000_000_000),
                lastModified: Date(timeIntervalSinceNow: -sample.daysAgo * 86_400),
                ruleID: rule.id,
                usedBy: sample.usedBy.map { RunningApp(name: $0, bundleID: nil) }
            )
        }
    }

    /// Renders a window to a PNG without screen-recording permission.
    @MainActor
    enum DemoSnapshot {
        static func save(to url: URL, sheet: Bool) {
            let windows = NSApp.windows.filter { $0.isVisible && $0.className != "NSStatusBarWindow" }
            let window = sheet ? windows.first { $0.isSheet } : windows.first { !$0.isSheet && $0.contentView != nil }
            guard let view = window?.contentView?.superview ?? window?.contentView,
                let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)
            else { return }
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: url)
        }
    }
#endif
