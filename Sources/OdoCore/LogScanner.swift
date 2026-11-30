import Foundation

/// Reads Claude Code transcripts (`~/.claude/projects/**/*.jsonl`) incrementally and
/// aggregates token usage and agent runtime into hourly buckets.
///
/// Not thread-safe: call `scan` from one queue.
public final class LogScanner {
    public private(set) var buckets: [Int: Bucket] = [:]
    /// Whether the last scan saw any transcript at all, however old. False means the
    /// projects folder is missing or empty, which is not the same as "nothing used".
    public private(set) var foundTranscripts = false

    private let root: URL
    private let windowDays: Int
    private var files: [String: FileState] = [:]
    private let decoder = JSONDecoder()
    /// Message keys counted so far, across all files. Resumed and forked sessions copy
    /// earlier messages into a new file, and those must not count twice.
    private var seen = Set<UInt64>()

    /// Gaps longer than this between two subagent events are treated as idle.
    private static let subagentIdleGap: TimeInterval = 600
    /// Pauses longer than this inside a turn without a duration entry do not count as runtime.
    private static let turnIdleGap: TimeInterval = 600
    /// A main-session turn counts as running if its last event is at most this old.
    private static let liveTurnGrace: TimeInterval = 120
    /// How many messages per file can still be corrected by a later line.
    private static let recentMessages = 64

    private struct Contribution {
        var hour: Int
        var model: String
        var usage: ModelUsage
    }

    /// A main-session turn, from a real user prompt to the next one.
    ///
    /// Claude Code writes `turn_duration` for only about a third of all turns (mostly the
    /// CLI; VS Code, SDK and aborted turns have none). So the scanner measures every turn
    /// itself from its events and swaps in the logged duration when one arrives.
    private struct Turn {
        var last: Date
        /// Runtime already added to the buckets for this turn, by hour.
        var provisional: [Int: Double] = [:]
    }

    private struct FileState {
        var offset: UInt64 = 0
        var isSubagent = false
        /// Contributions of this file by message key. Claude Code writes one line per
        /// content block, each repeating the message's usage; the last one is final.
        /// Only the most recent messages are kept: the repeated lines of a message follow
        /// each other closely, so older entries can no longer change.
        var contributions: [UInt64: Contribution] = [:]
        var recentKeys: [UInt64] = []
        /// Last event of a subagent file.
        var lastEvent: Date?
        /// The turn that is open in a main-session file.
        var turn: Turn?
    }

    private let chunkSize: Int

    /// `chunkSize` is how many bytes are read from a file at a time.
    public init(root: URL = LogScanner.defaultRoot, windowDays: Int = 35, chunkSize: Int = 4 << 20) {
        self.root = root
        self.windowDays = windowDays
        self.chunkSize = max(1, chunkSize)
    }

    public static var defaultRoot: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/projects", isDirectory: true)
    }

    /// Reads everything that was appended since the last call. Returns true if any file had new data.
    @discardableResult
    public func scan(now: Date = Date()) -> Bool {
        let cutoff = now.addingTimeInterval(-TimeInterval(windowDays) * 86400)
        let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey]
        guard let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys) else {
            foundTranscripts = false
            return false
        }

        var changed = false
        var sawTranscript = false
        defer { foundTranscripts = sawTranscript }
        for case let url as URL in enumerator where url.pathExtension == "jsonl" {
            sawTranscript = true
            guard let values = try? url.resourceValues(forKeys: Set(keys)),
                  values.isRegularFile == true,
                  let size = values.fileSize else { continue }
            let path = url.path
            if files[path] == nil {
                // Files untouched since before the window hold nothing the summaries show.
                guard let modified = values.contentModificationDate, modified >= cutoff else { continue }
                var state = FileState()
                state.isSubagent = path.contains("/subagents/")
                files[path] = state
            }
            guard UInt64(size) > files[path]!.offset else { continue }
            if read(url: url, path: path) { changed = true }
        }
        return changed
    }

    /// Time since the last event of turns that are still running, in milliseconds.
    /// Everything up to that event is already in the buckets.
    public func liveRuntimeMs(now: Date = Date()) -> Double {
        var total = 0.0
        for state in files.values {
            guard let turn = state.turn else { continue }
            let idle = now.timeIntervalSince(turn.last)
            if idle > 0, idle <= Self.liveTurnGrace { total += idle * 1000 }
        }
        return total
    }

    // MARK: - Reading

    /// Reads the file from its stored offset in chunks, so memory stays bounded by the
    /// chunk size plus the longest line. (Mapping the file would be shorter, but a file
    /// that is truncated while mapped crashes the process.)
    private func read(url: URL, path: String) -> Bool {
        guard var state = files[path], let file = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? file.close() }
        guard (try? file.seek(toOffset: state.offset)) != nil else { return false }

        // One buffer for the whole file: it holds the unfinished line plus the next chunk.
        var buffer = Data()
        var progressed = false
        while true {
            let finished: Bool = autoreleasepool {
                guard let chunk = try? file.read(upToCount: chunkSize), !chunk.isEmpty else { return true }
                buffer.append(chunk)
                // Only complete lines: Claude Code may be in the middle of writing the last one.
                let consumed = consumeLines(in: buffer, state: &state)
                buffer.removeSubrange(0..<consumed)
                if consumed > 0 {
                    state.offset += UInt64(consumed)
                    progressed = true
                }
                return false
            }
            if finished { break }
        }

        files[path] = state
        return progressed
    }

    /// Handles every complete line in `buffer` and returns how many bytes they span.
    private func consumeLines(in buffer: Data, state: inout FileState) -> Int {
        buffer.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> Int in
            guard let base = raw.baseAddress else { return 0 }
            var lineStart = 0
            while lineStart < raw.count {
                let ptr = base + lineStart
                guard let nl = memchr(ptr, 0x0A, raw.count - lineStart) else { break }
                let length = ptr.distance(to: UnsafeRawPointer(nl))
                if length > 0, Self.isCandidate(ptr, length) {
                    let line = Data(bytesNoCopy: UnsafeMutableRawPointer(mutating: ptr), count: length, deallocator: .none)
                    handle(line: line, state: &state)
                }
                lineStart += length + 1
            }
            return lineStart
        }
    }

    /// Cheap byte search so that the large tool-output lines are never JSON-decoded.
    private static func isCandidate(_ ptr: UnsafeRawPointer, _ length: Int) -> Bool {
        if contains(ptr, length, "\"turn_duration\"") { return true }
        // A user line without a tool result is a prompt and starts a turn.
        if contains(ptr, length, "\"type\":\"user\""), !contains(ptr, length, "\"tool_use_id\"") { return true }
        return contains(ptr, length, "\"usage\":") && contains(ptr, length, "\"type\":\"assistant\"")
    }

    private static func contains(_ ptr: UnsafeRawPointer, _ length: Int, _ needle: StaticString) -> Bool {
        memmem(ptr, length, needle.utf8Start, needle.utf8CodeUnitCount) != nil
    }

    private func handle(line: Data, state: inout FileState) {
        guard let raw = try? decoder.decode(RawLine.self, from: line),
              let stamp = raw.timestamp, let date = Self.parseDate(stamp) else { return }

        if raw.type == "system", raw.subtype == "turn_duration" {
            guard !state.isSubagent else { return }
            if let ms = raw.durationMs, ms > 0 {
                // The logged duration replaces what was measured for this turn so far.
                for (hour, measured) in state.turn?.provisional ?? [:] {
                    buckets[hour, default: Bucket()].runtimeMs -= measured
                }
                buckets[Self.hour(of: date), default: Bucket()].runtimeMs += ms
            }
            state.turn = nil
            return
        }

        if raw.type == "user" {
            guard !state.isSubagent, raw.isMeta != true else { return }
            // A message sent while the agent is still working belongs to the running turn,
            // whose logged duration will cover it. Anything later starts a new turn, and
            // what was measured for the old one (aborted, or never logged) stays counted.
            if let turn = state.turn, date.timeIntervalSince(turn.last) <= Self.liveTurnGrace {
                advance(turn, to: date, state: &state)
            } else {
                state.turn = Turn(last: date)
            }
            return
        }

        guard raw.type == "assistant", let message = raw.message, let usage = message.usage,
              let model = message.model, model != "<synthetic>" else { return }

        var tokens = TokenCounts()
        tokens.input = usage.input_tokens ?? 0
        tokens.output = usage.output_tokens ?? 0
        tokens.cacheRead = usage.cache_read_input_tokens ?? 0
        if let detail = usage.cache_creation {
            tokens.cacheWrite5m = detail.ephemeral_5m_input_tokens ?? 0
            tokens.cacheWrite1h = detail.ephemeral_1h_input_tokens ?? 0
        } else {
            tokens.cacheWrite5m = usage.cache_creation_input_tokens ?? 0
        }
        let contribution = Contribution(
            hour: Self.hour(of: date),
            model: model,
            usage: Pricing.usage(model: model, tokens: tokens, fast: usage.speed == "fast")
        )

        if let id = message.id {
            let key = Self.messageKey(id, raw.requestId)
            if let previous = state.contributions[key] {
                apply(previous, sign: -1)
                // Keep the hour of the first line so that a message never moves between buckets.
                var updated = contribution
                updated.hour = previous.hour
                apply(updated, sign: 1)
                state.contributions[key] = updated
            } else if seen.insert(key).inserted {
                apply(contribution, sign: 1)
                state.contributions[key] = contribution
                state.recentKeys.append(key)
                if state.recentKeys.count > Self.recentMessages {
                    state.contributions[state.recentKeys.removeFirst()] = nil
                }
            } else {
                return // Already counted from another file.
            }
        } else {
            apply(contribution, sign: 1)
        }

        if state.isSubagent {
            if let last = state.lastEvent {
                let gap = date.timeIntervalSince(last)
                if gap > 0, gap <= Self.subagentIdleGap {
                    buckets[Self.hour(of: date), default: Bucket()].subagentMs += gap * 1000
                }
            }
            state.lastEvent = date
        } else if let turn = state.turn {
            advance(turn, to: date, state: &state)
        } else {
            // Assistant output without a prompt in view, e.g. a file that starts mid-turn.
            state.turn = Turn(last: date)
        }
    }

    /// Counts the time since the turn's last event as runtime, unless it was a long pause.
    private func advance(_ turn: Turn, to date: Date, state: inout FileState) {
        var turn = turn
        let gap = date.timeIntervalSince(turn.last)
        if gap > 0, gap <= Self.turnIdleGap {
            let hour = Self.hour(of: date)
            buckets[hour, default: Bucket()].runtimeMs += gap * 1000
            turn.provisional[hour, default: 0] += gap * 1000
        }
        if gap > 0 { turn.last = date }
        state.turn = turn
    }

    private func apply(_ c: Contribution, sign: Int) {
        buckets[c.hour, default: Bucket()].models[c.model, default: ModelUsage()].add(c.usage, sign: sign)
    }

    // MARK: - Helpers

    /// 64-bit FNV-1a of message id and request id. Storing hashes instead of the
    /// strings keeps the set of counted messages small.
    static func messageKey(_ id: String, _ requestId: String?) -> UInt64 {
        var hash: UInt64 = 0xcbf29ce484222325
        func mix(_ text: String) {
            for byte in text.utf8 {
                hash ^= UInt64(byte)
                hash = hash &* 0x100000001b3
            }
        }
        mix(id)
        mix(":")
        mix(requestId ?? "")
        return hash
    }

    static func hour(of date: Date) -> Int {
        let seconds = Int(date.timeIntervalSince1970.rounded(.down))
        return seconds - (seconds % 3600 + 3600) % 3600
    }

    private static let fractionalFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static let plainFormatter = ISO8601DateFormatter()

    static func parseDate(_ string: String) -> Date? {
        fractionalFormatter.date(from: string) ?? plainFormatter.date(from: string)
    }
}

// MARK: - Transcript line format (only the fields the scanner needs)

private struct RawLine: Decodable {
    var type: String?
    var subtype: String?
    var durationMs: Double?
    var timestamp: String?
    var requestId: String?
    var isMeta: Bool?
    var message: RawMessage?
}

private struct RawMessage: Decodable {
    var id: String?
    var model: String?
    var usage: RawUsage?
}

private struct RawUsage: Decodable {
    var input_tokens: Int?
    var output_tokens: Int?
    var cache_creation_input_tokens: Int?
    var cache_read_input_tokens: Int?
    var cache_creation: RawCacheCreation?
    var speed: String?
}

private struct RawCacheCreation: Decodable {
    var ephemeral_5m_input_tokens: Int?
    var ephemeral_1h_input_tokens: Int?
}
