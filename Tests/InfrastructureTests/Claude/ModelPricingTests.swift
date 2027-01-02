import Foundation
import Testing
@testable import Infrastructure

@Suite
struct ModelPricingTests {
    @Test func `sonnet pricing matches published rates`() {
        let price = ModelPricing.price(for: "claude-sonnet-4-6")
        #expect(price.inputPer1M == 3)
        #expect(price.outputPer1M == 15)
        #expect(price.cacheWritePer1M == Decimal(string: "3.75"))
        #expect(price.cacheReadPer1M == Decimal(string: "0.30"))
    }

    @Test func `opus 4_6 pricing matches published rates`() {
        let price = ModelPricing.price(for: "claude-opus-4-6")
        #expect(price.inputPer1M == 5)
        #expect(price.outputPer1M == 25)
        #expect(price.cacheWritePer1M == Decimal(string: "6.25"))
        #expect(price.cacheReadPer1M == Decimal(string: "0.50"))
    }

    @Test func `unknown model falls back to sonnet pricing`() {
        let price = ModelPricing.price(for: "some-unknown-model")
        #expect(price.inputPer1M == 3)
        #expect(price.outputPer1M == 15)
    }

    @Test func `model with opus in name uses opus 4_6 pricing`() {
        let price = ModelPricing.price(for: "claude-opus-4-99-20260101")
        #expect(price.inputPer1M == 5)
    }

    @Test func `calculates cost for token usage record`() {
        let record = TokenUsageRecord(
            messageId: nil,
            requestId: nil,
            model: "claude-sonnet-4-6",
            inputTokens: 1_000_000, // $3
            outputTokens: 100_000,  // $1.50
            cacheCreationTokens: 0,
            cacheReadTokens: 0,
            timestamp: Date()
        )
        let cost = ModelPricing.cost(for: record)
        #expect(cost == Decimal(string: "4.5"))
    }

    @Test func `calculates cost including cache tokens`() {
        let record = TokenUsageRecord(
            messageId: nil,
            requestId: nil,
            model: "claude-sonnet-4-6",
            inputTokens: 0,
            outputTokens: 0,
            cacheCreationTokens: 1_000_000, // $3.75
            cacheReadTokens: 1_000_000,     // $0.30
            timestamp: Date()
        )
        let cost = ModelPricing.cost(for: record)
        #expect(cost == Decimal(string: "4.05"))
    }

    @Test func `calculates cache savings as input price minus cache read price`() {
        // Sonnet: input $3/M, cache_read $0.30/M → save $2.70 per 1M cache reads
        let record = TokenUsageRecord(
            messageId: nil,
            requestId: nil,
            model: "claude-sonnet-4-6",
            inputTokens: 0,
            outputTokens: 0,
            cacheCreationTokens: 0,
            cacheReadTokens: 1_000_000,
            timestamp: Date()
        )
        let savings = ModelPricing.savings(for: record)
        #expect(savings == Decimal(string: "2.7"))
    }

    @Test func `cache savings is zero when no cache reads`() {
        let record = TokenUsageRecord(
            messageId: nil,
            requestId: nil,
            model: "claude-sonnet-4-6",
            inputTokens: 1_000_000,
            outputTokens: 0,
            cacheCreationTokens: 0,
            cacheReadTokens: 0,
            timestamp: Date()
        )
        #expect(ModelPricing.savings(for: record) == 0)
    }

    @Test func `cache savings scales with cache read tokens`() {
        // Opus 4.6: input $5/M, cache_read $0.50/M → save $4.50 per 1M
        let record = TokenUsageRecord(
            messageId: nil,
            requestId: nil,
            model: "claude-opus-4-6",
            inputTokens: 0,
            outputTokens: 0,
            cacheCreationTokens: 0,
            cacheReadTokens: 2_000_000,
            timestamp: Date()
        )
        // 2M × $4.50/M = $9.00
        #expect(ModelPricing.savings(for: record) == 9)
    }

    @Test(arguments: [
        ("claude-fable-5-2", ["8", "40", "10", "16", "0.20"]),
        ("claude-fable-5-1", ["10", "50", "12.5", "20", "0.25"]),
        ("claude-fable-5", ["10", "50", "12.5", "20", "1"]),
        ("claude-opus-5-6", ["4", "20", "5", "8", "0.20"]),
        ("anthropic/claude-opus-5.6[1m]", ["4", "20", "5", "8", "0.20"]),
        ("claude-opus-5-5-20261022", ["4", "20", "5", "8", "0.20"]),
        ("claude-opus-5", ["5", "25", "6.25", "10", "0.50"]),
        ("claude-opus-4-1-20250805", ["15", "75", "18.75", "30", "1.50"]),
        ("claude-opus-4-20250514", ["15", "75", "18.75", "30", "1.50"]),
        ("claude-sonnet-5-6", ["2", "10", "2.5", "4", "0.10"]),
        ("claude-sonnet-5", ["2", "10", "2.5", "4", "0.20"]),
        ("claude-3-5-sonnet-20241022", ["3", "15", "3.75", "6", "0.30"]),
        ("claude-haiku-5-5", ["0.10", "0.50", "0.125", "0.20", "0.01"]),
        ("claude-haiku-4-5-20251001", ["1", "5", "1.25", "2", "0.10"]),
        ("claude-3-5-haiku-20241022", ["0.80", "4", "1", "1.6", "0.08"]),
    ])
    func `each model has the published price`(model: String, published: [String]) {
        let price = ModelPricing.price(for: model)
        let known = [price.inputPer1M, price.outputPer1M, price.cacheWritePer1M, price.cacheWrite1hPer1M, price.cacheReadPer1M]
        #expect(known == published.compactMap { Decimal(string: $0) })
    }

    @Test func `a model newer than the table takes the newest price of its family`() {
        #expect(ModelPricing.price(for: "claude-opus-6-1") == ModelPricing.price(for: "claude-opus-5-6"))
        #expect(ModelPricing.price(for: "claude-fable-7") == ModelPricing.price(for: "claude-fable-5-2"))
        #expect(ModelPricing.price(for: "claude-mythos-5-2") == ModelPricing.price(for: "claude-fable-5-2"))
        #expect(ModelPricing.price(for: "haiku") == ModelPricing.price(for: "claude-haiku-5-5"))
    }

    @Test func `haiku 5_5 costs more above one hundred thousand tokens of prompt`() {
        #expect(ModelPricing.cost(for: haiku(read: 99_000)) == Decimal(string: "0.00109"))
        #expect(ModelPricing.cost(for: haiku(read: 199_000)) == Decimal(string: "0.01045"))
    }

    @Test func `a one hour cache write costs twice the input price`() {
        let record = TokenUsageRecord(
            messageId: nil, requestId: nil, model: "claude-opus-5-6", inputTokens: 0, outputTokens: 0,
            cacheCreationTokens: 1_000_000, cacheReadTokens: 0, timestamp: Date(), cacheCreation1hTokens: 400_000
        )
        #expect(ModelPricing.cost(for: record) == Decimal(string: "6.2"))
    }

    @Test func `the one hour cache write is read from the transcript`() {
        let line = #"{"type":"assistant","timestamp":"2027-01-01T10:00:00Z","message":{"id":"m","model":"claude-opus-5-6","usage":{"input_tokens":2,"output_tokens":3,"cache_creation_input_tokens":10,"cache_read_input_tokens":5,"cache_creation":{"ephemeral_5m_input_tokens":4,"ephemeral_1h_input_tokens":6}}}}"#
        #expect(SessionJSONLParser().parse(content: line).first?.cacheCreation1hTokens == 6)
    }

    private func haiku(read: Int) -> TokenUsageRecord {
        TokenUsageRecord(
            messageId: nil, requestId: nil, model: "claude-haiku-5-5", inputTokens: 1_000, outputTokens: 0,
            cacheCreationTokens: 0, cacheReadTokens: read, timestamp: Date()
        )
    }
}
