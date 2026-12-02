import AppKit
import DiskPulseCore
import SwiftUI

@main
struct DiskPulseApp: App {
    @State private var model: ScanViewModel
    @State private var diskSpace = DiskSpaceMonitor()

    init() {
        var pathGuard = PathGuard()
        var scanner: any Scanning = DiskScanner(runningApps: { RunningApps.current() })
        var historyStore: any HistoryStoring = FileHistoryStore()
        var volumeProvider: @Sendable () -> VolumeInfo? = { VolumeInfo.current() }
        #if DEBUG
            if DemoScanner.isRequested {
                GlassStyle.isEnabled = !ProcessInfo.processInfo.arguments.contains("-demo-snapshot")
                scanner = DemoScanner()
                pathGuard = PathGuard(home: DemoScanner.home)
                historyStore = DemoScanner.historyStore
                volumeProvider = { DemoScanner.volume }
            }
        #endif
        _model = State(
            initialValue: ScanViewModel(
                scanner: scanner,
                cleaner: Cleaner(remover: TrashRemover(), pathGuard: pathGuard),
                pathGuard: pathGuard,
                historyStore: historyStore,
                runningApps: { RunningApps.current() },
                volumeProvider: volumeProvider
            )
        )
    }

    var body: some Scene {
        Window("DiskPulse", id: WindowID.main) {
            ContentView(model: model)
                .frame(minWidth: 900, minHeight: 560)
        }
        .defaultSize(width: 1180, height: 720)
        .windowToolbarStyle(.unified)

        MenuBarExtra {
            MenuBarView(diskSpace: diskSpace)
        } label: {
            Label(diskSpace.menuBarTitle, systemImage: "internaldrive")
                .labelStyle(.titleAndIcon)
        }
        .menuBarExtraStyle(.window)
    }
}

enum WindowID {
    static let main = "main"
}

/// Running apps, so that DiskPulse can keep their files from being selected.
enum RunningApps {
    static func current() -> [RunningApp] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .map {
                RunningApp(
                    name: $0.localizedName ?? $0.bundleIdentifier ?? "An app",
                    bundleID: $0.bundleIdentifier,
                    processID: $0.processIdentifier
                )
            }
    }

    /// Asks an app to quit, the same as choosing Quit in its menu. The app may ask to save first.
    @MainActor
    static func quit(_ app: RunningApp) {
        NSRunningApplication(processIdentifier: app.processID)?.terminate()
    }

    /// Fires whenever an app launches or quits.
    @MainActor
    static func changes() -> AsyncStream<Void> {
        AsyncStream { continuation in
            let center = NSWorkspace.shared.notificationCenter
            let names = [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification]
            let tokens = names.map { name in
                center.addObserver(forName: name, object: nil, queue: .main) { _ in continuation.yield() }
            }
            let box = ObserverTokens(tokens)
            continuation.onTermination = { _ in box.remove(from: center) }
        }
    }
}

/// Holds notification observers so they can be removed when the stream ends.
private final class ObserverTokens: @unchecked Sendable {
    private let tokens: [any NSObjectProtocol]

    init(_ tokens: [any NSObjectProtocol]) {
        self.tokens = tokens
    }

    func remove(from center: NotificationCenter) {
        tokens.forEach(center.removeObserver)
    }
}

enum SystemLinks {
    static let fullDiskAccess = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles"
    )

    static var trash: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: ".Trash")
    }
}
