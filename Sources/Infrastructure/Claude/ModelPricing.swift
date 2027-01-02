import Foundation

/// Token pricing per 1M tokens for Claude models, in USD.
/// Source: https://platform.claude.com/docs/en/about-claude/pricing (read 2027-01-01).
///
/// A model is priced by its family and version, not by the text its name starts
/// with: a version released after this table takes the newest known price of its
/// own family instead of an older model's.
enum ModelPricing {
    struct Price: Equatable {
        let inputPer1M: Decimal
        let outputPer1M: Decimal
        /// Cache write kept 5 minutes.
        let cacheWritePer1M: Decimal
        /// Cache write kept 1 hour, the one Claude Code mostly asks for.
        let cacheWrite1hPer1M: Decimal
        let cacheReadPer1M: Decimal

        init(input: Decimal, output: Decimal, cacheRead: Decimal) {
            inputPer1M = input
            outputPer1M = output
            cacheWritePer1M = input * 5 / 4
            cacheWrite1hPer1M = input * 2
            cacheReadPer1M = cacheRead
        }
    }

    enum Family: String, CaseIterable {
        case fable, opus, sonnet, haiku
    }

    struct Version: Comparable {
        let major: Int
        let minor: Int

        static func < (lhs: Version, rhs: Version) -> Bool {
            (lhs.major, lhs.minor) < (rhs.major, rhs.minor)
        }
    }

    private struct Tariff {
        let since: Version
        let price: Price
        /// Price of a prompt longer than `longPromptTokens`, when the model has one.
        let longPromptPrice: Price?

        init(_ major: Int, _ minor: Int, _ price: Price, longPrompt: Price? = nil) {
            since = Version(major: major, minor: minor)
            self.price = price
            longPromptPrice = longPrompt
        }
    }

    /// Prompt length (input and cache together) above which Haiku 5.5 costs more.
    static let longPromptTokens = 100_000

    /// Oldest first. Each price holds until the next line of the same family.
    private static let tariffs: [Family: [Tariff]] = [
        .fable: [
            Tariff(5, 0, Price(input: 10, output: 50, cacheRead: 1)),
            Tariff(5, 1, Price(input: 10, output: 50, cacheRead: usd("0.25"))),
            Tariff(5, 2, Price(input: 8, output: 40, cacheRead: usd("0.20"))),
        ],
        .opus: [
            Tariff(3, 0, Price(input: 15, output: 75, cacheRead: usd("1.50"))),
            Tariff(4, 5, Price(input: 5, output: 25, cacheRead: usd("0.50"))),
            Tariff(5, 5, Price(input: 4, output: 20, cacheRead: usd("0.20"))),
        ],
        .sonnet: [
            Tariff(3, 0, Price(input: 3, output: 15, cacheRead: usd("0.30"))),
            Tariff(5, 0, Price(input: 2, output: 10, cacheRead: usd("0.20"))),
            Tariff(5, 5, Price(input: 2, output: 10, cacheRead: usd("0.10"))),
        ],
        .haiku: [
            Tariff(3, 5, Price(input: usd("0.80"), output: 4, cacheRead: usd("0.08"))),
            Tariff(4, 5, Price(input: 1, output: 5, cacheRead: usd("0.10"))),
            Tariff(5, 5, Price(input: usd("0.10"), output: usd("0.50"), cacheRead: usd("0.01")),
                   longPrompt: Price(input: usd("0.50"), output: usd("2.50"), cacheRead: usd("0.05"))),
        ],
    ]

    /// A model that is not a Claude one is estimated at Sonnet 4's price.
    static let defaultPrice = Price(input: 3, output: 15, cacheRead: usd("0.30"))

    static func price(for model: String, promptTokens: Int = 0) -> Price {
        guard let (family, version) = identify(model), let known = tariffs[family], let oldest = known.first else {
            return defaultPrice
        }
        let tariff: Tariff
        if let version {
            tariff = known.last { $0.since <= version } ?? oldest
        } else {
            tariff = known[known.count - 1]
        }
        if promptTokens > longPromptTokens, let long = tariff.longPromptPrice { return long }
        return tariff.price
    }

    /// Family and version of a model id: `claude-opus-5-6`, `claude-sonnet-4-20250514`,
    /// `claude-3-5-haiku-20241022`, `anthropic/claude-opus-5.6[1m]`. The version is `nil`
    /// for an alias such as `opus`. A date or a long number is never read as a version.
    static func identify(_ model: String) -> (family: Family, version: Version?)? {
        let words = model.lowercased().split { !$0.isLetter && !$0.isNumber }
        guard let (index, family) = words.enumerated().lazy.compactMap({ index, word in
            // Mythos has Fable's prices, version by version.
            (word == "mythos" ? .fable : Family(rawValue: String(word))).map { (index, $0) }
        }).first else { return nil }

        func numbers(_ slice: ArraySlice<Substring>) -> [Int] {
            slice.prefix { $0.count <= 2 && $0.allSatisfy(\.isNumber) }.compactMap { Int($0) }
        }
        var digits = numbers(words[(index + 1)...])
        if digits.isEmpty, let claude = words[..<index].lastIndex(of: "claude") {
            digits = numbers(words[(claude + 1)..<index])
        }
        guard let major = digits.first else { return (family, nil) }
        return (family, Version(major: major, minor: digits.count > 1 ? digits[1] : 0))
    }

    /// Calculate cost for a token usage record
    static func cost(for record: TokenUsageRecord) -> Decimal {
        let p = price(for: record)
        let oneHour = min(record.cacheCreation1hTokens, record.cacheCreationTokens)
        let inputCost = Decimal(record.inputTokens) / 1_000_000 * p.inputPer1M
        let outputCost = Decimal(record.outputTokens) / 1_000_000 * p.outputPer1M
        let cacheWriteCost = Decimal(record.cacheCreationTokens - oneHour) / 1_000_000 * p.cacheWritePer1M
            + Decimal(oneHour) / 1_000_000 * p.cacheWrite1hPer1M
        let cacheReadCost = Decimal(record.cacheReadTokens) / 1_000_000 * p.cacheReadPer1M
        return inputCost + outputCost + cacheWriteCost + cacheReadCost
    }

    /// Estimated savings from cache hits — what cache_read tokens would have cost
    /// at the full input price minus what they actually cost.
    static func savings(for record: TokenUsageRecord) -> Decimal {
        let p = price(for: record)
        return Decimal(record.cacheReadTokens) / 1_000_000 * (p.inputPer1M - p.cacheReadPer1M)
    }

    private static func price(for record: TokenUsageRecord) -> Price {
        price(for: record.model,
              promptTokens: record.inputTokens + record.cacheCreationTokens + record.cacheReadTokens)
    }

    /// An exact amount: a `Decimal` written as a floating literal goes through `Double`.
    private static func usd(_ text: String) -> Decimal {
        Decimal(string: text, locale: Locale(identifier: "en_US_POSIX"))!
    }
}
