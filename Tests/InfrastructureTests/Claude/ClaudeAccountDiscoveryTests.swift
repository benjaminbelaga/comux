import Foundation
import Testing
@testable import Domain
@testable import Infrastructure

@Suite("Claude account discovery")
struct ClaudeAccountDiscoveryTests {
    @Test("keeps only authenticated candidates")
    func keepsOnlyAuthenticatedCandidates() async throws {
        let fixture = try Fixture(directories: [".claude-admin", ".claude-invalid"])
        defer { fixture.cleanup() }
        let validator = StubAccountValidator(accounts: [
            fixture.path(".claude-admin"): ClaudeAuthenticatedAccount(loggedIn: true, email: "admin@example.com"),
        ])

        let result = try await ClaudeAccountDiscovery(validator: validator).discover(
            homeDirectory: fixture.root.path,
            existing: []
        )

        #expect(result.map(\.accountId) == ["admin"])
        #expect(result.first?.email == "admin@example.com")
        #expect(result.first?.probeConfig["claudeConfigDir"] == fixture.path(".claude-admin"))
    }

    @Test("deduplicates normalized account IDs")
    func deduplicatesNormalizedAccountIds() async throws {
        let fixture = try Fixture(directories: [".claude-personal", ".claude-Personal"])
        defer { fixture.cleanup() }
        let validator = StubAccountValidator(accounts: [
            fixture.path(".claude-personal"): ClaudeAuthenticatedAccount(loggedIn: true, email: "first@example.com"),
            fixture.path(".claude-Personal"): ClaudeAuthenticatedAccount(loggedIn: true, email: "second@example.com"),
        ])

        let result = try await ClaudeAccountDiscovery(validator: validator).discover(
            homeDirectory: fixture.root.path,
            existing: []
        )

        #expect(result.count == 1)
        #expect(result[0].accountId == "personal")
        #expect(result[0].email == "first@example.com")
    }

    @Test("preserves existing settings without probing filesystem candidates")
    func preservesExistingSettingsWithoutProbing() async throws {
        let fixture = try Fixture(directories: [".claude-admin"])
        defer { fixture.cleanup() }
        let validator = StubAccountValidator(accounts: [
            fixture.path(".claude-admin"): ClaudeAuthenticatedAccount(loggedIn: true, email: "new@example.com"),
        ])
        let existing = [
            ProviderAccountConfig(accountId: "bedrock", label: "Bedrock", email: "kept@example.com"),
        ]

        let result = try await ClaudeAccountDiscovery(validator: validator).discover(
            homeDirectory: fixture.root.path,
            existing: existing
        )

        #expect(result == existing)
        #expect(validator.calls == [])
    }

    @Test("reads the account even when a warning is printed around it", arguments: [
        #"{"loggedIn": true, "email": "alice@example.com"}"#,
        "shell-init: error retrieving current directory\r\n{\"loggedIn\": true, \"email\": \"alice@example.com\"}\r\n",
        "warning {old option}\r\n{\r\n  \"loggedIn\": true,\r\n  \"email\": \"alice@example.com\"\r\n}\r\nA new version is available\r\n",
    ])
    func accountAmongWarnings(output: String) {
        #expect(ClaudeCLIAccountStatusValidator.account(in: output)
            == ClaudeAuthenticatedAccount(loggedIn: true, email: "alice@example.com"))
    }

    @Test("an answer without an account stays without an account", arguments: ["", "not logged in", "}{", "{}"])
    func noAccount(output: String) {
        #expect(ClaudeCLIAccountStatusValidator.account(in: output) == nil)
    }

    @Test("asks for the default login without CLAUDE_CONFIG_DIR, and for the others with it")
    func environmentOfEachLogin() {
        let home = "/Users/example"
        for folder in [home, home + "/.claude"] {
            let login = ClaudeCLIAccountStatusValidator.environment(for: folder, home: home)
            #expect(login.additions.isEmpty)
            #expect(login.exclusions.contains("CLAUDE_CONFIG_DIR"))
        }
        let work = ClaudeCLIAccountStatusValidator.environment(for: home + "/.claude-work", home: home)
        #expect(work.additions == ["CLAUDE_CONFIG_DIR": home + "/.claude-work"])
        #expect(!work.exclusions.contains("CLAUDE_CONFIG_DIR"))
    }
}

private final class StubAccountValidator: ClaudeAccountStatusValidating, @unchecked Sendable {
    let accounts: [String: ClaudeAuthenticatedAccount]
    private(set) var calls: [String] = []

    init(accounts: [String: ClaudeAuthenticatedAccount]) {
        self.accounts = accounts
    }

    func authenticatedAccount(configDirectory: String) async -> ClaudeAuthenticatedAccount? {
        calls.append(configDirectory)
        return accounts[configDirectory]
    }
}

private struct Fixture {
    let root: URL

    init(directories: [String]) throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ComuxDiscoveryTests-")
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        for directory in directories {
            let url = root.appendingPathComponent(directory)
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            try Data("{}".utf8).write(to: url.appendingPathComponent(".claude.json"))
        }
    }

    func path(_ component: String) -> String {
        root.appendingPathComponent(component).path
    }

    func cleanup() {
        try? FileManager.default.removeItem(at: root)
    }
}
