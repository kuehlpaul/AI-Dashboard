import Foundation
import Testing
@testable import OdoCore

private func makeRoot() throws -> URL {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("aidash-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: root.appendingPathComponent("proj/sess/subagents"), withIntermediateDirectories: true)
    return root
}

private func assistant(id: String, at time: String, model: String = "claude-opus-5-5", input: Int = 0, output: Int, cacheRead: Int = 0, write1h: Int = 0) -> String {
    """
    {"type":"assistant","timestamp":"\(time)","requestId":"req_\(id)","message":{"model":"\(model)","id":"\(id)","usage":{"input_tokens":\(input),"output_tokens":\(output),"cache_read_input_tokens":\(cacheRead),"cache_creation_input_tokens":\(write1h),"cache_creation":{"ephemeral_1h_input_tokens":\(write1h),"ephemeral_5m_input_tokens":0}}}}
    """
}

private func prompt(at time: String) -> String {
    "{\"type\":\"user\",\"timestamp\":\"\(time)\",\"message\":{\"role\":\"user\",\"content\":\"mach das\"}}"
}

private func turn(ms: Int, at time: String) -> String {
    "{\"type\":\"system\",\"subtype\":\"turn_duration\",\"durationMs\":\(ms),\"timestamp\":\"\(time)\"}"
}

private func append(_ lines: [String], to url: URL, terminate: Bool = true) throws {
    let text = lines.joined(separator: "\n") + (terminate ? "\n" : "")
    if let handle = try? FileHandle(forWritingTo: url) {
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(text.utf8))
        try handle.close()
    } else {
        try Data(text.utf8).write(to: url)
    }
}

private func totals(_ scanner: LogScanner) -> (tokens: TokenCounts, cost: Double, runtime: Double, subagent: Double) {
    var tokens = TokenCounts(), cost = 0.0, runtime = 0.0, subagent = 0.0
    for bucket in scanner.buckets.values {
        for usage in bucket.models.values { tokens.add(usage.tokens); cost += usage.cost }
        runtime += bucket.runtimeMs
        subagent += bucket.subagentMs
    }
    return (tokens, cost, runtime, subagent)
}

@Test func repeatedLinesOfOneMessageCountOnceWithFinalUsage() throws {
    let root = try makeRoot()
    let file = root.appendingPathComponent("proj/a.jsonl")
    try append([
        assistant(id: "m1", at: "2026-11-30T10:00:00.000Z", input: 2, output: 10, cacheRead: 100),
        assistant(id: "m1", at: "2026-11-30T10:00:01.000Z", input: 2, output: 340, cacheRead: 100),
        "{\"type\":\"user\",\"timestamp\":\"2026-11-30T10:00:02.000Z\",\"message\":{\"content\":\"\\\"usage\\\": noise\"}}",
        assistant(id: "m2", at: "2026-11-30T10:00:03.000Z", output: 5),
        turn(ms: 4000, at: "2026-11-30T10:00:04.000Z"),
    ], to: file)

    let scanner = LogScanner(root: root)
    #expect(scanner.scan(now: LogScanner.parseDate("2026-11-30T11:00:00Z")!))
    let t = totals(scanner)
    #expect(t.tokens == TokenCounts(input: 2, output: 345, cacheRead: 100))
    #expect(t.runtime == 4000)
}

@Test func messagesCopiedIntoAnotherSessionFileCountOnce() throws {
    let root = try makeRoot()
    let line = assistant(id: "m1", at: "2026-11-30T10:00:00.000Z", output: 50)
    try append([line], to: root.appendingPathComponent("proj/a.jsonl"))
    try append([line, assistant(id: "m2", at: "2026-11-30T10:05:00.000Z", output: 7)], to: root.appendingPathComponent("proj/b.jsonl"))

    let scanner = LogScanner(root: root)
    scanner.scan()
    #expect(totals(scanner).tokens.output == 57)
}

@Test func appendedDataIsReadIncrementallyAndPartialLinesWait() throws {
    let root = try makeRoot()
    let file = root.appendingPathComponent("proj/a.jsonl")
    let second = assistant(id: "m2", at: "2026-11-30T10:01:00.000Z", output: 20)
    let cut = second.index(second.startIndex, offsetBy: 60)

    try append([assistant(id: "m1", at: "2026-11-30T10:00:00.000Z", output: 10)], to: file)
    try append([String(second[..<cut])], to: file, terminate: false)
    let scanner = LogScanner(root: root)
    scanner.scan()
    #expect(totals(scanner).tokens.output == 10)

    try append([String(second[cut...])], to: file)
    #expect(scanner.scan())
    #expect(totals(scanner).tokens.output == 30)
    #expect(!scanner.scan())
    #expect(totals(scanner).tokens.output == 30)
}

@Test func subagentTimeIgnoresIdleGapsAndTurnDurations() throws {
    let root = try makeRoot()
    try append([
        assistant(id: "s1", at: "2026-11-30T10:00:00.000Z", output: 1),
        assistant(id: "s2", at: "2026-11-30T10:00:30.000Z", output: 1),
        assistant(id: "s3", at: "2026-11-30T11:00:00.000Z", output: 1),
        assistant(id: "s4", at: "2026-11-30T11:01:00.000Z", output: 1),
    ], to: root.appendingPathComponent("proj/sess/subagents/agent-1.jsonl"))

    let scanner = LogScanner(root: root)
    scanner.scan()
    let t = totals(scanner)
    #expect(t.subagent == 90_000)
    #expect(t.runtime == 0)
}

@Test func loggedDurationReplacesWhatWasMeasuredForTheRunningTurn() throws {
    let root = try makeRoot()
    let file = root.appendingPathComponent("proj/a.jsonl")
    try append([
        prompt(at: "2026-11-30T10:00:00.000Z"),
        assistant(id: "m1", at: "2026-11-30T10:01:00.000Z", output: 1),
        assistant(id: "m2", at: "2026-11-30T10:03:00.000Z", output: 1),
    ], to: file)
    let scanner = LogScanner(root: root)
    scanner.scan()
    // Measured up to the last event; the seconds since then are the live part.
    #expect(totals(scanner).runtime == 180_000)
    #expect(scanner.liveRuntimeMs(now: LogScanner.parseDate("2026-11-30T10:03:30Z")!) == 30_000)
    #expect(scanner.liveRuntimeMs(now: LogScanner.parseDate("2026-11-30T10:30:00Z")!) == 0)

    try append([turn(ms: 200_000, at: "2026-11-30T10:03:40.000Z")], to: file)
    scanner.scan()
    #expect(scanner.liveRuntimeMs(now: LogScanner.parseDate("2026-11-30T10:03:45Z")!) == 0)
    #expect(totals(scanner).runtime == 200_000)
}

@Test func turnsWithoutDurationEntryAreMeasuredFromPromptToLastEvent() throws {
    let root = try makeRoot()
    try append([
        // Aborted turn: no turn_duration follows.
        prompt(at: "2026-11-30T09:00:00.000Z"),
        assistant(id: "m1", at: "2026-11-30T09:00:20.000Z", output: 1),
        // Five hours later a new turn starts. It must not count from 09:00.
        prompt(at: "2026-11-30T14:00:00.000Z"),
        assistant(id: "m2", at: "2026-11-30T14:00:10.000Z", output: 1),
        // A tool call of six minutes belongs to the turn; a pause of eleven does not.
        assistant(id: "m3", at: "2026-11-30T14:06:10.000Z", output: 1),
        assistant(id: "m4", at: "2026-11-30T14:17:10.000Z", output: 1),
        // Tool results and meta lines are not prompts.
        "{\"type\":\"user\",\"timestamp\":\"2026-11-30T14:17:20.000Z\",\"message\":{\"content\":[{\"type\":\"tool_result\",\"tool_use_id\":\"t1\"}]}}",
        "{\"type\":\"user\",\"isMeta\":true,\"timestamp\":\"2026-11-30T14:17:25.000Z\",\"message\":{\"content\":\"caveat\"}}",
        assistant(id: "m5", at: "2026-11-30T14:17:40.000Z", output: 1),
    ], to: root.appendingPathComponent("proj/a.jsonl"))

    let scanner = LogScanner(root: root)
    scanner.scan()
    // 20 s + (10 s + 360 s + 30 s)
    #expect(totals(scanner).runtime == 420_000)
}

@Test func messageSentWhileTheAgentWorksStaysInTheSameTurn() throws {
    let root = try makeRoot()
    try append([
        prompt(at: "2026-11-30T10:00:00.000Z"),
        assistant(id: "m1", at: "2026-11-30T10:00:30.000Z", output: 1),
        prompt(at: "2026-11-30T10:00:40.000Z"),
        assistant(id: "m2", at: "2026-11-30T10:01:00.000Z", output: 1),
        // The logged duration covers the whole turn and must replace all of it.
        turn(ms: 61_000, at: "2026-11-30T10:01:01.000Z"),
    ], to: root.appendingPathComponent("proj/a.jsonl"))

    let scanner = LogScanner(root: root)
    scanner.scan()
    #expect(totals(scanner).runtime == 61_000)
}

@Test func linesLongerThanTheReadChunkAreCountedOnce() throws {
    let root = try makeRoot()
    let lines = [
        assistant(id: "m1", at: "2026-11-30T10:00:00.000Z", output: 10),
        "{\"type\":\"user\",\"timestamp\":\"2026-11-30T10:00:01.000Z\",\"message\":{\"content\":[{\"tool_use_id\":\"t\",\"content\":\"" + String(repeating: "x", count: 5000) + "\"}]}}",
        assistant(id: "m2", at: "2026-11-30T10:00:02.000Z", output: 20),
        assistant(id: "m3", at: "2026-11-30T10:00:03.000Z", output: 30),
    ]
    try append(lines, to: root.appendingPathComponent("proj/a.jsonl"))

    for chunkSize in [7, 64, 1000, 1 << 20] {
        let scanner = LogScanner(root: root, chunkSize: chunkSize)
        #expect(scanner.scan())
        #expect(totals(scanner).tokens.output == 60, "chunk size \(chunkSize)")
        #expect(!scanner.scan())
    }
}

@Test func oddLinesAreCountedOrSkippedWithoutStoppingTheScan() throws {
    let root = try makeRoot()
    try append([
        // Older format: no cache_creation breakdown, so the total counts as a 5-minute write.
        "{\"type\":\"assistant\",\"timestamp\":\"2026-11-30T10:00:00.000Z\",\"requestId\":\"r1\",\"message\":{\"model\":\"claude-opus-5-5\",\"id\":\"m1\",\"usage\":{\"input_tokens\":1,\"output_tokens\":2,\"cache_creation_input_tokens\":300}}}",
        "{\"type\":\"assistant\",\"usage\": broken json",
        // No message id: counted every time, nothing to dedupe on.
        "{\"type\":\"assistant\",\"timestamp\":\"2026-11-30T10:00:01.000Z\",\"message\":{\"model\":\"claude-opus-5-5\",\"usage\":{\"output_tokens\":5}}}",
        "{\"type\":\"assistant\",\"timestamp\":\"2026-11-30T10:00:02.000Z\",\"message\":{\"model\":\"claude-opus-5-5\",\"usage\":{\"output_tokens\":5}}}",
        "{\"type\":\"assistant\",\"timestamp\":\"2026-11-30T10:00:03.000Z\",\"message\":{\"model\":\"<synthetic>\",\"id\":\"s\",\"usage\":{\"output_tokens\":999}}}",
    ], to: root.appendingPathComponent("proj/a.jsonl"))

    let scanner = LogScanner(root: root)
    scanner.scan()
    #expect(totals(scanner).tokens == TokenCounts(input: 1, output: 12, cacheWrite5m: 300))
}

@Test func filesUntouchedSinceBeforeTheWindowAreSkipped() throws {
    let root = try makeRoot()
    let old = root.appendingPathComponent("proj/old.jsonl")
    let recent = root.appendingPathComponent("proj/recent.jsonl")
    try append([assistant(id: "m1", at: "2026-10-01T10:00:00.000Z", output: 100)], to: old)
    try append([assistant(id: "m2", at: "2026-11-30T10:00:00.000Z", output: 7)], to: recent)
    let now = LogScanner.parseDate("2026-11-30T12:00:00Z")!
    try FileManager.default.setAttributes([.modificationDate: now.addingTimeInterval(-36 * 86400)], ofItemAtPath: old.path)
    try FileManager.default.setAttributes([.modificationDate: now.addingTimeInterval(-34 * 86400)], ofItemAtPath: recent.path)

    let scanner = LogScanner(root: root)
    scanner.scan(now: now)
    #expect(totals(scanner).tokens.output == 7)
}

@Test func pricesFollowTheListAndFallBackByFamily() {
    let million = TokenCounts(input: 1_000_000, output: 1_000_000, cacheWrite5m: 1_000_000, cacheWrite1h: 1_000_000, cacheRead: 1_000_000)
    // Opus 5.5: 4 + 20 + 5 (1.25x) + 8 (2x) + 0.20
    #expect(abs(Pricing.usage(model: "claude-opus-5-5", tokens: million).cost - 37.20) < 1e-9)
    #expect(abs(Pricing.usage(model: "claude-opus-5-5", tokens: million, fast: true).cost - 74.40) < 1e-9)
    #expect(Pricing.price(for: "claude-opus-5").input == 5)
    #expect(Pricing.price(for: "claude-fable-5-2").cacheRead == 0.20)
    #expect(Pricing.price(for: "claude-sonnet-4-6-20260101").input == 3)
    #expect(!Pricing.price(for: "claude-opus-5-5").estimated)
    let unknown = Pricing.price(for: "claude-sonnet-9")
    #expect(unknown.estimated && unknown.input == 2)
}

@Test func snapshotSplitsTodayWeekAndMonthOnLocalMondayWeeks() {
    var calendar = Calendar.mondayFirst
    calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
    func hour(_ s: String) -> Int { LogScanner.hour(of: LogScanner.parseDate(s)!) }
    func bucket(_ output: Int, runtime: Double = 0) -> Bucket {
        var b = Bucket()
        b.models["claude-opus-5-5"] = Pricing.usage(model: "claude-opus-5-5", tokens: TokenCounts(output: output))
        b.runtimeMs = runtime
        return b
    }
    // Now: Wednesday 2026-12-02 12:00 Berlin. Week starts Monday 2026-11-30 00:00 Berlin (= Sunday 23:00 UTC).
    let now = LogScanner.parseDate("2026-12-02T11:00:00Z")!
    let buckets = [
        hour("2026-12-02T09:00:00Z"): bucket(1, runtime: 1000), // today
        hour("2026-11-29T23:00:00Z"): bucket(10),               // Monday 00:00 Berlin, last month
        hour("2026-11-29T22:00:00Z"): bucket(100),              // Sunday 23:00 Berlin, previous week
        hour("2026-12-01T05:00:00Z"): bucket(1000),             // Tuesday, this month
    ]
    let snap = Snapshot.make(buckets: buckets, liveRuntimeMs: 500, now: now, calendar: calendar)
    #expect(snap.today.tokens.output == 1)
    #expect(snap.week.tokens.output == 1011)
    #expect(snap.month.tokens.output == 1001)
    #expect(snap.lastFiveHours.tokens.output == 1)
    #expect(snap.today.runtimeMs == 1500)
    #expect(snap.days.map(\.summary.tokens.output) == [10, 1000, 1, 0, 0, 0, 0])
    // The bucket at 09:00 UTC is the hour from 10:00 in Berlin; the running turn belongs to the current hour.
    #expect(snap.todayHours.count == 24)
    #expect(snap.todayHours[10].summary.tokens.output == 1)
    #expect(snap.todayHours[10].summary.runtimeMs == 1000)
    #expect(snap.todayHours[12].summary.runtimeMs == 500)
    #expect(snap.todayHours.map(\.summary.tokens.output).reduce(0, +) == snap.today.tokens.output)
    // December has 31 days; Monday the 30th of November is in the week but not in the month.
    #expect(snap.monthDays.count == 31)
    #expect(snap.monthDays.prefix(3).map(\.summary.tokens.output) == [1000, 1, 0])
    #expect(snap.monthDays.map(\.summary.tokens.output).reduce(0, +) == snap.month.tokens.output)
    #expect(snap.monthDays[1].summary.runtimeMs == 1500)
}

@Test func limitsResetToZeroOnceTheWindowHasPassed() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("aidash-\(UUID().uuidString).json")
    try Data(#"{"rate_limits":{"five_hour":{"used_percentage":12,"resets_at":1000},"seven_day":{"used_percentage":3,"resets_at":5000}}}"#.utf8).write(to: url)
    let before = Limits.load(from: url, now: Date(timeIntervalSince1970: 500))
    #expect(before?.fiveHour?.usedPercentage == 12)
    let after = Limits.load(from: url, now: Date(timeIntervalSince1970: 2000))
    #expect(after?.fiveHour?.usedPercentage == 0)
    #expect(after?.sevenDay?.usedPercentage == 3)

    try Data(#"{"model":{}}"#.utf8).write(to: url)
    #expect(Limits.load(from: url) == nil)
}

@Test func limitsFromSeveralSessionsKeepTheNewestStatePerWindow() {
    let now = Date(timeIntervalSince1970: 1000)
    func window(_ used: Double, _ resets: TimeInterval) -> Limits.Window {
        Limits.Window(usedPercentage: used, resetsAt: Date(timeIntervalSince1970: resets))
    }
    let known = Limits(fiveHour: window(40, 5000), sevenDay: window(10, 90_000), updatedAt: now)

    // An idle session writes an older value for the same window, and no weekly window.
    let stale = Limits(fiveHour: window(25, 5000), sevenDay: nil, updatedAt: now)
    let merged = Limits.merge(new: stale, previous: known, now: now)
    #expect(merged?.fiveHour == window(40, 5000))
    #expect(merged?.sevenDay == window(10, 90_000))

    // A new window starts lower and still wins, because it resets later.
    let next = Limits(fiveHour: window(3, 23_000), sevenDay: window(11, 90_000), updatedAt: now)
    #expect(Limits.merge(new: next, previous: known, now: now)?.fiveHour == window(3, 23_000))
    #expect(Limits.merge(new: next, previous: known, now: now)?.sevenDay == window(11, 90_000))

    // Without a fresh file, known windows last until they reset.
    #expect(Limits.merge(new: nil, previous: known, now: now) == known)
    #expect(Limits.merge(new: nil, previous: known, now: Date(timeIntervalSince1970: 6000))?.fiveHour == nil)
    #expect(Limits.merge(new: nil, previous: known, now: Date(timeIntervalSince1970: 100_000)) == nil)
    #expect(Limits.merge(new: stale, previous: nil, now: now) == stale)
}

@Test(arguments: [
    (0, "0"), (999, "999"), (1000, "1 Tsd."), (43_700_000, "43,7 Mio."), (3_750_000_000, "3,75 Mrd."),
])
func tokenCountsAreShortened(value: Int, expected: String) {
    #expect(Format.tokens(value, locale: Locale(identifier: "de_DE")) == expected)
}

@Test func amountsDurationsAndModelNamesAreFormatted() {
    let german = Locale(identifier: "de_DE")
    #expect(Format.cost(29.3, locale: german) == "$29,30")
    #expect(Format.cost(1630.6, locale: german) == "$1.631")
    #expect(Format.cost(29.3, locale: Locale(identifier: "en_US")) == "$29.30")
    #expect(Format.duration(seconds: 59 * 60) == "59 min")
    #expect(Format.duration(seconds: 60 * 60) == "1 h 0 min")
    #expect(Format.duration(ms: 8_040_000) == "2 h 14 min")
    #expect(Format.duration(seconds: -5) == "0 min")
    #expect(Format.percent(17.6) == "18 %")
    #expect(Format.modelName("claude-opus-5-5") == "Opus 5.5")
    #expect(Format.modelName("claude-sonnet-4-6-20260101") == "Sonnet 4.6")
    #expect(Format.modelName("claude-haiku-5") == "Haiku 5")
    #expect(Format.modelName("gpt") == "Gpt")
    let now = Date(timeIntervalSince1970: 10_000)
    #expect(Format.ago(now.addingTimeInterval(-30), now: now) == "gerade eben")
    #expect(Format.ago(now.addingTimeInterval(-180), now: now) == "vor 3 min")
}


@Test func scannerTellsAMissingOrEmptyLogFolderFromOneWithoutRecentUse() throws {
    let missing = LogScanner(root: FileManager.default.temporaryDirectory.appendingPathComponent("aidash-missing-\(UUID().uuidString)"))
    missing.scan()
    #expect(!missing.foundTranscripts)

    let root = try makeRoot()
    let scanner = LogScanner(root: root)
    scanner.scan()
    #expect(!scanner.foundTranscripts)

    // A transcript from long before the window counts as found, although it adds no usage.
    let old = root.appendingPathComponent("proj/sess/old.jsonl")
    try append([assistant(id: "m1", at: "2020-01-01T10:00:00Z", output: 5)], to: old)
    try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_577_872_800)], ofItemAtPath: old.path)
    scanner.scan()
    #expect(scanner.foundTranscripts)
    #expect(scanner.buckets.isEmpty)
}

@Test func limitsCountAsStaleAfterHalfAnHour() {
    let now = Date(timeIntervalSince1970: 100_000)
    func limits(age: TimeInterval) -> Limits {
        Limits(fiveHour: nil, sevenDay: nil, updatedAt: now.addingTimeInterval(-age))
    }
    #expect(!limits(age: 0).isStale(now: now))
    #expect(!limits(age: 30 * 60).isStale(now: now))
    #expect(limits(age: 30 * 60 + 1).isStale(now: now))
}
