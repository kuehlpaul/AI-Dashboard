import OdoCore
import Combine
import Foundation

/// Owns the scanner and publishes fresh numbers to the UI. Use from the main thread.
final class UsageStore: ObservableObject {
    @Published private(set) var snapshot: Snapshot?
    @Published private(set) var limits: Limits?
    /// False when the scanner saw no transcript at all; the numbers are then not zeros but unknown.
    @Published private(set) var logsFound = true

    private let scanner = LogScanner()
    private let queue = DispatchQueue(label: "Odo.scan", qos: .utility)
    private var watcher: FileWatcher?
    private var timer: Timer?
    private var scanning = false
    private var pending = false
    private let isStatic: Bool

    /// Fixed values without scanning or watching, for rendering the popover to an image.
    init(snapshot: Snapshot, limits: Limits?, logsFound: Bool = true) {
        self.snapshot = snapshot
        self.limits = limits
        self.logsFound = logsFound
        isStatic = true
    }

    init() {
        isStatic = false
        let supportDir = Limits.defaultFile.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: supportDir, withIntermediateDirectories: true)
        watcher = FileWatcher(paths: [LogScanner.defaultRoot.path, supportDir.path]) { [weak self] in
            self?.refresh()
        }
        // The timer keeps "reset in ..." and the running turn current when no file changes.
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            self?.refresh()
        }
        refresh()
    }

    func refresh() {
        guard !isStatic else { return }
        limits = Limits.merge(new: Limits.load(), previous: limits)
        guard !scanning else {
            pending = true
            return
        }
        scanning = true
        queue.async { [scanner] in
            scanner.scan()
            let snap = Snapshot.make(buckets: scanner.buckets, liveRuntimeMs: scanner.liveRuntimeMs())
            let found = scanner.foundTranscripts
            DispatchQueue.main.async {
                self.snapshot = snap
                self.logsFound = found
                self.scanning = false
                if self.pending {
                    self.pending = false
                    self.refresh()
                }
            }
        }
    }
}
