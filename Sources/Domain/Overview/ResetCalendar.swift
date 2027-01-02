import Foundation

/// When each account gets its quota back, over the next seven days.
///
/// Only reset dates a provider reported are shown; nothing is projected. A
/// 5-hour window comes back several times a day, so it appears only when it is
/// used up.
public enum ResetCalendar {

    public struct Event: Identifiable, Sendable, Equatable {
        public let id: String
        public let date: Date
        public let providerId: String
        public let providerName: String
        public let accountLabel: String?
        /// Titles of the windows that reset at that minute ("7d, Opus").
        public let windows: String
        /// Share left now; nil when the reading is too old to quote.
        public let percentRemaining: Double?
    }

    public struct Day: Identifiable, Sendable, Equatable {
        /// Start of the day.
        public let id: Date
        public let events: [Event]
    }

    public struct Week: Sendable, Equatable {
        /// Seven days, today first, empty ones included.
        public let days: [Day]
        /// Resets past the seventh day (monthly windows).
        public let later: [Event]

        public var isEmpty: Bool { later.isEmpty && days.allSatisfy(\.events.isEmpty) }
    }

    public static func week(rows: [ProviderSnapshot], now: Date, calendar: Calendar = .current) -> Week {
        let events = rows.flatMap { events(for: $0, now: now) }
            .sorted { ($0.date, $0.providerName, $0.id) < ($1.date, $1.providerName, $1.id) }
        let today = calendar.startOfDay(for: now)
        let starts = (0...7).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
        let days = zip(starts, starts.dropFirst()).map { start, end in
            Day(id: start, events: events.filter { $0.date >= start && $0.date < end })
        }
        let end = starts.last ?? today
        return Week(days: days, later: events.filter { $0.date >= end })
    }

    /// One event per minute at which something of this account resets.
    private static func events(for row: ProviderSnapshot, now: Date) -> [Event] {
        let coming = row.windows.filter { window in
            guard let reset = window.resetsAt, reset > now, !window.isDollarBased else { return false }
            return window.scope != .session || (!window.isStale && window.percentRemaining <= 0)
        }
        let byMinute = Dictionary(grouping: coming) { Int(($0.resetsAt!.timeIntervalSince1970 / 60).rounded()) }
        return byMinute.map { minute, windows in
            let main = windows.first(where: \.isAccountWeekly)
                ?? windows.min { $0.percentRemaining < $1.percentRemaining }!
            var titles: [String] = []
            for window in ([main] + windows) where !titles.contains(window.title) {
                titles.append(window.title)
            }
            return Event(
                id: "\(row.id)|\(minute)",
                date: main.resetsAt!,
                providerId: row.providerId,
                providerName: row.providerName,
                accountLabel: row.accountLabel,
                windows: titles.joined(separator: ", "),
                percentRemaining: main.isStale ? nil : max(0, main.percentRemaining)
            )
        }
    }
}
