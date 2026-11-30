import Foundation

/// Anthropic first-party API list prices in USD per million tokens (as of 2026-11).
/// Used to express subscription usage as an API-equivalent value.
public struct ModelPrice: Equatable, Sendable {
    public var input: Double
    public var output: Double
    public var cacheRead: Double
    public var estimated = false

    /// Cache writes cost 1.25x base input for the 5-minute TTL and 2x for the 1-hour TTL.
    public var cacheWrite5m: Double { input * 1.25 }
    public var cacheWrite1h: Double { input * 2 }
}

public enum Pricing {
    /// Longest prefix wins, so more specific ids must come first.
    static let table: [(prefix: String, price: ModelPrice)] = [
        ("claude-fable-5-2", ModelPrice(input: 8, output: 40, cacheRead: 0.20)),
        ("claude-mythos-5-2", ModelPrice(input: 8, output: 40, cacheRead: 0.20)),
        ("claude-fable-5-1", ModelPrice(input: 10, output: 50, cacheRead: 0.25)),
        ("claude-mythos-5-1", ModelPrice(input: 10, output: 50, cacheRead: 0.25)),
        ("claude-fable-5", ModelPrice(input: 10, output: 50, cacheRead: 1.00)),
        ("claude-mythos-5", ModelPrice(input: 10, output: 50, cacheRead: 1.00)),
        ("claude-opus-5-5", ModelPrice(input: 4, output: 20, cacheRead: 0.20)),
        ("claude-opus-5", ModelPrice(input: 5, output: 25, cacheRead: 0.50)),
        ("claude-opus-4-8", ModelPrice(input: 5, output: 25, cacheRead: 0.50)),
        ("claude-opus-4-7", ModelPrice(input: 5, output: 25, cacheRead: 0.50)),
        ("claude-opus-4-6", ModelPrice(input: 5, output: 25, cacheRead: 0.50)),
        ("claude-opus-4-5", ModelPrice(input: 5, output: 25, cacheRead: 0.50)),
        ("claude-sonnet-5-5", ModelPrice(input: 2, output: 10, cacheRead: 0.10)),
        ("claude-sonnet-5", ModelPrice(input: 2, output: 10, cacheRead: 0.20)),
        ("claude-sonnet-4", ModelPrice(input: 3, output: 15, cacheRead: 0.30)),
        ("claude-haiku-5-5", ModelPrice(input: 0.10, output: 0.50, cacheRead: 0.01)),
        ("claude-haiku-4-5", ModelPrice(input: 1, output: 5, cacheRead: 0.10)),
    ]

    static let familyFallback: [(needle: String, prefix: String)] = [
        ("fable", "claude-fable-5-2"),
        ("mythos", "claude-fable-5-2"),
        ("opus", "claude-opus-5-5"),
        ("sonnet", "claude-sonnet-5-5"),
        ("haiku", "claude-haiku-5-5"),
    ]

    public static func price(for model: String) -> ModelPrice {
        if let hit = table.first(where: { model.hasPrefix($0.prefix) }) { return hit.price }
        let family = familyFallback.first { model.contains($0.needle) }?.prefix ?? "claude-opus-5-5"
        var price = table.first { $0.prefix == family }!.price
        price.estimated = true
        return price
    }

    /// `fast` is Claude's fast mode, billed at twice the standard rate.
    public static func usage(model: String, tokens: TokenCounts, fast: Bool = false) -> ModelUsage {
        let p = price(for: model)
        var cost = Double(tokens.input) * p.input
        cost += Double(tokens.output) * p.output
        cost += Double(tokens.cacheWrite5m) * p.cacheWrite5m
        cost += Double(tokens.cacheWrite1h) * p.cacheWrite1h
        cost += Double(tokens.cacheRead) * p.cacheRead
        var usage = ModelUsage()
        usage.tokens = tokens
        usage.cost = cost / 1_000_000 * (fast ? 2 : 1)
        usage.estimated = p.estimated
        return usage
    }
}
