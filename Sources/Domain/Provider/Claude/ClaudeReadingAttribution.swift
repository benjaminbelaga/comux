import Foundation

/// The identity one side of a Claude measure carries: the mailbox the provider
/// reported, and — when a source publishes one — the provider's own account
/// UUID.
///
/// Two sides are compared for ONE question: may this reading be stored under
/// that account?
public struct ClaudeAccountIdentity: Sendable, Equatable {
    /// The mailbox exactly as a source reported it, before normalisation.
    public let email: String?
    /// The PROVIDER's account UUID. This is never the Comux-local
    /// `accountUUID` a descriptor carries (that one is minted on this Mac and
    /// names a settings slot, not an Anthropic account): comparing the two
    /// would contradict on every correctly measured profile.
    public let accountUUID: String?

    public init(email: String? = nil, accountUUID: String? = nil) {
        self.email = email
        self.accountUUID = accountUUID
    }

    /// Comparison form of the mailbox: trimmed, case-folded, blank → nil. An
    /// address is compared case-insensitively because a provider may echo it
    /// in a different case than the settings file stores it.
    public var normalizedEmail: String? {
        guard let trimmed = email?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else { return nil }
        return trimmed.lowercased()
    }

    /// Comparison form of the provider account UUID: trimmed, case-folded,
    /// blank → nil (a UUID is case-insensitive in its textual form).
    public var normalizedAccountUUID: String? {
        guard let trimmed = accountUUID?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else { return nil }
        return trimmed.lowercased()
    }

    /// Whether this side declares an identity at all — a mailbox or a provider
    /// account UUID, in comparison form.
    public var hasIdentity: Bool {
        normalizedEmail != nil || normalizedAccountUUID != nil
    }
}

/// Decides whether one Claude reading belongs to one configured account.
///
/// Why this exists four Claude
/// accounts configured without their own `claudeConfigDir`, so every
/// account's probe read the SAME `~/.claude` login. `ClaudeProvider` published
/// that one measure under all four accounts, and all four rows showed the Mac
/// login's numbers. The cached-reading path already refused a reading whose
/// mailbox contradicted the account; the live path did not. This is that
/// decision, extracted so BOTH paths call it and can never disagree again.
///
/// The rule is fail-closed and deliberately small:
///
/// 1. **Both sides carry a mailbox** — the mailboxes must be equal
///    (case-insensitively). A different mailbox is a CONTRADICTION: the
///    reading measures another account, and publishing it would show that
///    account's quota under this one.
/// 2. **A mailbox cannot decide** (one side has none) but **both carry a
///    provider account UUID** — those must be equal, with the same
///    contradiction rule.
/// 3. **The reading declares an identity, the account declares none** — nothing
///    can confirm they are the same profile, so it is refused and the message
///    names the missing piece of configuration.
/// 4. **Neither side declares an identity** — the reading is attributed ONLY
///    when no other configured account of the provider probes the same source
///    (`same claudeConfigDir`, `nil` meaning the default login). When the
///    source is shared, an anonymous reading cannot be told apart from the
///    other accounts' measure, so it is refused rather than spread over them.
public enum ClaudeReadingAttribution {

    /// Why a reading must NOT be stored under an account.
    public enum Refusal: Sendable, Equatable {
        /// The reading carries an identity, and it is not this account's.
        case foreignIdentity
        /// Neither side carries an identity, and the probe source is shared
        /// with another configured account, so no account can claim it.
        case ambiguousSource
        /// The READING carries a mailbox but this account is configured
        /// WITHOUT one, so nothing can confirm the two are the same profile.
        /// Distinct from `ambiguousSource` because the fix is different: the
        /// account is missing its expected mailbox, the measure is not
        /// anonymous.
        case unconfiguredAccount

        /// The short line the account's state carries. It says what was
        /// NOT proven, never that the profile is
        /// unavailable, which is a different claim. Each case names the thing
        /// that is actually missing, so the operator knows what to fix.
        public var message: String {
            switch self {
            case .foreignIdentity:
                return "Reading belongs to another identity. This profile was not measured."
            case .ambiguousSource:
                return "Reading names no account on a shared login. This profile was not measured."
            case .unconfiguredAccount:
                return "This account has no email address, so the reading cannot be attributed."
            }
        }

        /// Whether the measure positively names someone ELSE, which makes the
        /// refusal FINAL: every probe tier reads the same login, so asking
        /// another tier would only measure the wrong account again.
        ///
        /// An absence of identity is the opposite case — a different tier may
        /// be able to name the reading (Claude's API probe reports no mailbox
        /// while its CLI probe reads one from `~/.claude.json`), so the caller
        /// still runs its fallback chain before settling.
        public var isContradiction: Bool {
            switch self {
            case .foreignIdentity, .unconfiguredAccount: return true
            case .ambiguousSource: return false
            }
        }
    }

    /// What the decision is.
    public enum Decision: Sendable, Equatable {
        case attribute
        case refuse(Refusal)

        /// Convenience for the call sites that only branch on "store it or not".
        public var isAttributed: Bool { self == .attribute }
    }

    /// The one decision both the live path and the cached-reading path take.
    ///
    /// - Parameters:
    ///   - reading: the identity the measure itself reports.
    ///   - expected: the identity the configured account claims.
    ///   - sourceIsShared: `true` when at least one OTHER configured account of
    ///     the same provider probes the same source (same config directory,
    ///     `nil` = the default login).
    public static func decide(
        reading: ClaudeAccountIdentity,
        expected: ClaudeAccountIdentity,
        sourceIsShared: Bool
    ) -> Decision {
        if let seen = reading.normalizedEmail, let claimed = expected.normalizedEmail {
            return seen == claimed ? .attribute : .refuse(.foreignIdentity)
        }
        if let seen = reading.normalizedAccountUUID, let claimed = expected.normalizedAccountUUID {
            return seen == claimed ? .attribute : .refuse(.foreignIdentity)
        }
        // The measure DID declare who it is while this account declares nobody.
        // On a source nobody else reads, the reading cannot belong to anyone
        // else either — refusing it would leave a single-account install (the
        // built-in Default account carries no mailbox) permanently unmeasured,
        // which is the opposite of the point. When the source IS shared,
        // another account may be the real owner and the message names the
        // missing configuration.
        if reading.hasIdentity {
            return sourceIsShared ? .refuse(.unconfiguredAccount) : .attribute
        }
        return sourceIsShared ? .refuse(.ambiguousSource) : .attribute
    }
}

extension ClaudeReadingAttribution {
    /// The LOGIN a stored `claudeConfigDir` really probes, in comparison form.
    ///
    /// The probe factories route every directory through
    /// `ClaudeProfileLocation.customDirectory`, which maps `nil`, `""`, the
    /// home directory and `<home>/.claude` to ONE default login. Comparing the
    /// raw stored strings would therefore treat "no config dir" and "config
    /// dir = ~/.claude" as two different sources while both probes read the
    /// same `~/.claude` login — and an anonymous reading would be published
    /// under both accounts, which is exactly the fan-out this rule closes.
    ///
    /// The mapping is repeated here rather than imported because Domain must
    /// not depend on Infrastructure; `sourcesShareALogin` is the contract both
    /// sides must keep.
    public static func normalizedSource(_ configDir: String?, home: String = NSHomeDirectory()) -> String? {
        guard let configDir else { return nil }
        let trimmed = configDir.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let expanded = URL(fileURLWithPath: (trimmed as NSString).expandingTildeInPath)
            .standardizedFileURL.path
        let homePath = URL(fileURLWithPath: home).standardizedFileURL.path
        let defaultDirectory = URL(fileURLWithPath: homePath).appendingPathComponent(".claude").path
        return expanded == homePath || expanded == defaultDirectory ? nil : expanded
    }

    /// Whether two configured accounts read the SAME login, so an anonymous
    /// reading from that login can belong to neither of them in particular.
    public static func sourcesShareALogin(
        _ lhs: String?,
        _ rhs: String?,
        home: String = NSHomeDirectory()
    ) -> Bool {
        normalizedSource(lhs, home: home) == normalizedSource(rhs, home: home)
    }
}

/// A refused reading, surfaced as the account's failure. `LocalizedError` so
/// the existing `ProviderAccountRefreshState.failed(message:)` path carries the
/// sentence verbatim into the UI.
public struct ClaudeIdentityRefusal: Error, LocalizedError, Equatable, Sendable {
    public let reason: ClaudeReadingAttribution.Refusal

    public init(reason: ClaudeReadingAttribution.Refusal) {
        self.reason = reason
    }

    public var errorDescription: String? { reason.message }
}
