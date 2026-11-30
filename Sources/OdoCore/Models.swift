import Foundation

public struct TokenCounts: Equatable, Sendable {
    public var input = 0
    public var output = 0
    public var cacheWrite5m = 0
    public var cacheWrite1h = 0
    public var cacheRead = 0

    public init(input: Int = 0, output: Int = 0, cacheWrite5m: Int = 0, cacheWrite1h: Int = 0, cacheRead: Int = 0) {
        self.input = input
        self.output = output
        self.cacheWrite5m = cacheWrite5m
        self.cacheWrite1h = cacheWrite1h
        self.cacheRead = cacheRead
    }

    public var total: Int { input + output + cacheWrite5m + cacheWrite1h + cacheRead }

    public mutating func add(_ other: TokenCounts, sign: Int = 1) {
        input += sign * other.input
        output += sign * other.output
        cacheWrite5m += sign * other.cacheWrite5m
        cacheWrite1h += sign * other.cacheWrite1h
        cacheRead += sign * other.cacheRead
    }
}

/// Tokens and API-equivalent cost of one model.
public struct ModelUsage: Equatable, Sendable {
    public var tokens = TokenCounts()
    public var cost = 0.0
    /// True when the price came from a family fallback instead of an exact table entry.
    public var estimated = false

    public init() {}

    public mutating func add(_ other: ModelUsage, sign: Int = 1) {
        tokens.add(other.tokens, sign: sign)
        cost += Double(sign) * other.cost
        estimated = estimated || other.estimated
    }
}

/// One hour of usage. Keyed in the scanner by the hour's start (Unix seconds).
public struct Bucket: Equatable, Sendable {
    public var models: [String: ModelUsage] = [:]
    /// Wall-clock time of finished main-session turns.
    public var runtimeMs = 0.0
    /// Active time of subagents, which run in parallel to the main session.
    public var subagentMs = 0.0

    public init() {}
}

public struct PeriodSummary: Equatable, Sendable {
    public var tokens = TokenCounts()
    public var cost = 0.0
    public var runtimeMs = 0.0
    public var subagentMs = 0.0
    public var byModel: [String: ModelUsage] = [:]

    public init() {}

    mutating func add(_ bucket: Bucket) {
        for (model, usage) in bucket.models {
            tokens.add(usage.tokens)
            cost += usage.cost
            byModel[model, default: ModelUsage()].add(usage)
        }
        runtimeMs += bucket.runtimeMs
        subagentMs += bucket.subagentMs
    }

    public var hasEstimatedPrices: Bool { byModel.values.contains { $0.estimated } }
}

public struct DaySummary: Equatable, Sendable, Identifiable {
    public var date: Date
    public var summary: PeriodSummary
    public var id: Date { date }
}

public struct Snapshot: Equatable, Sendable {
    public var today = PeriodSummary()
    public var week = PeriodSummary()
    public var month = PeriodSummary()
    /// Rolling five hours, at hour granularity. Only used when Claude Code reports no limit.
    public var lastFiveHours = PeriodSummary()
    /// Monday to Sunday of the current week.
    public var days: [DaySummary] = []
    /// Every hour of today in local time, including the ones still to come. `date` is the hour's start.
    public var todayHours: [DaySummary] = []
    /// Every day of the current month, including the ones still to come.
    public var monthDays: [DaySummary] = []
    public var generatedAt = Date()

    public init() {}

    public static func make(buckets: [Int: Bucket], liveRuntimeMs: Double = 0, now: Date = Date(), calendar: Calendar = .mondayFirst) -> Snapshot {
        var snap = Snapshot()
        snap.generatedAt = now
        let dayStart = calendar.startOfDay(for: now)
        let weekStart = calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? dayStart
        let monthStart = calendar.dateInterval(of: .month, for: now)?.start ?? dayStart
        let fiveHoursAgo = now.addingTimeInterval(-5 * 3600)

        var perDay: [Date: PeriodSummary] = [:]
        var perHour: [Date: PeriodSummary] = [:]
        func hourStart(_ date: Date) -> Date { calendar.dateInterval(of: .hour, for: date)?.start ?? date }
        for (hour, bucket) in buckets {
            let date = Date(timeIntervalSince1970: TimeInterval(hour))
            if date > now { continue }
            if date >= monthStart { snap.month.add(bucket) }
            if date >= weekStart { snap.week.add(bucket) }
            if date >= min(weekStart, monthStart) {
                perDay[calendar.startOfDay(for: date), default: PeriodSummary()].add(bucket)
            }
            if date >= dayStart {
                snap.today.add(bucket)
                perHour[hourStart(date), default: PeriodSummary()].add(bucket)
            }
            if date.addingTimeInterval(3600) > fiveHoursAgo { snap.lastFiveHours.add(bucket) }
        }
        // A turn that is still running has no turn_duration entry yet.
        snap.today.runtimeMs += liveRuntimeMs
        snap.week.runtimeMs += liveRuntimeMs
        snap.month.runtimeMs += liveRuntimeMs

        func days(from start: Date, count: Int) -> [DaySummary] {
            (0..<count).compactMap { offset in
                guard let day = calendar.date(byAdding: .day, value: offset, to: start) else { return nil }
                var summary = perDay[day] ?? PeriodSummary()
                if day == dayStart { summary.runtimeMs += liveRuntimeMs }
                return DaySummary(date: day, summary: summary)
            }
        }
        // Walking hour by hour keeps days with a clock change at 23 or 25 entries.
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart.addingTimeInterval(86400)
        let currentHour = hourStart(now)
        var hour = dayStart
        while hour < dayEnd {
            var summary = perHour[hour] ?? PeriodSummary()
            if hour == currentHour { summary.runtimeMs += liveRuntimeMs }
            snap.todayHours.append(DaySummary(date: hour, summary: summary))
            hour = hour.addingTimeInterval(3600)
        }
        snap.days = days(from: weekStart, count: 7)
        snap.monthDays = days(from: monthStart, count: calendar.range(of: .day, in: .month, for: now)?.count ?? 0)
        return snap
    }
}

public extension Calendar {
    static var mondayFirst: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = 2
        cal.minimumDaysInFirstWeek = 4
        cal.timeZone = .current
        return cal
    }
}
