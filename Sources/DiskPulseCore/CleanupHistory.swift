import Foundation

/// What happened to one item in a cleanup.
public enum CleanupOutcome: Codable, Hashable, Sendable {
    case movedToTrash(trashPath: String?)
    case failed(reason: String)
}

/// A permanent record of one cleanup the user confirmed: what was moved to the Trash, where it went,
/// and what couldn't be moved.
public struct CleanupRecord: Codable, Identifiable, Hashable, Sendable {
    public struct Entry: Codable, Hashable, Sendable {
        public let name: String
        public let owner: String
        public let kind: ItemKind
        public let risk: RiskLevel
        public let size: Int64
        /// Where the item was before it was moved.
        public let originalPath: String
        public let outcome: CleanupOutcome

        public init(
            name: String,
            owner: String,
            kind: ItemKind,
            risk: RiskLevel,
            size: Int64,
            originalPath: String,
            outcome: CleanupOutcome
        ) {
            self.name = name
            self.owner = owner
            self.kind = kind
            self.risk = risk
            self.size = size
            self.originalPath = originalPath
            self.outcome = outcome
        }

        public var wasMoved: Bool {
            if case .movedToTrash = outcome { return true }
            return false
        }
    }

    public let id: UUID
    public let date: Date
    public let entries: [Entry]

    public init(id: UUID = UUID(), date: Date, entries: [Entry]) {
        self.id = id
        self.date = date
        self.entries = entries
    }

    public init(report: CleanupReport, id: UUID = UUID()) {
        func entry(_ item: ScanItem, _ outcome: CleanupOutcome) -> Entry {
            Entry(
                name: item.name,
                owner: item.owner,
                kind: item.kind,
                risk: item.risk,
                size: item.size,
                originalPath: item.url.path,
                outcome: outcome
            )
        }
        self.init(
            id: id,
            date: report.date,
            entries: report.moved.map { entry($0.item, .movedToTrash(trashPath: $0.trashURL?.path)) }
                + report.failed.map { entry($0.item, .failed(reason: $0.reason)) }
        )
    }

    public var movedCount: Int {
        entries.filter(\.wasMoved).count
    }

    public var failedCount: Int {
        entries.count - movedCount
    }

    public var movedSize: Int64 {
        entries.filter(\.wasMoved).reduce(0) { $0 + $1.size }
    }
}

/// Keeps the cleanup history.
public protocol HistoryStoring: Sendable {
    /// All records, newest first.
    func load() async throws -> [CleanupRecord]
    func append(_ record: CleanupRecord) async throws
    func clear() async throws
}

/// Stores the history as JSON in Application Support. Only DiskPulse's own log file is written;
/// clearing the history never touches the items themselves.
public actor FileHistoryStore: HistoryStoring {
    private let url: URL

    public static var defaultURL: URL {
        URL.applicationSupportDirectory.appending(path: "DiskPulse/cleanup-history.json")
    }

    public init(url: URL = FileHistoryStore.defaultURL) {
        self.url = url
    }

    public func load() throws -> [CleanupRecord] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        let records = try Self.decoder.decode([CleanupRecord].self, from: Data(contentsOf: url))
        return records.sorted { $0.date > $1.date }
    }

    public func append(_ record: CleanupRecord) throws {
        try save(load() + [record])
    }

    public func clear() throws {
        try save([])
    }

    private func save(_ records: [CleanupRecord]) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Self.encoder.encode(records.sorted { $0.date < $1.date }).write(to: url, options: .atomic)
    }

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
}

/// Turns the history into reports the user can save or share.
public enum HistoryReport {
    /// One row per item, for Numbers or Excel.
    public static func csv(_ records: [CleanupRecord]) -> String {
        let header = [
            "Date", "Item", "Owner", "Type", "Risk", "Size (bytes)", "Size", "Result", "Original location",
            "Trash location or reason",
        ]
        let rows = records.sorted { $0.date < $1.date }.flatMap { record in
            record.entries.map { entry in
                let (result, detail) = describe(entry.outcome)
                return [
                    record.date.ISO8601Format(), entry.name, entry.owner, entry.kind.title, entry.risk.title,
                    String(entry.size), ByteFormat.string(entry.size), result, entry.originalPath, detail,
                ]
            }
        }
        return ([header] + rows).map { $0.map(escape).joined(separator: ",") }.joined(separator: "\n") + "\n"
    }

    /// A readable summary, newest cleanup first.
    public static func text(_ records: [CleanupRecord], generated: Date = .now) -> String {
        let sorted = records.sorted { $0.date > $1.date }
        let total = sorted.reduce(Int64(0)) { $0 + $1.movedSize }
        var lines = [
            "DiskPulse cleanup report",
            "Generated \(generated.formatted(date: .long, time: .shortened))",
            "\(sorted.count) \(sorted.count == 1 ? "cleanup" : "cleanups"), "
                + "\(ByteFormat.string(total)) moved to the Trash in total",
            "",
        ]
        for record in sorted {
            lines.append(
                "\(record.date.formatted(date: .abbreviated, time: .shortened)): "
                    + "\(record.movedCount) moved (\(ByteFormat.string(record.movedSize)))"
                    + (record.failedCount > 0 ? ", \(record.failedCount) failed" : "")
            )
            for entry in record.entries {
                let (result, detail) = describe(entry.outcome)
                lines.append(
                    "  • \(entry.name) [\(entry.risk.title), \(entry.kind.title)] \(ByteFormat.string(entry.size)): "
                        + "\(result). \(entry.originalPath)" + (detail.isEmpty ? "" : " → \(detail)")
                )
            }
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }

    private static func describe(_ outcome: CleanupOutcome) -> (String, String) {
        switch outcome {
        case let .movedToTrash(path): ("Moved to Trash", path ?? "")
        case let .failed(reason): ("Not moved", reason)
        }
    }

    private static func escape(_ field: String) -> String {
        guard field.contains(where: { [",", "\"", "\n", "\r"].contains($0) }) else { return field }
        return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}

/// Keeps the history in memory only. Used by tests and the screenshot demo.
public actor InMemoryHistoryStore: HistoryStoring {
    private var records: [CleanupRecord]

    public init(records: [CleanupRecord] = []) {
        self.records = records
    }

    public func load() -> [CleanupRecord] {
        records.sorted { $0.date > $1.date }
    }

    public func append(_ record: CleanupRecord) {
        records.append(record)
    }

    public func clear() {
        records = []
    }
}
