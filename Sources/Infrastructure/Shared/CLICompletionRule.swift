import Foundation

/// Tells a PTY run when a TUI screen is actually finished.
///
/// Going idle is not proof that a screen is done. `claude /usage` paints its
/// cost panel plus a `Loading usage data…` placeholder within milliseconds of
/// opening the Usage tab, then fills the quota bars in from a separate request
/// a few seconds later. A capture that stops at the placeholder holds no quota
/// to parse, which surfaced as `Could not find session usage` (issue #271).
///
/// The PTY buffer is cumulative — a redraw appends, it does not erase — so
/// "still loading" cannot be decided by the placeholder disappearing. Readiness
/// is decided by a marker that only the settled screen carries, whether that is
/// the data we wanted or the error that replaced it.
public struct CLICompletionRule: Sendable, Equatable {
    /// Markers whose presence means the screen may still be filling in.
    public let pendingMarkers: [String]
    /// Markers whose presence means the screen has settled, data or error.
    public let readyMarkers: [String]

    public init(pendingMarkers: [String], readyMarkers: [String]) {
        self.pendingMarkers = pendingMarkers
        self.readyMarkers = readyMarkers
    }

    /// True while the output shows a pending marker and no ready marker yet.
    public func isPending(_ text: String) -> Bool {
        guard contains(any: pendingMarkers, in: text) else { return false }
        return !contains(any: readyMarkers, in: text)
    }

    private func contains(any markers: [String], in text: String) -> Bool {
        markers.contains { text.range(of: $0, options: .caseInsensitive) != nil }
    }

    /// The rule for `claude /usage`.
    ///
    /// Ready markers name the SETTLED panel, never the account's window labels:
    /// the CLI paints a bare « Current session » before its bars, so the label
    /// alone stays pending until a real bar (« % used ») arrives.
    ///
    /// A quota line is only ready when it carries a real percentage: CLI
    /// v2.1.318 draws « Current week (all models) / N% used » and, for an
    /// account with no 5-hour meter, **no** « Current session » row at all
    /// (verified on live captures 2026-11-04: the settled screen has the
    /// weekly bars and the words « Current session » never appear). Anchoring
    /// readiness on « Current session » therefore held every run to the
    /// timeout on such accounts.
    ///
    /// Ready markers cover both outcomes so a stalled or rate-limited endpoint
    /// ends the wait as soon as the CLI says so, instead of holding the run open
    /// until the probe timeout.
    public static let claudeUsage = CLICompletionRule(
        // « running SessionStart hooks… 3/18 » precedes the command itself: a
        // capture that stops there never saw /usage run (2026-10-12).
        // The echoed `/usage` stays pending until the Usage tab settles: 16 of
        // 20 failed captures (10–12/10) stopped at « ❯ /usage » + spinner. Safe
        // only because the rule reads the screen text, where the ready markers
        // do match (#186 held every probe to the timeout on raw bytes; #188).
        pendingMarkers: ["Loading usage data", "running SessionStart hooks", "/usage"],
        readyMarkers: [
            // A drawn quota bar — the panel has data, whichever windows the
            // account actually has. A bare section TITLE is deliberately not a
            // marker: this rule's contract is that readiness means the data is
            // there, and the section label is painted before its bars.
            "% used",
            "% left",
            "rate limited",
            "Error:",
            "/usage is only available",
            // Error screens end the wait too, now that the echo is pending.
            "API Error",
            "Please run /login",
            "Unable to connect",
        ]
    )
}
