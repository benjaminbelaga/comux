import Foundation
import Testing
@testable import Domain

private let utc: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar
}()
/// 2027-01-02 12:00 UTC.
private let now = Date(timeIntervalSince1970: 1_798_891_200)

private func window(
    _ title: String, _ scope: WindowScope, left: Double, in hours: Double,
    weekly: Bool = false, stale: Bool = false
) -> WindowSnapshot {
    WindowSnapshot(
        id: title, title: title, percentRemaining: left,
        resetsAt: now.addingTimeInterval(hours * 3600), compactReset: nil, scope: scope,
        isStale: stale, isAccountWeekly: weekly
    )
}

private func row(_ account: String, _ windows: [WindowSnapshot]) -> ProviderSnapshot {
    ProviderSnapshot(
        id: "claude|\(account)", providerId: "claude", providerName: "Claude",
        accountLabel: account, windows: windows
    )
}

@Suite("Seven days of resets")
struct ResetCalendarTests {
    @Test("seven days from today, every account in time order")
    func ordering() {
        let week = ResetCalendar.week(rows: [
            row("Home", [window("7d", .weekly, left: 40, in: 50, weekly: true)]),
            row("Work", [window("7d", .weekly, left: 62, in: 2, weekly: true)]),
        ], now: now, calendar: utc)

        #expect(week.days.count == 7)
        #expect(week.days[0].events.map(\.accountLabel) == ["Work"])
        #expect(week.days[2].events.map(\.accountLabel) == ["Home"])
        #expect(week.later.isEmpty)
    }

    @Test("windows of one account resetting together are one line")
    func merged() {
        let week = ResetCalendar.week(rows: [row("Work", [
            window("Opus", .weekly, left: 10, in: 30),
            window("7d", .weekly, left: 62, in: 30, weekly: true),
        ])], now: now, calendar: utc)

        let events = week.days.flatMap(\.events)
        #expect(events.map(\.windows) == ["7d, Opus"])
        #expect(events.map(\.percentRemaining) == [62])
    }

    @Test("a 5-hour window shows only when it is used up")
    func sessionWindows() {
        let week = ResetCalendar.week(rows: [
            row("Home", [window("5h", .session, left: 40, in: 2)]),
            row("Work", [window("5h", .session, left: 0, in: 2)]),
        ], now: now, calendar: utc)

        #expect(week.days.flatMap(\.events).map(\.accountLabel) == ["Work"])
    }

    @Test("past resets are dropped, far ones come after, old readings quote no figure")
    func pastLaterStale() {
        let week = ResetCalendar.week(rows: [
            row("Past", [window("7d", .weekly, left: 5, in: -1, weekly: true)]),
            row("Far", [window("Monthly", .weekly, left: 70, in: 24 * 20)]),
            row("Old", [window("7d", .weekly, left: 33, in: 20, weekly: true, stale: true)]),
        ], now: now, calendar: utc)

        #expect(week.days.flatMap(\.events).map(\.accountLabel) == ["Old"])
        #expect(week.days.flatMap(\.events).first?.percentRemaining == nil)
        #expect(week.later.map(\.accountLabel) == ["Far"])
        #expect(!week.isEmpty)
        #expect(ResetCalendar.week(rows: [], now: now, calendar: utc).isEmpty)
    }
}
