import Foundation

/// The last line of defense before anything is moved to the Trash. Independently of the rules,
/// it refuses system locations, whole top-level folders and anything that isn't a real file or folder.
public struct PathGuard: Sendable {
    public enum Rejection: Error, Equatable, Sendable {
        case notAbsolute
        case outsideAllowedAreas
        case systemLocation
        case wholeFolder
        case symbolicLink
        case missing
    }

    private let home: URL

    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        self.home = home.standardizedFileURL
    }

    /// Paths under these are never touched, even inside an allowed area.
    static let systemPrefixes = [
        "/System", "/bin", "/sbin", "/usr", "/private", "/var", "/etc", "/tmp", "/Library", "/dev", "/cores", "/opt",
        "/Applications/Utilities",
    ]

    /// Folders that may contain deletable items but must never be deleted themselves.
    private var wholeFolders: [URL] {
        let homeFolders = [
            "", "Library", "Library/Caches", "Library/Application Support", "Library/Containers",
            "Library/Group Containers", "Library/Developer", "Library/Logs", "Desktop", "Documents",
            "Downloads", "Movies", "Music", "Pictures", ".Trash",
        ]
        return homeFolders.map { $0.isEmpty ? home : home.appending(path: $0) }
            + [URL(filePath: "/"), URL(filePath: "/Applications"), URL(filePath: "/Users")]
    }

    public func check(_ url: URL) throws(Rejection) {
        guard url.isFileURL, url.path.hasPrefix("/") else { throw .notAbsolute }
        let target = url.standardizedFileURL

        if wholeFolders.contains(where: { $0.standardizedFileURL.pathComponents == target.pathComponents }) {
            throw .wholeFolder
        }
        let inHome = PathRelation.isSameOrInside(target, home)
        if !inHome {
            if Self.systemPrefixes.contains(where: { PathRelation.isSameOrInside(target, URL(filePath: $0)) }) {
                throw .systemLocation
            }
            guard PathRelation.isSameOrInside(target, URL(filePath: "/Applications")) else {
                throw .outsideAllowedAreas
            }
        }

        guard let values = try? target.resourceValues(forKeys: [.isSymbolicLinkKey]) else { throw .missing }
        if values.isSymbolicLink == true { throw .symbolicLink }
    }
}
