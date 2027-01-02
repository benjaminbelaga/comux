import Testing
import Foundation
@testable import Domain

/// Several accounts on one login must never all show that login's reading.
@Suite("ClaudeProvider reading identity")
@MainActor
struct ClaudeProviderIdentityTests {

    // MARK: - Fixtures (neutral aliases, reserved mailboxes, UUIDs minted here)

    private static func reading(percent: Double, email: String?) -> UsageSnapshot {
        UsageSnapshot(
            providerId: "claude",
            quotas: [UsageQuota(percentRemaining: percent, quotaType: .weekly, providerId: "claude")],
            capturedAt: Date(),
            accountEmail: email
        )
    }

    /// Two accounts, both with an expected mailbox, both on the DEFAULT login
    /// (`claudeConfigDir` absent) — two accounts reading one login.
    private func sharedSourceProvider(
        probe: any UsageProbe
    ) -> ClaudeProvider {
        ClaudeProvider(
            cliProbe: probe,
            apiProbe: probe,
            settingsRepository: MultiAccountFixture(configs: [
                ProviderAccountConfig(accountId: "alpha", label: "alpha", email: "alpha@example.invalid"),
                ProviderAccountConfig(accountId: "beta", label: "beta", email: "beta@example.invalid"),
            ]),
            cliProbeFactory: { _ in probe },
            apiProbeFactory: { _ in nil }
        )
    }

    // MARK: - A reading lands on its own account only

    @Test func aReadingWithOneAccountsIdentityLandsOnThatAccountOnly() async {
        let provider = sharedSourceProvider(
            probe: StubProbe(reading: Self.reading(percent: 50, email: "alpha@example.invalid"))
        )

        _ = try? await provider.refreshAccount("alpha")
        _ = try? await provider.refreshAccount("beta")

        #expect(provider.accountSnapshots["alpha"]?.quotas.first?.percentRemaining == 50)
        #expect(provider.accountSnapshots["beta"] == nil)
        #expect(provider.accountRefreshStates["alpha"] == .ready)
        // Refused for beta: a failed state carrying the refusal, never a
        // copy of alpha's numbers.
        guard case let .failed(message)? = provider.accountRefreshStates["beta"] else {
            Issue.record("beta should be failed after a foreign reading")
            return
        }
        #expect(message == "Reading belongs to another identity. This profile was not measured.")
    }

    // MARK: - A reading without identity: shared refuses, unshared accepts

    @Test func anIdentityLessReadingIsRefusedWhenTheSourceIsShared() async {
        let provider = sharedSourceProvider(
            probe: StubProbe(reading: Self.reading(percent: 66, email: nil))
        )

        _ = try? await provider.refreshAccount("alpha")
        _ = try? await provider.refreshAccount("beta")

        #expect(provider.accountSnapshots["alpha"] == nil)
        #expect(provider.accountSnapshots["beta"] == nil)
        guard case let .failed(message)? = provider.accountRefreshStates["alpha"] else {
            Issue.record("alpha should be failed on an anonymous shared-source reading")
            return
        }
        #expect(message == "Reading names no account on a shared login. This profile was not measured.")
    }

    @Test func anIdentityLessReadingIsAcceptedWhenTheSourceIsNotShared() async {
        // Two accounts, each on its OWN config directory.
        let provider = ClaudeProvider(
            cliProbe: StubProbe(reading: Self.reading(percent: 31, email: nil)),
            apiProbe: StubProbe(reading: Self.reading(percent: 31, email: nil)),
            settingsRepository: MultiAccountFixture(configs: [
                ProviderAccountConfig(accountId: "alpha", label: "alpha",
                                      email: "alpha@example.invalid",
                                      probeConfig: ["claudeConfigDir": "alpha"]),
                ProviderAccountConfig(accountId: "beta", label: "beta",
                                      email: "beta@example.invalid",
                                      probeConfig: ["claudeConfigDir": "beta"]),
            ]),
            cliProbeFactory: { _ in StubProbe(reading: Self.reading(percent: 31, email: nil)) },
            apiProbeFactory: { _ in nil }
        )

        _ = try? await provider.refreshAccount("alpha")

        #expect(provider.accountSnapshots["alpha"]?.quotas.first?.percentRemaining == 31)
        #expect(provider.accountRefreshStates["alpha"] == .ready)
    }

    @Test func anIdentityCarryingReadingIsAcceptedOnASharedSourceWhenItMatches() async {
        let provider = sharedSourceProvider(
            probe: StubProbe(reading: Self.reading(percent: 12, email: "BETA@example.invalid"))
        )

        _ = try? await provider.refreshAccount("beta")

        // Case-insensitive: the provider may echo the mailbox in another case.
        #expect(provider.accountSnapshots["beta"]?.quotas.first?.percentRemaining == 12)
    }

    // MARK: - The refusal reaches the caller as a failure

    @Test func theRefusedRefreshThrowsTheFrenchRefusal() async {
        let provider = sharedSourceProvider(
            probe: StubProbe(reading: Self.reading(percent: 44, email: "beta@example.invalid"))
        )

        await #expect {
            try await provider.refreshAccount("alpha")
        } throws: { error in
            (error as? ClaudeIdentityRefusal)?.reason == .foreignIdentity
        }
        // alpha is the active account here, so the provider-level error is the
        // refusal itself — never a generic probe failure.
        #expect(provider.lastError is ClaudeIdentityRefusal)
    }

    /// The active account follows the SAME rule: a refused measure clears the
    /// active row's own snapshot. The provider-level reading falls back to the
    /// signed-in account on the same login, which is what status.json and the
    /// menu bar show.
    @Test func theActiveAccountFollowsTheSameRule() async {
        let settings = MultiAccountFixture(configs: [
            ProviderAccountConfig(accountId: "alpha", label: "alpha", email: "alpha@example.invalid"),
            ProviderAccountConfig(accountId: "beta", label: "beta", email: "beta@example.invalid"),
        ], activeId: "beta")
        let provider = ClaudeProvider(
            cliProbe: StubProbe(reading: Self.reading(percent: 50, email: "alpha@example.invalid")),
            apiProbe: StubProbe(reading: Self.reading(percent: 50, email: "alpha@example.invalid")),
            settingsRepository: settings,
            cliProbeFactory: { _ in StubProbe(reading: Self.reading(percent: 50, email: "alpha@example.invalid")) },
            apiProbeFactory: { _ in nil }
        )
        #expect(provider.activeAccount.accountId == "beta")

        _ = try? await provider.refreshAccount("beta")

        #expect(provider.accountSnapshots["beta"] == nil)
        #expect(provider.snapshot?.quotas.first?.percentRemaining == 50)
        #expect(provider.snapshot?.accountEmail == "alpha@example.invalid")
        #expect(provider.lastError is ClaudeIdentityRefusal)
    }

    // MARK: - Two accounts, two sources, two real measures

    @Test func twoAccountsOnTheirOwnLoginsEachKeepTheirOwnMeasure() async {
        let alphaProbe = StubProbe(reading: Self.reading(percent: 70, email: "alpha@example.invalid"))
        let betaProbe = StubProbe(reading: Self.reading(percent: 20, email: "beta@example.invalid"))
        let provider = ClaudeProvider(
            cliProbe: alphaProbe,
            apiProbe: StubProbe(reading: Self.reading(percent: 0, email: nil)),
            settingsRepository: MultiAccountFixture(configs: [
                ProviderAccountConfig(accountId: "alpha", label: "alpha",
                                      email: "alpha@example.invalid",
                                      probeConfig: ["claudeConfigDir": "alpha"]),
                ProviderAccountConfig(accountId: "beta", label: "beta",
                                      email: "beta@example.invalid",
                                      probeConfig: ["claudeConfigDir": "beta"]),
            ]),
            cliProbeFactory: { dir in dir == "beta" ? betaProbe : alphaProbe },
            apiProbeFactory: { _ in nil }
        )

        await provider.refreshAllAccounts(.background)

        #expect(provider.accountSnapshots["alpha"]?.quotas.first?.percentRemaining == 70)
        #expect(provider.accountSnapshots["beta"]?.quotas.first?.percentRemaining == 20)
    }

    // MARK: - An anonymous reading still reaches a tier that can name it

    /// An ABSENCE of identity is not a contradiction: the API probe reports no
    /// mailbox while the CLI probe reads one, so an anonymous API reading with
    /// a shared source must still offer the fallback chain before the account
    /// is declared unmeasured — otherwise every account on the default login
    /// would go failed although the CLI tier could have attributed it.
    @Test func anAnonymousReadingStillReachesAFallbackTierThatNamesIt() async {
        let apiProbe = StubProbe(reading: Self.reading(percent: 40, email: nil))
        let cliProbe = StubProbe(reading: Self.reading(percent: 40, email: "alpha@example.invalid"))
        // API mode WITH the CLI fallback enabled: the settings fixture returns
        // `claudeCliFallbackEnabled == false`, so this one asks for `true`.
        let settings = MultiAccountFixture(configs: [
            ProviderAccountConfig(accountId: "alpha", label: "alpha", email: "alpha@example.invalid"),
            ProviderAccountConfig(accountId: "beta", label: "beta", email: "beta@example.invalid"),
        ], probeMode: .api, cliFallbackEnabled: true)
        let provider = ClaudeProvider(
            cliProbe: cliProbe,
            apiProbe: apiProbe,
            settingsRepository: settings,
            cliProbeFactory: { _ in cliProbe },
            apiProbeFactory: { _ in apiProbe }
        )

        _ = try? await provider.refreshAccount("alpha")

        // The CLI tier named the reading, so alpha IS measured.
        #expect(provider.accountSnapshots["alpha"]?.quotas.first?.percentRemaining == 40)
        #expect(provider.accountRefreshStates["alpha"] == .ready)
    }

    /// A CONTRADICTION stays final: no tier is asked, because every tier reads
    /// the same login and would only measure the wrong account again.
    @Test func aContradictingReadingNeverReachesTheFallbackTiers() async {
        let apiProbe = RecordingProbe(reading: Self.reading(percent: 40, email: "beta@example.invalid"))
        let cliProbe = RecordingProbe(reading: Self.reading(percent: 40, email: "beta@example.invalid"))
        let settings = MultiAccountFixture(configs: [
            ProviderAccountConfig(accountId: "alpha", label: "alpha", email: "alpha@example.invalid"),
            ProviderAccountConfig(accountId: "beta", label: "beta", email: "beta@example.invalid"),
        ], probeMode: .api, cliFallbackEnabled: true)
        let provider = ClaudeProvider(
            cliProbe: cliProbe,
            apiProbe: apiProbe,
            settingsRepository: settings,
            cliProbeFactory: { _ in cliProbe },
            apiProbeFactory: { _ in apiProbe }
        )

        _ = try? await provider.refreshAccount("alpha")

        #expect(apiProbe.callCount == 1)
        #expect(cliProbe.callCount == 0)
    }

    // MARK: - A single-account install stays measured

    /// The built-in Default account carries NO mailbox, and the production CLI
    /// probe always fills one from `~/.claude.json`. If that were a refusal, a
    /// single-account install would show the unconfigured-account refusal for
    /// ever and never paint a bar.
    @Test func theDefaultAccountIsMeasuredByAReadingThatCarriesAMailbox() async {
        let provider = ClaudeProvider(
            cliProbe: StubProbe(reading: Self.reading(percent: 63, email: "alpha@example.invalid")),
            apiProbe: StubProbe(reading: Self.reading(percent: 63, email: "alpha@example.invalid")),
            settingsRepository: MultiAccountFixture(configs: []),
            cliProbeFactory: { _ in StubProbe(reading: Self.reading(percent: 63, email: "alpha@example.invalid")) },
            apiProbeFactory: { _ in nil }
        )

        _ = try? await provider.refresh()

        #expect(provider.snapshot?.quotas.first?.percentRemaining == 63)
        #expect(provider.accountRefreshStates[ProviderAccount.defaultAccountId] == .ready)
    }

    /// An account added without an email, alone on its own login, is measured
    /// too — the address is optional in the Add-account sheet.
    @Test func anAccountWithoutAConfiguredEmailIsStillMeasuredAloneOnItsSource() async {
        let provider = ClaudeProvider(
            cliProbe: StubProbe(reading: Self.reading(percent: 22, email: "alpha@example.invalid")),
            apiProbe: StubProbe(reading: Self.reading(percent: 22, email: "alpha@example.invalid")),
            settingsRepository: MultiAccountFixture(configs: [
                ProviderAccountConfig(accountId: "alpha", label: "alpha",
                                      probeConfig: ["claudeConfigDir": "alpha"]),
            ]),
            cliProbeFactory: { _ in StubProbe(reading: Self.reading(percent: 22, email: "alpha@example.invalid")) },
            apiProbeFactory: { _ in nil }
        )

        _ = try? await provider.refreshAccount("alpha")

        #expect(provider.accountSnapshots["alpha"]?.quotas.first?.percentRemaining == 22)
    }

    // MARK: - A fallback that names nobody must not blank a good reading

    /// One CLI hiccup used to clear the bars: the fallback tier returns a
    /// reading with no mailbox, `deliver` refused it, and `refuse` wiped the
    /// previous attributed measure. A fallback that cannot name its reading
    /// proves nothing about the account, so it is dropped and the last
    /// attributed reading stays.
    @Test func anAnonymousFallbackReadingDoesNotEraseTheLastAttributedMeasure() async {
        let good = Self.reading(percent: 55, email: "alpha@example.invalid")
        let cliProbe = SequencedProbe(results: [.success(good), .failure(ProbeError.timeout)])
        let anonymous = StubProbe(reading: Self.reading(percent: 99, email: nil))
        let settings = MultiAccountFixture(configs: [
            ProviderAccountConfig(accountId: "alpha", label: "alpha", email: "alpha@example.invalid"),
            ProviderAccountConfig(accountId: "beta", label: "beta", email: "beta@example.invalid"),
        ], probeMode: .cli, cliFallbackEnabled: true)
        let provider = ClaudeProvider(
            cliProbe: cliProbe,
            apiProbe: anonymous,
            settingsRepository: settings,
            cliProbeFactory: { _ in cliProbe },
            apiProbeFactory: { _ in anonymous }
        )

        _ = try? await provider.refreshAccount("alpha")
        #expect(provider.accountSnapshots["alpha"]?.quotas.first?.percentRemaining == 55)

        // Second round: the CLI fails, the API tier answers with no identity.
        _ = try? await provider.refreshAccount("alpha")

        // The good reading is kept — not blanked by a tier that names nobody,
        // and never replaced by the anonymous 99 %.
        #expect(provider.accountSnapshots["alpha"]?.quotas.first?.percentRemaining == 55)
    }

    // MARK: - An anonymous PRIMARY reading never clears the last measure

    /// The API probe reports no mailbox BY CONSTRUCTION, so in API mode the
    /// primary reading is always anonymous on a shared login. Clearing the bars
    /// at that point blanked them before the CLI tier could name the reading —
    /// and left them blank whenever that tier then failed.
    @Test func anAnonymousPrimaryKeepsItsBarsWhileTheChainNamesIt() async {
        let good = Self.reading(percent: 48, email: "alpha@example.invalid")
        let anonymousPrimary = SequencedProbe(results: [
            .success(good),                                        // round 1: named
            .success(Self.reading(percent: 99, email: nil)),       // round 2: anonymous
        ])
        let cliProbe = StubProbe(reading: Self.reading(percent: 33, email: "alpha@example.invalid"))
        let settings = MultiAccountFixture(configs: [
            ProviderAccountConfig(accountId: "alpha", label: "alpha", email: "alpha@example.invalid"),
            ProviderAccountConfig(accountId: "beta", label: "beta", email: "beta@example.invalid"),
        ], probeMode: .api, cliFallbackEnabled: true)
        let provider = ClaudeProvider(
            cliProbe: cliProbe,
            apiProbe: anonymousPrimary,
            settingsRepository: settings,
            cliProbeFactory: { _ in cliProbe },
            apiProbeFactory: { _ in anonymousPrimary }
        )

        _ = try? await provider.refreshAccount("alpha")
        #expect(provider.accountSnapshots["alpha"]?.quotas.first?.percentRemaining == 48)

        // Round 2: the API tier answers anonymously, the CLI tier names it.
        _ = try? await provider.refreshAccount("alpha")

        // The chain named the account, so the CLI reading wins — the anonymous
        // 99 % is never published, and the previous reading was not blanked
        // while the chain ran.
        #expect(provider.accountSnapshots["alpha"]?.quotas.first?.percentRemaining == 33)
        #expect(provider.accountRefreshStates["alpha"] == .ready)
    }

    /// Primary anonymous AND every fallback failing: the account keeps its last
    /// attributed reading, is marked failed with the ambiguousSource
    /// message.
    @Test func anAnonymousPrimaryWithEveryFallbackFailingKeepsTheLastAttributedMeasure() async {
        let good = Self.reading(percent: 61, email: "alpha@example.invalid")
        let apiProbe = SequencedProbe(results: [
            .success(good),
            .success(Self.reading(percent: 99, email: nil)),
        ])
        let failingCLI = SequencedProbe(results: [.failure(ProbeError.timeout)])
        let settings = MultiAccountFixture(configs: [
            ProviderAccountConfig(accountId: "alpha", label: "alpha", email: "alpha@example.invalid"),
            ProviderAccountConfig(accountId: "beta", label: "beta", email: "beta@example.invalid"),
        ], probeMode: .api, cliFallbackEnabled: true)
        let provider = ClaudeProvider(
            cliProbe: failingCLI,
            apiProbe: apiProbe,
            settingsRepository: settings,
            cliProbeFactory: { _ in failingCLI },
            apiProbeFactory: { _ in apiProbe }
        )

        _ = try? await provider.refreshAccount("alpha")
        #expect(provider.accountSnapshots["alpha"]?.quotas.first?.percentRemaining == 61)

        _ = try? await provider.refreshAccount("alpha")

        // Bars kept, state failed in the refusal's own words.
        #expect(provider.accountSnapshots["alpha"]?.quotas.first?.percentRemaining == 61)
        guard case let .failed(message)? = provider.accountRefreshStates["alpha"] else {
            Issue.record("alpha should be failed after an unnameable measure")
            return
        }
        #expect(message == "Reading names no account on a shared login. This profile was not measured.")
    }

    /// A fallback that names ANOTHER account IS a contradiction: the bars are
    /// cleared and the state carries the foreignIdentity message.
    @Test func anAnonymousPrimaryWithAFallbackNamingAnotherAccountClearsTheBars() async {
        let good = Self.reading(percent: 58, email: "alpha@example.invalid")
        let apiProbe = SequencedProbe(results: [
            .success(good),
            .success(Self.reading(percent: 99, email: nil)),
        ])
        let cliProbe = StubProbe(reading: Self.reading(percent: 12, email: "beta@example.invalid"))
        let settings = MultiAccountFixture(configs: [
            ProviderAccountConfig(accountId: "alpha", label: "alpha", email: "alpha@example.invalid"),
            ProviderAccountConfig(accountId: "beta", label: "beta", email: "beta@example.invalid"),
        ], probeMode: .api, cliFallbackEnabled: true)
        let provider = ClaudeProvider(
            cliProbe: cliProbe,
            apiProbe: apiProbe,
            settingsRepository: settings,
            cliProbeFactory: { _ in cliProbe },
            apiProbeFactory: { _ in apiProbe }
        )

        _ = try? await provider.refreshAccount("alpha")
        #expect(provider.accountSnapshots["alpha"]?.quotas.first?.percentRemaining == 58)

        _ = try? await provider.refreshAccount("alpha")

        // beta's numbers are never published under alpha, and alpha's stale
        // bars do not survive a measure that belongs to somebody else.
        #expect(provider.accountSnapshots["alpha"] == nil)
        guard case let .failed(message)? = provider.accountRefreshStates["alpha"] else {
            Issue.record("alpha should be failed after a contradicting fallback")
            return
        }
        #expect(message == "Reading belongs to another identity. This profile was not measured.")
    }

    // MARK: - Two spellings of the default login are one source

    /// `nil` and `<home>/.claude` both probe the default login. Compared as raw
    /// strings they look like two sources, and an anonymous reading would be
    /// published under both accounts — the fan-out this lot closes.
    @Test func aHomeDirectoryConfigDirCountsAsTheSameLoginAsNoConfigDir() async {
        let home = NSHomeDirectory()
        let provider = ClaudeProvider(
            cliProbe: StubProbe(reading: Self.reading(percent: 77, email: nil)),
            apiProbe: StubProbe(reading: Self.reading(percent: 77, email: nil)),
            settingsRepository: MultiAccountFixture(configs: [
                ProviderAccountConfig(accountId: "alpha", label: "alpha", email: "alpha@example.invalid"),
                ProviderAccountConfig(accountId: "beta", label: "beta", email: "beta@example.invalid",
                                      probeConfig: ["claudeConfigDir": "\(home)/.claude"]),
            ]),
            cliProbeFactory: { _ in StubProbe(reading: Self.reading(percent: 77, email: nil)) },
            apiProbeFactory: { _ in nil }
        )

        _ = try? await provider.refreshAccount("alpha")

        #expect(provider.accountSnapshots["alpha"] == nil)
        guard case let .failed(message)? = provider.accountRefreshStates["alpha"] else {
            Issue.record("alpha should be failed: the source is the shared default login")
            return
        }
        #expect(message == "Reading names no account on a shared login. This profile was not measured.")
    }

}

// MARK: - Test helpers

/// One scripted probe. `isAvailable` is always true so the fallback chain is
/// never the reason a reading is offered.
private struct StubProbe: UsageProbe {
    let reading: UsageSnapshot
    func isAvailable() async -> Bool { true }
    func probe() async throws -> UsageSnapshot { reading }
}

/// A probe that answers with a scripted sequence, so a test can make the same
/// tier succeed and then fail.
private final class SequencedProbe: UsageProbe, @unchecked Sendable {
    private let lock = NSLock()
    private var results: [Result<UsageSnapshot, Error>]

    init(results: [Result<UsageSnapshot, Error>]) { self.results = results }

    func isAvailable() async -> Bool { true }
    func probe() async throws -> UsageSnapshot {
        let next = lock.withLock { results.isEmpty ? nil : results.removeFirst() }
        guard let next else { throw ProbeError.noData }
        return try next.get()
    }
}

/// A probe that counts its calls, so a test can prove a tier was never asked.
private final class RecordingProbe: UsageProbe, @unchecked Sendable {
    private let lock = NSLock()
    private var calls = 0
    private let reading: UsageSnapshot

    init(reading: UsageSnapshot) { self.reading = reading }

    var callCount: Int { lock.withLock { calls } }
    func isAvailable() async -> Bool { true }
    func probe() async throws -> UsageSnapshot {
        lock.withLock { calls += 1 }
        return reading
    }
}

private final class MultiAccountFixture: ClaudeSettingsRepository, MultiAccountSettingsRepository,
                                          @unchecked Sendable {
    private var configs: [ProviderAccountConfig]
    private var activeId: String?
    private let probeMode: ClaudeProbeMode
    private let cliFallbackEnabled: Bool

    init(
        configs: [ProviderAccountConfig],
        activeId: String? = nil,
        probeMode: ClaudeProbeMode = .cli,
        cliFallbackEnabled: Bool = false
    ) {
        self.configs = configs
        self.activeId = activeId
        self.probeMode = probeMode
        self.cliFallbackEnabled = cliFallbackEnabled
    }

    func isEnabled(forProvider id: String) -> Bool { true }
    func isEnabled(forProvider id: String, defaultValue: Bool) -> Bool { true }
    func setEnabled(_ enabled: Bool, forProvider id: String) {}
    func customCardURL(forProvider id: String) -> String? { nil }
    func setCustomCardURL(_ url: String?, forProvider id: String) {}
    func claudeProbeMode() -> ClaudeProbeMode { probeMode }
    func setClaudeProbeMode(_ mode: ClaudeProbeMode) {}
    func claudeCliFallbackEnabled() -> Bool { cliFallbackEnabled }
    func setClaudeCliFallbackEnabled(_ enabled: Bool) {}
    func accounts(forProvider id: String) -> [ProviderAccountConfig] { configs }
    func addAccount(_ config: ProviderAccountConfig, forProvider id: String) { configs.append(config) }
    func removeAccount(accountId: String, forProvider id: String) {
        configs.removeAll { $0.accountId == accountId }
    }
    func updateAccount(_ config: ProviderAccountConfig, forProvider id: String) {
        guard let index = configs.firstIndex(where: { $0.accountId == config.accountId }) else { return }
        configs[index] = config
    }
    func activeAccountId(forProvider id: String) -> String? { activeId }
    func setActiveAccountId(_ accountId: String?, forProvider id: String) { activeId = accountId }
}
