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
        var volumeProvider: @Sendable () -> VolumeInfo? = { VolumeInfo.current() }
        #if DEBUG
            if DemoScanner.isRequested {
                scanner = DemoScanner()
                pathGuard = PathGuard(home: DemoScanner.home)
                volumeProvider = { DemoScanner.volume }
            }
        #endif
        _model = State(
            initialValue: ScanViewModel(
                scanner: scanner,
                cleaner: Cleaner(remover: TrashRemover(), pathGuard: pathGuard),
                pathGuard: pathGuard,
                volumeProvider: volumeProvider
            )
        )
    }

    var body: some Scene {
        Window("DiskPulse", id: WindowID.main) {
            ContentView(model: model)
                .frame(minWidth: 820, minHeight: 540)
        }
        .defaultSize(width: 980, height: 660)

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
                RunningApp(name: $0.localizedName ?? $0.bundleIdentifier ?? "An app", bundleID: $0.bundleIdentifier)
            }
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
