import Testing
import Foundation
@testable import Infrastructure
@testable import Domain

@Suite
struct VercelSettingsRepositoryTests {
    @Test
    func `user defaults repository persists and removes Vercel settings`() {
        let suiteName = "VercelSettingsRepositoryTests.\(UUID().uuidString)"
        let secureSuiteName = "VercelSecureCredentialsTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        let secureDefaults = UserDefaults(suiteName: secureSuiteName)!
        let secureCredentials = UserDefaultsCredentialRepository(defaults: secureDefaults)
        defer {
            defaults.removePersistentDomain(forName: suiteName)
            secureDefaults.removePersistentDomain(forName: secureSuiteName)
        }
        let repository = UserDefaultsProviderSettingsRepository(
            userDefaults: defaults,
            secureCredentials: secureCredentials
        )

        #expect(repository.vercelAuthEnvVar().isEmpty)
        #expect(repository.hasVercelApiKey() == false)

        repository.setVercelAuthEnvVar("CUSTOM_VERCEL_KEY")
        repository.saveVercelApiKey("vck_test")

        #expect(repository.vercelAuthEnvVar() == "CUSTOM_VERCEL_KEY")
        #expect(repository.getVercelApiKey() == "vck_test")
        #expect(repository.hasVercelApiKey() == true)
        #expect(secureCredentials.get(forKey: CredentialKey.vercelApiKey) == "vck_test")
        #expect(defaults.object(forKey: "app.comux.Comux.credentials.vercel-api-key") == nil)

        #expect(repository.deleteVercelApiKey() == true)
        #expect(repository.getVercelApiKey() == nil)
        #expect(repository.hasVercelApiKey() == false)
    }

    @Test
    func `JSON repository persists and removes Vercel settings`() {
        let tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("VercelJSONSettingsTests.\(UUID().uuidString)")
        let settingsURL = tempDirectory.appendingPathComponent("settings.json")
        let suiteName = "VercelJSONCredentialsTests.\(UUID().uuidString)"
        let secureSuiteName = "VercelJSONSecureCredentialsTests.\(UUID().uuidString)"
        let credentials = UserDefaults(suiteName: suiteName)!
        let secureDefaults = UserDefaults(suiteName: secureSuiteName)!
        let secureCredentials = UserDefaultsCredentialRepository(defaults: secureDefaults)
        defer {
            try? FileManager.default.removeItem(at: tempDirectory)
            credentials.removePersistentDomain(forName: suiteName)
            secureDefaults.removePersistentDomain(forName: secureSuiteName)
        }
        let repository = JSONSettingsRepository(
            store: JSONSettingsStore(fileURL: settingsURL),
            credentials: credentials,
            secureCredentials: secureCredentials
        )

        #expect(repository.vercelAuthEnvVar().isEmpty)
        #expect(repository.hasVercelApiKey() == false)

        repository.setVercelAuthEnvVar("CUSTOM_VERCEL_KEY")
        repository.saveVercelApiKey("vck_test")

        #expect(repository.vercelAuthEnvVar() == "CUSTOM_VERCEL_KEY")
        #expect(repository.getVercelApiKey() == "vck_test")
        #expect(repository.hasVercelApiKey() == true)
        #expect(secureCredentials.get(forKey: CredentialKey.vercelApiKey) == "vck_test")
        #expect(credentials.object(forKey: "app.comux.Comux.credentials.vercel-api-key") == nil)

        #expect(repository.deleteVercelApiKey() == true)
        #expect(repository.getVercelApiKey() == nil)
        #expect(repository.hasVercelApiKey() == false)
    }

    @Test
    func `secure deletion failure is reported and retains the Vercel API key`() {
        let tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("VercelFailedDeleteJSONTests.\(UUID().uuidString)")
        let suiteName = "VercelFailedDeleteJSONCredentialsTests.\(UUID().uuidString)"
        let credentials = UserDefaults(suiteName: suiteName)!
        defer {
            try? FileManager.default.removeItem(at: tempDirectory)
            credentials.removePersistentDomain(forName: suiteName)
        }
        let repository = JSONSettingsRepository(
            store: JSONSettingsStore(fileURL: tempDirectory.appendingPathComponent("settings.json")),
            credentials: credentials,
            secureCredentials: FailingCredentialRepository(storedValue: "stored-key")
        )

        #expect(repository.deleteVercelApiKey() == false)
        #expect(repository.getVercelApiKey() == "stored-key")
    }
}

private struct FailingCredentialRepository: CredentialRepository {
    let storedValue: String?

    init(storedValue: String? = nil) {
        self.storedValue = storedValue
    }

    func save(_: String, forKey _: String) {}
    func get(forKey _: String) -> String? { storedValue }
    func delete(forKey _: String) -> Bool { false }
    func exists(forKey _: String) -> Bool { storedValue != nil }
}
