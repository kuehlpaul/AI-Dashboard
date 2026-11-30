import OdoCore
import Foundation
import ServiceManagement
import SwiftUI

// `Odo --dump` prints the numbers without starting the menu bar app.
if CommandLine.arguments.contains("--dump") {
    let started = Date()
    let scanner = LogScanner()
    scanner.scan()
    let snap = Snapshot.make(buckets: scanner.buckets, liveRuntimeMs: scanner.liveRuntimeMs())
    func line(_ name: String, _ p: PeriodSummary) {
        print("\(name): \(Format.cost(p.cost)) · \(Format.tokens(p.tokens.total)) Tokens · Runtime \(Format.duration(ms: p.runtimeMs)) · Subagents \(Format.duration(ms: p.subagentMs))")
    }
    line("Heute", snap.today)
    line("Woche", snap.week)
    line("Monat", snap.month)
    for (model, usage) in snap.week.byModel.sorted(by: { $0.value.cost > $1.value.cost }) {
        let t = usage.tokens
        print("  \(model): \(Format.cost(usage.cost)) in=\(t.input) out=\(t.output) w5m=\(t.cacheWrite5m) w1h=\(t.cacheWrite1h) read=\(t.cacheRead)")
    }
    if let limits = Limits.load() {
        print("5h: \(limits.fiveHour.map { "\(Int($0.usedPercentage)) %" } ?? "–") · 7 Tage: \(limits.sevenDay.map { "\(Int($0.usedPercentage)) %" } ?? "–")")
    } else {
        print("Limits: keine Daten")
    }
    print(String(format: "Scan: %.1f s", Date().timeIntervalSince(started)))
    exit(0)
}

// `Odo --render out.png` draws the popover with the current numbers into an image.
// `--period day|week|month` picks the view (default: the stored choice) and
// `--scheme light|dark` the appearance (default: dark). For checking special states,
// `--logs <dir>` reads transcripts from another folder and `--limits <file>` another bridge file.
if let index = CommandLine.arguments.firstIndex(of: "--render"), CommandLine.arguments.count > index + 1 {
    let args = CommandLine.arguments
    func value(_ flag: String) -> String? {
        args.firstIndex(of: flag).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil }
    }
    let scanner = value("--logs").map { LogScanner(root: URL(fileURLWithPath: $0, isDirectory: true)) } ?? LogScanner()
    scanner.scan()
    let snap = Snapshot.make(buckets: scanner.buckets, liveRuntimeMs: scanner.liveRuntimeMs())
    let limits = value("--limits").map { Limits.load(from: URL(fileURLWithPath: $0)) } ?? Limits.load()
    let period = value("--period").flatMap(Period.init(rawValue:))
    let scheme: ColorScheme = value("--scheme") == "light" ? .light : .dark
    let ok = MainActor.assumeIsolated {
        PopoverRenderer.write(snapshot: snap, limits: limits, period: period, scheme: scheme, logsFound: scanner.foundTranscripts, to: URL(fileURLWithPath: args[index + 1]))
    }
    exit(ok ? 0 : 1)
}

// `Odo --login-item status|on|off` reads or sets "Beim Anmelden starten" from the terminal.
if let index = CommandLine.arguments.firstIndex(of: "--login-item") {
    let action = CommandLine.arguments.count > index + 1 ? CommandLine.arguments[index + 1] : "status"
    do {
        if action == "on" { try SMAppService.mainApp.register() }
        if action == "off" { try SMAppService.mainApp.unregister() }
    } catch {
        print("Fehler: \(error.localizedDescription)")
        exit(1)
    }
    let names: [SMAppService.Status: String] = [.enabled: "an", .notRegistered: "aus", .requiresApproval: "wartet auf Freigabe in den Systemeinstellungen", .notFound: "nicht gefunden"]
    print("Beim Anmelden starten: \(names[SMAppService.mainApp.status] ?? "unbekannt")")
    exit(0)
}

OdoApp.main()
