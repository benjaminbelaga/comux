import Foundation
import Domain

/// One secret in the secure credential store.
struct SecureSecret {
    let store: any CredentialRepository
    let key: String

    func save(_ value: String) { store.save(value, forKey: key) }
    func get() -> String? { store.get(forKey: key) }
    @discardableResult
    func delete() -> Bool { store.delete(forKey: key) }
    func exists() -> Bool { get() != nil }
}
