import Foundation
import Domain

/// Protocol for resolving Kimi authentication tokens.
/// Enables testability by allowing mock implementations.
public protocol KimiTokenProviding: Sendable {
    func resolveToken() throws -> String
}

/// Resolves the Kimi authentication value: `KIMI_AUTH_TOKEN` from the
/// environment first, then the one pasted in Settings. An app opened from the
/// Finder does not inherit the shell environment, so pasting is the usual path.
public struct KimiCookieTokenProvider: KimiTokenProviding {
    private let environment: [String: String]
    private let pasted: @Sendable () -> String?

    public init(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        pasted: @escaping @Sendable () -> String? = { nil }
    ) {
        self.environment = environment
        self.pasted = pasted
    }

    public func resolveToken() throws -> String {
        for candidate in [environment["KIMI_AUTH_TOKEN"], pasted()] {
            if let value = candidate?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty {
                return value
            }
        }
        AppLog.probes.error("Kimi: no kimi-auth value. Paste it in Settings or set KIMI_AUTH_TOKEN.")
        throw ProbeError.authenticationRequired
    }
}
