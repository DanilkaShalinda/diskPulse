import Foundation

@testable import DiskPulseCore

/// A throwaway home folder for tests, deleted when the value is released.
final class TemporaryHome {
    let url: URL

    init() throws {
        url =
            FileManager.default.temporaryDirectory
            .appending(path: "DiskPulseTests-\(UUID().uuidString)", directoryHint: .isDirectory)
            .standardizedFileURL
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: url)
    }

    /// Creates a file of `bytes` bytes (and any missing folders) and returns its URL.
    @discardableResult
    func file(_ path: String, bytes: Int = 4096) throws -> URL {
        let file = url.appending(path: path)
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data(repeating: 7, count: bytes).write(to: file)
        return file
    }

    @discardableResult
    func folder(_ path: String) throws -> URL {
        let folder = url.appending(path: path, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }
}

extension ScanItem {
    static func fixture(
        url: URL,
        risk: RiskLevel = .safe,
        size: Int64 = 1_000,
        usedBy: RunningApp? = nil
    ) -> ScanItem {
        ScanItem(
            url: url,
            name: url.lastPathComponent,
            owner: "Test",
            kind: .cache,
            risk: risk,
            whatItIs: "Test data.",
            ifDeleted: "Nothing.",
            size: size,
            lastModified: nil,
            ruleID: "test",
            usedBy: usedBy
        )
    }
}

extension RuleCatalog {
    /// Rules that only look inside the home folder, so tests never depend on the real system.
    static var homeOnly: [CleanupRule] {
        all.filter { rule in
            switch rule.target {
            case let .folder(path), let .eachChild(path, _), let .matching(path, _, _):
                path.hasPrefix("~")
            }
        }
    }
}

/// Records instead of moving anything.
final class RecordingRemover: FileRemoving, @unchecked Sendable {
    private let lock = NSLock()
    private var urls: [URL] = []
    let failing: Set<URL>

    init(failing: Set<URL> = []) {
        self.failing = failing
    }

    var removed: [URL] {
        lock.withLock { urls }
    }

    func moveToTrash(_ url: URL) throws -> URL? {
        if failing.contains(url) { throw CocoaError(.fileWriteNoPermission) }
        lock.withLock { urls.append(url) }
        return URL(filePath: "/Trash/" + url.lastPathComponent)
    }
}
