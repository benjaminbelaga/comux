import Foundation
import Domain

/// Persists extension config values: non-secrets in `JSONSettingsStore`, secrets in
/// the credential store (Keychain in production).
///
/// Each secret's credential account is `ext-<extensionId>-<fieldId>`.
public final class JSONExtensionConfigRepository: ExtensionConfigRepository, @unchecked Sendable {
    private let settingsStore: JSONSettingsStore
    private let credentialStore: any CredentialRepository

    /// Creates an extension config repository.
    /// - Parameters:
    ///   - settingsStore: The JSON store for non-secret values.
    ///   - credentialStore: The secure store for secret values.
    public init(
        settingsStore: JSONSettingsStore,
        credentialStore: any CredentialRepository
    ) {
        self.settingsStore = settingsStore
        self.credentialStore = credentialStore
    }

    // MARK: - Non-Secret Values

    public func value(forFieldId fieldId: String, extensionId: String) -> String? {
        settingsStore.read(key: "extensions.\(extensionId).\(fieldId)")
    }

    public func setValue(_ value: String?, forFieldId fieldId: String, extensionId: String) {
        settingsStore.write(value: value, key: "extensions.\(extensionId).\(fieldId)")
    }

    // MARK: - Secret Values

    public func secretValue(forFieldId fieldId: String, extensionId: String) -> String? {
        credentialStore.get(forKey: accountKey(extensionId: extensionId, fieldId: fieldId))
    }

    public func setSecretValue(_ value: String?, forFieldId fieldId: String, extensionId: String) {
        let account = accountKey(extensionId: extensionId, fieldId: fieldId)
        guard let value, !value.isEmpty else {
            // A blank field is the absence of a secret, never a secret to store.
            credentialStore.delete(forKey: account)
            return
        }
        credentialStore.save(value, forKey: account)
    }

    // MARK: - All Values

    public func allValues(forExtensionId extensionId: String, fields: [ConfigField]) -> [String: String] {
        var result: [String: String] = [:]
        for field in fields {
            let stored: String? = if field.isSecret {
                secretValue(forFieldId: field.id, extensionId: extensionId)
            } else {
                value(forFieldId: field.id, extensionId: extensionId)
            }
            if let effective = field.effectiveValue(stored: stored) {
                result[field.id] = effective
            }
        }
        return result
    }

    // MARK: - Private

    /// The credential account for an extension secret, e.g. `ext-openrouter-apiKey`.
    private func accountKey(extensionId: String, fieldId: String) -> String {
        "ext-\(extensionId)-\(fieldId)"
    }
}
