import Foundation

/// The result of a scan.
public struct ScanResult: Sendable, Equatable {
    /// Found items, largest first.
    public let items: [ScanItem]
    /// Folders that exist but couldn't be read, usually because DiskPulse doesn't have Full Disk Access.
    public let unreadable: [URL]

    public init(items: [ScanItem], unreadable: [URL]) {
        self.items = items
        self.unreadable = unreadable
    }
}

/// Finds and measures items. Scanning only reads; it never changes anything on disk.
public protocol Scanning: Sendable {
    func scan(progress: @escaping @Sendable (Double) -> Void) async -> ScanResult
}

public struct DiskScanner: Scanning {
    private let rules: [CleanupRule]
    private let home: URL
    private let runningApps: @Sendable () -> [RunningApp]

    public init(
        rules: [CleanupRule] = RuleCatalog.all,
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        runningApps: @escaping @Sendable () -> [RunningApp]
    ) {
        self.rules = rules
        self.home = home
        self.runningApps = runningApps
    }

    public func scan(progress: @escaping @Sendable (Double) -> Void) async -> ScanResult {
        let apps = runningApps()
        var candidates: [Candidate] = []
        var unreadable: [URL] = []
        for rule in rules {
            let resolved = Self.resolve(rule, home: home)
            candidates += resolved.candidates
            unreadable += resolved.unreadable
        }
        let kept = Self.removingOverlaps(candidates)
        let total = kept.count
        progress(0)

        let items = await withTaskGroup(of: ScanItem?.self) { group in
            for candidate in kept {
                group.addTask { Self.measure(candidate, runningApps: apps) }
            }
            var items: [ScanItem] = []
            var done = 0
            for await item in group {
                done += 1
                progress(Double(done) / Double(max(total, 1)))
                if let item { items.append(item) }
            }
            return items
        }
        return ScanResult(
            items: items.sorted { ($0.size, $1.name) > ($1.size, $0.name) },
            unreadable: unreadable.sorted { $0.path < $1.path }
        )
    }

    // MARK: Finding candidates

    struct Candidate: Sendable, Equatable {
        let url: URL
        let name: String
        let rule: CleanupRule
        let minimumSize: Int64

        static func == (lhs: Candidate, rhs: Candidate) -> Bool {
            lhs.url == rhs.url && lhs.rule.id == rhs.rule.id
        }
    }

    static func resolve(_ rule: CleanupRule, home: URL) -> (candidates: [Candidate], unreadable: [URL]) {
        switch rule.target {
        case let .folder(path):
            let url = path.expandingTilde(home: home)
            switch FileProbe.check(url) {
            case .missing, .symlink: return ([], [])
            case .unreadable: return ([], [url])
            case .readable:
                return ([Candidate(url: url, name: rule.name, rule: rule, minimumSize: 1)], [])
            }

        case let .eachChild(path, minimumSize):
            let parent = path.expandingTilde(home: home)
            switch FileProbe.children(of: parent) {
            case .missing: return ([], [])
            case .unreadable: return ([], [parent])
            case let .found(children):
                let candidates =
                    children
                    .filter { rule.childFilter.accepts($0.lastPathComponent) }
                    .filter { !rule.excluding.contains($0.lastPathComponent) }
                    .map {
                        Candidate(
                            url: $0,
                            name: $0.lastPathComponent,
                            rule: rule,
                            minimumSize: max(minimumSize, 1)
                        )
                    }
                return (candidates, [])
            }

        case let .matching(path, prefix, suffix):
            let parent = path.expandingTilde(home: home)
            guard case let .found(children) = FileProbe.children(of: parent) else { return ([], []) }
            let candidates =
                children
                .filter { $0.lastPathComponent.hasPrefix(prefix) && $0.lastPathComponent.hasSuffix(suffix) }
                .map {
                    let name = String($0.lastPathComponent.dropLast(suffix.count))
                    return Candidate(url: $0, name: name, rule: rule, minimumSize: 1)
                }
            return (candidates, [])
        }
    }

    /// Keeps candidates in rule order and drops any that are the same as, inside, or contain one
    /// already kept, so that no space is counted twice.
    static func removingOverlaps(_ candidates: [Candidate]) -> [Candidate] {
        var kept: [Candidate] = []
        for candidate in candidates {
            let overlaps = kept.contains {
                PathRelation.isSameOrInside(candidate.url, $0.url) || PathRelation.isSameOrInside($0.url, candidate.url)
            }
            if !overlaps { kept.append(candidate) }
        }
        return kept
    }

    // MARK: Measuring

    static func measure(_ candidate: Candidate, runningApps: [RunningApp]) -> ScanItem? {
        let measurement = FileProbe.measure(candidate.url)
        guard measurement.size >= candidate.minimumSize else { return nil }
        let rule = candidate.rule
        let owner = rule.owner ?? candidate.name
        return ScanItem(
            url: candidate.url,
            name: candidate.name,
            owner: owner,
            kind: rule.kind,
            risk: rule.risk,
            whatItIs: rule.text(rule.whatItIs, name: candidate.name),
            ifDeleted: rule.text(rule.ifDeleted, name: candidate.name),
            size: measurement.size,
            lastModified: measurement.lastModified,
            ruleID: rule.id,
            inUseBy: InUseDetector.app(using: candidate.rule, entryName: candidate.name, runningApps: runningApps)
        )
    }
}

/// Decides whether a running app is using an item.
enum InUseDetector {
    static func app(using rule: CleanupRule, entryName: String, runningApps: [RunningApp]) -> String? {
        if let app = runningApps.first(where: { $0.bundleID.map(rule.bundleIDs.contains) ?? false }) {
            return app.name
        }
        // Per-entry rules without a fixed owner name folders after the app, such as
        // "com.spotify.client" or "JetBrains". Match those to running apps.
        guard rule.owner == nil else { return nil }
        let entry = entryName.lowercased()
        return runningApps.first { app in
            if app.name.lowercased() == entry { return true }
            guard let bundleID = app.bundleID?.lowercased() else { return false }
            return bundleID == entry || bundleID.hasPrefix("com.\(entry).")
        }?.name
    }
}

enum PathRelation {
    /// Whether `url` is `parent` or somewhere inside it.
    static func isSameOrInside(_ url: URL, _ parent: URL) -> Bool {
        let child = url.standardizedFileURL.pathComponents
        let base = parent.standardizedFileURL.pathComponents
        return child.count >= base.count && Array(child.prefix(base.count)) == base
    }
}
