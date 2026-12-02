import Foundation

/// The items the user chose to delete, already checked. It can only be created through `init`,
/// which refuses anything that isn't allowed, so the cleaner never sees an unchecked list.
public struct DeletionRequest: Sendable, Equatable {
    public enum Problem: Error, Equatable, Sendable {
        case nothingSelected
        case notSelectable(URL)
        case riskyNotAcknowledged
        case unsafePath(URL, PathGuard.Rejection)
    }

    public let items: [ScanItem]

    /// - Parameters:
    ///   - items: The items the user selected.
    ///   - acknowledgedRisky: Whether the user confirmed they checked the Risky items.
    public init(items: [ScanItem], acknowledgedRisky: Bool, pathGuard: PathGuard) throws(Problem) {
        guard !items.isEmpty else { throw .nothingSelected }
        for item in items {
            guard item.isSelectable else { throw .notSelectable(item.url) }
            do {
                try pathGuard.check(item.url)
            } catch {
                throw .unsafePath(item.url, error)
            }
        }
        if items.contains(where: { $0.risk == .risky }), !acknowledgedRisky {
            throw .riskyNotAcknowledged
        }
        self.items = items
    }

    public var totalSize: Int64 {
        items.reduce(0) { $0 + $1.size }
    }

    public var containsRisky: Bool {
        items.contains { $0.risk == .risky }
    }
}

/// Moves files to the Trash.
public protocol FileRemoving: Sendable {
    func moveToTrash(_ url: URL) throws
}

public struct TrashRemover: FileRemoving {
    public init() {}

    public func moveToTrash(_ url: URL) throws {
        try FileManager.default.trashItem(at: url, resultingItemURL: nil)
    }
}

/// What happened after the user confirmed a deletion.
public struct CleanupReport: Sendable, Equatable {
    public struct Failure: Sendable, Equatable {
        public let item: ScanItem
        public let reason: String
    }

    public let moved: [ScanItem]
    public let failed: [Failure]

    public var movedSize: Int64 {
        moved.reduce(0) { $0 + $1.size }
    }
}

/// Carries out a confirmed `DeletionRequest`. This is the only code in DiskPulse that changes files,
/// and it only runs when the user confirms. Items go to the Trash, so they can be put back.
public struct Cleaner: Sendable {
    private let remover: any FileRemoving
    private let pathGuard: PathGuard

    public init(remover: any FileRemoving = TrashRemover(), pathGuard: PathGuard = PathGuard()) {
        self.remover = remover
        self.pathGuard = pathGuard
    }

    public func perform(_ request: DeletionRequest) async -> CleanupReport {
        var moved: [ScanItem] = []
        var failed: [CleanupReport.Failure] = []
        for item in request.items {
            do {
                // Check again: the disk may have changed since the user reviewed the list.
                try pathGuard.check(item.url)
                try remover.moveToTrash(item.url)
                moved.append(item)
            } catch {
                failed.append(.init(item: item, reason: Self.describe(error)))
            }
        }
        return CleanupReport(moved: moved, failed: failed)
    }

    static func describe(_ error: any Error) -> String {
        switch error {
        case PathGuard.Rejection.missing: "It no longer exists."
        case PathGuard.Rejection.symbolicLink: "It's now a link to another place, so it was skipped."
        case is PathGuard.Rejection: "DiskPulse doesn't delete files in this location."
        case let error as CocoaError where error.code == .fileWriteNoPermission:
            "macOS didn't allow it. The file may belong to another user or app."
        default: error.localizedDescription
        }
    }
}
