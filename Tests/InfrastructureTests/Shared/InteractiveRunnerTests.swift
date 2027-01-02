import Testing
import Foundation
@testable import Infrastructure

@Suite
struct InteractiveRunnerTests {

    @Test
    func `run executes command and returns output`() throws {
        let runner = InteractiveRunner()
        // Use absolute path since 'echo' is a shell built-in
        let result = try runner.run(
            binary: "/bin/echo",
            input: "",
            options: .init(arguments: ["hello"])
        )

        #expect(result.exitCode == 0)
        #expect(result.output.contains("hello"))
    }

    @Test
    func `run throws when binary not found`() {
        let runner = InteractiveRunner()
        #expect(throws: InteractiveRunner.RunError.self) {
            try runner.run(binary: "unknown-binary-xyz-123", input: "")
        }
    }

    @Test
    func `a folder of the current directory is never taken for the tool`() throws {
        let fm = FileManager.default
        let folder = try #require(
            fm.contentsOfDirectory(atPath: fm.currentDirectoryPath).first { name in
                var isDirectory: ObjCBool = false
                return fm.fileExists(atPath: name, isDirectory: &isDirectory) && isDirectory.boolValue
                    && fm.isExecutableFile(atPath: name) && BinaryLocator.which(name) == nil
            }
        )
        do {
            _ = try InteractiveRunner().run(binary: folder, input: "")
            Issue.record("the folder was run")
        } catch InteractiveRunner.RunError.binaryNotFound(let name) {
            #expect(name == folder)
        }
    }

    @Test
    func `Options defaults environmentExclusions to empty`() {
        let options = InteractiveRunner.Options()
        #expect(options.environmentExclusions.isEmpty)
    }

    @Test
    func `Options stores environmentExclusions`() {
        let options = InteractiveRunner.Options(
            environmentExclusions: ["CLAUDE_CODE_OAUTH_TOKEN", "OTHER_VAR"]
        )
        #expect(options.environmentExclusions == ["CLAUDE_CODE_OAUTH_TOKEN", "OTHER_VAR"])
    }

    @Test
    func `run with environmentExclusions strips env vars from subprocess`() throws {
        let runner = InteractiveRunner()
        // Set a test env var that we'll verify is excluded
        let testKey = "COMUX_TEST_EXCLUSION_VAR"
        setenv(testKey, "should_be_stripped", 1)
        defer { unsetenv(testKey) }

        // Run env command with the exclusion — the var should NOT appear in output
        let result = try runner.run(
            binary: "/usr/bin/env",
            input: "",
            options: .init(environmentExclusions: [testKey])
        )

        #expect(!result.output.contains("COMUX_TEST_EXCLUSION_VAR=should_be_stripped"))
    }

    @Test
    func `run without environmentExclusions preserves env vars in subprocess`() throws {
        let runner = InteractiveRunner()
        let testKey = "COMUX_TEST_PRESERVE_VAR"
        setenv(testKey, "should_be_present", 1)
        defer { unsetenv(testKey) }

        // Run env command without exclusion — the var SHOULD appear in output
        let result = try runner.run(
            binary: "/usr/bin/env",
            input: "",
            options: .init()
        )

        #expect(result.output.contains("COMUX_TEST_PRESERVE_VAR=should_be_present"))
    }

    // MARK: - Completion Rule (issue #271)

    @Test
    func `Options defaults completionRule to nil`() {
        #expect(InteractiveRunner.Options().completionRule == nil)
    }

    @Test
    func `Options stores completionRule`() {
        let options = InteractiveRunner.Options(completionRule: .claudeUsage)
        #expect(options.completionRule == .claudeUsage)
    }

    @Test
    func `run keeps waiting while the output is still a pending placeholder`() throws {
        let runner = InteractiveRunner()
        // Paints a placeholder, then goes quiet for longer than the 3s idle
        // cutoff before the real content arrives — exactly how `claude /usage`
        // fills its quota bars in asynchronously.
        let script = "printf 'Loading usage data...'; sleep 5; printf 'Current session 1%% used'"

        let result = try runner.run(
            binary: "/bin/sh",
            input: "",
            options: .init(
                timeout: 20.0,
                arguments: ["-c", script],
                completionRule: .claudeUsage
            )
        )

        #expect(result.output.contains("Current session"))
    }
}

// MARK: - hasMeaningfulContent Tests

@Suite("hasMeaningfulContent")
struct HasMeaningfulContentTests {
    
    let runner = InteractiveRunner()
    
    // MARK: - Empty and Basic Cases
    
    @Test
    func `empty data returns false`() {
        let data = Data()
        #expect(runner.hasMeaningfulContent(data) == false)
    }
    
    @Test
    func `whitespace only returns false`() {
        let data = Data("   \n\t\r\n  ".utf8)
        #expect(runner.hasMeaningfulContent(data) == false)
    }
    
    @Test
    func `visible text returns true`() {
        let data = Data("Hello, World!".utf8)
        #expect(runner.hasMeaningfulContent(data) == true)
    }
    
    // MARK: - CSI Sequences (ESC [ ... letter)
    
    @Test
    func `CSI reset sequence only returns false`() {
        // \x1B[0m = reset all attributes
        let data = Data([0x1B, 0x5B, 0x30, 0x6D])  // ESC [ 0 m
        #expect(runner.hasMeaningfulContent(data) == false)
    }
    
    @Test
    func `CSI cursor show sequence only returns false`() {
        // \x1B[?25h = show cursor
        let data = Data([0x1B, 0x5B, 0x3F, 0x32, 0x35, 0x68])  // ESC [ ? 2 5 h
        #expect(runner.hasMeaningfulContent(data) == false)
    }
    
    @Test
    func `multiple CSI sequences only returns false`() {
        // \x1B[0m\x1B[?25h\x1B[2J = reset, show cursor, clear screen
        var data = Data()
        data.append(contentsOf: [0x1B, 0x5B, 0x30, 0x6D])        // ESC [ 0 m
        data.append(contentsOf: [0x1B, 0x5B, 0x3F, 0x32, 0x35, 0x68])  // ESC [ ? 2 5 h
        data.append(contentsOf: [0x1B, 0x5B, 0x32, 0x4A])        // ESC [ 2 J
        #expect(runner.hasMeaningfulContent(data) == false)
    }
    
    // MARK: - Charset Sequences (ESC ( or ESC ))
    
    @Test
    func `charset designation sequence only returns false`() {
        // \x1B(B = ASCII charset, \x1B(0 = line drawing
        var data = Data()
        data.append(contentsOf: [0x1B, 0x28, 0x42])  // ESC ( B
        data.append(contentsOf: [0x1B, 0x28, 0x30])  // ESC ( 0
        #expect(runner.hasMeaningfulContent(data) == false)
    }
    
    // MARK: - OSC Sequences (ESC ] ... BEL or ST)
    
    @Test
    func `OSC sequence with BEL termination returns false`() {
        // \x1B]0;Window Title\x07 = set window title
        var data = Data()
        data.append(contentsOf: [0x1B, 0x5D])  // ESC ]
        data.append(Data("0;Window Title".utf8))
        data.append(0x07)  // BEL
        #expect(runner.hasMeaningfulContent(data) == false)
    }
    
    @Test
    func `OSC sequence with ST termination returns false`() {
        // \x1B]0;Window Title\x1B\\ = set window title (ST = ESC \)
        var data = Data()
        data.append(contentsOf: [0x1B, 0x5D])  // ESC ]
        data.append(Data("0;Window Title".utf8))
        data.append(contentsOf: [0x1B, 0x5C])  // ESC \ (ST)
        #expect(runner.hasMeaningfulContent(data) == false)
    }
    
    @Test
    func `OSC sequence spanning multiple lines with BEL returns false`() {
        // OSC with newlines in content
        var data = Data()
        data.append(contentsOf: [0x1B, 0x5D])  // ESC ]
        data.append(Data("0;Line1\nLine2\nLine3".utf8))
        data.append(0x07)  // BEL
        #expect(runner.hasMeaningfulContent(data) == false)
    }
    
    @Test
    func `OSC sequence spanning multiple lines with ST returns false`() {
        // OSC with newlines in content, ST termination
        var data = Data()
        data.append(contentsOf: [0x1B, 0x5D])  // ESC ]
        data.append(Data("0;Line1\nLine2\nLine3".utf8))
        data.append(contentsOf: [0x1B, 0x5C])  // ESC \ (ST)
        #expect(runner.hasMeaningfulContent(data) == false)
    }
    
    // MARK: - Mixed ANSI + Visible Text
    
    @Test
    func `ANSI sequences with visible text returns true`() {
        // \x1B[0mHello\x1B[1mWorld
        var data = Data()
        data.append(contentsOf: [0x1B, 0x5B, 0x30, 0x6D])  // ESC [ 0 m
        data.append(Data("Hello".utf8))
        data.append(contentsOf: [0x1B, 0x5B, 0x31, 0x6D])  // ESC [ 1 m
        data.append(Data("World".utf8))
        #expect(runner.hasMeaningfulContent(data) == true)
    }
    
    @Test
    func `OSC sequence followed by visible text returns true`() {
        var data = Data()
        data.append(contentsOf: [0x1B, 0x5D])  // ESC ]
        data.append(Data("0;Title".utf8))
        data.append(0x07)  // BEL
        data.append(Data("Actual content".utf8))
        #expect(runner.hasMeaningfulContent(data) == true)
    }
    
    @Test
    func `complex mix of all escape types with visible text returns true`() {
        var data = Data()
        // OSC title
        data.append(contentsOf: [0x1B, 0x5D])
        data.append(Data("0;Title".utf8))
        data.append(0x07)
        // CSI reset
        data.append(contentsOf: [0x1B, 0x5B, 0x30, 0x6D])
        // Charset
        data.append(contentsOf: [0x1B, 0x28, 0x42])
        // Visible text
        data.append(Data("Usage: 50%".utf8))
        // More CSI
        data.append(contentsOf: [0x1B, 0x5B, 0x3F, 0x32, 0x35, 0x68])
        #expect(runner.hasMeaningfulContent(data) == true)
    }
    
    // MARK: - Non-UTF8 Binary Data
    
    @Test
    func `non-UTF8 binary data returns true`() {
        // Invalid UTF-8 sequence
        let data = Data([0xFF, 0xFE, 0x00, 0x01, 0x80, 0x81])
        #expect(runner.hasMeaningfulContent(data) == true)
    }
    
    @Test
    func `empty non-UTF8 is still false`() {
        // This tests the empty check before UTF-8 decode
        let data = Data()
        #expect(runner.hasMeaningfulContent(data) == false)
    }
    
    // MARK: - Edge Cases
    
    @Test
    func `lone ESC character only returns false`() {
        let data = Data([0x1B])
        #expect(runner.hasMeaningfulContent(data) == false)
    }
    
    @Test
    func `multiple lone ESC characters returns false`() {
        let data = Data([0x1B, 0x1B, 0x1B])
        #expect(runner.hasMeaningfulContent(data) == false)
    }
    
    @Test
    func `incomplete CSI sequence is not output`() {
        // ESC [ cut at the end of a read (the rest arrives with the next chunk):
        // an escape in progress, not text a terminal would show.
        let data = Data([0x1B, 0x5B])  // ESC [
        #expect(runner.hasMeaningfulContent(data) == false)
    }
    
    @Test
    func `real world Claude CLI escape sequences only returns false`() {
        // Simulates what Claude CLI outputs before actual content
        // \x1B[?25l\x1B[?2004h\x1B[?25h\x1B[?2004l
        var data = Data()
        data.append(contentsOf: [0x1B, 0x5B, 0x3F, 0x32, 0x35, 0x6C])  // ESC [ ? 2 5 l (hide cursor)
        data.append(contentsOf: [0x1B, 0x5B, 0x3F, 0x32, 0x30, 0x30, 0x34, 0x68])  // ESC [ ? 2 0 0 4 h
        data.append(contentsOf: [0x1B, 0x5B, 0x3F, 0x32, 0x35, 0x68])  // ESC [ ? 2 5 h (show cursor)
        data.append(contentsOf: [0x1B, 0x5B, 0x3F, 0x32, 0x30, 0x30, 0x34, 0x6C])  // ESC [ ? 2 0 0 4 l
        #expect(runner.hasMeaningfulContent(data) == false)
    }

    // MARK: - Prompts painted with cursor moves (2026-10-12)

    /// The Chrome-extension onboarding exactly as Claude Code 2.1 paints it in
    /// the probe's PTY: words are separated by ESC[nG column moves, not spaces.
    private static let chromeOnboarding = Data((
        "\u{1B}[3GClaude\u{1B}[10Gin\u{1B}[13GChrome\u{1B}[20Gextension\u{1B}[30Gdetected\u{1B}[0m\r\n\r\n"
        + "\u{1B}[3G❯\u{1B}[5G1.\u{1B}[8GYes,\u{1B}[13Guse\u{1B}[17Gmy\u{1B}[20Gbrowser\u{1B}[0m\r\n"
        + "\u{1B}[3GEnter\u{1B}[9Gto\u{1B}[12Gconfirm\u{1B}[20G·\u{1B}[22GEsc\u{1B}[29Gto\u{1B}[32Gkeep\u{1B}[34Gbrowser"
        + "\u{1B}[42Gtools\u{1B}[48Goff\u{1B}[0m\r\n").utf8)

    @Test
    func `screen text turns column moves into spaces`() {
        let screen = InteractiveRunner.screenText(Self.chromeOnboarding)
        #expect(screen.contains("Claude in Chrome extension detected"))
        #expect(screen.contains("Esc to keep browser tools off"))
        #expect(!screen.contains("\u{1B}"))
    }

    @Test
    func `a cursor-painted prompt is invisible to a raw byte match`() {
        #expect(Self.chromeOnboarding.range(of: Data("Esc to keep browser tools off".utf8)) == nil,
                "the raw match the runner used to rely on cannot see this prompt")
    }

    @Test
    func `screen text keeps plain output and collapses runs of spaces`() {
        let screen = InteractiveRunner.screenText(Data("Current session   \u{1B}[1m42%\u{1B}[0m used".utf8))
        #expect(screen == "Current session 42% used")
    }

    // MARK: - Completion rule on the painted screen (claude 2.1.296 byte shapes, 2026-10-12)

    /// `/usage` echoed, then the placeholder — every multi-word line painted
    /// with column moves between the words, as the real CLI does.
    static let usageLoading = Data(("\u{1B}[38;2;153;153;153m❯ \u{1B}[38;2;255;255;255m/usage\u{1B}[39m\r\n"
        + "\u{1B}[3G\u{1B}[38;2;153;153;153mLoading\u{1B}[11Gusage\u{1B}[17Gdata…\u{1B}[39m\r\n").utf8)
    /// The « Current session » label painted with column moves, before its bar.
    static let usageTitleOnly = Data("\u{1B}[3G\u{1B}[1mCurrent\u{1B}[11Gsession\u{1B}[22m\r\r\n".utf8)
    /// The real quota bar that settles the screen.
    static let usagePercentBar = Data(("\u{1B}[3G████████\u{1B}[54G\u{1B}[39m\u{1B}[49m62%\u{1B}[58Gused\r\r\n").utf8)
    /// The quota bars that settle the screen.
    static let usageLoaded = usageTitleOnly + usagePercentBar

    @Test
    func `the completion rule sees markers the CLI paints with column moves`() {
        #expect(Self.usageLoaded.range(of: Data("Current session".utf8)) == nil, "absent from the raw bytes")
        #expect(Self.usageLoading.range(of: Data("Loading usage data".utf8)) == nil, "absent from the raw bytes")
        #expect(runner.isAwaitingCompletion(Self.usageLoading, rule: .claudeUsage))
        #expect(!runner.isAwaitingCompletion(Self.usageLoading + Self.usageLoaded, rule: .claudeUsage))
    }

    @Test
    func `an ANSI-painted bare Current session title stays pending until a percent bar arrives`() {
        let titleOnly = Self.usageLoading + Self.usageTitleOnly
        #expect(InteractiveRunner.screenText(titleOnly).contains("Current session"))
        #expect(runner.isAwaitingCompletion(titleOnly, rule: .claudeUsage))
        #expect(!runner.isAwaitingCompletion(titleOnly + Self.usagePercentBar, rule: .claudeUsage))
    }

    /// A shell script that paints `parts` with absolute-path tools only (the
    /// runner scrubs PATH: a bare `sleep` is not found and the script ends early).
    private func paintingScript(_ parts: [(Data, Double)], in dir: URL) throws -> String {
        var lines: [String] = []
        for (index, part) in parts.enumerated() {
            let file = dir.appendingPathComponent("part-\(index)")
            try part.0.write(to: file)
            lines.append("/bin/cat '\(file.path)'")
            if part.1 > 0 { lines.append("/bin/sleep \(part.1)") }
        }
        return lines.joined(separator: "; ")
    }

    @Test
    func `a painted placeholder holds the run past the idle gap until the quota lands`() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("runner-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        // Placeholder, a 4.5 s network wait (> the 3 s idle gap), the quota, then the CLI stays open.
        let script = try paintingScript([(Self.usageLoading, 4.5), (Self.usageLoaded, 30)], in: dir)
        let start = Date()
        let result = try InteractiveRunner().run(
            binary: "/bin/sh", input: "",
            options: .init(timeout: 20, arguments: ["-c", script], completionRule: .claudeUsage))
        let elapsed = Date().timeIntervalSince(start)
        #expect(InteractiveRunner.screenText(Data(result.output.utf8)).contains("62% used"),
                "the capture waited for the quota instead of stopping at the placeholder")
        #expect(elapsed < 14, "ended on the settled screen, not at the 20 s timeout (\(elapsed) s)")
    }

    @Test
    func `a bare Current session title holds the run past the idle gap until a real bar lands`() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("runner-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        // Placeholder plus a painted bare title, a 4.5 s wait (> the 3 s idle
        // gap), then only the real percent bar arrives, then the CLI stays open.
        let script = try paintingScript(
            [(Self.usageLoading + Self.usageTitleOnly, 4.5), (Self.usagePercentBar, 30)], in: dir)
        let start = Date()
        let result = try InteractiveRunner().run(
            binary: "/bin/sh", input: "",
            options: .init(timeout: 20, arguments: ["-c", script], completionRule: .claudeUsage))
        let elapsed = Date().timeIntervalSince(start)
        let screen = InteractiveRunner.screenText(Data(result.output.utf8))
        #expect(screen.contains("Current session"))
        #expect(screen.contains("62% used"),
                "the capture waited for the real percent bar instead of ending on the bare title")
        #expect(elapsed < 14, "ended on the settled screen, not at the 20 s timeout (\(elapsed) s)")
    }

    @Test
    func `a capture ending inside a multi-byte character is output, not a timeout`() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("runner-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        // The settled screen, then the first two bytes of « █ » (E2 96 88) and a stall.
        let split = Self.usageLoaded + Data([0xE2, 0x96])
        let script = try paintingScript([(split, 30)], in: dir)
        let result = try InteractiveRunner().run(
            binary: "/bin/sh", input: "", options: .init(timeout: 20, arguments: ["-c", script]))
        #expect(InteractiveRunner.screenText(Data(result.output.utf8)).contains("Current session"))
    }

    // MARK: - Terminal init and the /usage echo (failed captures 10–12/10)

    /// What claude 2.1.296 writes before its first frame: save/restore cursor,
    /// mode switches, kitty keyboard and capability queries. No visible text.
    static let terminalInit = Data(("\u{1B}7\u{1B}[r\u{1B}8\u{1B}[?25h\u{1B}[?25l\u{1B}[?2004h\u{1B}[?2031h"
        + "\u{1B}[?1004h\u{1B}[<u\u{1B}[>5u\u{1B}[>4;2m\u{1B}]11;?\u{07}\u{1B}[c\u{1B}[>0q\u{1B}[?u"
        + "\u{1B}]7501;?\u{07}\u{1B}[c\u{1B}[>4m\u{1B}[<u").utf8)
    /// The welcome banner and the echoed command, before the Usage tab opens.
    static let usageEcho = Data(("\u{1B}[38;2;215;119;87m ▐▛███▛█ Claude Code v2.1.296\r\n"
        + "\u{1B}[38;2;153;153;153m❯ \u{1B}[38;2;255;255;255m/usage\u{1B}[39m\r\n"
        + "\u{1B}[38;2;215;119;87m✻\u{1B}[39m\r\n").utf8)

    @Test
    func `terminal init sequences are not output`() {
        #expect(!runner.hasMeaningfulContent(Self.terminalInit),
                "read as text they left « 78[>0q[>4m[<u », which counted as output")
        #expect(InteractiveRunner.screenText(Self.terminalInit).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        #expect(runner.hasMeaningfulContent(Self.terminalInit + Self.usageEcho))
    }

    @Test
    func `a slow first frame does not end the capture`() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("runner-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        // Only the init sequences, a 4.5 s wait (> the 3 s idle gap), then the usage screen.
        let script = try paintingScript([(Self.terminalInit, 4.5), (Self.usageEcho + Self.usageLoaded, 30)], in: dir)
        let result = try InteractiveRunner().run(
            binary: "/bin/sh", input: "",
            options: .init(timeout: 20, arguments: ["-c", script], completionRule: .claudeUsage))
        #expect(InteractiveRunner.screenText(Data(result.output.utf8)).contains("62% used"))
    }

    @Test
    func `the echoed command waits for the usage tab`() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("runner-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        // « ❯ /usage » + spinner, a 4.5 s wait, then the tab with its quota.
        let script = try paintingScript([(Self.usageEcho, 4.5), (Self.usageLoaded, 30)], in: dir)
        let start = Date()
        let result = try InteractiveRunner().run(
            binary: "/bin/sh", input: "",
            options: .init(timeout: 20, arguments: ["-c", script], completionRule: .claudeUsage))
        let elapsed = Date().timeIntervalSince(start)
        #expect(InteractiveRunner.screenText(Data(result.output.utf8)).contains("62% used"))
        #expect(elapsed < 14, "the settled screen ends the wait, not the 20 s timeout (\(elapsed) s)")
    }

    @Test
    func `the runner answers a cursor-painted prompt`() throws {
        let runner = InteractiveRunner()
        // printf emits the painted dialog, then waits for one byte on stdin and echoes it in hex.
        let script = #"printf '\033[3GEsc\033[9Gto\033[12Gkeep\033[17Gbrowser\033[25Gtools\033[31Goff\n'; "#
            + #"IFS= read -r -n 1 -t 5 key; printf 'got:%s\n' "$(printf '%s' "$key" | od -An -tx1 | tr -d ' ')""#
        let result = try runner.run(
            binary: "/bin/bash",
            input: "",
            options: .init(timeout: 10, arguments: ["-c", script],
                           autoResponses: ["Esc to keep browser tools off": "\u{1B}"])
        )
        #expect(result.output.contains("got:1b"), "the Esc answer reached the CLI")
    }
}
