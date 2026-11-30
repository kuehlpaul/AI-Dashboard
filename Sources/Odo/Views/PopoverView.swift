import OdoCore
import SwiftUI

/// Which stretch of time the summary, the chart and the model list show.
enum Period: String, CaseIterable {
    case day, week, month

    var label: String {
        switch self {
        case .day: return "Day"
        case .week: return "Week"
        case .month: return "Month"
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

enum Layout {
    static let width: CGFloat = 300
    /// Where the system's own menu items start their text, so the content lines up with them.
    static let inset: CGFloat = 16
    /// How long the model list takes to open or close. The menu's height follows in the same time.
    static let disclosureDuration: TimeInterval = 0.22
}

/// The part of the menu above "Settings…". It is shown as one menu item, so the
/// system draws the window around it: shape, material and margins are the menu's own.
struct PopoverView: View {
    @ObservedObject var store: UsageStore
    /// Fixes the period regardless of the stored choice, for rendering to an image.
    var periodOverride: Period? = nil
    /// Fixes the model list open or closed, likewise.
    var modelsExpandedOverride: Bool? = nil
    @AppStorage("period") private var storedPeriod = Period.week.rawValue
    @AppStorage("subscriptionPrice") private var subscriptionPrice = 200.0

    private var period: Period { periodOverride ?? Period(rawValue: storedPeriod) ?? .week }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // The limits describe right now, so they stay above the switcher and never change with it.
            LimitsSection(limits: store.limits, fallback: store.snapshot?.lastFiveHours)
            Divider()
            Picker("Period", selection: Binding(get: { period }, set: { storedPeriod = $0.rawValue })) {
                ForEach(Period.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            if let snapshot = store.snapshot {
                if !store.logsFound {
                    NoLogsNotice()
                } else {
                    switch period {
                    case .day:
                        PeriodHero(title: "Today", summary: snapshot.today, subscriptionPrice: nil) {
                            UsageChart(bars: snapshot.todayHours, period: .day, now: snapshot.generatedAt)
                        }
                        Divider()
                        ModelList(summary: snapshot.today, expandedOverride: modelsExpandedOverride)
                    case .week:
                        PeriodHero(title: "This week", summary: snapshot.week, subscriptionPrice: nil) {
                            UsageChart(bars: snapshot.days, period: .week, now: snapshot.generatedAt)
                        }
                        Divider()
                        ModelList(summary: snapshot.week, expandedOverride: modelsExpandedOverride)
                    case .month:
                        PeriodHero(title: snapshot.generatedAt.formatted(.dateTime.month(.wide).locale(Format.dateLocale)), summary: snapshot.month, subscriptionPrice: subscriptionPrice > 0 ? subscriptionPrice : nil) {
                            UsageChart(bars: snapshot.monthDays, period: .month, now: snapshot.generatedAt)
                        }
                        Divider()
                        ModelList(summary: snapshot.month, expandedOverride: modelsExpandedOverride)
                    }
                }
            } else {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Reading Claude Code logs…").foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.vertical, 24)
            }
        }
        .padding(.horizontal, Layout.inset)
        .padding(.top, 6)
        .padding(.bottom, 4)
        .frame(width: Layout.width)
        // While the model list opens, the menu item is shorter than its content for a moment.
        // The content keeps its full height anyway (otherwise the chart and texts would be
        // squeezed into the smaller space and jump), stays at the top and is cut at the item's edge.
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxHeight: .infinity, alignment: .top)
        .clipped()
    }
}

/// The small gray line above a group, like a section header in a system menu.
private struct SectionHeader: View {
    let text: String

    var body: some View {
        Text(text).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
    }
}

/// Shown instead of numbers when the scanner found no transcript at all. Zeros would
/// read as "nothing used", which is a different statement.
private struct NoLogsNotice: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("No Claude Code logs found")
            Text((LogScanner.defaultRoot.path as NSString).abbreviatingWithTildeInPath)
                .font(.subheadline.monospaced())
                .foregroundStyle(.secondary)
            Text("The numbers appear after the first session.")
                .font(.subheadline)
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

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if let limits {
                // Claude Code reports limits only while it answers. An old value must look old.
                let stale = limits.isStale()
                let age = "Updated \(Format.ago(limits.updatedAt))"
                if let window = limits.sevenDay {
                    LimitBar(title: "Weekly limit", window: window, stale: stale, age: age)
                }
                if let window = limits.fiveHour {
                    LimitBar(title: "5-hour window", window: window, stale: stale, age: age)
                }
                if stale {
                    Text(age).font(.subheadline).foregroundStyle(.secondary)
                }
            } else {
                Text("No limit value yet")
                Text("It arrives with the next answer from Claude Code.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let fallback {
                    Text("Last 5 hours: \(Format.cost(fallback.cost)) · \(Format.tokens(fallback.tokens.total)) tokens")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// Name and reset on the left, the percentage on the right, the bar below.
private struct LimitBar: View {
    let title: String
    let window: Limits.Window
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
        if seconds <= 0 { return "reset" }
        if seconds < 24 * 3600 { return "resets in " + Format.duration(seconds: seconds) }
        return "resets " + window.resetsAt.formatted(.dateTime.weekday(.abbreviated).hour().minute().locale(Format.dateLocale))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(title)
                Text(resetText).font(.subheadline).foregroundStyle(.secondary)
                Spacer(minLength: 4)
                Text(Format.percent(window.usedPercentage))
                    .fontWeight(.semibold)
                    .monospacedDigit()
                    .foregroundStyle(stale ? .secondary : .primary)
            }
            .lineLimit(1)
            // Drawn here in the shape of the system's progress bar. The system one turns gray
            // whenever its window is not the key window, and the color carries meaning here.
            Capsule()
                .fill(Color.primary.opacity(scheme == .light ? 0.12 : 0.16))
                .overlay(alignment: .leading) {
                    GeometryReader { geo in
                        Capsule().fill(tint)
                            .frame(width: max(geo.size.height, geo.size.width * min(max(window.usedPercentage, 0), 100) / 100))
                    }
                }
                .frame(height: 5)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue("\(Int(window.usedPercentage.rounded())) percent, \(resetText)" + (stale ? ", \(age)" : ""))
    }
}

// MARK: - Periods

/// The period's API-equivalent as the one big number, the chart below
/// it, and under that the rest as gray tiles: a big value with a small label each.
private struct PeriodHero<Chart: View>: View {
    let title: String
    let summary: PeriodSummary
    /// Set in the month view only: the monthly price the total is compared with.
    let subscriptionPrice: Double?
    /// Sits between the big number and the tiles.
    @ViewBuilder let chart: Chart

    private var metrics: [(value: String, label: String)] {
        var items: [(String, String)] = []
        if let subscriptionPrice {
            items.append(("\((summary.cost / subscriptionPrice).formatted(.number.precision(.fractionLength(1))))×", "Plan"))
        }
        items.append((Format.tokens(summary.tokens.total), "Tokens"))
        items.append((Self.compact(ms: summary.runtimeMs), "Runtime"))
        return items
    }

    /// "92h 51m" instead of "92 h 51 min": a month of runtime still fits a tile at full size.
    private static func compact(ms: Double) -> String {
        let minutes = Int((max(0, ms) / 60_000).rounded())
        return minutes < 60 ? "\(minutes)m" : "\(minutes / 60)h \(minutes % 60)m"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // No visible header: the switcher above already names the period. VoiceOver
            // still hears what the number is.
            Text(Format.cost(summary.cost))
                .font(.largeTitle.weight(.semibold))
                .monospacedDigit()
                // A little more room below the switcher than the menu's usual spacing.
                .padding(.top, 6)
                .accessibilityLabel("\(title), API equivalent")
                .accessibilityValue(Format.cost(summary.cost))
            chart
            HStack(spacing: 6) {
                ForEach(metrics, id: \.label) { metric in
                    MetricTile(value: metric.value, label: metric.label)
                }
            }
        }
    }
}

/// One number in a gray box, its meaning in small gray type below it.
private struct MetricTile: View {
    let value: String
    let label: String
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value)
                .font(.title3.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(scheme == .light ? 0.07 : 0.1), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(value)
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
            return hour % 6 == 0 ? "\(hour):00" : ""
        case .week:
            return date.formatted(.dateTime.weekday(.short).locale(Format.dateLocale))
        case .month:
            let day = Calendar.current.component(.day, from: date)
            return day % 7 == 1 ? "\(day)" : ""
        }
    }

    private func name(_ date: Date) -> String {
        if period != .day { return date.formatted(.dateTime.weekday(.wide).day().month().locale(Format.dateLocale)) }
        let hour = Calendar.current.component(.hour, from: date)
        return "\(hour):00–\(hour + 1):00"
    }

    private func isCurrent(_ bar: DaySummary) -> Bool {
        Calendar.current.isDate(bar.date, equalTo: now, toGranularity: period == .day ? .hour : .day)
    }

    /// One sentence for VoiceOver instead of up to 31 silent rectangles.
    private var spoken: String {
        guard let peak = bars.max(by: { $0.summary.cost < $1.summary.cost }), peak.summary.cost > 0 else {
            return "No usage in this period."
        }
        var text = "Peak \(name(peak.date)): \(Format.cost(peak.summary.cost))."
        if let current = bars.first(where: isCurrent) {
            text += " \(period == .day ? "Current hour" : "Today"): \(Format.cost(current.summary.cost))."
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
        .accessibilityLabel("History")
        .accessibilityValue(spoken)
    }
}

/// The breakdown by model, folded away behind its header. Closed, the header names the
/// most expensive model, which is the answer most of the time.
private struct ModelList: View {
    let summary: PeriodSummary
    /// Fixes the state regardless of the stored choice, for rendering to an image.
    var expandedOverride: Bool? = nil
    @AppStorage("modelsExpanded") private var storedExpanded = false

    private var expanded: Bool { expandedOverride ?? storedExpanded }

    var body: some View {
        let models = summary.byModel.sorted { $0.value.cost > $1.value.cost }
        VStack(alignment: .leading, spacing: 4) {
            Button {
                storedExpanded = !expanded
            } label: {
                HStack(spacing: 4) {
                    SectionHeader(text: "Models")
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                    Spacer(minLength: 4)
                    // Always there, so the header keeps its height; open, the rows say it better.
                    Text(Self.digest(models.map(\.key)))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .opacity(expanded ? 0 : 1)
                }
                // Makes the empty stretch between the two texts part of the click target.
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // Keeps the header where it is while the rows below fade.
            .zIndex(1)
            .accessibilityLabel("Models")
            .accessibilityValue(expanded ? "expanded" : "collapsed, \(Self.digest(models.map(\.key)))")
            if expanded {
                // One group, so the rows fade as one while the menu grows or shrinks over them.
                VStack(alignment: .leading, spacing: 4) {
                    if models.isEmpty {
                        Text("No usage yet").foregroundStyle(.secondary)
                    }
                    ForEach(models, id: \.key) { model, usage in
                        HStack {
                            Text(Format.modelName(model) + (usage.estimated ? " *" : ""))
                            Spacer()
                            Text(Format.tokens(usage.tokens.total)).foregroundStyle(.secondary)
                            Text(Format.cost(usage.cost)).frame(width: 64, alignment: .trailing)
                        }
                        .monospacedDigit()
                    }
                    if summary.hasEstimatedPrices {
                        Text("* Price estimated from model family")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: Layout.disclosureDuration), value: expanded)
    }

    /// The most expensive model and how many more there are: "Fable 5.2 +2".
    private static func digest(_ ids: [String]) -> String {
        guard let first = ids.first else { return "No usage yet" }
        return Format.modelName(first) + (ids.count > 1 ? " +\(ids.count - 1)" : "")
    }
}
