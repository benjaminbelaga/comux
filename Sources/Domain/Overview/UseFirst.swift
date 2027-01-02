import Foundation

/// Which account of a provider to use first, and why, in one sentence.
///
/// Every account carries its own weekly quota, and what is left when the week
/// resets is lost. So the account whose week resets soonest goes first, unless
/// it has almost nothing left to give. This is advice: Comux switches nothing.
public enum UseFirst {

    /// Below this share (weekly or 5-hour) an account has too little left to
    /// go first just because its week resets sooner.
    public static let minimumPercent: Double = 10

    public struct Advice: Sendable, Equatable {
        public let providerId: String
        /// The advised account row; nil when no account has quota left.
        public let rowId: String?
        public let sentence: String
    }

    /// What the rule knows about one readable account.
    private struct Account {
        let row: ProviderSnapshot
        let name: String
        let weekly: Double
        let reset: Date?
        let session: Double?
        /// When the exhausted windows of an account without quota are all back.
        let backAt: Date?

        var usable: Bool { weekly > 0 && session != 0 }

        var tier: Int {
            if weekly < UseFirst.minimumPercent { return 2 }
            if let session, session < UseFirst.minimumPercent { return 1 }
            return 0
        }
    }

    /// Advice per provider, keyed by provider id. Only providers with several
    /// accounts and at least one weekly reading get one.
    public static func advice(for rows: [ProviderSnapshot], now: Date) -> [String: Advice] {
        let accounts = Dictionary(grouping: rows.filter { $0.accountLabel != nil }, by: \.providerId)
        return accounts.compactMapValues { advise($0, now: now) }
    }

    private static func advise(_ rows: [ProviderSnapshot], now: Date) -> Advice? {
        guard rows.count > 1, let providerId = rows.first?.providerId else { return nil }
        let read = rows.compactMap { account($0, now: now) }
        let ranked = read.enumerated()
            .filter { $0.element.usable }
            .sorted { lhs, rhs in
                let l = (lhs.element.tier, lhs.element.reset ?? .distantFuture, -lhs.element.weekly, lhs.offset)
                let r = (rhs.element.tier, rhs.element.reset ?? .distantFuture, -rhs.element.weekly, rhs.offset)
                return l < r
            }
            .map(\.element)

        guard let first = ranked.first else {
            // Only say "no account" when every account was actually read.
            guard read.count == rows.count,
                  let next = read.filter({ $0.backAt != nil }).min(by: { $0.backAt! < $1.backAt! }),
                  let back = next.backAt
            else { return nil }
            return Advice(
                providerId: providerId,
                rowId: nil,
                sentence: "No account has quota left. \(next.name) comes back first, in \(wait(until: back, from: now))."
            )
        }
        return Advice(
            providerId: providerId,
            rowId: first.row.id,
            sentence: sentence(first, others: Array(ranked.dropFirst()), allRead: read.count == rows.count, now: now)
        )
    }

    private static func sentence(_ first: Account, others: [Account], allRead: Bool, now: Date) -> String {
        let left = "\(Int(first.weekly.rounded()))%"
        guard !others.isEmpty else {
            return allRead
                ? "Use \(first.name): it is the only account with quota left right now."
                : "Use \(first.name): it is the only account Comux can confirm has quota left."
        }
        guard let reset = first.reset else {
            return "Use \(first.name) first: it has the most weekly quota left (\(left))."
        }
        // An account that resets sooner but was passed over needs its reason said.
        if let sooner = others
            .filter({ ($0.reset ?? .distantFuture) < reset })
            .min(by: { $0.reset! < $1.reset! }) {
            return sooner.weekly < minimumPercent
                ? "Use \(first.name) first: \(sooner.name) resets sooner but has under 10% of its week left."
                : "Use \(first.name) first: \(sooner.name) resets sooner but its 5-hour limit is almost used up."
        }
        return "Use \(first.name) first: its week resets soonest, in \(wait(until: reset, from: now)), "
            + "and the \(left) left would be lost."
    }

    private static func account(_ row: ProviderSnapshot, now: Date) -> Account? {
        guard !row.needsReconnect, row.errorMessage == nil, let name = row.accountLabel else { return nil }
        let live = row.windows.filter { !$0.isStale && !$0.isDollarBased }
        // A weekly reading whose reset has passed describes the previous week.
        guard let weekly = live.first(where: \.isAccountWeekly),
              weekly.resetsAt.map({ $0 > now }) ?? true
        else { return nil }
        let session = live.first { $0.scope == .session && ($0.resetsAt.map { $0 > now } ?? true) }
        let exhausted = ([weekly, session].compactMap { $0 }).filter { $0.percentRemaining <= 0 }
        let backs = exhausted.compactMap(\.resetsAt)
        return Account(
            row: row,
            name: name,
            weekly: max(0, weekly.percentRemaining),
            reset: weekly.resetsAt,
            session: session.map { max(0, $0.percentRemaining) },
            backAt: !exhausted.isEmpty && backs.count == exhausted.count ? backs.max() : nil
        )
    }

    /// "3d 4h", "5h 20m" or "12m".
    public static func wait(until date: Date, from now: Date) -> String {
        let minutes = max(1, Int(date.timeIntervalSince(now) / 60))
        let days = minutes / 1440, hours = (minutes % 1440) / 60
        if days > 0 { return hours > 0 ? "\(days)d \(hours)h" : "\(days)d" }
        if hours > 0 { return minutes % 60 > 0 ? "\(hours)h \(minutes % 60)m" : "\(hours)h" }
        return "\(minutes)m"
    }
}
