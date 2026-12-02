import Foundation

/// Read-only file system checks used by the scanner.
enum FileProbe {
    enum Status: Equatable {
        case missing
        case symlink
        case unreadable
        case readable
    }

    enum Listing: Equatable {
        case missing
        case unreadable
        case found([URL])
    }

    struct Measurement: Equatable {
        var size: Int64 = 0
        var lastModified: Date?
    }

    private static let keys: Set<URLResourceKey> = [
        .isSymbolicLinkKey, .isRegularFileKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey,
        .contentModificationDateKey,
    ]

    static func check(_ url: URL) -> Status {
        guard let values = try? url.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey]) else {
            return .missing
        }
        if values.isSymbolicLink == true { return .symlink }
        // Privacy protection (TCC) can block a folder even when its permissions allow reading,
        // so try to list it.
        if values.isDirectory == true, (try? FileManager.default.contentsOfDirectory(atPath: url.path)) == nil {
            return .unreadable
        }
        return .readable
    }

    /// The entries directly inside `directory`, skipping hidden files and symbolic links.
    static func children(of directory: URL) -> Listing {
        switch check(directory) {
        case .missing, .symlink: return .missing
        case .unreadable: return .unreadable
        case .readable: break
        }
        do {
            let entries = try FileManager.default.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: [.isSymbolicLinkKey],
                options: [.skipsHiddenFiles]
            )
            let real = entries.filter { (try? $0.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) != true }
            return .found(real.sorted { $0.lastPathComponent < $1.lastPathComponent })
        } catch {
            return .unreadable
        }
    }

    /// Space used on disk by a file or folder and everything inside it. Symbolic links are not followed.
    static func measure(_ url: URL) -> Measurement {
        var result = Measurement()
        guard let root = try? url.resourceValues(forKeys: keys), root.isSymbolicLink != true else { return result }
        add(root, to: &result)
        guard root.isRegularFile != true,
            let enumerator = FileManager.default.enumerator(
                at: url,
                includingPropertiesForKeys: Array(keys),
                options: [],
                errorHandler: { _, _ in true }
            )
        else { return result }
        for case let child as URL in enumerator {
            guard let values = try? child.resourceValues(forKeys: keys) else { continue }
            add(values, to: &result)
        }
        return result
    }

    private static func add(_ values: URLResourceValues, to result: inout Measurement) {
        if values.isRegularFile == true {
            result.size += Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? 0)
        }
        if let date = values.contentModificationDate, date > (result.lastModified ?? .distantPast) {
            result.lastModified = date
        }
    }
}
