import DiskPulseCore
import Foundation
import Observation

/// Keeps the free-space figure in the menu bar current. It only reads disk capacity.
@MainActor
@Observable
final class DiskSpaceMonitor {
    private(set) var volume: VolumeInfo?
    private let read: @Sendable () -> VolumeInfo?
    private var task: Task<Void, Never>?

    init(interval: Duration = .seconds(60), read: @escaping @Sendable () -> VolumeInfo? = { VolumeInfo.current() }) {
        self.read = read
        volume = read()
        task = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: interval)
                self?.refresh()
            }
        }
    }

    isolated deinit {
        task?.cancel()
    }

    func refresh() {
        volume = read()
    }

    var menuBarTitle: String {
        guard let volume else { return "—" }
        return ByteFormat.string(volume.available)
    }
}
