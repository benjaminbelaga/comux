import Testing
import Foundation
@testable import Infrastructure
@testable import Domain

/// Tests for provider-level settings in JSONSettingsRepository.
@Suite("JSONSettingsRepository Provider Settings Tests")
struct JSONSettingsRepositoryProviderTests {

    private func makeRepository() -> (JSONSettingsRepository, URL) {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("comux-test-\(UUID().uuidString)")
        let fileURL = tempDir.appendingPathComponent("settings.json")
        let store = JSONSettingsStore(fileURL: fileURL)
        let repo = JSONSettingsRepository(store: store)
        return (repo, tempDir)
    }

    private func cleanup(_ dir: URL) {
        try? FileManager.default.removeItem(at: dir)
    }

    // MARK: - Provider Enabled State

    @Test
    func `isEnabled defaults to true`() {
        let (repo, dir) = makeRepository()
        defer { cleanup(dir) }

        #expect(repo.isEnabled(forProvider: "claude") == true)
    }

    @Test
    func `isEnabled with custom default returns that default`() {
        let (repo, dir) = makeRepository()
        defer { cleanup(dir) }

        #expect(repo.isEnabled(forProvider: "copilot", defaultValue: false) == false)
    }

    @Test
    func `setEnabled persists value`() {
        let (repo, dir) = makeRepository()
        defer { cleanup(dir) }

        repo.setEnabled(false, forProvider: "claude")
        #expect(repo.isEnabled(forProvider: "claude") == false)
    }

    @Test
    func `providers have independent enabled state`() {
        let (repo, dir) = makeRepository()
        defer { cleanup(dir) }

        repo.setEnabled(false, forProvider: "claude")
        repo.setEnabled(true, forProvider: "codex")

        #expect(repo.isEnabled(forProvider: "claude") == false)
        #expect(repo.isEnabled(forProvider: "codex") == true)
    }

    // MARK: - Custom Card URL

    @Test
    func `customCardURL defaults to nil`() {
        let (repo, dir) = makeRepository()
        defer { cleanup(dir) }

        #expect(repo.customCardURL(forProvider: "claude") == nil)
    }

    @Test
    func `setCustomCardURL persists value`() {
        let (repo, dir) = makeRepository()
        defer { cleanup(dir) }

        repo.setCustomCardURL("https://claude.owo.nz/", forProvider: "claude")
        #expect(repo.customCardURL(forProvider: "claude") == "https://claude.owo.nz/")
    }

    @Test
    func `setCustomCardURL nil removes value`() {
        let (repo, dir) = makeRepository()
        defer { cleanup(dir) }

        repo.setCustomCardURL("https://claude.owo.nz/", forProvider: "claude")
        repo.setCustomCardURL(nil, forProvider: "claude")
        #expect(repo.customCardURL(forProvider: "claude") == nil)
    }

    @Test
    func `setCustomCardURL empty string removes value`() {
        let (repo, dir) = makeRepository()
        defer { cleanup(dir) }

        repo.setCustomCardURL("https://claude.owo.nz/", forProvider: "claude")
        repo.setCustomCardURL("", forProvider: "claude")
        #expect(repo.customCardURL(forProvider: "claude") == nil)
    }

    @Test
    func `customCardURL is per provider`() {
        let (repo, dir) = makeRepository()
        defer { cleanup(dir) }

        repo.setCustomCardURL("https://claude.owo.nz/", forProvider: "claude")
        repo.setCustomCardURL("https://codex.example.com/", forProvider: "codex")

        #expect(repo.customCardURL(forProvider: "claude") == "https://claude.owo.nz/")
        #expect(repo.customCardURL(forProvider: "codex") == "https://codex.example.com/")
        #expect(repo.customCardURL(forProvider: "gemini") == nil)
    }

    // MARK: - Claude Settings

    @Test
    func `claudeProbeMode defaults to cli`() {
        let (repo, dir) = makeRepository()
        defer { cleanup(dir) }

        #expect(repo.claudeProbeMode() == .cli)
    }

    @Test
    func `setClaudeProbeMode persists value`() {
        let (repo, dir) = makeRepository()
        defer { cleanup(dir) }

        repo.setClaudeProbeMode(.api)
        #expect(repo.claudeProbeMode() == .api)
    }

    @Test
    func `claudeCliFallbackEnabled defaults to true`() {
        let (repo, dir) = makeRepository()
        defer { cleanup(dir) }

        #expect(repo.claudeCliFallbackEnabled() == true)
    }

    @Test
    func `setClaudeCliFallbackEnabled persists value`() {
        let (repo, dir) = makeRepository()
        defer { cleanup(dir) }

        repo.setClaudeCliFallbackEnabled(false)
        #expect(repo.claudeCliFallbackEnabled() == false)
    }

    // MARK: - Codex Settings

    @Test
    func `codexProbeMode defaults to rpc`() {
        let (repo, dir) = makeRepository()
        defer { cleanup(dir) }

        #expect(repo.codexProbeMode() == .rpc)
    }

    @Test
    func `setCodexProbeMode persists value`() {
        let (repo, dir) = makeRepository()
        defer { cleanup(dir) }

        repo.setCodexProbeMode(.api)
        #expect(repo.codexProbeMode() == .api)
    }

    // MARK: - Kimi Settings

    @Test
    func `kimiProbeMode defaults to cli (upstream public default)`() {
        let (repo, dir) = makeRepository()
        defer { cleanup(dir) }

        #expect(repo.kimiProbeMode() == .cli)
    }

    @Test
    func `setKimiProbeMode persists value`() {
        let (repo, dir) = makeRepository()
        defer { cleanup(dir) }

        repo.setKimiProbeMode(.api)
        #expect(repo.kimiProbeMode() == .api)
    }

    // MARK: - Zai Settings

    @Test
    func `zaiConfigPath defaults to empty string`() {
        let (repo, dir) = makeRepository()
        defer { cleanup(dir) }

        #expect(repo.zaiConfigPath() == "")
    }

    @Test
    func `setZaiConfigPath persists value`() {
        let (repo, dir) = makeRepository()
        defer { cleanup(dir) }

        repo.setZaiConfigPath("/custom/path")
        #expect(repo.zaiConfigPath() == "/custom/path")
    }

    @Test
    func `glmAuthEnvVar defaults to empty string`() {
        let (repo, dir) = makeRepository()
        defer { cleanup(dir) }

        #expect(repo.glmAuthEnvVar() == "")
    }

    @Test
    func `setGlmAuthEnvVar persists value`() {
        let (repo, dir) = makeRepository()
        defer { cleanup(dir) }

        repo.setGlmAuthEnvVar("GLM_TOKEN")
        #expect(repo.glmAuthEnvVar() == "GLM_TOKEN")
    }

    // MARK: - Copilot Settings

    @Test
    func `copilotProbeMode defaults to billing`() {
        let (repo, dir) = makeRepository()
        defer { cleanup(dir) }

        #expect(repo.copilotProbeMode() == .billing)
    }

    @Test
    func `setCopilotProbeMode persists value`() {
        let (repo, dir) = makeRepository()
        defer { cleanup(dir) }

        repo.setCopilotProbeMode(.copilotAPI)
        #expect(repo.copilotProbeMode() == .copilotAPI)
    }

    @Test
    func `copilotAuthEnvVar defaults to empty string`() {
        let (repo, dir) = makeRepository()
        defer { cleanup(dir) }

        #expect(repo.copilotAuthEnvVar() == "")
    }

    @Test
    func `copilotMonthlyLimit defaults to nil`() {
        let (repo, dir) = makeRepository()
        defer { cleanup(dir) }

        #expect(repo.copilotMonthlyLimit() == nil)
    }

    @Test
    func `setCopilotMonthlyLimit persists value`() {
        let (repo, dir) = makeRepository()
        defer { cleanup(dir) }

        repo.setCopilotMonthlyLimit(100)
        #expect(repo.copilotMonthlyLimit() == 100)
    }

    // MARK: - Hook Settings

    @Test
    func `isHookEnabled defaults to false`() {
        let (repo, dir) = makeRepository()
        defer { cleanup(dir) }

        #expect(repo.isHookEnabled() == false)
    }

    @Test
    func `setHookEnabled persists value`() {
        let (repo, dir) = makeRepository()
        defer { cleanup(dir) }

        repo.setHookEnabled(true)
        #expect(repo.isHookEnabled() == true)
    }

    @Test
    func `hookPort defaults to 19947`() {
        let (repo, dir) = makeRepository()
        defer { cleanup(dir) }

        #expect(repo.hookPort() == HookConstants.defaultPort)
    }

    @Test
    func `setHookPort persists value`() {
        let (repo, dir) = makeRepository()
        defer { cleanup(dir) }

        repo.setHookPort(8080)
        #expect(repo.hookPort() == 8080)
    }

}

// MARK: - Credential Storage

/// The JSONSettingsRepository secrets live in the injected credential store.
@Suite
struct JSONSettingsRepositoryCredentialStorageTests {

    private struct Fixture {
        let repository: JSONSettingsRepository
        let dir: URL
        let suiteName: String
        let defaults: UserDefaults
        let credentials: InMemoryCredentialStore
    }

    private func makeFixture() -> Fixture {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("comux-credential-test-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let suiteName = "app.comux.Comux.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        let credentials = InMemoryCredentialStore()
        let repository = JSONSettingsRepository(
            store: JSONSettingsStore(fileURL: tempDir.appendingPathComponent("settings.json")),
            credentials: defaults,
            secureCredentials: credentials
        )
        return Fixture(repository: repository, dir: tempDir, suiteName: suiteName, defaults: defaults, credentials: credentials)
    }

    private func cleanup(_ fixture: Fixture) {
        try? FileManager.default.removeItem(at: fixture.dir)
        UserDefaults(suiteName: fixture.suiteName)?.removePersistentDomain(forName: fixture.suiteName)
    }

    // MARK: - GitHub token

    /// (a) The token round-trips through the credential store and is not in UserDefaults.
    @Test
    func `GitHub token round-trips through the credential store, not UserDefaults`() {
        let fixture = makeFixture()
        defer { cleanup(fixture) }

        fixture.repository.saveGithubToken("ghp_secret")

        #expect(fixture.repository.getGithubToken() == "ghp_secret")
        #expect(fixture.repository.hasGithubToken() == true)
        #expect(fixture.credentials.get(forKey: CredentialKey.githubToken) == "ghp_secret")
        #expect(fixture.defaults.string(forKey: "app.comux.Comux.credentials.github-copilot-token") == nil)
    }

    // MARK: - Alibaba secrets

    /// (a) Both Alibaba secrets round-trip through the credential store.
    @Test
    func `Alibaba secrets round-trip through the credential store, not UserDefaults`() {
        let fixture = makeFixture()
        defer { cleanup(fixture) }

        fixture.repository.saveAlibabaApiKey("ali_key")
        fixture.repository.saveAlibabaManualCookie("login_aliyunid_ticket=abc")

        #expect(fixture.repository.getAlibabaApiKey() == "ali_key")
        #expect(fixture.repository.getAlibabaManualCookie() == "login_aliyunid_ticket=abc")
        #expect(fixture.credentials.get(forKey: CredentialKey.alibabaApiKey) == "ali_key")
        #expect(fixture.credentials.get(forKey: CredentialKey.alibabaManualCookie) == "login_aliyunid_ticket=abc")
        #expect(fixture.defaults.string(forKey: "app.comux.Comux.credentials.alibaba-api-key") == nil)
        #expect(fixture.defaults.string(forKey: "app.comux.Comux.credentials.alibaba-manual-cookie") == nil)
    }

}

/// In-memory `CredentialRepository` for the tests above.
private final class InMemoryCredentialStore: CredentialRepository, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: String] = [:]

    func save(_ value: String, forKey key: String) {
        lock.withLock { values[key] = value }
    }

    func get(forKey key: String) -> String? {
        lock.withLock { values[key] }
    }

    func delete(forKey key: String) -> Bool {
        lock.withLock { values[key] = nil }
        return true
    }

    func exists(forKey key: String) -> Bool {
        get(forKey: key) != nil
    }
}
