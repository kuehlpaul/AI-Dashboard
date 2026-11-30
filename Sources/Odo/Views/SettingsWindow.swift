import AppKit
import ServiceManagement
import SwiftUI

/// The settings live in their own window, as in any Mac app, and not inside the popover.
@MainActor
enum SettingsWindow {
    private static var window: NSWindow?

    static func show() {
        if window == nil {
            let created = NSWindow(contentViewController: NSHostingController(rootView: SettingsView()))
            created.styleMask = [.titled, .closable]
            created.title = "Odo-Einstellungen"
            created.isReleasedWhenClosed = false
            created.center()
            window = created
        }
        // The app has no Dock icon and is never frontmost by itself.
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

struct SettingsView: View {
    @AppStorage("subscriptionPrice") private var subscriptionPrice = 200.0
    @StateObject private var login = LoginItem()

    var body: some View {
        Form {
            Section {
                Toggle("Beim Anmelden starten", isOn: Binding(
                    get: { login.enabled },
                    set: { login.set($0) }
                ))
                if let error = login.error {
                    Text(error).font(.callout).foregroundStyle(.red)
                }
            }
            Section {
                TextField("Abo-Preis pro Monat ($)", value: $subscriptionPrice, format: .number)
                    .multilineTextAlignment(.trailing)
            } footer: {
                Text("Die Monatsansicht vergleicht den API-Gegenwert mit diesem Betrag. 0 blendet den Vergleich aus.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .formStyle(.grouped)
        .frame(width: 420)
        .fixedSize(horizontal: false, vertical: true)
    }
}

final class LoginItem: ObservableObject {
    @Published private(set) var enabled = SMAppService.mainApp.status == .enabled
    @Published private(set) var error: String?

    func set(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        enabled = SMAppService.mainApp.status == .enabled
    }
}
