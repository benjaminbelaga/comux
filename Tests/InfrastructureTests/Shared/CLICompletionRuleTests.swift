import Testing
import Foundation
@testable import Infrastructure

@Suite
struct CLICompletionRuleTests {

    /// What `claude /usage` paints within milliseconds of opening the Usage tab —
    /// the cost panel plus a placeholder, before the quota request comes back.
    static let loadingScreen = """
    Claude Code v2.1.251
    Opus 5 (1M context) · Claude Max

      Settings  Status  Config  Usage  Stats

      Session
        Total cost:            $0.0000
        Total duration (API):  0s
        Usage:                 0 input, 0 output, 0 cache read, 0 cache write

        Loading usage data…

      Esc to cancel
    """

    /// The same capture a few seconds later. The PTY buffer is cumulative, so the
    /// placeholder is still in the text — readiness comes from the quota bars.
    static let loadedScreen = loadingScreen + """

      Current session
        ▌                       1% used
        Resets 3:20pm (Asia/Shanghai)
    """

    @Test
    func `output is pending while the placeholder is the only thing rendered`() {
        #expect(CLICompletionRule.claudeUsage.isPending(Self.loadingScreen))
    }

    @Test
    func `output is ready once quota bars arrive even though the placeholder remains`() {
        #expect(!CLICompletionRule.claudeUsage.isPending(Self.loadedScreen))
    }

    @Test
    func `output without a placeholder is never pending`() {
        let costPanelOnly = """
        Opus 5 (1M context) · API Usage Billing
          Session
            Total cost:            $0.0000
        """
        #expect(!CLICompletionRule.claudeUsage.isPending(costPanelOnly))
    }

    @Test
    func `a settled error ends the wait instead of stalling until the timeout`() {
        let rateLimited = Self.loadingScreen + "\nError: Usage endpoint is rate limited. Please try again in a moment."
        #expect(!CLICompletionRule.claudeUsage.isPending(rateLimited))
    }

    @Test
    func `markers match regardless of case`() {
        let rule = CLICompletionRule(pendingMarkers: ["loading"], readyMarkers: ["done"])
        #expect(rule.isPending("LOADING…"))
        #expect(!rule.isPending("LOADING… DONE"))
    }
    @Test
    func `the SessionStart hook phase is pending until the usage screen arrives`() {
        // Captured 2026-10-12: /usage typed, the CLI still running its hooks.
        let hooks = """
        ❯ /usage
        ✢ Flummoxing… (running SessionStart hooks… 0/18 · 0s)
        """
        #expect(CLICompletionRule.claudeUsage.isPending(hooks))
        #expect(!CLICompletionRule.claudeUsage.isPending(hooks + "\n" + Self.loadedScreen))
    }

    @Test
    func `the echoed command is pending until the usage tab settles`() {
        // Captured 2026-10-12: the banner and « ❯ /usage », no Usage tab yet.
        let echo = """
        Claude Code v2.1.296
        ❯ /usage
        ✻
        """
        #expect(CLICompletionRule.claudeUsage.isPending(echo))
        #expect(!CLICompletionRule.claudeUsage.isPending(echo + "\n" + Self.loadedScreen))
        #expect(!CLICompletionRule.claudeUsage.isPending(echo + "\n/usage is only available for subscription plans"))
        for failure in ["API Error: 529 overloaded", "Invalid API key · Please run /login",
                        "Unable to connect to Anthropic services"] {
            #expect(!CLICompletionRule.claudeUsage.isPending(echo + "\n" + failure),
                    "an error screen ends the wait instead of holding to the timeout: \(failure)")
        }
        #expect(CLICompletionRule.claudeUsage.isPending(echo + "\nTip: use /login to switch accounts"),
                "a tip that mentions /login is not an error screen")
    }

    @Test
    func `a settled panel without a session row ends the wait`() {
        // Live capture 2026-11-04: the real CLI settled the Usage tab on an
        // account with no 5-hour meter. The echo « ❯ /usage » is still in the
        // cumulative buffer, so only a data-bearing ready marker can release
        // the run — anchoring on « Current session » held it to the timeout.
        let noSessionPanel = """
        ❯ /usage
          Settings  Status   Config   Usage   Stats
        Session
        Total cost:            $0.0000
        Current week (all models)
        █████████████████████ 44% used
        Resets Nov 11 at 2:59pm (Europe/Paris)
        """
        #expect(!CLICompletionRule.claudeUsage.isPending(noSessionPanel))
        #expect(noSessionPanel.range(of: "Current session", options: .caseInsensitive) == nil,
                "the fixture must not contain the label that used to gate readiness")
    }

    @Test
    func `a weekly bar alone is a ready marker`() {
        let weeklyOnly = "❯ /usage\nCurrent week (all models) 44% used"
        #expect(!CLICompletionRule.claudeUsage.isPending(weeklyOnly))
    }

    @Test
    func `a bare Current session title after the echo is not ready`() {
        // The CLI can paint the « Current session » label before the bars fill
        // in; the label alone must stay pending until a real percentage arrives.
        let bareTitle = "❯ /usage\nCurrent session\n"
        #expect(CLICompletionRule.claudeUsage.isPending(bareTitle))
        #expect(!CLICompletionRule.claudeUsage.isPending(bareTitle + "  42% used"))
    }

    @Test
    func `a bare Current session title after the loading placeholder is not ready`() {
        let bareTitle = Self.loadingScreen + "\n  Current session\n"
        #expect(CLICompletionRule.claudeUsage.isPending(bareTitle))
        #expect(!CLICompletionRule.claudeUsage.isPending(bareTitle + "\n  42% used\n"))
    }

    @Test
    func `a section title without its bar is not ready`() {
        // Readiness means the DATA is there: the CLI paints « Current week
        // (all models) » before the bars, so the bare title must stay pending —
        // otherwise the run stops on a panel that has nothing to parse.
        let titleOnly = "❯ /usage\nCurrent week (all models)\n"
        #expect(CLICompletionRule.claudeUsage.isPending(titleOnly))
    }

    @Test
    func `probe sessions run without tools and without the user's hooks`() throws {
        let args = ClaudeUsageProbe.probeSessionArgs
        #expect(Array(args.prefix(2)) == ["--allowed-tools", ""])
        let index = try #require(args.firstIndex(of: "--settings"))
        let json = try #require(args[index + 1].data(using: .utf8))
        let settings = try #require(try JSONSerialization.jsonObject(with: json) as? [String: Bool])
        #expect(settings == ["disableAllHooks": true])
    }

    @Test
    func `probe sessions start none of the user's MCP servers`() {
        // `--strict-mcp-config` without `--mcp-config` loads zero servers.
        let args = ClaudeUsageProbe.probeSessionArgs
        #expect(args.contains("--strict-mcp-config"))
        #expect(!args.contains("--mcp-config"))
    }
}
