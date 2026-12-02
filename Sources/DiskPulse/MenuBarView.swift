import AppKit
import DiskPulseCore
import SwiftUI

/// The menu bar panel: free space at a glance, and a way into the app. It never cleans anything.
struct MenuBarView: View {
    let diskSpace: DiskSpaceMonitor
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("DiskPulse")
                .font(.headline)
            if let volume = diskSpace.volume {
                Text("\(ByteFormat.string(volume.available)) free of \(ByteFormat.string(volume.total))")
                ProgressView(value: volume.usedFraction)
                    .tint(volume.usedFraction > 0.9 ? .orange : .accentColor)
            } else {
                Text("Disk space unavailable")
                    .foregroundStyle(.secondary)
            }
            Divider()
            Button("Open DiskPulse…") {
                openWindow(id: WindowID.main)
                NSApp.activate()
            }
            Button("Quit DiskPulse") { NSApp.terminate(nil) }
                .keyboardShortcut("q")
        }
        .buttonStyle(.plain)
        .padding(14)
        .frame(width: 260)
        .onAppear { diskSpace.refresh() }
    }
}
