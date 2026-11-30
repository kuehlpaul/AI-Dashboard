import OdoCore
import AppKit
import Combine
import SwiftUI

/// The menu bar item and its menu. A real `NSMenu` rather than a window of our own, so
/// that shape, material, margins and the highlight of the commands are the system's.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let store = UsageStore()
    private var statusItem: NSStatusItem?
    private var content: NSHostingView<PopoverView>?
    private var observers: Set<AnyCancellable> = []
    private var menuIsOpen = false
    private var modelsExpanded = UserDefaults.standard.bool(forKey: "modelsExpanded")
    private var resize: (timer: Timer, target: NSSize)?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.imagePosition = .imageLeading
        let host = NSHostingView(rootView: PopoverView(store: store))

        let menu = NSMenu()
        menu.delegate = self
        let dashboard = NSMenuItem()
        dashboard.view = host
        menu.addItem(dashboard)
        menu.addItem(.separator())
        // "…" because the command opens a window.
        let settings = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        menu.addItem(NSMenuItem(title: "Quit Odo", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        item.menu = menu

        statusItem = item
        content = host
        update()

        // Both publish before the value changes, so read it one turn later.
        store.objectWillChange
            .merge(with: NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification).map { _ in })
            .sink { [weak self] in DispatchQueue.main.async { self?.update() } }
            .store(in: &observers)
    }

    func menuWillOpen(_ menu: NSMenu) {
        store.refresh()
        update()
        menuIsOpen = true
    }

    func menuDidClose(_ menu: NSMenu) {
        menuIsOpen = false
    }

    @objc private func openSettings() {
        SettingsWindow.show()
    }

    /// Redraws the menu bar item and fits the menu to its content, which changes height
    /// with the period and the number of models.
    private func update() {
        if let button = statusItem?.button {
            if let limits = store.limits, let window = limits.fiveHour {
                // A value older than half an hour is drawn fainter: it may no longer be true.
                button.image = RingImage.make(fraction: window.usedPercentage / 100, dimmed: limits.isStale())
                button.title = Format.percent(window.usedPercentage)
            } else {
                // Without a limit: the local API-equivalent of the last five hours.
                button.image = NSImage(systemSymbolName: "gauge.with.dots.needle.33percent", accessibilityDescription: "Odo")
                button.title = store.snapshot.map { Format.cost($0.lastFiveHours.cost) } ?? ""
            }
        }
        if let content {
            let size = content.fittingSize
            let expanded = UserDefaults.standard.bool(forKey: "modelsExpanded")
            let toggled = expanded != modelsExpanded
            modelsExpanded = expanded
            // Opening or closing the model list in front of the user glides. Everything else
            // (another period, new numbers) swaps its content at once, so the height does too.
            if toggled, menuIsOpen, size != content.frame.size {
                glide(content, to: size)
            } else if resize?.target != size {
                resize?.timer.invalidate()
                resize = nil
                if size != content.frame.size { content.setFrameSize(size) }
            }
        }
    }

    /// Moves the menu item's height to `target` in step with the fade of the rows.
    private func glide(_ view: NSView, to target: NSSize) {
        resize?.timer.invalidate()
        let from = view.frame.height
        let started = CACurrentMediaTime()
        let timer = Timer(timeInterval: 1.0 / 120, repeats: true) { [weak self, weak view] timer in
            MainActor.assumeIsolated {
                let t = min(1, (CACurrentMediaTime() - started) / Layout.disclosureDuration)
                // Ease in and out, like the fade.
                let eased = t * t * (3 - 2 * t)
                view?.setFrameSize(NSSize(width: target.width, height: (from + (target.height - from) * eased).rounded()))
                if t >= 1 {
                    timer.invalidate()
                    self?.resize = nil
                }
            }
        }
        // A menu runs the run loop in its own mode, in which a default timer would not fire.
        RunLoop.main.add(timer, forMode: .common)
        resize = (timer, target)
    }
}

enum RingImage {
    static func make(fraction: Double, dimmed: Bool = false) -> NSImage {
        let clamped = min(max(fraction, 0), 1)
        let image = NSImage(size: NSSize(width: 16, height: 16), flipped: false) { rect in
            let lineWidth: CGFloat = 2.5
            let center = NSPoint(x: rect.midX, y: rect.midY)
            let radius = rect.width / 2 - lineWidth / 2 - 0.5

            let track = NSBezierPath()
            track.appendArc(withCenter: center, radius: radius, startAngle: 0, endAngle: 360)
            track.lineWidth = lineWidth
            NSColor.black.withAlphaComponent(dimmed ? 0.14 : 0.28).setStroke()
            track.stroke()

            if clamped > 0 {
                let arc = NSBezierPath()
                arc.appendArc(withCenter: center, radius: radius, startAngle: 90, endAngle: 90 - 360 * clamped, clockwise: true)
                arc.lineWidth = lineWidth
                arc.lineCapStyle = .round
                NSColor.black.withAlphaComponent(dimmed ? 0.5 : 1).setStroke()
                arc.stroke()
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}
