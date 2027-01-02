import Testing
import Foundation
@testable import Infrastructure
@testable import Domain

/// A CLI throttle is a THROTTLE, not a credential verdict.
///
/// Before this, `claude /usage` printing « rate limited » resolved to
/// `.executionFailed("Rate limited - too many requests")`. The provider's
/// backoff only short-circuits on `ProbeError.rateLimited`, so every throttled
/// refresh fell through to the fallback tiers — and, on a login shared by
/// several accounts, each account re-discovered the same throttle. These
/// tests pin the typed error, its retry time, and the absence of any auth
/// wording.
@Suite("ClaudeUsageProbe CLI throttle typing")
struct ClaudeUsageProbeThrottleTests {

    private func error(_ text: String) -> ProbeError? {
        ClaudeUsageProbe.usageErrorForTesting(text)
    }

    @Test("durationless throttle resolves to ProbeError.rateLimited with the 5-minute default")
    func durationlessThrottleIsTypedRateLimited() throws {
        let now = Date()
        let result = error("Error: Rate limited. Please wait before sending another message.")
        let probeError = try #require(result)
        guard case .rateLimited(let retryAt) = probeError else {
            Issue.record("expected .rateLimited, got \(probeError)")
            return
        }
        let delta = retryAt.timeIntervalSince(now)
        #expect(abs(delta - ClaudeUsageProbe.defaultRateLimitRetry) < 5)
    }

    @Test("a named retry time is respected")
    func namedRetryTimeIsRespected() throws {
        let now = Date()
        let result = error("Too many requests — please retry after 30 seconds.")
        let probeError = try #require(result)
        guard case .rateLimited(let retryAt) = probeError else {
            Issue.record("expected .rateLimited, got \(probeError)")
            return
        }
        let delta = retryAt.timeIntervalSince(now)
        #expect(delta > 25 && delta < 35)
    }

    @Test("a retry time in minutes is converted")
    func minuteRetryTimeIsConverted() {
        #expect(ClaudeUsageProbe.retryAfter(in: "try again in 2 minutes") == 120)
        #expect(ClaudeUsageProbe.retryAfter(in: "retry in 1m") == 60)
        #expect(ClaudeUsageProbe.retryAfter(in: "retry after 45s") == 45)
        #expect(ClaudeUsageProbe.retryAfter(in: "nothing here") == nil)
    }

    @Test("a throttle is never reported as an authentication failure")
    func throttleIsNotAuth() throws {
        let probeError = try #require(error("429 Too Many Requests"))
        guard case .rateLimited = probeError else {
            Issue.record("expected .rateLimited, got \(probeError)")
            return
        }
        let message = probeError.localizedDescription.lowercased()
        #expect(!message.contains("log in"))
        #expect(!message.contains("authentication"))
    }

    @Test("the promotional « rate limits are higher » line is not a throttle")
    func promotionalLineIsNotAThrottle() {
        #expect(error("Pro rate limits are 2x higher this week") == nil)
    }

    @Test("an invalid duration falls back safely, even alongside a banner")
    func malformedDurationUsesDefault() throws {
        for duration in ["0s", "9223372036854775807h", "99999999999999999999999m"] {
            let now = Date()
            let text = "Rate limits are higher this week.\nToo many requests, try again in \(duration)"
            guard case .rateLimited(let retryAt)? = error(text) else {
                Issue.record("Expected a typed throttle with a default delay")
                continue
            }
            #expect(abs(retryAt.timeIntervalSince(now) - 300) < 5)
        }
    }

    @Test("the legacy wording is gone from the captured error")
    func legacyExecutionFailedWordingIsGone() throws {
        let probeError = try #require(error("rate limit exceeded"))
        guard case .rateLimited = probeError else {
            Issue.record("expected .rateLimited, got \(probeError)")
            return
        }
        if case .executionFailed = probeError {
            Issue.record("a throttle must not stay .executionFailed")
        }
    }
}
