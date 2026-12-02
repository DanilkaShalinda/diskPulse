import Foundation

/// How risky it is to delete an item. The level decides whether the item can be selected at all
/// and what warnings the user sees before deleting it.
public enum RiskLevel: Int, CaseIterable, Comparable, Sendable {
    /// Rebuilt automatically. Nothing is lost.
    case safe
    /// Safe, but has a cost: a re-download, a rebuild or a slower first launch.
    case caution
    /// Might contain something the user wants to keep.
    case risky
    /// Needed by macOS or another app. Shown for information only and can never be selected.
    case protected

    public static func < (lhs: RiskLevel, rhs: RiskLevel) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    /// Only `protected` items can never be deleted.
    public var allowsDeletion: Bool {
        self != .protected
    }

    public var title: String {
        switch self {
        case .safe: "Safe"
        case .caution: "Caution"
        case .risky: "Risky"
        case .protected: "Protected"
        }
    }

    public var summary: String {
        switch self {
        case .safe: "Rebuilt automatically. Nothing is lost."
        case .caution: "Safe to delete, but something will need to be downloaded or rebuilt again."
        case .risky: "May contain files you want to keep. Check before deleting."
        case .protected: "Needed by macOS or an app. DiskPulse won't delete it."
        }
    }
}

/// What kind of data an item is.
public enum ItemKind: String, CaseIterable, Sendable {
    case cache
    case log
    case developer
    case backup
    case installer
    case appData
    case userFile
    case system

    public var title: String {
        switch self {
        case .cache: "Caches"
        case .log: "Logs"
        case .developer: "Developer"
        case .backup: "Backups"
        case .installer: "Installers"
        case .appData: "App data"
        case .userFile: "Your files"
        case .system: "System"
        }
    }

    /// SF Symbol name used in the UI.
    public var symbol: String {
        switch self {
        case .cache: "archivebox"
        case .log: "doc.text"
        case .developer: "hammer"
        case .backup: "externaldrive"
        case .installer: "shippingbox"
        case .appData: "square.stack.3d.up"
        case .userFile: "person.crop.circle"
        case .system: "gearshape.2"
        }
    }
}

/// One file or folder found by a scan, with everything the user needs to decide about it.
public struct ScanItem: Identifiable, Hashable, Sendable {
    public var id: URL { url }
    public let url: URL
    public let name: String
    /// The app or tool the data belongs to, such as "Xcode" or "Gradle".
    public let owner: String
    public let kind: ItemKind
    public let risk: RiskLevel
    /// Plain-language description of what this is.
    public let whatItIs: String
    /// Plain-language description of what happens if the user deletes it.
    public let ifDeleted: String
    /// Space on disk, in bytes.
    public let size: Int64
    /// The most recent modification of anything inside the item.
    public let lastModified: Date?
    public let ruleID: String
    /// Set when an app that owns the item is running. Items in use can't be selected.
    public let inUseBy: String?

    public init(
        url: URL,
        name: String,
        owner: String,
        kind: ItemKind,
        risk: RiskLevel,
        whatItIs: String,
        ifDeleted: String,
        size: Int64,
        lastModified: Date?,
        ruleID: String,
        inUseBy: String? = nil
    ) {
        self.url = url
        self.name = name
        self.owner = owner
        self.kind = kind
        self.risk = risk
        self.whatItIs = whatItIs
        self.ifDeleted = ifDeleted
        self.size = size
        self.lastModified = lastModified
        self.ruleID = ruleID
        self.inUseBy = inUseBy
    }

    /// Whether the user may select this item for deletion.
    public var isSelectable: Bool {
        risk.allowsDeletion && inUseBy == nil
    }

    /// Why the item can't be selected, or `nil` if it can.
    public var notSelectableReason: String? {
        if !risk.allowsDeletion { return risk.summary }
        if let inUseBy { return "\(inUseBy) is open. Quit it first, then scan again." }
        return nil
    }
}

/// An app that is currently running.
public struct RunningApp: Hashable, Sendable {
    public let name: String
    public let bundleID: String?

    public init(name: String, bundleID: String?) {
        self.name = name
        self.bundleID = bundleID
    }
}
