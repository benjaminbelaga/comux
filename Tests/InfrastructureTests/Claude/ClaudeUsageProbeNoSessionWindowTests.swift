import Testing
import Foundation
@testable import Infrastructure
@testable import Domain

/// Regression suite for `Could not find session usage`, which fired several
/// times per hour on an account whose Usage tab publishes no 5-hour row.
///
/// Ground truth: CLI v2.1.318 draws « Current session » only for accounts that
/// have a 5-hour meter. On an account without one the SETTLED panel carries
/// `Current week (all models)` + `Current week (Fable)` and the words
/// « Current session » never appear — verified across the 490 captures in
/// the app log and a fresh live capture,
/// where the panel was fully drawn (44 % used) with no session section.
///
/// The old parser required `sessionPct` and threw otherwise, so a perfectly
/// parseable panel was reported as an unparseable one.
@Suite
struct ClaudeUsageProbeNoSessionWindowTests {

    /// A settled panel as the real CLI renders it for an account with no
    /// 5-hour meter.
    static let settledPanelWithoutSession = """
    Claude Code v2.1.318
    Opus 5.5 with xhigh effort · Claude Ultra

    Settings Status Config Usage Stats

    Session

    Total cost:            $0.0000
    Total duration (API):  0s
    Total duration (wall): 25s
    Total code changes:    0 lines added, 0 lines removed
    Usage: 0 input, 0 output, 0 cache read, 0 cache write

    Current week (all models)
    ████████████████████ 44% used
    Resets Nov 11 at 2:59pm (Europe/Paris)

    Current week (Fable)
    0% used
    Resets Nov 11 at 3pm (Europe/Paris)

    What's contributing to your usage?
    Approximate · sessions on this machine only
    """

    @Test
    func `a settled panel with no session row parses instead of failing`() throws {
        let snapshot = try ClaudeUsageProbe.parse(Self.settledPanelWithoutSession)

        #expect(snapshot.providerId == "claude")
        #expect(!snapshot.quotas.isEmpty)
    }

    @Test
    func `no session quota is invented when the account has no 5-hour meter`() throws {
        let snapshot = try ClaudeUsageProbe.parse(Self.settledPanelWithoutSession)

        #expect(!snapshot.quotas.contains { $0.quotaType == .session })
    }

    @Test
    func `the weekly bars are read from a panel without a session row`() throws {
        let snapshot = try ClaudeUsageProbe.parse(Self.settledPanelWithoutSession)

        let weekly = snapshot.quotas.first { $0.quotaType == .weekly }
        #expect(weekly != nil)
        // "44% used" → 56 % remaining.
        #expect(weekly?.percentRemaining == 56)

        let fable = snapshot.quotas.first { $0.quotaType == .modelSpecific("fable") }
        #expect(fable != nil)
        #expect(fable?.percentRemaining == 100)
    }

    @Test
    func `a cost panel with no placeholder is a parse failure`() {
        // A SETTLED cost panel with no bars and no placeholder: retrying
        // reproduces it, so it is a real parse failure. Only a capture that
        // still shows the placeholder is temporary (see the next test).
        let costOnly = """
        Claude Code v2.1.318

        Settings Status Config Usage Stats

        Session

        Total cost:            $0.0000
        Total duration (API):  0s
        """

        #expect(throws: ProbeError.parseFailed("Could not find session usage")) {
            _ = try ClaudeUsageProbe.parse(costOnly)
        }
    }

    @Test
    func `a pending usage panel reads as a temporary failure, not an expired login`() {
        let loading = """
        Claude Code v2.1.318

        Settings Status Config Usage Stats

        Session

        Loading usage data…
        """

        // The point is that it must NOT be an auth verdict, and must say the
        // data never arrived rather than blame the account.
        #expect(throws: ProbeError.executionFailed(
            "Claude usage data did not finish loading — the usage endpoint may be rate limited. Try again in a moment."
        )) {
            _ = try ClaudeUsageProbe.parse(loading)
        }
    }

    @Test
    func `a pending panel is never reported as an authentication requirement`() {
        let loading = "Loading usage data…"

        do {
            _ = try ClaudeUsageProbe.parse(loading)
            Issue.record("expected a thrown probe error")
        } catch let error as ProbeError {
            #expect(error != .authenticationRequired)
            #expect(error != .sessionExpired())
            guard case .executionFailed = error else {
                Issue.record("expected a plain execution failure, got \(error)")
                return
            }
        } catch {
            Issue.record("unexpected error type: \(error)")
        }
    }

    // MARK: - Repaint: the final screen lost the bars

    /// The SwiftTerm replay only returns the FINAL composed screen. When the
    /// CLI repaints over the panel (plugin footprint, "what's contributing"),
    /// the weekly bars survive only in the ANSI-stripped stream — and on an
    /// account with no 5-hour meter there is no « Current session » row to
    /// anchor that fallback on, so it must accept « Current week » too.
    @Test
    func `a repaint that erased the weekly bars is recovered from the raw stream`() throws {
        // The panel is emitted, then a repaint ERASES it. Scrolling with blank
        // lines is not enough: TerminalRenderer.extractScreenText iterates the
        // scrollback too (rows + scrollback), so the bars would survive and the
        // guard below would fail. ESC[2J clears the screen and ESC[3J clears
        // the scrollback, which is what the real CLI does when it repaints.
        let erase = "\u{1B}[2J\u{1B}[3J\u{1B}[H"
        let captured = Self.settledPanelWithoutSession + "\r\n" + erase
            + """
            Plugin skill-listing footprint
            codex                2 skills · ~75 tok/turn
            runpod               1 skill  · ~40 tok/turn
            Total                       ~115 tok/turn
            """

        // The rendered final screen really has lost the quota section.
        let rendered = ClaudeUsageProbe.renderForTesting(captured)
        #expect(rendered.range(of: "Current week", options: .caseInsensitive) == nil,
                "fixture must actually lose the bars on the final screen; got: \(rendered.suffix(200))")

        let snapshot = try ClaudeUsageProbe.parse(captured)
        #expect(snapshot.quotas.contains { $0.quotaType == .weekly })
    }

    /// A 5-hour account whose repaint erased ONLY the session section: the
    /// final screen still carries « Current week », so a fallback that waits
    /// for EVERY marker to disappear keeps the truncated screen, drops the
    /// session quota, and can make the row read as usable.
    @Test
    func `a repaint that erased only the session section keeps the session quota`() throws {
        let erase = "\u{1B}[2J\u{1B}[3J\u{1B}[H"
        // Session section first, then the weekly sections; the repaint wipes
        // everything, then the CLI redraws only the weekly part.
        let captured = """
        Current session
        ████████░░░░░░░░░░░░ 60% left
        Resets in 2h 15m

        Current week (all models)
        ██████████░░░░░░░░░░ 35% left
        Resets Jan 15, 3:30pm (America/Los_Angeles)
        """
        + "\r\n" + erase + """
        Current week (all models)
        ██████████░░░░░░░░░░ 35% left
        Resets Jan 15, 3:30pm (America/Los_Angeles)
        """

        // The final screen keeps the weekly section and has lost the session.
        let rendered = ClaudeUsageProbe.renderForTesting(captured)
        #expect(rendered.range(of: "Current week", options: .caseInsensitive) != nil,
                "fixture must KEEP a section on the final screen, or it tests the other path")
        #expect(rendered.range(of: "Current session", options: .caseInsensitive) == nil,
                "fixture must lose the session section on the final screen")

        let snapshot = try ClaudeUsageProbe.parse(captured)
        let session = snapshot.quotas.first { $0.quotaType == .session }
        #expect(session != nil, "the session quota must be recovered from the raw stream")
        #expect(session?.percentRemaining == 60)
    }

    // MARK: - Settled vs truncated

    /// A SETTLED capture with no quota bar is a real parse failure: retrying
    /// reproduces it, so dressing it as « temporary » would hide a permanent
    /// format change behind a reassuring message.
    @Test
    func `a settled capture with no bar stays a parse failure`() {
        do {
            _ = try ClaudeUsageProbe.parse("Claude Code v2.1.318\n\nSettings Status Config Usage Stats")
            Issue.record("expected a thrown probe error")
        } catch let error as ProbeError {
            guard case .parseFailed = error else {
                Issue.record("a settled barless panel must be parseFailed, got \(error)")
                return
            }
        } catch {
            Issue.record("unexpected error type: \(error)")
        }
    }

    /// A capture whose text still shows the placeholder reports that the data
    /// never arrived — never that the account needs a login. The placeholder is
    /// read from the TEXT, so a slow panel that reaches the probe timeout still
    /// lands here.
    @Test
    func `a capture still showing the placeholder reports data that never arrived`() {
        do {
            _ = try ClaudeUsageProbe.parse(
                "Claude Code v2.1.318\n\nSettings Status Config Usage Stats\nSession\nLoading usage data…"
            )
            Issue.record("expected a thrown probe error")
        } catch let error as ProbeError {
            #expect(error != .authenticationRequired)
            #expect(error != .sessionExpired())
            guard case .executionFailed(let message) = error else {
                Issue.record("expected a plain execution failure, got \(error)")
                return
            }
            #expect(message.contains("did not finish loading"))
        } catch {
            Issue.record("unexpected error type: \(error)")
        }
    }

    /// The folder-trust guard looked only for « current session », so on an
    /// account with no 5-hour meter a stream holding the trust prompt beside
    /// valid « Current week » bars was reported as `.folderTrustRequired` even
    /// though /usage had clearly run.
    @Test
    func `a trust prompt beside Current week bars is not a trust requirement`() {
        let captured = """
        Do you trust the files in this folder?
        ❯ 1. Yes, I trust this folder
          2. No, exit

        Current week (all models)
        ████████████████████ 44% used
        Resets Nov 11 at 2:59pm (Europe/Paris)
        """

        #expect(ClaudeUsageProbe.usageErrorForTesting(captured) != .folderTrustRequired)
    }

    @Test
    func `a trust prompt with no quota bar still requires folder trust`() {
        let captured = """
        Do you trust the files in this folder?
        ❯ 1. Yes, I trust this folder
          2. No, exit
        """
        #expect(ClaudeUsageProbe.usageErrorForTesting(captured) == .folderTrustRequired)
    }

    @Test
    func `a full panel with a session row still parses its session quota`() throws {
        // The pre-existing shape must keep working unchanged.
        let withSession = """
        Current session
        ████████░░░░░░░░░░░░ 60% left
        Resets in 2h 15m

        Current week (all models)
        ██████████░░░░░░░░░░ 35% left
        Resets Jan 15, 3:30pm (America/Los_Angeles)
        """

        let snapshot = try ClaudeUsageProbe.parse(withSession)
        let session = snapshot.quotas.first { $0.quotaType == .session }
        #expect(session != nil)
        #expect(session?.percentRemaining == 60)
    }

    // MARK: - Echoed /usage with an active spinner and no panel yet

    /// Synthetic capture shaped like the 3 Mac failures: banner, echoed
    /// command, prompt and an active spinner line, then the budget expired
    /// before any usage panel arrived. It must be a neutral transient
    /// no-response — never a parse, rate-limit, login or timeout verdict.
    @Test
    func `echoed usage plus an active spinner before any panel is a transient no response`() {
        let spinnerOnly = """
        Claude Code v2.1.318
        Opus 5.5 with xhigh effort · Claude Max

        ❯ /usage
        ✻ Thinking… (esc to interrupt · 0s)

        ❯
        """
        do {
            _ = try ClaudeUsageProbe.parse(spinnerOnly)
            Issue.record("expected a thrown probe error")
        } catch let error as ProbeError {
            #expect(error == .executionFailed(ClaudeUsageProbe.noResponseBeforePanel))
            #expect(error != .parseFailed("Could not find session usage"))
            #expect(error != .timeout)
            #expect(error != .authenticationRequired)
            #expect(error != .sessionExpired())
            if case .rateLimited = error {
                Issue.record("a stalled spinner must not be dressed as a throttle")
            }
            let message = error.localizedDescription.lowercased()
            #expect(!message.contains("parse"))
            #expect(!message.contains("rate"))
            #expect(!message.contains("log in") && !message.contains("login"))
            #expect(!message.contains("timeout") && !message.contains("timed out"))
        } catch {
            Issue.record("unexpected error type: \(error)")
        }
    }

    /// The real CLI also paints the status line as « Esc to cancel » inside a
    /// parenthesised spinner, not only « esc to interrupt ».
    @Test
    func `an inline Esc to cancel spinner after the echo is a transient no response`() {
        let spinnerWithEscToCancel = """
        Claude Code v2.1.318

        ❯ /usage
        ✽ Pondering… (esc to cancel · 2s)
        """
        #expect(throws: ProbeError.executionFailed(ClaudeUsageProbe.noResponseBeforePanel)) {
            try ClaudeUsageProbe.parse(spinnerWithEscToCancel)
        }
    }

    /// Table of borders, footers, arrows and historical spinners that are NOT
    /// positive evidence the echoed command is still pending. Every one must
    /// remain a parse/format diagnostic. The historical spinner precedes the
    /// last valid echo; the rest have no visible status phrase before
    /// « Esc to cancel ».
    static let nonEvidenceAfterEcho: [(String, String)] = [
        ("missing closing dot", "❯ /usage\n✢  7 agents ·  esc to interrupt"),
        ("double-spaced hint on a settled panel", "❯ /usage\n✢  7 agents ·  esc to interrupt ·  ← for agents\nCurrent week"),
        ("double-spaced hint before a newer echo", "❯ /usage\n✢  7 agents ·  esc to interrupt ·  ← for agents\n❯ /usage"),
        ("boxed footer", "Claude Code v2.1.318\n❯ /usage\n│ Esc to cancel │"),
        ("bare parenthesised footer", "Claude Code v2.1.318\n❯ /usage\n(Esc to cancel)"),
        ("arrowed footer", "Claude Code v2.1.318\n❯ /usage\n↳ esc to cancel"),
        ("historical spinner before the echo", "✳ Working… (esc to interrupt)\nClaude Code v2.1.318\n❯ /usage\n"),
        ("plain footer", "Claude Code v2.1.318\n❯ /usage\nEsc to cancel"),
        ("old compact hint paint before settled title", "Claude Code v2.1.318\n❯ /usage\n  (shift+tab to cycle) · esc to interrupt · ↓ 100 tokens\nCurrent session"),
    ]

    @Test(arguments: nonEvidenceAfterEcho)
    func `footer or historical spinner alone after the echo is a parse failure`(name: String, capture: String) {
        #expect(throws: ProbeError.parseFailed("Could not find session usage")) {
            try ClaudeUsageProbe.parse(capture)
        }
    }

    /// Table of positive in-progress evidence painted AFTER the last echoed
    /// `/usage`, with no settled panel: each is the neutral transient response.
    static let progressEvidenceAfterEcho: [(String, String)] = [
        ("extra redraw column", "❯  /usage\n❯ \n⏵⏵ auto mode on\n✢  7 agents ·  esc to interrupt ·  ← for agents"),
        ("extra gaps inside the interrupt hint", "❯ /usage\n·  Esc  to  interrupt  ·"),
        ("parenthesised Esc to cancel with status", "Claude Code v2.1.318\n❯ /usage\n✽ Pondering… (esc to cancel · 2s)"),
        ("Working Esc to interrupt", "Claude Code v2.1.318\n❯ /usage\n✳ Working (Esc to interrupt)"),
        ("Thinking Esc to interrupt", "Claude Code v2.1.318\n❯ /usage\n✻ Thinking… (esc to interrupt · 0s)"),
        ("running SessionStart hooks", "Claude Code v2.1.296\n❯ /usage\n✢ Flummoxing… (running SessionStart hooks… 0/18 · 0s)"),
        ("latest echo after an earlier echo", "Claude Code v2.1.318\n❯ /usage\n✻ Thinking… (esc to interrupt · 0s)\n❯ /usage\n✳ Working (Esc to interrupt)"),
        ("compact separator-delimited interrupt hint", "Claude Code v2.1.318\n❯ /usage\n  (shift+tab to cycle) · esc to interrupt · ↓ 100 tokens"),
    ]

    @Test(arguments: progressEvidenceAfterEcho)
    func `progress evidence after the last echo is a transient no response`(name: String, capture: String) {
        #expect(throws: ProbeError.executionFailed(ClaudeUsageProbe.noResponseBeforePanel)) {
            try ClaudeUsageProbe.parse(capture)
        }
    }

    /// SessionStart hooks still running after the echoed command is an active
    /// in-progress marker, with no panel on screen yet.
    @Test
    func `running SessionStart hooks spinner after the echo is a transient no response`() {
        let hooks = """
        Claude Code v2.1.296

        ❯ /usage
        ✢ Flummoxing… (running SessionStart hooks… 0/18 · 0s)
        """
        #expect(throws: ProbeError.executionFailed(ClaudeUsageProbe.noResponseBeforePanel)) {
            try ClaudeUsageProbe.parse(hooks)
        }
    }

    /// Adjacent negative: a bare title or the word /usage alone is never
    /// proof of a timeout or a transient response — it stays a parse failure.
    @Test
    func `a bare title after the echoed command is not a transient no response`() {
        let bareTitle = """
        Claude Code v2.1.318

        ❯ /usage
        Current session
        """
        do {
            _ = try ClaudeUsageProbe.parse(bareTitle)
            Issue.record("expected a thrown probe error")
        } catch let error as ProbeError {
            #expect(error == .parseFailed("Could not find session usage"))
        } catch {
            Issue.record("unexpected error type: \(error)")
        }
    }

    @Test
    func `the echoed word usage without a spinner is not a transient no response`() {
        let echoOnly = """
        Claude Code v2.1.318
        Opus 5.5 with xhigh effort · Claude Max

        ❯ /usage
        ❯
        """
        #expect(throws: ProbeError.parseFailed("Could not find session usage")) {
            try ClaudeUsageProbe.parse(echoOnly)
        }
    }

    /// Adjacent negative: the settled Usage tab header (with no bars) after an
    /// echoed /usage is an unknown settled format, not a spinning CLI — even
    /// if a leftover spinner glyph is still in the cumulative buffer.
    @Test
    func `a settled Usage tab header without bars stays a parse failure`() {
        let settledTabHeader = """
        Claude Code v2.1.318

        ❯ /usage
        ✻ Thinking… (esc to interrupt · 0s)

        Settings  Status  Config  Usage  Stats
        """
        #expect(throws: ProbeError.parseFailed("Could not find session usage")) {
            try ClaudeUsageProbe.parse(settledTabHeader)
        }
    }

    @Test
    func `a settled bare Current session title beside an old spinner stays a parse failure`() {
        let settledTitle = """
        Claude Code v2.1.318

        ❯ /usage
        ✻ Thinking… (esc to interrupt · 0s)

        Current session
        """
        #expect(throws: ProbeError.parseFailed("Could not find session usage")) {
            try ClaudeUsageProbe.parse(settledTitle)
        }
    }

    @Test
    func `a bare Esc to cancel footer without a spinner stays a parse failure`() {
        let footerOnly = """
        Claude Code v2.1.318

        ❯ /usage
          Session
          Total cost: $0.0000
        Esc to cancel
        """
        #expect(throws: ProbeError.parseFailed("Could not find session usage")) {
            try ClaudeUsageProbe.parse(footerOnly)
        }
    }

    /// Successful data that arrived after the old spinner: the PTY buffer is
    /// cumulative, so the spinner line is still present, yet the settled bars
    /// must parse normally.
    @Test
    func `successful quota bars after an old spinner parse normally`() throws {
        let captured = """
        Claude Code v2.1.318
        Opus 5.5 with xhigh effort · Claude Max

        ❯ /usage
        ✻ Thinking… (esc to interrupt · 0s)

        Current session
        ████████░░░░░░░░░░░░ 60% left
        Resets in 2h 15m

        Current week (all models)
        ██████████░░░░░░░░░░ 35% left
        Resets Jan 15, 3:30pm (America/Los_Angeles)
        """
        let snapshot = try ClaudeUsageProbe.parse(captured)
        let session = snapshot.quotas.first { $0.quotaType == .session }
        let weekly = snapshot.quotas.first { $0.quotaType == .weekly }
        #expect(session?.percentRemaining == 60)
        #expect(weekly?.percentRemaining == 35)
    }

    /// The existing loading placeholder keeps its own message even when the
    /// echoed command and an old spinner are also in the buffer.
    @Test
    func `loading placeholder after an old spinner keeps the loading message`() {
        let loading = """
        Claude Code v2.1.318

        ❯ /usage
        ✻ Thinking… (esc to interrupt · 0s)

        Settings Status Config Usage Stats
        Session
        Loading usage data…
        """
        #expect(throws: ProbeError.executionFailed(
            "Claude usage data did not finish loading — the usage endpoint may be rate limited. Try again in a moment."
        )) {
            try ClaudeUsageProbe.parse(loading)
        }
    }

    /// An error marker inside the same buffer still wins over the spinner
    /// branch.
    @Test
    func `a rate limit error after the echo and spinner stays a throttle`() {
        let throttled = """
        Claude Code v2.1.318

        ❯ /usage
        ✻ Thinking… (esc to interrupt · 0s)
        Error: Rate limited. Please wait before sending another message.
        """
        do {
            _ = try ClaudeUsageProbe.parse(throttled)
            Issue.record("expected a thrown probe error")
        } catch let error as ProbeError {
            guard case .rateLimited = error else {
                Issue.record("expected .rateLimited, got \(error)")
                return
            }
        } catch {
            Issue.record("unexpected error type: \(error)")
        }
    }

    /// The API billing cost panel with no bars still routes to /cost, even
    /// when the cumulative buffer still shows the old spinner.
    @Test
    func `an API billing panel after an old spinner still routes to the cost fallback`() {
        let billing = """
        Claude Code v2.1.318

        ❯ /usage
        ✻ Thinking… (esc to interrupt · 0s)

        Settings Status Config Usage Stats
        Opus 5.5 · API Usage Billing
        Session
        Total cost:            $0.0000
        Total duration (API):  0s
        """
        #expect(throws: ProbeError.subscriptionRequired) {
            try ClaudeUsageProbe.parse(billing)
        }
    }

    // MARK: - Lost-echo repaint, idle prompt and capture isolation

    static let eraseScreen = "\u{1B}[2J\u{1B}[3J\u{1B}[H"

    /// CR-joined capture whose full-width repaint erased the echoed command.
    static let fullWidthRepaint = [
        "Claude Code v2.1.318",
        "❯ /usage",
        "working",
        " " + String(repeating: "─", count: 160),
        "❯  ",
        " " + String(repeating: "─", count: 160),
        "  (shift+tab to cycle) · esc to interrupt · ↓ 100 tokens",
    ].joined(separator: "\r")

    static let spinner = "✻ Thinking… (esc to interrupt · 0s)"
    static let hint = "  (shift+tab to cycle) · esc to interrupt · ↓ 100 tokens"
    static let parseFailed = ProbeError.parseFailed("Could not find session usage")
    static let transient = ProbeError.executionFailed(ClaudeUsageProbe.noResponseBeforePanel)

    static func lines(_ text: String) -> [String] {
        text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    static func hasStrictEcho(_ text: String) -> Bool {
        lines(text).contains { raw in
            var line = raw
            if let first = line.first, "❯>›".contains(first) { line.removeFirst() }
            return line.trimmingCharacters(in: .whitespaces) == "/usage"
        }
    }

    static func erased(_ after: String) -> String {
        "Claude Code v2.1.318\n❯ /usage\n\(spinner)\n\(after)\n" + eraseScreen + after + "\n"
    }

    static func capture(_ body: String) -> String {
        "Claude Code v2.1.318\n❯ /usage\n\(spinner)\n\(body)\r\n" + eraseScreen + hint + "\r\n"
    }

    @Test
    func `full width repaint with lost echo is a transient no response`() {
        let rendered = ClaudeUsageProbe.renderForTesting(Self.fullWidthRepaint)
        #expect(!Self.hasStrictEcho(rendered))
        #expect(rendered.contains("────") && rendered.contains("· esc to interrupt ·"))
        #expect(Self.hasStrictEcho(ANSIStripper.strip(Self.fullWidthRepaint)))
        #expect(throws: Self.transient) { try ClaudeUsageProbe.parse(Self.fullWidthRepaint) }
    }

    @Test
    func `lost echo transient error carries the neutral message`() {
        do {
            _ = try ClaudeUsageProbe.parse(Self.fullWidthRepaint)
            Issue.record("expected a thrown probe error")
        } catch let error as ProbeError {
            #expect(error == Self.transient)
            #expect(error.localizedDescription.contains("no usage panel"))
            #expect(error != Self.parseFailed)
        } catch {
            Issue.record("unexpected error type: \(error)")
        }
    }

    /// Erased-spinner fixture, plus table of synthetic CR/ANSI captures.
    static let lostEchoCases: [(String, String, ProbeError)] = [
        ("erased spinner", [
            "Claude Code v2.1.318", "❯ /usage", Self.spinner,
            " " + String(repeating: "─", count: 160),
        ].joined(separator: "\r"), Self.parseFailed),
        ("no command anywhere", [
            "Claude Code v2.1.318", "working",
            " " + String(repeating: "─", count: 160), Self.hint,
        ].joined(separator: "\r"), Self.parseFailed),
        ("malformed hint", [
            "Claude Code v2.1.318", "❯ /usage", "working",
            " " + String(repeating: "─", count: 160), "esc to interrupt",
        ].joined(separator: "\r"), Self.parseFailed),
        ("stale spinner then bare prompt", Self.erased("\(Self.spinner)\n❯"), Self.parseFailed),
        ("repaint to bare prompt", Self.erased("❯"), Self.parseFailed),
        ("erased rate limit", Self.capture("Error: Rate limited. try later"), Self.parseFailed),
        ("erased auth error", Self.capture("Token has expired"), Self.parseFailed),
        ("settled tab header", "Claude Code v2.1.318\n❯ /usage\n\(Self.spinner)\n"
            + Self.eraseScreen + "\(Self.spinner)\r\nSettings  Status  Config  Usage  Stats\r\n", Self.parseFailed),
        ("erased cost panel", Self.capture("Settings Status Config Usage Stats\nOpus 5.5 · API Usage Billing\nSession\nTotal cost:            $0.0000\nTotal duration (API):  0s"), Self.parseFailed),
    ]

    @Test(arguments: lostEchoCases)
    func `lost echo refusal table stays a parse failure`(name: String, capture: String, expected: ProbeError) {
        #expect(throws: expected) { try ClaudeUsageProbe.parse(capture) }
    }

    @Test
    func `weekly bar erased by repaint is still parsed`() throws {
        let capture = Self.capture("Current week (all models)\n████████████████████ 44% used\nResets Nov 11 at 2:59pm (Europe/Paris)")
        let rendered = ClaudeUsageProbe.renderForTesting(capture)
        #expect(!rendered.contains("Current week"))
        let snapshot = try ClaudeUsageProbe.parse(capture)
        #expect(snapshot.quotas.first { $0.quotaType == .weekly }?.percentRemaining == 56)
    }

    @Test
    func `idle glyph and trailing blank lines beside progress`() {
        let probe = ClaudeUsageProbe(accountInfoResolver: NoOpAccountInfoResolver())
        let stripped = "Claude Code v2.1.318\n❯ /usage\n\(Self.spinner)"
        #expect(probe.isSpinningAfterLostEcho(clean: "\(Self.spinner)\n   \n\n  ", stripped: stripped))
        #expect(!probe.isSpinningAfterLostEcho(clean: "\(Self.spinner)\n❯\n", stripped: stripped))

        let blanks = ClaudeUsageProbe.renderForTesting(Self.erased("\(Self.spinner)\n\n\n"))
        #expect(blanks.contains("esc to interrupt"))
        #expect(throws: Self.transient) { try ClaudeUsageProbe.parse(Self.erased("\(Self.spinner)\n\n\n")) }

        let visibleIdle = "Claude Code v2.1.318\n\n❯ /usage\n\(Self.spinner)\n\n❯"
        #expect(throws: Self.transient) { try ClaudeUsageProbe.parse(visibleIdle) }

        let erasedIdle = Self.erased("\(Self.spinner)\n❯")
        let rendered = ClaudeUsageProbe.renderForTesting(erasedIdle)
        #expect(rendered.contains("❯") && !Self.hasStrictEcho(rendered))
        #expect(throws: Self.parseFailed) { try ClaudeUsageProbe.parse(erasedIdle) }
    }

    @Test
    func `capture policy keeps fixtures and test hosts quiet from production`() {
        let runtime = ClaudeUsageProbe.RawCapturePolicy.runtime
        let fixture = ClaudeUsageProbe.RawCapturePolicy.fixture
        #expect(runtime.recordsCapture(isTesting: false))
        #expect(!runtime.recordsCapture(isTesting: true))
        #expect(!fixture.recordsCapture(isTesting: false))
        #expect(!fixture.recordsCapture(isTesting: true))
        #expect(throws: Self.parseFailed) {
            try ClaudeUsageProbe.parse("Claude Code v2.1.318\nSettings Status Config Usage Stats")
        }
        #expect(throws: ProbeError.parseFailed("Could not find total cost")) {
            try ClaudeUsageProbe.parseCost("not a cost panel")
        }
    }
}
