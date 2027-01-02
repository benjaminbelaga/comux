import Foundation
import Testing
@testable import Domain

private let now = Date(timeIntervalSince1970: 1_800_000_000)

private func hours(_ value: Double) -> Date { now.addingTimeInterval(value * 3600) }

private func account(
    _ name: String, week: Double, resetsIn: Double?, session: Double? = nil,
    provider: String = "claude", stale: Bool = false, error: String? = nil
) -> ProviderSnapshot {
    let id = "\(provider)|\(name)"
    var windows = [WindowSnapshot(
        id: "\(id)|7d", title: "7d", percentRemaining: week,
        resetsAt: resetsIn.map(hours), compactReset: nil, scope: .weekly,
        isStale: stale, isAccountWeekly: true
    )]
    if let session {
        windows.append(WindowSnapshot(
            id: "\(id)|5h", title: "5h", percentRemaining: session,
            resetsAt: hours(2), compactReset: nil, scope: .session
        ))
    }
    return ProviderSnapshot(
        id: id, providerId: provider, providerName: provider, accountLabel: name,
        windows: windows, errorMessage: error
    )
}

private func advice(_ rows: ProviderSnapshot...) -> UseFirst.Advice? {
    UseFirst.advice(for: rows, now: now)["claude"]
}

@Suite("Which account to use first")
struct UseFirstTests {
    @Test("the week that resets soonest goes first, and the sentence says why")
    func soonestReset() {
        let result = advice(
            account("Home", week: 90, resetsIn: 100),
            account("Work", week: 62, resetsIn: 28)
        )
        #expect(result?.rowId == "claude|Work")
        #expect(result?.sentence == "Use Work first: its week resets soonest, in 1d 4h, and the 62% left would be lost.")
    }

    @Test("an almost empty week does not win on an earlier reset")
    func weeklyFloor() {
        let result = advice(
            account("Home", week: 6, resetsIn: 10),
            account("Work", week: 62, resetsIn: 90)
        )
        #expect(result?.sentence == "Use Work first: Home resets sooner but has under 10% of its week left.")
    }

    @Test("an almost used 5-hour limit passes the account over")
    func sessionFloor() {
        let result = advice(
            account("Home", week: 80, resetsIn: 10, session: 4),
            account("Work", week: 62, resetsIn: 90, session: 50)
        )
        #expect(result?.sentence == "Use Work first: Home resets sooner but its 5-hour limit is almost used up.")
    }

    @Test("without reset dates the most quota left goes first")
    func noResetDate() {
        let result = advice(
            account("Home", week: 40, resetsIn: nil),
            account("Work", week: 70, resetsIn: nil)
        )
        #expect(result?.sentence == "Use Work first: it has the most weekly quota left (70%).")
    }

    @Test("the only account with quota is said to be the only one")
    func onlyOne() {
        let result = advice(
            account("Home", week: 0, resetsIn: 10),
            account("Work", week: 30, resetsIn: 90)
        )
        #expect(result?.sentence == "Use Work: it is the only account with quota left right now.")
    }

    @Test("an unread account is never counted as empty")
    func unreadAccount() {
        let result = advice(
            account("Home", week: 50, resetsIn: 10, error: "No response"),
            account("Work", week: 30, resetsIn: 90)
        )
        #expect(result?.sentence == "Use Work: it is the only account Comux can confirm has quota left.")
    }

    @Test("when every account is empty, it names the one that comes back first")
    func allEmpty() {
        let result = advice(
            account("Home", week: 0, resetsIn: 50),
            account("Work", week: 0, resetsIn: 5)
        )
        #expect(result?.rowId == nil)
        #expect(result?.sentence == "No account has quota left. Work comes back first, in 5h.")
    }

    @Test("stale readings and single accounts get no advice")
    func noAdvice() {
        #expect(advice(account("Work", week: 62, resetsIn: 28)) == nil)
        #expect(advice(
            account("Home", week: 90, resetsIn: 100, stale: true),
            account("Work", week: 62, resetsIn: 28, stale: true)
        ) == nil)
    }

    @Test("each provider is ranked on its own")
    func perProvider() {
        let result = UseFirst.advice(for: [
            account("A", week: 50, resetsIn: 10, provider: "claude"),
            account("B", week: 50, resetsIn: 20, provider: "claude"),
            account("C", week: 50, resetsIn: 1, provider: "codex"),
            account("D", week: 50, resetsIn: 2, provider: "codex"),
        ], now: now)
        #expect(result["claude"]?.rowId == "claude|A")
        #expect(result["codex"]?.rowId == "codex|C")
    }
}
