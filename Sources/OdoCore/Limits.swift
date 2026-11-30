import Foundation

/// Subscription rate limits as Claude Code reports them to its status line command.
public struct Limits: Equatable, Sendable {
    public struct Window: Equatable, Sendable {
        /// 0 to 100.
        public var usedPercentage: Double
        public var resetsAt: Date
    }

    public var fiveHour: Window?
    public var sevenDay: Window?
    /// When Claude Code last wrote the values.
    public var updatedAt: Date

    /// Claude Code only reports limits while it answers, so older values may be far off.
    public static let staleAfter: TimeInterval = 30 * 60

    public func isStale(now: Date = Date()) -> Bool {
        now.timeIntervalSince(updatedAt) > Limits.staleAfter
    }

    public static var defaultFile: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Odo/statusline.json")
    }

    /// Returns nil if the bridge file is missing or carries no `rate_limits`.
    public static func load(from url: URL = Limits.defaultFile, now: Date = Date()) -> Limits? {
        guard let data = try? Data(contentsOf: url),
              let raw = try? JSONDecoder().decode(RawStatus.self, from: data),
              let limits = raw.rate_limits else { return nil }
        let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? now
        let result = Limits(
            fiveHour: window(limits.five_hour, now: now),
            sevenDay: window(limits.seven_day, now: now),
            updatedAt: modified
        )
        return result.fiveHour == nil && result.sevenDay == nil ? nil : result
    }

    /// Combines freshly loaded limits with the last known ones.
    ///
    /// Every Claude Code session writes the bridge file, so an idle session can write
    /// older numbers over newer ones, or leave a window out. Usage inside one window
    /// never goes down: the later reset wins, and for the same reset the higher value.
    public static func merge(new: Limits?, previous: Limits?, now: Date = Date()) -> Limits? {
        guard let previous else { return new }
        guard let new else {
            let kept = Limits(fiveHour: live(previous.fiveHour, now), sevenDay: live(previous.sevenDay, now), updatedAt: previous.updatedAt)
            return kept.fiveHour == nil && kept.sevenDay == nil ? nil : kept
        }
        return Limits(
            fiveHour: better(new.fiveHour, live(previous.fiveHour, now)),
            sevenDay: better(new.sevenDay, live(previous.sevenDay, now)),
            updatedAt: max(new.updatedAt, previous.updatedAt)
        )
    }

    private static func live(_ window: Window?, _ now: Date) -> Window? {
        guard let window, window.resetsAt > now else { return nil }
        return window
    }

    private static func better(_ a: Window?, _ b: Window?) -> Window? {
        guard let a else { return b }
        guard let b else { return a }
        if a.resetsAt != b.resetsAt { return a.resetsAt > b.resetsAt ? a : b }
        return a.usedPercentage >= b.usedPercentage ? a : b
    }

    private static func window(_ raw: RawWindow?, now: Date) -> Window? {
        guard let raw, let used = raw.used_percentage, let resets = raw.resets_at else { return nil }
        let resetsAt = Date(timeIntervalSince1970: resets)
        // Once the window has reset, the stored percentage is no longer true.
        return Window(usedPercentage: resetsAt <= now ? 0 : min(max(used, 0), 100), resetsAt: resetsAt)
    }
}

private struct RawStatus: Decodable {
    var rate_limits: RawLimits?
}

private struct RawLimits: Decodable {
    var five_hour: RawWindow?
    var seven_day: RawWindow?
}

private struct RawWindow: Decodable {
    var used_percentage: Double?
    var resets_at: Double?
}
