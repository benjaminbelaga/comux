import Testing
import Foundation
@testable import Domain

/// One probe chain per distinct login: the reading goes to the account it
/// names, and a throttle covers that login only.
@Suite("ClaudeProvider probe coalescing")
@MainActor
struct ClaudeProviderSourceCoalescingTests {

    // MARK: - Fixtures

    private nonisolated static func reading(percent: Double, email: String?) -> UsageSnapshot {
        UsageSnapshot(
            providerId: "claude",
            quotas: [UsageQuota(percentRemaining: percent, quotaType: .weekly, providerId: "claude")],
            capturedAt: Date(),
            accountEmail: email
        )
    }

    private static func configs(
        _ ids: [String],
        email: (String) -> String? = { "\($0)@example.invalid" },
        dir: (String) -> String? = { _ in nil }
    ) -> [ProviderAccountConfig] {
        ids.map { id in
            ProviderAccountConfig(
                accountId: id,
                label: id,
                email: email(id),
                probeConfig: dir(id).map { ["claudeConfigDir": $0] } ?? [:]
            )
        }
    }

    @discardableResult
    private func makeProvider(
        configs: [ProviderAccountConfig],
        probes: [String: any UsageProbe],
        fallback: (any UsageProbe)? = nil,
        activeId: String? = nil,
        analyzer: (any DailyUsageAnalyzing)? = nil
    ) -> ClaudeProvider {
        makeProviderAndSettings(
            configs: configs, probes: probes, fallback: fallback, activeId: activeId,
            analyzer: analyzer
        ).provider
    }

    /// Same fixture, also handing back the repository so a test can mutate
    /// the roster while a probe is in flight.
    private func makeProviderAndSettings(
        configs: [ProviderAccountConfig],
        probes: [String: any UsageProbe],
        fallback: (any UsageProbe)? = nil,
        activeId: String? = nil,
        analyzer: (any DailyUsageAnalyzing)? = nil
    ) -> (provider: ClaudeProvider, settings: SourceFixture) {
        let settings = SourceFixture(configs: configs, activeId: activeId)
        let provider = ClaudeProvider(
            cliProbe: probes.values.first!,
            apiProbe: fallback ?? UnavailableProbe(),
            settingsRepository: settings,
            dailyUsageAnalyzer: analyzer,
            cliProbeFactory: { dir in probes[dir ?? "default"] ?? probes.values.first! },
            apiProbeFactory: { _ in fallback }
        )
        return (provider, settings)
    }

    // MARK: - One chain for one login

    @Test("seven accounts on the default login probe it once per cycle")
    func sharedLoginProbesOnce() async {
        let ids = ["alpha", "beta", "gamma", "delta", "epsilon", "zeta", "eta"]
        let reading = Self.reading(percent: 42, email: "alpha@example.invalid")
        let probe = CountingProbe { _ in .success(reading) }
        let provider = makeProvider(
            configs: Self.configs(ids),
            probes: ["default": probe]
        )

        await provider.refreshAllAccounts(.background)

        // One subprocess for seven rows …
        #expect(probe.callCount == 1)
        // … and the one reading lands on the account it names.
        #expect(provider.accountSnapshots["alpha"]?.quotas.first?.percentRemaining == 42)
        for id in ids where id != "alpha" {
            #expect(provider.accountSnapshots[id] == nil)
        }
    }

    @Test("independent profiles keep one chain each and stay parallel")
    func independentSourcesProbeOnceEach() async {
        let alpha = CountingProbe { _ in .success(Self.reading(percent: 70, email: "alpha@example.invalid")) }
        let beta = CountingProbe { _ in .success(Self.reading(percent: 20, email: "beta@example.invalid")) }
        let provider = makeProvider(
            configs: Self.configs(
                ["alpha", "beta"],
                dir: { id in "/profiles/\(id)" }
            ),
            probes: ["/profiles/alpha": alpha, "/profiles/beta": beta]
        )

        await provider.refreshAllAccounts(.background)

        #expect(alpha.callCount == 1)
        #expect(beta.callCount == 1)
        #expect(provider.accountSnapshots["alpha"]?.quotas.first?.percentRemaining == 70)
        #expect(provider.accountSnapshots["beta"]?.quotas.first?.percentRemaining == 20)
    }

    // MARK: - Routing: one named reading, one owner

    @Test("a measured identity routes to its own account, not the active or first row")
    func identityBeatsPosition() async {
        let reading = Self.reading(percent: 55, email: "delta@example.invalid")
        let probe = CountingProbe { _ in .success(reading) }
        // alpha is the FIRST row and the ACTIVE account; the reading names delta.
        let provider = makeProvider(
            configs: Self.configs(["alpha", "delta"]),
            probes: ["default": probe],
            activeId: "alpha"
        )

        await provider.refreshAllAccounts(.background)

        #expect(provider.accountSnapshots["delta"]?.quotas.first?.percentRemaining == 55)
        // Never fanned out: the other account is refused, not painted.
        #expect(provider.accountSnapshots["alpha"] == nil)
        guard case let .failed(message)? = provider.accountRefreshStates["alpha"] else {
            Issue.record("alpha should be failed after a foreign reading")
            return
        }
        #expect(message == "Reading belongs to another identity. This profile was not measured.")
        #expect(probe.callCount == 1)
    }

    @Test("a reading that names nobody is never published on a shared login")
    func anonymousOnSharedSourceIsRefusedForEverySibling() async {
        let probe = CountingProbe { _ in .success(Self.reading(percent: 66, email: nil)) }
        let provider = makeProvider(
            configs: Self.configs(["alpha", "beta", "gamma"]),
            probes: ["default": probe]
        )

        await provider.refreshAllAccounts(.background)

        #expect(provider.accountSnapshots.isEmpty)
        #expect((provider.lastError as? ClaudeIdentityRefusal)?.reason == .ambiguousSource)
        for id in ["alpha", "beta", "gamma"] {
            guard case let .failed(message)? = provider.accountRefreshStates[id] else {
                Issue.record("\(id) should be failed on an anonymous shared reading")
                continue
            }
            #expect(message == "Reading names no account on a shared login. This profile was not measured.")
        }
        #expect(probe.callCount == 1)
    }

    @Test("an anonymous reading on an unshared login is still measured")
    func anonymousOnUnsharedSourceIsAccepted() async {
        let probe = CountingProbe { _ in .success(Self.reading(percent: 31, email: nil)) }
        let provider = makeProvider(
            configs: Self.configs(["solo"], email: { _ in "solo@example.invalid" }, dir: { _ in "/profiles/solo" }),
            probes: ["/profiles/solo": probe]
        )

        await provider.refreshAllAccounts(.background)

        #expect(provider.accountSnapshots["solo"]?.quotas.first?.percentRemaining == 31)
    }

    @Test("a reading is never routed across login sources")
    func readingNeverCrossesSources() async {
        // Each account probes its own profile. The alpha profile answers with
        // BETA's mailbox — stale configuration, not beta's measure.
        let alpha = CountingProbe { _ in .success(Self.reading(percent: 12, email: "beta@example.invalid")) }
        let beta = CountingProbe { _ in .success(Self.reading(percent: 90, email: "beta@example.invalid")) }
        let provider = makeProvider(
            configs: Self.configs(["alpha", "beta"], dir: { id in "/profiles/\(id)" }),
            probes: ["/profiles/alpha": alpha, "/profiles/beta": beta]
        )

        await provider.refreshAllAccounts(.background)

        // alpha's own row is refused; it never borrows beta's login result …
        guard case let .failed(message)? = provider.accountRefreshStates["alpha"] else {
            Issue.record("alpha should be refused after naming another profile")
            return
        }
        #expect(message == "Reading belongs to another identity. This profile was not measured.")
        #expect(provider.accountSnapshots["alpha"] == nil)
        // … and beta keeps ITS OWN measure, not alpha's copy.
        #expect(provider.accountSnapshots["beta"]?.quotas.first?.percentRemaining == 90)
        #expect(alpha.callCount == 1)
        #expect(beta.callCount == 1)
    }

    @Test("refreshing one account still routes the shared reading to its named owner")
    func singleAccountRefreshRoutesToOwner() async {
        let probe = CountingProbe { _ in .success(Self.reading(percent: 37, email: "alpha@example.invalid")) }
        let provider = makeProvider(
            configs: Self.configs(["alpha", "delta"]),
            probes: ["default": probe]
        )

        _ = try? await provider.refreshAccount("delta")

        #expect(provider.accountSnapshots["alpha"]?.quotas.first?.percentRemaining == 37)
        #expect(provider.accountSnapshots["delta"] == nil)
        #expect(probe.callCount == 1)
    }

    // MARK: - The selection follows the login

    @Test("the selection follows the signed-in account, and a later pick stays")
    func selectionFollowsTheLogin() async {
        // The login changes on the third read.
        let probe = CountingProbe { call in
            .success(Self.reading(percent: 55, email: call < 3 ? "delta@example.invalid" : "eta@example.invalid"))
        }
        let provider = makeProvider(
            configs: Self.configs(["alpha", "delta", "eta"]),
            probes: ["default": probe],
            activeId: "alpha"
        )

        await provider.refreshAllAccounts(.background)
        #expect(provider.activeAccount.accountId == "delta")
        #expect(provider.snapshot?.accountEmail == "delta@example.invalid")
        #expect(provider.lastError == nil)

        // Picked by hand while the login stays: it stays picked.
        #expect(provider.switchAccount(to: "alpha"))
        await provider.refreshAllAccounts(.background)
        #expect(provider.activeAccount.accountId == "alpha")
        #expect((provider.lastError as? ClaudeIdentityRefusal)?.reason == .foreignIdentity)
        #expect(provider.snapshot?.accountEmail == "delta@example.invalid")
        #expect(provider.accountSnapshots["alpha"] == nil)

        await provider.refreshAllAccounts(.background)
        #expect(provider.activeAccount.accountId == "eta")
        #expect(provider.snapshot?.accountEmail == "eta@example.invalid")
    }

    @Test("a picked account sharing the Mac's login exposes the signed-in account's reading")
    func pickedSharedLoginExposesSignedInReading() async {
        let probe = CountingProbe { _ in
            .success(Self.reading(percent: 55, email: "delta@example.invalid"))
        }
        let provider = makeProvider(
            configs: Self.configs(["alpha", "delta", "eta"]),
            probes: ["default": probe],
            activeId: "alpha"
        )
        await provider.refreshAllAccounts(.background)
        #expect(provider.activeAccount.accountId == "delta")

        // Picked by hand while the Mac stays signed into delta.
        #expect(provider.switchAccount(to: "alpha"))
        #expect(provider.snapshot?.quotas.first?.percentRemaining == 55)
        #expect(provider.accountSnapshots["alpha"] == nil)

        _ = try? await provider.refreshAccount("alpha")
        #expect(provider.activeAccount.accountId == "alpha")
        #expect(provider.snapshot?.quotas.first?.percentRemaining == 55)
        #expect(provider.accountSnapshots["alpha"] == nil)
        #expect((provider.lastError as? ClaudeIdentityRefusal)?.reason == .foreignIdentity)
    }

    @Test("another login never moves a selection that has its own profile")
    func selectionOnItsOwnProfileStays() async {
        let other = CountingProbe { _ in .success(Self.reading(percent: 70, email: "beta@example.invalid")) }
        let own = CountingProbe { _ in .failure(ProbeError.timeout) }
        let provider = makeProvider(
            configs: Self.configs(["alpha", "beta"], dir: { id in "/profiles/\(id)" }),
            probes: ["/profiles/alpha": own, "/profiles/beta": other],
            activeId: "alpha"
        )

        await provider.refreshAllAccounts(.background)

        #expect(provider.activeAccount.accountId == "alpha")
        #expect(provider.accountSnapshots["beta"]?.quotas.first?.percentRemaining == 70)
    }

    // MARK: - Throttle: typed, shared by source, never an auth verdict

    @Test("a throttled login records ProbeError.rateLimited and is not probed again inside the window")
    func rateLimitIsTypedAndCooldownHolds() async {
        let probe = CountingProbe { _ in .failure(ProbeError.rateLimited(retryAt: Date().addingTimeInterval(300))) }
        let provider = makeProvider(
            configs: Self.configs(["alpha", "beta", "gamma"]),
            probes: ["default": probe]
        )

        await provider.refreshAllAccounts(.background)

        // ONE probe for the whole source, even though it failed.
        #expect(probe.callCount == 1)
        for id in ["alpha", "beta", "gamma"] {
            // The failure is the typed throttle — not an auth verdict.
            guard case let .failed(message)? = provider.accountRefreshStates[id] else {
                Issue.record("\(id) should be failed after a throttled probe")
                continue
            }
            #expect(message.contains("Rate limited"))
            #expect(!message.localizedCaseInsensitiveContains("log in"))
            #expect(!message.localizedCaseInsensitiveContains("authentication"))
        }

        // A second cycle inside the cooldown does not touch the probe again.
        await provider.refreshAllAccounts(.background)
        #expect(probe.callCount == 1)
    }

    @Test("a throttle on one login never cascades to an independent profile")
    func rateLimitDoesNotCascade() async {
        let throttled = CountingProbe { _ in .failure(ProbeError.rateLimited(retryAt: Date().addingTimeInterval(300))) }
        let healthy = CountingProbe { _ in .success(Self.reading(percent: 80, email: "beta@example.invalid")) }
        let provider = makeProvider(
            configs: Self.configs(["alpha", "beta"], dir: { id in "/profiles/\(id)" }),
            probes: ["/profiles/alpha": throttled, "/profiles/beta": healthy]
        )

        await provider.refreshAllAccounts(.background)

        #expect(throttled.callCount == 1)
        #expect(healthy.callCount == 1)
        #expect(provider.accountSnapshots["beta"]?.quotas.first?.percentRemaining == 80)
        guard case .failed? = provider.accountRefreshStates["alpha"] else {
            Issue.record("alpha should be failed on its own throttled login")
            return
        }
    }

    // MARK: - Overlapping refreshes share one chain

    /// Wait for both callers to register on the main actor before releasing
    /// the first probe. A busy runner cannot shorten the overlap.
    private func waitForJoin(_ provider: ClaudeProvider) async {
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while (provider.outstanding["alpha"] ?? 0) < 2 && ContinuousClock.now < deadline {
            await Task.yield()
        }
        #expect(provider.outstanding["alpha"] == 2)
    }

    @Test("a switch during a single refresh releases the old source's spinner")
    func switchDuringRefresh() async {
        let gate = SourceGate()
        let probe = GatedCountingProbe(gate: gate) { _ in
            .success(Self.reading(percent: 37, email: "alpha@example.invalid"))
        }
        let provider = makeProvider(configs: Self.configs(["alpha", "beta"]), probes: ["default": probe])
        let first = Task { _ = try? await provider.refreshAccount("alpha") }
        await gate.waitUntilInFlight()
        #expect(provider.isSyncing)
        #expect(provider.switchAccount(to: "beta"))
        #expect(!provider.isSyncing)
        await gate.open()
        await first.value
        #expect(provider.accountSnapshots["beta"] == nil)
        #expect(provider.snapshot?.quotas.first?.percentRemaining == 37)
        #expect(!provider.isSyncing)
        #expect(provider.accountSnapshots["alpha"]?.quotas.first?.percentRemaining == 37)
    }

    @Test("a delayed daily report cannot restore quota from a previous profile")
    func movedDuringEnrichment() async {
        let gate = SourceGate()
        let analyzer = CountingAnalyzer(gate: gate)
        let probe = CountingProbe { _ in .success(Self.reading(percent: 70, email: "alpha@example.invalid")) }
        let (provider, settings) = makeProviderAndSettings(
            configs: Self.configs(["alpha"]), probes: ["default": probe], analyzer: analyzer)
        let first = Task { _ = try? await provider.refreshAccount("alpha") }
        await gate.waitUntilInFlight()
        #expect(provider.snapshot?.quotas.first?.percentRemaining == 70)
        settings.updateAccount(ProviderAccountConfig(
            accountId: "alpha", label: "alpha", email: "alpha@example.invalid",
            probeConfig: ["claudeConfigDir": "/profiles/replacement"]), forProvider: "claude")
        provider.reloadAccounts()
        await gate.open()
        await first.value
        #expect(provider.snapshot == nil)
        #expect(provider.accountSnapshots["alpha"] == nil)
        #expect(!provider.isSyncing)
    }

    @Test("cancelling the first caller does not cancel a joined user refresh")
    func cancelLeaderKeepsJoiner() async {
        let gate = SourceGate()
        let probe = GatedCountingProbe(gate: gate) { _ in
            if Task.isCancelled { return .failure(CancellationError()) }
            return .success(Self.reading(percent: 42, email: "alpha@example.invalid"))
        }
        let provider = makeProvider(configs: Self.configs(["alpha"]), probes: ["default": probe])
        let first = Task { await provider.refreshAllAccounts(.background) }
        await gate.waitUntilInFlight()
        let second = Task { try? await provider.refreshAccount("alpha") }
        await waitForJoin(provider)
        first.cancel()
        await gate.open()
        await first.value
        let reading = await second.value
        #expect(reading?.quotas.first?.percentRemaining == 42)
        #expect(probe.callCount == 1)
        #expect(provider.lastError == nil)
        #expect(provider.outstanding.isEmpty)
    }

    @Test("a daily scan finishing after a background tick keeps the newer quota")
    func scanAttachesToNewerQuota() async {
        let gate = SourceGate()
        let analyzer = CountingAnalyzer(gate: gate)
        let probe = CountingProbe { call in
            .success(Self.reading(percent: call == 1 ? 80 : 55, email: "alpha@example.invalid"))
        }
        let provider = makeProvider(configs: Self.configs(["alpha"]), probes: ["default": probe], analyzer: analyzer)
        let interactive = Task { _ = try? await provider.refreshAccount("alpha") }
        await gate.waitUntilInFlight()
        await provider.refreshAllAccounts(.background)
        let latest = provider.snapshot
        await gate.open()
        await interactive.value
        #expect(provider.snapshot?.quotas.first?.percentRemaining == 55)
        #expect(provider.snapshot?.capturedAt == latest?.capturedAt)
        #expect(provider.snapshot?.dailyUsageReport != nil)
        #expect(provider.accountSnapshots["alpha"] == provider.snapshot)
        #expect(analyzer.callCount == 1)
    }

    @Test("two interactive callers share both the probe and the daily scan")
    func sharedInteractiveScan() async {
        let gate = SourceGate()
        let scan = SourceGate()
        let analyzer = CountingAnalyzer(gate: scan)
        let probe = GatedCountingProbe(gate: gate) { _ in
            .success(Self.reading(percent: 70, email: "alpha@example.invalid"))
        }
        let provider = makeProvider(configs: Self.configs(["alpha", "beta"]),
                                    probes: ["default": probe], analyzer: analyzer)
        let first = Task { _ = try? await provider.refreshAccount("alpha") }
        await gate.waitUntilInFlight()
        let second = Task { await provider.refreshAllAccounts(.opening) }
        await waitForJoin(provider)
        await gate.open()
        await scan.waitUntilInFlight()
        await scan.open()
        await first.value
        await second.value
        #expect(probe.callCount == 1)
        #expect(analyzer.callCount == 1)
        #expect(provider.accountSnapshots["alpha"]?.dailyUsageReport != nil)
        #expect(provider.accountSnapshots["beta"] == nil)
        #expect(provider.outstanding.isEmpty)
    }

    @Test("a refresh arriving mid-flight joins the in-flight chain")
    func overlappingRefreshesCoalesce() async {
        let gate = SourceGate()
        let probe = GatedCountingProbe(gate: gate) { _ in
            .success(Self.reading(percent: 44, email: "alpha@example.invalid"))
        }
        let provider = makeProvider(
            configs: Self.configs(["alpha", "beta"]),
            probes: ["default": probe]
        )

        let first = Task { await provider.refreshAllAccounts(.background) }
        await gate.waitUntilInFlight()
        // A second full cycle arrives while the first chain is still running:
        // it must JOIN that chain, not start another probe.
        let second = Task { await provider.refreshAllAccounts(.background) }
        await waitForJoin(provider)
        await gate.open()
        await first.value
        await second.value

        // The count is the proof: a second chain would have called the probe
        // a second time.
        #expect(probe.callCount == 1)
        #expect(provider.accountSnapshots["alpha"]?.quotas.first?.percentRemaining == 44)
    }

    // MARK: - Zero or several claimants: never default, never fan out

    @Test("a reading naming nobody on a shared login is refused for every row")
    func noClaimantIsNeverDefaultedToARow() async {
        // Every row has a configured mailbox; the measure names a third one.
        let probe = CountingProbe { _ in .success(Self.reading(percent: 51, email: "stranger@example.invalid")) }
        let provider = makeProvider(
            configs: Self.configs(["alpha", "beta"]),
            probes: ["default": probe]
        )

        await provider.refreshAllAccounts(.background)

        #expect(provider.accountSnapshots.isEmpty)
        for id in ["alpha", "beta"] {
            guard case let .failed(message)? = provider.accountRefreshStates[id] else {
                Issue.record("\(id) should be refused when no row is named")
                continue
            }
            #expect(message == "Reading belongs to another identity. This profile was not measured.")
        }
        #expect(probe.callCount == 1)
    }

    @Test("two rows claiming one mailbox make the source ambiguous, never a winner")
    func multipleClaimantsAreRefusedNotPicked() async {
        // Two configured rows share alpha's mailbox. The measure names alpha,
        // so both rows match: the reading must not be painted on either.
        let probe = CountingProbe { _ in .success(Self.reading(percent: 73, email: "alpha@example.invalid")) }
        let provider = makeProvider(
            configs: [
                ProviderAccountConfig(accountId: "alpha", label: "alpha", email: "alpha@example.invalid"),
                ProviderAccountConfig(accountId: "alpha2", label: "alpha2", email: "alpha@example.invalid"),
            ],
            probes: ["default": probe]
        )

        await provider.refreshAllAccounts(.background)

        #expect(provider.accountSnapshots.isEmpty)
        for id in ["alpha", "alpha2"] {
            guard case let .failed(message)? = provider.accountRefreshStates[id] else {
                Issue.record("\(id) should be refused on an ambiguous mailbox")
                continue
            }
            #expect(message == "Reading names no account on a shared login. This profile was not measured.")
        }
        #expect(probe.callCount == 1)
    }

    // MARK: - The roster and the source can move while a probe is in flight

    @Test("an account removed mid-probe is not resurrected")
    func accountRemovedMidProbeIsNotPainted() async {
        let gate = SourceGate()
        let probe = GatedCountingProbe(gate: gate) { _ in
            .success(Self.reading(percent: 64, email: "beta@example.invalid"))
        }
        // Every profile answers with the same stub, so beta's local server is
        // what blocks; the other group finishes and is irrelevant here.
        let (provider, settings) = makeProviderAndSettings(
            configs: Self.configs(["alpha", "beta"], dir: { id in "/profiles/\(id)" }),
            probes: ["/profiles/alpha": UnavailableProbe(), "/profiles/beta": probe],
            activeId: "beta"
        )

        let refresh = Task { _ = try? await provider.refreshAccount("beta") }
        await gate.waitUntilInFlight()

        // beta is removed from the roster while its probe is still gated.
        settings.removeAccount(accountId: "beta", forProvider: "claude")
        provider.reloadAccounts()

        await gate.open()
        await refresh.value

        // Neither resurrected nor stamped as a fresh failure of a gone row.
        #expect(!provider.accounts.contains(where: { $0.accountId == "beta" }))
        #expect(provider.accountSnapshots["beta"] == nil)
        #expect(provider.accountRefreshStates["beta"] == nil)
    }

    @Test("an account moved to another login mid-probe is not painted with the old login")
    func accountMovedToAnotherSourceMidProbeIsNotPainted() async {
        let gate = SourceGate()
        let probe = GatedCountingProbe(gate: gate) { _ in
            .success(Self.reading(percent: 68, email: "alpha@example.invalid"))
        }
        let (provider, settings) = makeProviderAndSettings(
            configs: [
                ProviderAccountConfig(accountId: "alpha", label: "alpha", email: "alpha@example.invalid",
                                      probeConfig: ["claudeConfigDir": "/profiles/alpha"]),
            ],
            probes: ["/profiles/alpha": probe]
        )

        let refresh = Task { _ = try? await provider.refreshAccount("alpha") }
        await gate.waitUntilInFlight()

        // alpha is moved to another profile while the old one is measured.
        settings.updateAccount(
            ProviderAccountConfig(accountId: "alpha", label: "alpha", email: "alpha@example.invalid",
                                  probeConfig: ["claudeConfigDir": "/profiles/moved"]),
            forProvider: "claude"
        )
        provider.reloadAccounts()

        await gate.open()
        await refresh.value

        // The old login's reading is not painted on the new one, and the row
        // does not stay stuck in „refreshing".
        #expect(provider.accountSnapshots["alpha"] == nil)
        #expect(provider.accountRefreshStates["alpha"] == .idle)
    }

    // MARK: - An overlapping background read never eats the interactive scan

    @Test("an interactive refresh joining a background read still enriches")
    func interactiveEnrichmentSurvivesAnOverlappingBackgroundRead() async {
        let gate = SourceGate()
        let probe = GatedCountingProbe(gate: gate) { _ in
            .success(Self.reading(percent: 46, email: "alpha@example.invalid"))
        }
        let analyzer = CountingAnalyzer()
        let provider = makeProvider(
            configs: Self.configs(["alpha", "beta"]),
            probes: ["default": probe],
            analyzer: analyzer
        )

        // The background cycle owns the chain and would skip the scan.
        let background = Task { await provider.refreshAllAccounts(.background) }
        await gate.waitUntilInFlight()
        // The interactive refresh joins the SAME chain; it must still run the
        // daily-usage scan for its own delivery.
        let interactive = Task { _ = try? await provider.refreshAccount("alpha") }
        await waitForJoin(provider)
        await gate.open()
        await background.value
        await interactive.value

        #expect(probe.callCount == 1)
        // The interactive delivery enriched the row with the daily report.
        #expect(provider.accountSnapshots["alpha"]?.dailyUsageReport != nil)
        // Only the interactive delivery scans: the background one never does.
        #expect(analyzer.callCount == 1)
    }
}

// MARK: - Test helpers

/// Counts probes. The closure returns one scripted outcome per call.
private final class CountingProbe: UsageProbe, @unchecked Sendable {
    private let lock = NSLock()
    private var calls = 0
    private let outcome: @Sendable (Int) -> Result<UsageSnapshot, Error>

    init(outcome: @escaping @Sendable (Int) -> Result<UsageSnapshot, Error>) {
        self.outcome = outcome
    }

    var callCount: Int { lock.withLock { calls } }
    func isAvailable() async -> Bool { true }
    func probe() async throws -> UsageSnapshot {
        let index = lock.withLock { () -> Int in
            calls += 1
            return calls
        }
        return try outcome(index).get()
    }
}

/// Holds its first probe until the test opens the gate, then returns; later
/// probes never wait. `onBlocked` lets the test know the chain is in flight.
private final class GatedCountingProbe: UsageProbe, @unchecked Sendable {
    private let gate: SourceGate
    private let lock = NSLock()
    private var calls = 0
    private let outcome: @Sendable (Int) -> Result<UsageSnapshot, Error>

    init(gate: SourceGate, outcome: @escaping @Sendable (Int) -> Result<UsageSnapshot, Error>) {
        self.gate = gate
        self.outcome = outcome
    }

    var callCount: Int { lock.withLock { calls } }
    func isAvailable() async -> Bool { true }
    func probe() async throws -> UsageSnapshot {
        let index = lock.withLock { () -> Int in
            calls += 1
            return calls
        }
        if index == 1 { await gate.pass() }
        return try outcome(index).get()
    }
}

/// An API tier that is never available, so a CLI-mode chain has no fallback —
/// the fixture models a CLI-only install instead of re-probing itself.
private final class UnavailableProbe: UsageProbe, @unchecked Sendable {
    func isAvailable() async -> Bool { false }
    func probe() async throws -> UsageSnapshot {
        throw ProbeError.cliNotFound("unavailable")
    }
}

/// Counts how often the daily-usage scan ran, and returns a non-empty report so
/// an interactive delivery always changes the row.
private final class CountingAnalyzer: DailyUsageAnalyzing, @unchecked Sendable {
    private let gate: SourceGate?
    init(gate: SourceGate? = nil) { self.gate = gate }
    private let lock = NSLock()
    private var calls = 0

    var callCount: Int { lock.withLock { calls } }

    func analyzeToday() async throws -> DailyUsageReport {
        lock.withLock { calls += 1 }
        await gate?.pass()
        let today = DailyUsageStat(date: Date(), totalCost: 1, totalTokens: 10, workingTime: 60, sessionCount: 1)
        return DailyUsageReport(today: today, previous: .empty(for: Date().addingTimeInterval(-86_400)))
    }
}

private actor SourceGate {
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var isOpen = false

    func pass() async {
        guard !isOpen else { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    func waitUntilInFlight() async {
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while waiters.isEmpty && ContinuousClock.now < deadline { await Task.yield() }
        #expect(!waiters.isEmpty)
    }

    func open() {
        isOpen = true
        waiters.forEach { $0.resume() }
        waiters.removeAll()
    }
}

private final class SourceFixture: ClaudeSettingsRepository, MultiAccountSettingsRepository,
                                    @unchecked Sendable {
    private var configs: [ProviderAccountConfig]
    private var activeId: String?

    init(configs: [ProviderAccountConfig], activeId: String? = nil) {
        self.configs = configs
        self.activeId = activeId
    }

    func isEnabled(forProvider id: String) -> Bool { true }
    func isEnabled(forProvider id: String, defaultValue: Bool) -> Bool { true }
    func setEnabled(_ enabled: Bool, forProvider id: String) {}
    func customCardURL(forProvider id: String) -> String? { nil }
    func setCustomCardURL(_ url: String?, forProvider id: String) {}
    func claudeProbeMode() -> ClaudeProbeMode { .cli }
    func setClaudeProbeMode(_ mode: ClaudeProbeMode) {}
    func claudeCliFallbackEnabled() -> Bool { false }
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
