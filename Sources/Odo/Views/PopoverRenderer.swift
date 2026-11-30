import OdoCore
import AppKit
import SwiftUI

/// Draws the popover into a PNG, so the layout can be checked without opening the menu.
@MainActor
enum PopoverRenderer {
    static func write(snapshot: Snapshot, limits: Limits?, period: Period? = nil, modelsExpanded: Bool? = nil, scheme: ColorScheme = .dark, logsFound: Bool = true, to url: URL) -> Bool {
        let store = UsageStore(snapshot: snapshot, limits: limits, logsFound: logsFound)
        // The view is hosted in a real window that never comes on screen: system controls
        // (the segmented picker) are AppKit views, which `ImageRenderer` leaves out.
        // The image shows the part above the menu commands. The real one sits on the menu's
        // material; here an opaque window color stands in.
        _ = NSApplication.shared
        let view = PopoverView(store: store, periodOverride: period, modelsExpandedOverride: modelsExpanded)
            .background(Color(nsColor: .windowBackgroundColor))
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        window.contentView = host
        window.setContentSize(host.fittingSize)
        host.layoutSubtreeIfNeeded()
        guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return false }
        host.cacheDisplay(in: host.bounds, to: bitmap)
        guard let png = bitmap.representation(using: .png, properties: [:]) else { return false }
        return (try? png.write(to: url)) != nil
    }
}
