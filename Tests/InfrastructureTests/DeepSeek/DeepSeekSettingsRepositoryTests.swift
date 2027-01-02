import Testing
import Foundation
@testable import Infrastructure
@testable import Domain

@Suite
struct DeepSeekSettingsRepositoryTests {
    @Test
    func `user defaults repository persists and removes DeepSeek settings`() {
        let suiteName = "DeepSeekSettingsRepositoryTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let repository = UserDefaultsProviderSettingsRepository(userDefaults: defaults)

        #expect(repository.deepseekAuthEnvVar().isEmpty)
        #expect(repository.hasDeepSeekApiKey() == false)

        repository.setDeepSeekAuthEnvVar("CUSTOM_DEEPSEEK_KEY")
        repository.saveDeepSeekApiKey("sk-test")

        #expect(repository.deepseekAuthEnvVar() == "CUSTOM_DEEPSEEK_KEY")
        #expect(repository.getDeepSeekApiKey() == "sk-test")
        #expect(repository.hasDeepSeekApiKey() == true)

        repository.deleteDeepSeekApiKey()
        #expect(repository.getDeepSeekApiKey() == nil)
        #expect(repository.hasDeepSeekApiKey() == false)
    }

    @Test
    func `JSON repository persists and removes DeepSeek settings`() {
        let tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("DeepSeekJSONSettingsTests.\(UUID().uuidString)")
        let suiteName = "DeepSeekJSONCredentialsTests.\(UUID().uuidString)"
        let credentials = UserDefaults(suiteName: suiteName)!
        let secureCredentials = InMemoryCredentialStore()
        defer {
            try? FileManager.default.removeItem(at: tempDirectory)
            credentials.removePersistentDomain(forName: suiteName)
        }
        let repository = JSONSettingsRepository(
            store: JSONSettingsStore(fileURL: tempDirectory.appendingPathComponent("settings.json")),
            credentials: credentials,
            secureCredentials: secureCredentials
        )

        #expect(repository.deepseekAuthEnvVar().isEmpty)
        #expect(repository.hasDeepSeekApiKey() == false)

        repository.setDeepSeekAuthEnvVar("CUSTOM_DEEPSEEK_KEY")
        repository.saveDeepSeekApiKey("sk-test")

        #expect(repository.deepseekAuthEnvVar() == "CUSTOM_DEEPSEEK_KEY")
        #expect(repository.getDeepSeekApiKey() == "sk-test")
        #expect(repository.hasDeepSeekApiKey() == true)
        // The secret lives in the credential store, not in UserDefaults.
        #expect(secureCredentials.get(forKey: CredentialKey.deepseekApiKey) == "sk-test")
        #expect(credentials.string(forKey: "app.comux.Comux.credentials.deepseek-api-key") == nil)

        repository.deleteDeepSeekApiKey()
        #expect(repository.getDeepSeekApiKey() == nil)
        #expect(repository.hasDeepSeekApiKey() == false)
        #expect(secureCredentials.get(forKey: CredentialKey.deepseekApiKey) == nil)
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
