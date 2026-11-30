import OdoCore
import AppKit
import SwiftUI

struct OdoApp: App {
    @StateObject private var store = UsageStore()

    var body: some Scene {
        MenuBarExtra {
            PopoverView(store: store)
        } label: {
            MenuBarLabel(store: store)
        }
        .menuBarExtraStyle(.window)
    }
}

/// Ring plus percentage of the five-hour window. Falls back to the local
/// API-equivalent of the last five hours if Claude Code reports no limit.
struct MenuBarLabel: View {
    @ObservedObject var store: UsageStore

    var body: some View {
        if let limits = store.limits, let window = limits.fiveHour {
            // A value older than half an hour is drawn fainter: it may no longer be true.
            Image(nsImage: RingImage.make(fraction: window.usedPercentage / 100, dimmed: limits.isStale()))
            Text(Format.percent(window.usedPercentage))
        } else if let snapshot = store.snapshot {
            Image(systemName: "gauge.with.dots.needle.33percent")
            Text(Format.cost(snapshot.lastFiveHours.cost))
        } else {
            Image(systemName: "gauge.with.dots.needle.33percent")
        }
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
