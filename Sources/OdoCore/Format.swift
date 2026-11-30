import Foundation

/// Text for the numbers the app shows. `locale` is a parameter so that tests do not
/// depend on the machine's settings.
public enum Format {
    public static func cost(_ value: Double, locale: Locale = .current) -> String {
        let digits = value >= 100 ? 0 : 2
        return "$" + value.formatted(.number.precision(.fractionLength(digits)).locale(locale))
    }

    public static func tokens(_ value: Int, locale: Locale = .current) -> String {
        let v = Double(value)
        switch v {
        case 1_000_000_000...: return (v / 1_000_000_000).formatted(.number.precision(.fractionLength(2)).locale(locale)) + " Mrd."
        case 1_000_000...: return (v / 1_000_000).formatted(.number.precision(.fractionLength(1)).locale(locale)) + " Mio."
        case 1_000...: return (v / 1_000).formatted(.number.precision(.fractionLength(0)).locale(locale)) + " Tsd."
        default: return "\(value)"
        }
    }

    public static func duration(ms: Double) -> String {
        duration(seconds: ms / 1000)
    }

    public static func duration(seconds: Double) -> String {
        let minutes = Int((max(0, seconds) / 60).rounded())
        if minutes < 60 { return "\(minutes) min" }
        return "\(minutes / 60) h \(minutes % 60) min"
    }

    public static func percent(_ value: Double) -> String {
        "\(Int(value.rounded())) %"
    }

    /// "claude-opus-5-5" -> "Opus 5.5"
    public static func modelName(_ id: String) -> String {
        var parts = id.split(separator: "-").map(String.init)
        if parts.first == "claude" { parts.removeFirst() }
        guard let family = parts.first else { return id }
        let version = parts.dropFirst().filter { $0.count <= 2 && Int($0) != nil }
        return ([family.capitalized] + (version.isEmpty ? [] : [version.joined(separator: ".")])).joined(separator: " ")
    }

    public static func ago(_ date: Date, now: Date = Date()) -> String {
        let seconds = now.timeIntervalSince(date)
        if seconds < 60 { return "gerade eben" }
        return "vor " + duration(seconds: seconds)
    }
}
