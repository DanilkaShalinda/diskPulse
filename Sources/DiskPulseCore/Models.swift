import Foundation

/// How risky it is to delete an item. The level decides whether the item can be selected at all
/// and what warnings the user sees before deleting it.
public enum RiskLevel: Int, CaseIterable, Comparable, Codable, Sendable {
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
public enum ItemKind: String, CaseIterable, Codable, Sendable {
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
    /// Which running apps count as using this item.
    public let appMatcher: AppMatcher
    /// The open app that is using the item, if any. Items in use can't be selected.
    public private(set) var usedBy: RunningApp?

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
        appMatcher: AppMatcher = .none,
        usedBy: RunningApp? = nil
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
        self.appMatcher = appMatcher
        self.usedBy = usedBy
    }

    /// The same item, with `usedBy` worked out again for the apps running now.
    public func checkingUsage(by runningApps: [RunningApp]) -> ScanItem {
        var copy = self
        copy.usedBy = appMatcher.match(in: runningApps)
        return copy
    }

    /// Why the item is locked, or `nil` if the user can select it.
    public var lockReason: LockReason? {
        if !risk.allowsDeletion { return .protected }
        if let usedBy { return .appOpen(usedBy) }
        return nil
    }

    /// Whether the user may select this item for deletion.
    public var isSelectable: Bool {
        lockReason == nil
    }
}

/// Why an item can't be selected.
public enum LockReason: Hashable, Sendable {
    /// macOS or an app needs the item. It stays locked.
    case protected
    /// An open app is using the item. It unlocks when the app quits.
    case appOpen(RunningApp)

    public var title: String {
        switch self {
        case .protected: "Protected"
        case let .appOpen(app): "\(app.name) is open"
        }
    }

    /// Why it's locked, in plain words.
    public var explanation: String {
        switch self {
        case .protected:
            "macOS or an app needs this. DiskPulse shows it so you know where your space went, "
                + "but it never deletes it."
        case let .appOpen(app):
            "\(app.name) is using these files right now. Deleting them while it runs could make it "
                + "crash or lose data."
        }
    }

    /// What the user can do about it, or `nil` if nothing.
    public var resolution: String? {
        switch self {
        case .protected:
            nil
        case let .appOpen(app):
            "Quit \(app.name). The item unlocks automatically, without scanning again."
        }
    }
}

/// An app that is currently running.
public struct RunningApp: Hashable, Sendable {
    public let name: String
    public let bundleID: String?
    public let processID: Int32

    public init(name: String, bundleID: String?, processID: Int32 = 0) {
        self.name = name
        self.bundleID = bundleID
        self.processID = processID
    }
}

/// Decides which running app, if any, is using an item.
public struct AppMatcher: Hashable, Sendable {
    /// Bundle IDs of apps known to use the item, such as Xcode for DerivedData.
    public let bundleIDs: Set<String>
    /// For folders named after their app, such as "com.spotify.client" or "JetBrains".
    public let entryName: String?

    public static let none = AppMatcher(bundleIDs: [], entryName: nil)

    public init(bundleIDs: Set<String>, entryName: String?) {
        self.bundleIDs = bundleIDs
        self.entryName = entryName
    }

    public func match(in runningApps: [RunningApp]) -> RunningApp? {
        if let app = runningApps.first(where: { $0.bundleID.map(bundleIDs.contains) ?? false }) {
            return app
        }
        guard let entry = entryName?.lowercased() else { return nil }
        return runningApps.first { app in
            if app.name.lowercased() == entry { return true }
            guard let bundleID = app.bundleID?.lowercased() else { return false }
            return bundleID == entry || bundleID.hasPrefix("com.\(entry).")
        }
    }
}
