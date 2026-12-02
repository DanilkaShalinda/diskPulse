import Foundation

/// Capacity of the disk that holds the user's home folder.
public struct VolumeInfo: Sendable, Equatable {
    public let total: Int64
    /// Free space as Finder reports it, including space macOS can free on its own (purgeable).
    public let available: Int64

    public init(total: Int64, available: Int64) {
        self.total = total
        self.available = available
    }

    public var used: Int64 {
        max(total - available, 0)
    }

    public var usedFraction: Double {
        total > 0 ? Double(used) / Double(total) : 0
    }

    public static func current(for url: URL = FileManager.default.homeDirectoryForCurrentUser) -> VolumeInfo? {
        let keys: Set<URLResourceKey> = [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]
        guard let values = try? url.resourceValues(forKeys: keys),
            let total = values.volumeTotalCapacity,
            let available = values.volumeAvailableCapacityForImportantUsage
        else { return nil }
        return VolumeInfo(total: Int64(total), available: available)
    }
}

public enum ByteFormat {
    public static func string(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}
