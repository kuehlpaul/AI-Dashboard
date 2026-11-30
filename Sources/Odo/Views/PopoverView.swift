import OdoCore
import SwiftUI

/// Which stretch of time the summary, the day chart and the model list show.
enum Period: String, CaseIterable {
    case day, week, month

    var label: String {
        switch self {
        case .day: return "Tag"
        case .week: return "Woche"
        case .month: return "Monat"
        }
    }
}

/// The few colors with a meaning. Data is always the same blue, whatever accent color
/// the system uses, so that orange and red can only ever mean "close to the limit".
enum Palette {
    static let data = Color(nsColor: .systemBlue)
    static let warn = Color.orange
    static let critical = Color.red
}

struct PopoverView: View {
    @ObservedObject var store: UsageStore
    /// Fixes the period regardless of the stored choice, for rendering to an image.
    var periodOverride: Period? = nil
    @AppStorage("period") private var storedPeriod = Period.week.rawValue
    @AppStorage("subscriptionPrice") private var subscriptionPrice = 200.0
    private var period: Period { periodOverride ?? Period(rawValue: storedPeriod) ?? .week }

    /// Moves the period one step; the ends do not wrap around.
    private func step(_ offset: Int) {
        let all = Period.allCases
        guard let index = all.firstIndex(of: period), all.indices.contains(index + offset) else { return }
        storedPeriod = all[index + offset].rawValue
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                // The limits describe right now, so they stay above the switcher and never change with it.
                LimitsSection(limits: store.limits, fallback: store.snapshot?.lastFiveHours)
                Divider()
                Picker("Zeitraum", selection: Binding(get: { period }, set: { storedPeriod = $0.rawValue })) {
                    ForEach(Period.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                if let snapshot = store.snapshot {
                    if !store.logsFound {
                        NoLogsNotice()
                    } else {
                        let month = snapshot.generatedAt.formatted(.dateTime.month(.wide))
                        switch period {
                        case .day:
                            PeriodRow(title: "Heute", summary: snapshot.today, subscriptionPrice: nil)
                            UsageChart(bars: snapshot.todayHours, period: .day, now: snapshot.generatedAt)
                            Divider()
                            ModelList(title: "Modelle heute", summary: snapshot.today)
                        case .week:
                            PeriodRow(title: "Diese Woche", summary: snapshot.week, subscriptionPrice: nil)
                            UsageChart(bars: snapshot.days, period: .week, now: snapshot.generatedAt)
                            Divider()
                            ModelList(title: "Modelle diese Woche", summary: snapshot.week)
                        case .month:
                            PeriodRow(title: month, summary: snapshot.month, subscriptionPrice: subscriptionPrice > 0 ? subscriptionPrice : nil)
                            UsageChart(bars: snapshot.monthDays, period: .month, now: snapshot.generatedAt)
                            Divider()
                            ModelList(title: "Modelle im \(month)", summary: snapshot.month)
                        }
                    }
                } else {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Lese Claude-Code-Logs …").foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 24)
                }
            }
            .padding(.horizontal, Layout.inset)
            .padding(.top, Layout.inset)
            .padding(.bottom, 10)
            Divider().padding(.horizontal, Layout.inset)
            // The commands sit at the bottom as menu items, as in the system's own menu bar
            // panels. "…" because the first one opens a window.
            VStack(spacing: 0) {
                MenuRow(title: "Einstellungen …", shortcut: "⌘,") { SettingsWindow.show() }
                    .keyboardShortcut(",", modifiers: .command)
                MenuRow(title: "Odo beenden", shortcut: "⌘Q") { NSApplication.shared.terminate(nil) }
                    .keyboardShortcut("q", modifiers: .command)
            }
            .padding(Layout.menuInset)
        }
        .frame(width: 320)
        .background {
            // Arrow keys switch the period wherever the focus is.
            Group {
                Button("") { step(-1) }.keyboardShortcut(.leftArrow, modifiers: [])
                Button("") { step(1) }.keyboardShortcut(.rightArrow, modifiers: [])
            }
            .opacity(0)
            .accessibilityHidden(true)
        }
        .onAppear { store.refresh() }
    }
}

enum Layout {
    /// Distance of the content from the window edge.
    static let inset: CGFloat = 14
    /// Distance of a menu row's highlight from the window edge. Its text is indented by
    /// the difference, so it lines up with the content above.
    static let menuInset: CGFloat = 5
}

// MARK: - Menu rows

/// A command that looks and behaves like a menu item: full-width highlight under the
/// pointer, the keyboard shortcut on the right.
private struct MenuRow: View {
    let title: String
    let shortcut: String
    let action: () -> Void
    @StateObject private var hover = HoverState()

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title)
                Spacer()
                Text(shortcut).foregroundStyle(.secondary)
            }
            .padding(.horizontal, Layout.inset - Layout.menuInset)
            .padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.primary.opacity(hover.inside ? 0.1 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover.inside = $0 }
        .accessibilityLabel(title.replacingOccurrences(of: " …", with: ""))
    }
}

private final class HoverState: ObservableObject {
    // An ObservableObject instead of @State: with only the Command Line Tools installed,
    // the macro plugin behind @State is missing, while @StateObject still compiles.
    @Published var inside = false
}

/// Shown instead of numbers when the scanner found no transcript at all. Zeros would
/// read as "nothing used", which is a different statement.
private struct NoLogsNotice: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Keine Claude-Code-Logs gefunden").font(.headline)
            Text((LogScanner.defaultRoot.path as NSString).abbreviatingWithTildeInPath)
                .font(.callout.monospaced())
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            Text("Die Zahlen erscheinen, sobald Claude Code hier eine Session protokolliert hat.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 8)
    }
}

// MARK: - Limits

private struct LimitsSection: View {
    let limits: Limits?
    let fallback: PeriodSummary?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let limits {
                // Claude Code reports limits only while it answers. An old value must look old.
                let stale = limits.isStale()
                let age = "Stand: \(Format.ago(limits.updatedAt))"
                if let window = limits.fiveHour {
                    LimitBar(title: "5-Stunden-Fenster", window: window, prominent: true, stale: stale, age: age)
                }
                if let window = limits.sevenDay {
                    LimitBar(title: "Wochenlimit", window: window, prominent: false, stale: stale, age: age)
                }
                Text("\(age) · neu bei jeder Claude-Code-Antwort")
                    .font(.caption)
                    // Tertiary text is too faint to read on a light window.
                    .foregroundStyle(stale || scheme == .light ? HierarchicalShapeStyle.secondary : .tertiary)
            } else {
                Text("5-Stunden-Fenster").font(.headline)
                Text("Claude Code hat noch keinen Limit-Wert geliefert. Er kommt mit der nächsten Antwort in einer Claude-Code-Session.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let fallback {
                    Text("Letzte 5 Stunden lokal: \(Format.cost(fallback.cost)) · \(Format.tokens(fallback.tokens.total)) Tokens")
                        .font(.callout)
                }
            }
        }
    }
}

private struct LimitBar: View {
    let title: String
    let window: Limits.Window
    let prominent: Bool
    let stale: Bool
    let age: String
    @Environment(\.colorScheme) private var scheme

    private var tint: Color {
        if stale { return .secondary }
        switch window.usedPercentage {
        case 90...: return Palette.critical
        case 70...: return Palette.warn
        default: return Palette.data
        }
    }

    private var resetText: String {
        let seconds = window.resetsAt.timeIntervalSinceNow
        if seconds <= 0 { return "zurückgesetzt" }
        if seconds < 24 * 3600 { return "Reset in " + Format.duration(seconds: seconds) }
        return "Reset " + window.resetsAt.formatted(.dateTime.weekday(.abbreviated).hour().minute())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(prominent ? .headline : .callout)
                Spacer()
                Text(Format.percent(window.usedPercentage))
                    .font(prominent ? .title2.weight(.semibold) : .callout.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(stale ? .secondary : .primary)
            }
            // Drawn here in the shape of the system's progress bar. The system one turns gray
            // whenever its window is not the key window, and the color carries meaning here.
            Capsule()
                .fill(Color.primary.opacity(scheme == .light ? 0.12 : 0.14))
                .overlay(alignment: .leading) {
                    GeometryReader { geo in
                        Capsule().fill(tint)
                            .frame(width: max(geo.size.height, geo.size.width * min(max(window.usedPercentage, 0), 100) / 100))
                    }
                }
                .frame(height: prominent ? 6 : 4)
            Text(resetText).font(.caption).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue("\(Int(window.usedPercentage.rounded())) Prozent, \(resetText)" + (stale ? ", \(age)" : ""))
    }
}

// MARK: - Periods

/// Title on the left, the period's API-equivalent as the one big number on the right,
/// the same pattern as a limit bar. Everything else is a secondary line below.
private struct PeriodRow: View {
    let title: String
    let summary: PeriodSummary
    /// Set in the month view only: the monthly price the total is compared with.
    let subscriptionPrice: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.headline)
                Spacer()
                Text(Format.cost(summary.cost))
                    .font(.title2.weight(.semibold))
                    .monospacedDigit()
                    .help("Was diese Nutzung zum API-Listenpreis gekostet hätte. Du zahlst dein Abo, nicht diesen Betrag.")
            }
            if let subscriptionPrice {
                let factor = summary.cost / subscriptionPrice
                Text("\(factor.formatted(.number.precision(.fractionLength(1))))× dein Abo (\(Format.cost(subscriptionPrice)) pro Monat)")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Text("zum API-Preis · \(Format.tokens(summary.tokens.total)) Tokens · \(Format.duration(ms: summary.runtimeMs)) Laufzeit")
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .help("Laufzeit: Zeit, in der Claude Code in der Haupt-Session gearbeitet hat.")
            if summary.subagentMs >= 60_000 {
                Text("zusätzlich \(Format.duration(ms: summary.subagentMs)) Subagents (parallel)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .help("Subagents laufen parallel zur Haupt-Session und zählen deshalb getrennt.")
            }
        }
    }
}

private struct HorizontalLine: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        return path
    }
}

/// One bar per hour (day) or per day (week, month), scaled to the most expensive one.
/// A dashed line marks that bar's height and names its amount, so the others can be read
/// against it. Week bars carry weekday names; day and month bars are labelled every few bars.
private struct UsageChart: View {
    let bars: [DaySummary]
    let period: Period
    let now: Date
    @Environment(\.colorScheme) private var scheme

    private static let barHeight: CGFloat = 44
    private static let labelHeight: CGFloat = 11

    private func label(_ date: Date) -> String {
        switch period {
        case .day:
            let hour = Calendar.current.component(.hour, from: date)
            return hour % 6 == 0 ? "\(hour) Uhr" : ""
        case .week:
            return date.formatted(.dateTime.weekday(.short))
        case .month:
            let day = Calendar.current.component(.day, from: date)
            return day % 7 == 1 ? "\(day)." : ""
        }
    }

    private func name(_ date: Date) -> String {
        if period != .day { return date.formatted(.dateTime.weekday(.wide).day().month()) }
        let hour = Calendar.current.component(.hour, from: date)
        return "\(hour)–\(hour + 1) Uhr"
    }

    private func isCurrent(_ bar: DaySummary) -> Bool {
        Calendar.current.isDate(bar.date, equalTo: now, toGranularity: period == .day ? .hour : .day)
    }

    /// One sentence for VoiceOver instead of up to 31 silent rectangles.
    private var spoken: String {
        guard let peak = bars.max(by: { $0.summary.cost < $1.summary.cost }), peak.summary.cost > 0 else {
            return "Keine Nutzung im Zeitraum."
        }
        var text = "Höchster Wert \(name(peak.date)): \(Format.cost(peak.summary.cost))."
        if let current = bars.first(where: isCurrent) {
            text += " \(period == .day ? "Aktuelle Stunde" : "Heute"): \(Format.cost(current.summary.cost))."
        }
        return text
    }

    var body: some View {
        let peak = bars.map(\.summary.cost).max() ?? 0
        let scale = max(peak, 0.01)
        VStack(alignment: .trailing, spacing: 2) {
            if peak > 0 {
                Text(Format.cost(peak))
                    .font(.caption2)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            HStack(alignment: .bottom, spacing: period == .week ? 6 : 2) {
                ForEach(bars) { bar in
                    let current = isCurrent(bar)
                    let future = bar.date > now
                    VStack(spacing: 3) {
                        RoundedRectangle(cornerRadius: period == .week ? 3 : 1.5)
                            .fill(Palette.data.opacity(current ? 1 : future ? (scheme == .light ? 0.25 : 0.15) : (scheme == .light ? 0.55 : 0.45)))
                            .frame(height: max(2, Self.barHeight * bar.summary.cost / scale))
                            .frame(maxWidth: .infinity)
                        // The label may be wider than a thin bar, so it must not set the column width.
                        Color.clear
                            .frame(height: Self.labelHeight)
                            .overlay(alignment: period == .week ? .center : .leading) {
                                Text(label(bar.date))
                                    .font(.caption2)
                                    .foregroundStyle(current ? .primary : .secondary)
                                    .fixedSize()
                            }
                    }
                    .help("\(name(bar.date)): \(Format.cost(bar.summary.cost)) · \(Format.tokens(bar.summary.tokens.total)) Tokens · \(Format.duration(ms: bar.summary.runtimeMs))")
                }
            }
            // Exactly as tall as the tallest bar plus its label, so the line sits on that bar's top.
            .frame(height: Self.barHeight + 3 + Self.labelHeight, alignment: .bottom)
            .background(alignment: .top) {
                if peak > 0 {
                    HorizontalLine()
                        .stroke(Color.primary.opacity(scheme == .light ? 0.3 : 0.2), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                        .frame(height: 1)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Verlauf")
        .accessibilityValue(spoken)
    }
}

private struct ModelList: View {
    let title: String
    let summary: PeriodSummary

    var body: some View {
        let models = summary.byModel.sorted { $0.value.cost > $1.value.cost }
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            if models.isEmpty {
                Text("Noch keine Nutzung.").font(.callout).foregroundStyle(.secondary)
            }
            ForEach(models, id: \.key) { model, usage in
                HStack {
                    Text(Format.modelName(model) + (usage.estimated ? " *" : ""))
                    Spacer()
                    Text(Format.tokens(usage.tokens.total)).foregroundStyle(.secondary)
                    Text(Format.cost(usage.cost)).frame(width: 72, alignment: .trailing)
                }
                .font(.callout)
                .monospacedDigit()
                .help("Input \(Format.tokens(usage.tokens.input)) · Output \(Format.tokens(usage.tokens.output)) · Cache-Write \(Format.tokens(usage.tokens.cacheWrite5m + usage.tokens.cacheWrite1h)) · Cache-Read \(Format.tokens(usage.tokens.cacheRead))")
            }
            if summary.hasEstimatedPrices {
                Text("* Preis unbekannt, nach Modellfamilie geschätzt")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
