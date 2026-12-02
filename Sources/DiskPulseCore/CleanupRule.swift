import Foundation

/// Describes one place on disk that DiskPulse knows about: where it is, what it holds and how risky
/// it is to delete. DiskPulse only ever reports items found through these rules.
public struct CleanupRule: Identifiable, Sendable {
    public enum Target: Sendable, Equatable {
        /// The folder itself is one item.
        case folder(String)
        /// Each entry inside the folder is a separate item, if it's at least `minimumSize` bytes.
        case eachChild(of: String, minimumSize: Int64 = 0)
        /// Entries in `directory` whose names start with `prefix` and end with `suffix`.
        case matching(directory: String, prefix: String, suffix: String)
    }

    /// Limits which entries an `eachChild` target reports.
    public enum ChildFilter: Sendable, Equatable {
        case all
        case prefixed(String)
        case notPrefixed(String)

        func accepts(_ name: String) -> Bool {
            switch self {
            case .all: true
            case let .prefixed(prefix): name.hasPrefix(prefix)
            case let .notPrefixed(prefix): !name.hasPrefix(prefix)
            }
        }
    }

    public let id: String
    /// Display name for single-folder rules. For per-entry rules each item uses the entry's name.
    public let name: String
    /// The owning app or tool. `nil` means "use the entry's name", for per-entry rules.
    public let owner: String?
    public let kind: ItemKind
    public let risk: RiskLevel
    /// May contain `{name}`, which is replaced with the item's name.
    public let whatItIs: String
    /// May contain `{name}`, which is replaced with the item's name.
    public let ifDeleted: String
    public let target: Target
    public let childFilter: ChildFilter
    /// Entry names a per-entry rule skips, because another rule covers them.
    public let excluding: Set<String>
    /// Bundle IDs of apps that use this data. While one of them runs, the item can't be selected.
    public let bundleIDs: Set<String>

    public init(
        id: String,
        name: String,
        owner: String?,
        kind: ItemKind,
        risk: RiskLevel,
        whatItIs: String,
        ifDeleted: String,
        target: Target,
        childFilter: ChildFilter = .all,
        excluding: Set<String> = [],
        bundleIDs: Set<String> = []
    ) {
        self.id = id
        self.name = name
        self.owner = owner
        self.kind = kind
        self.risk = risk
        self.whatItIs = whatItIs
        self.ifDeleted = ifDeleted
        self.target = target
        self.childFilter = childFilter
        self.excluding = excluding
        self.bundleIDs = bundleIDs
    }

    /// Fills `{name}` in one of the rule's texts.
    public func text(_ template: String, name: String) -> String {
        template.replacingOccurrences(of: "{name}", with: name)
    }
}

extension String {
    /// Expands a leading `~` against `home`. Other paths must be absolute.
    func expandingTilde(home: URL) -> URL {
        if self == "~" { return home }
        if hasPrefix("~/") {
            return home.appending(path: String(dropFirst(2)), directoryHint: .isDirectory)
        }
        return URL(filePath: self, directoryHint: .isDirectory)
    }
}
