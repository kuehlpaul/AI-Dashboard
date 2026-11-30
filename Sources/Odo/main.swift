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
        print("\(name): \(Format.cost(p.cost)) · \(Format.tokens(p.tokens.total)) tokens · Runtime \(Format.duration(ms: p.runtimeMs)) · Subagents \(Format.duration(ms: p.subagentMs))")
    }
    line("Today", snap.today)
    line("Week", snap.week)
    line("Month", snap.month)
    for (model, usage) in snap.week.byModel.sorted(by: { $0.value.cost > $1.value.cost }) {
        let t = usage.tokens
        print("  \(model): \(Format.cost(usage.cost)) in=\(t.input) out=\(t.output) w5m=\(t.cacheWrite5m) w1h=\(t.cacheWrite1h) read=\(t.cacheRead)")
    }
    if let limits = Limits.load() {
        print("5h: \(limits.fiveHour.map { "\(Int($0.usedPercentage))%" } ?? "–") · 7 days: \(limits.sevenDay.map { "\(Int($0.usedPercentage))%" } ?? "–")")
    } else {
        print("Limits: no data")
    }
    print(String(format: "Scan: %.1f s", Date().timeIntervalSince(started)))
    exit(0)
}

// `Odo --render out.png` draws the popover with the current numbers into an image.
// `--period day|week|month` picks the view (default: the stored choice) and
// `--scheme light|dark` the appearance (default: dark) and `--models open|closed` the model
// list (default: the stored choice). For checking special states,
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
    let modelsExpanded = value("--models").map { $0 == "open" }
    let ok = MainActor.assumeIsolated {
        PopoverRenderer.write(snapshot: snap, limits: limits, period: period, modelsExpanded: modelsExpanded, scheme: scheme, logsFound: scanner.foundTranscripts, to: URL(fileURLWithPath: args[index + 1]))
    }
    exit(ok ? 0 : 1)
}

// `Odo --login-item status|on|off` reads or sets "Launch at login" from the terminal.
if let index = CommandLine.arguments.firstIndex(of: "--login-item") {
    let action = CommandLine.arguments.count > index + 1 ? CommandLine.arguments[index + 1] : "status"
    do {
        if action == "on" { try SMAppService.mainApp.register() }
        if action == "off" { try SMAppService.mainApp.unregister() }
    } catch {
        print("Error: \(error.localizedDescription)")
        exit(1)
    }
    let names: [SMAppService.Status: String] = [.enabled: "on", .notRegistered: "off", .requiresApproval: "waiting for approval in System Settings", .notFound: "not found"]
    print("Launch at login: \(names[SMAppService.mainApp.status] ?? "unknown")")
    exit(0)
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    // No Dock icon, no app menu: the menu bar item is the whole app.
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
}
