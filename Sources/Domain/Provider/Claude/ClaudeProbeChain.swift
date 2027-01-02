import Foundation

/// The typed reason a shared Claude probe chain could not produce a readable
/// measure. It carries the SAME refusal vocabulary the per-account identity
/// rule uses, plus a throttle typed as `ProbeError.rateLimited` so a CLI
/// throttle never has to be dressed as an auth failure.
enum ClaudeProbeFailure: Error, Sendable, Equatable {
    /// The reading (or its absence) cannot be attributed to this login.
    case refusal(ClaudeReadingAttribution.Refusal)
    /// A tier's own typed failure — throttling included.
    case probe(ProbeError)
    /// A non-provider failure, kept as its localized sentence.
    case other(String)

    /// The error a caller sees for this failure.
    var error: ProbeError? {
        switch self {
        case .refusal:
            return nil
        case .probe(let error):
            return error
        case .other(let message):
            return .executionFailed(message)
        }
    }

    var localizedDescription: String {
        switch self {
        case .refusal(let refusal):
            return refusal.message
        case .probe(let error):
            return error.localizedDescription
        case .other(let message):
            return message
        }
    }
}

/// One operation per normalized login, owned by the coordinator. Restarting
/// a background monitor must not cancel a request an interactive caller has
/// already joined. Every caller still checks its own cancellation and roster.
@MainActor
final class ClaudeProbeChain {
    typealias Outcome = Result<UsageSnapshot, ClaudeProbeFailure>

    private var flights: [String: Task<Outcome, Never>] = [:]
    private var cooldowns: [String: Date] = [:]
    private let now: () -> Date

    init(now: @escaping () -> Date = { Date() }) {
        self.now = now
    }

    /// A typed throttle covers the whole login, including manual refreshes.
    /// This keeps the existing provider contract that no fallback tier runs
    /// on a rate limit. Other logins always have independent retry times.
    func measure(source: String, work: @escaping @MainActor () async -> Outcome) async -> Outcome {
        if let until = cooldowns[source] {
            if until > now() { return .failure(.probe(.rateLimited(retryAt: until))) }
            cooldowns[source] = nil
        }
        if let flight = flights[source] { return await flight.value }

        let flight = Task { await work() }
        flights[source] = flight
        defer { flights[source] = nil }
        let result = await flight.value
        if case .failure(.probe(.rateLimited(let retryAt))) = result {
            cooldowns[source] = retryAt
        }
        return result
    }
}
