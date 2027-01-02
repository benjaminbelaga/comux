import Foundation
import Observation

/// Claude AI provider - a rich domain model.
/// Observable class with its own state (isSyncing, snapshot, error).
/// Supports dual probe modes: CLI (default) and API.
@MainActor
@Observable
public final class ClaudeProvider: AIProvider, MultiAccountProvider {
    // MARK: - Identity (Protocol Requirement)

    public let id: String = "claude"
    public let name: String = "Claude"
    public let cliCommand: String = "claude"

    public var dashboardURL: URL? {
        URL(string: "https://console.anthropic.com/settings/billing")
    }

    public var statusPageURL: URL? {
        URL(string: "https://status.anthropic.com")
    }

    /// Whether the provider is enabled (persisted via settingsRepository)
    public var isEnabled: Bool {
        didSet {
            settingsRepository.setEnabled(isEnabled, forProvider: id)
            // Its accounts may have changed while it was off.
            if isEnabled, !oldValue { reloadAccounts() }
        }
    }

    // MARK: - State (Observable)

    /// Switching the active row cannot strand the previous row's spinner.
    private(set) var outstanding: [String: Int] = [:]
    public var isSyncing: Bool { outstanding[activeAccount.accountId] != nil }

    /// The current usage snapshot (nil if never refreshed or unavailable)
    public private(set) var snapshot: UsageSnapshot?

    /// The last error that occurred during refresh
    public private(set) var lastError: Error?

    /// The current guest pass information (nil if never fetched)
    public private(set) var guestPass: ClaudePass?

    /// Whether the provider is currently fetching passes
    public private(set) var isFetchingPasses: Bool = false

    /// The last error from a guest pass fetch (nil when the last fetch succeeded).
    /// Kept separate from `lastError` so a failed invitation-link fetch never
    /// makes the provider's usage data look unavailable.
    public private(set) var passError: Error?

    // MARK: - Multi-Account State

    /// All configured Claude accounts. Always contains at least the default account.
    public private(set) var accounts: [ProviderAccount] = []

    /// The currently active account (whose snapshot is exposed via `snapshot`).
    public private(set) var activeAccount: ProviderAccount = ProviderAccount(
        accountId: ProviderAccount.defaultAccountId,
        providerId: "claude",
        label: "Default"
    )

    /// Snapshots for all accounts (keyed by account ID).
    public private(set) var accountSnapshots: [String: UsageSnapshot] = [:]

    /// Independent refresh lifecycle for every configured account.
    public private(set) var accountRefreshStates: [String: ProviderAccountRefreshState] = [:]

    /// Probes for each configured account.
    private var accountProbes: [String: AccountProbes] = [:]

    /// One shared probe chain per distinct normalized login source. Several
    /// accounts on the default login run ONE `claude /usage` per refresh, and overlapping refreshes join the in-flight chain.
    private let probeChain = ClaudeProbeChain()

    /// Factories for creating per-account probes.
    private let cliProbeFactory: (String?) -> any UsageProbe
    private let apiProbeFactory: (String?) -> (any UsageProbe)?
    /// Factory for the passive status-line probe (D2, opt-in). Nil disables
    /// the status-line tier entirely — the legacy initializer leaves it nil.
    private let statusLineProbeFactory: ((String?) -> (any UsageProbe)?)?

    /// Per-account probe triple.
    private struct AccountProbes {
        let cli: any UsageProbe
        let api: (any UsageProbe)?
        /// Passive status-line observation (D2, opt-in). Checked last, only
        /// when the adapter is enabled — the probe itself gates on the setting
        /// plus observation freshness, so a disabled adapter is invisible here.
        let statusLine: (any UsageProbe)?

        func active(for mode: ClaudeProbeMode) -> any UsageProbe {
            switch mode {
            case .cli:
                return cli
            case .api:
                return api ?? cli
            }
        }

        /// Ordered fallback tiers for the mode, each returned only when it
        /// reports itself available. Every tier that answers is offered in
        /// turn, so a failing CLI fallback still reaches the passive
        /// status-line tier instead of ending the chain.
        func fallbackTiers(for mode: ClaudeProbeMode, cliFallbackEnabled: Bool) async -> [any UsageProbe] {
            switch mode {
            case .cli:
                var tiers: [any UsageProbe] = []
                if let api, await api.isAvailable() { tiers.append(api) }
                if let statusLine, await statusLine.isAvailable() { tiers.append(statusLine) }
                return tiers
            case .api:
                var tiers: [any UsageProbe] = []
                if cliFallbackEnabled, await cli.isAvailable() { tiers.append(cli) }
                if let statusLine, await statusLine.isAvailable() { tiers.append(statusLine) }
                return tiers
            }
        }
    }

    // MARK: - Probe Mode

    /// The current probe mode (CLI or API)
    public var probeMode: ClaudeProbeMode {
        get {
            // Only use ClaudeSettingsRepository if available
            if let claudeSettings = settingsRepository as? ClaudeSettingsRepository {
                return claudeSettings.claudeProbeMode()
            }
            return .cli
        }
        set {
            if let claudeSettings = settingsRepository as? ClaudeSettingsRepository {
                claudeSettings.setClaudeProbeMode(newValue)
            }
        }
    }

    /// Background poll cadence floor. In API mode, background refreshes are
    /// floored at 15 min to match `ClaudeAPIUsageProbe`'s snapshot-cache TTL:
    /// polling faster only re-serves the cache (or, once expired, risks 429s),
    /// so there's no benefit to a tighter background cadence (issue #204). CLI
    /// mode keeps the user's chosen interval (no floor).
    public var backgroundRefreshFloor: Duration? {
        switch probeMode {
        case .api: return .seconds(900)
        case .cli: return nil
        }
    }

    // MARK: - Internal

    /// The CLI probe for fetching usage data via `claude /usage`
    private let cliProbe: any UsageProbe

    /// The API probe for fetching usage data via HTTP API (optional)
    private let apiProbe: (any UsageProbe)?

    /// The probe used to fetch guest pass data
    private let passProbe: (any ClaudePassProbing)?

    /// The settings repository for persisting provider settings
    private let settingsRepository: any ProviderSettingsRepository

    /// Optional analyzer for daily usage from JSONL session data
    private let dailyUsageAnalyzer: (any DailyUsageAnalyzing)?

    /// The probe source (`claudeConfigDir`, `nil` = the default login) each
    /// account reads, keyed by account id. Two accounts sharing a source read
    /// the SAME login, so an anonymous reading from it proves nothing about
    /// either of them.
    private var accountSources: [String: String?] = [:]

    /// The account each login last named, keyed like the probe chain.
    private var signedIn: [String: String] = [:]

    /// The login sources a full cycle has already followed, so a single
    /// account refresh records the login without moving the selection.
    private var followedSources: Set<String> = []

    /// The reading exposed at provider level for the active account. An account
    /// sharing this Mac's login cannot be read on its own, so the signed-in
    /// account's reading stands in; the account rows keep saying which was read.
    private var activeSnapshot: UsageSnapshot? {
        let activeId = activeAccount.accountId
        if let own = accountSnapshots[activeId] { return own }
        let key = Self.chainKey(for: accountSources[activeId] ?? nil)
        guard let owner = signedIn[key], owner != activeId,
              stillOnSource(owner, sourceKey: key) else { return nil }
        return accountSnapshots[owner]
    }

    /// Returns the probe pair for the active account.
    private var activeProbes: AccountProbes {
        accountProbes[activeAccount.accountId]
            ?? AccountProbes(cli: cliProbe, api: apiProbe, statusLine: statusLineProbeFactory?(nil))
    }

    // MARK: - Initialization

    /// Creates a Claude provider with CLI probe only (legacy initializer)
    /// - Parameters:
    ///   - probe: The CLI probe to use for fetching usage data
    ///   - passProbe: The probe to use for fetching guest pass data (optional)
    ///   - settingsRepository: The repository for persisting settings
    public init(
        probe: any UsageProbe,
        passProbe: (any ClaudePassProbing)? = nil,
        settingsRepository: any ProviderSettingsRepository,
        dailyUsageAnalyzer: (any DailyUsageAnalyzing)? = nil
    ) {
        self.cliProbe = probe
        self.apiProbe = nil
        self.passProbe = passProbe
        self.settingsRepository = settingsRepository
        self.dailyUsageAnalyzer = dailyUsageAnalyzer
        self.cliProbeFactory = { _ in probe }
        self.apiProbeFactory = { _ in nil }
        self.statusLineProbeFactory = nil
        // Load persisted enabled state (defaults to true)
        self.isEnabled = settingsRepository.isEnabled(forProvider: "claude")
        self.accounts = [defaultAccount()]
        self.activeAccount = self.accounts[0]
        self.accountSnapshots = [:]
        self.accountRefreshStates = [ProviderAccount.defaultAccountId: .idle]
        self.accountProbes = [:]
    }

    /// Creates a Claude provider with both CLI and API probes
    /// - Parameters:
    ///   - cliProbe: The CLI probe for fetching usage via `claude /usage`
    ///   - apiProbe: The API probe for fetching usage via HTTP API
    ///   - passProbe: The probe to use for fetching guest pass data (optional)
    ///   - settingsRepository: The repository for persisting settings (must be ClaudeSettingsRepository for mode switching)
    ///   - dailyUsageAnalyzer: Optional daily usage analyzer
    ///   - cliProbeFactory: Optional factory for creating per-account CLI probes. Receives the account's
    ///     `probeConfig["claudeConfigDir"]` if configured, otherwise `nil` for the default account.
    ///   - apiProbeFactory: Optional factory for creating per-account API probes.
    ///   - statusLineProbeFactory: Optional factory for the passive status-line probe (D2,
    ///     opt-in). Receives the account's config dir like the CLI factory; return `nil`
    ///     to disable the tier. Consulted last, after the CLI/API fallback chain —
    ///     never fabricates (the probe throws when no fresh observation exists).
    public init(
        cliProbe: any UsageProbe,
        apiProbe: any UsageProbe,
        passProbe: (any ClaudePassProbing)? = nil,
        settingsRepository: any ClaudeSettingsRepository,
        dailyUsageAnalyzer: (any DailyUsageAnalyzing)? = nil,
        cliProbeFactory: ((String?) -> any UsageProbe)? = nil,
        apiProbeFactory: ((String?) -> (any UsageProbe)?)? = nil,
        statusLineProbeFactory: ((String?) -> (any UsageProbe)?)? = nil
    ) {
        self.cliProbe = cliProbe
        self.apiProbe = apiProbe
        self.passProbe = passProbe
        self.settingsRepository = settingsRepository
        self.dailyUsageAnalyzer = dailyUsageAnalyzer
        self.cliProbeFactory = cliProbeFactory ?? { _ in cliProbe }
        self.apiProbeFactory = apiProbeFactory ?? { _ in apiProbe }
        self.statusLineProbeFactory = statusLineProbeFactory
        // Load persisted enabled state (defaults to true)
        self.isEnabled = settingsRepository.isEnabled(forProvider: "claude")
        // Set up multi-account state if the repository supports it.
        reloadAccounts()
    }

    // MARK: - AIProvider Protocol

    public func isAvailable() async -> Bool {
        let probes = activeProbes
        switch probeMode {
        case .cli:
            if await probes.cli.isAvailable() {
                return true
            }
            if let api = probes.api, await api.isAvailable() {
                return true
            }
            if let statusLine = probes.statusLine, await statusLine.isAvailable() {
                return true
            }
            return false
        case .api:
            if let api = probes.api, await api.isAvailable() {
                return true
            }
            guard cliFallbackEnabled else {
                if let statusLine = probes.statusLine, await statusLine.isAvailable() {
                    return true
                }
                return false
            }
            if await probes.cli.isAvailable() {
                return true
            }
            if let statusLine = probes.statusLine, await statusLine.isAvailable() {
                return true
            }
            return false
        }
    }

    /// Refreshes the usage data and updates the snapshot.
    /// Interactive refresh: delegates to the kind-aware implementation.
    @discardableResult
    public func refresh() async throws -> UsageSnapshot {
        try await refresh(.interactive)
    }

    /// Refreshes the usage data and updates the snapshot.
    /// Uses the active probe based on current probe mode.
    /// Sets isSyncing during refresh and captures any errors.
    ///
    /// The probe and fallback behaviour are identical for both kinds — CLI stays
    /// CLI, the rate-limit short-circuit still holds. The only difference is that
    /// a `.background` refresh skips the daily-usage JSONL scan
    /// (`attachDailyReport`), which the menu-bar label never shows; that scan
    /// runs only when the dropdown is open, which always refreshes interactively
    /// (issue #204).
    @discardableResult
    public func refresh(_ kind: RefreshKind) async throws -> UsageSnapshot {
        let snapshot = try await refreshAccount(activeAccount.accountId, kind: kind)
        return snapshot
    }

    /// A single-row request may discover the owner on a sibling. The caller
    /// only receives a result if it asked for the actual owner.
    private func refreshAccount(_ accountId: String, kind: RefreshKind) async throws -> UsageSnapshot {
        guard accounts.contains(where: { $0.accountId == accountId }) else { throw ProbeError.noData }
        let key = Self.chainKey(for: accountSources[accountId] ?? nil)
        return try await refreshSource(key, requested: accountId, kind: kind)
    }

    private func beginRefresh(_ accountId: String) {
        outstanding[accountId, default: 0] += 1
        accountRefreshStates[accountId] = .refreshing
    }

    private func endRefresh(_ accountId: String) {
        let remaining = (outstanding[accountId] ?? 1) - 1
        outstanding[accountId] = remaining > 0 ? remaining : nil
        if remaining == 0, accountRefreshStates[accountId] == .refreshing {
            accountRefreshStates[accountId] = .idle
        }
    }

    /// Stamps a typed chain failure on ONE account. A throttle is its own
    /// state; it is never dressed as an auth failure for a sibling.
    private func stamp(_ failure: ClaudeProbeFailure, for accountId: String) {
        if accountId == activeAccount.accountId {
            lastError = failure.error ?? ProbeError.executionFailed(failure.localizedDescription)
        }
        accountRefreshStates[accountId] = .failed(message: failure.localizedDescription)
    }

    /// All spellings of the default profile share a flight and a cooldown.
    private static func chainKey(for source: String?) -> String {
        ClaudeReadingAttribution.normalizedSource(source) ?? "default-login"
    }

    private enum ReadingClaim {
        case none
        case one(String)
        case many
    }

    private func claim(for reading: UsageSnapshot, on sourceKey: String) -> ReadingClaim {
        let sameLogin = accounts.filter {
            Self.chainKey(for: accountSources[$0.accountId] ?? nil) == sourceKey
        }
        let seen = ClaudeAccountIdentity(email: reading.accountEmail)
        guard seen.hasIdentity else {
            // An anonymous reading is nobody's unless the login is read by
            // exactly one account; on a shared login `deliver` refuses it.
            return sameLogin.count == 1 ? .one(sameLogin[0].accountId) : .none
        }
        let shared = sameLogin.count > 1
        let matches = sameLogin.filter { account in
            ClaudeReadingAttribution.decide(
                reading: seen,
                expected: ClaudeAccountIdentity(email: account.email),
                sourceIsShared: shared
            ) == .attribute
        }
        switch matches.count {
        case 0: return .none
        case 1: return .one(matches[0].accountId)
        default: return .many
        }
    }

    /// Whether `accountId` is STILL configured on the login the chain just
    /// measured. Both sides can move while a probe is in flight: a removed
    /// account must not be resurrected, and an account moved to another
    /// profile must not be painted with the old login's numbers.
    private func stillOnSource(_ accountId: String, sourceKey: String) -> Bool {
        guard accounts.contains(where: { $0.accountId == accountId }) else { return false }
        return Self.chainKey(for: accountSources[accountId] ?? nil) == sourceKey
    }

    /// Runs the tier chain ONCE for a login source. The result is the reading
    /// every account on that source evaluates, or the failure the source hit.
    ///
    /// - A reading that carries an identity is FINAL: it positively names
    ///   someone, and every tier reads the same login, so no fallback could
    ///   name it differently.
    /// - A reading with NO identity is returned only when the source is not
    ///   shared. On a shared login it may belong to any sibling, so the chain
    ///   offers the next tier; if none names it, the ambiguity itself is the
    ///   result (the refusal), never an anonymous bar on several rows.
    /// - A rate limit is final: the fallback talks to the same backend.
    private func runProbeChain(
        probes: AccountProbes,
        sourceIsShared: Bool
    ) async -> Result<UsageSnapshot, ClaudeProbeFailure> {
        let primary: Result<UsageSnapshot, Error>
        do {
            primary = .success(try await probes.active(for: probeMode).probe())
        } catch {
            primary = .failure(error)
        }
        if case .success(let reading) = primary {
            let named = ClaudeAccountIdentity(email: reading.accountEmail).hasIdentity
            if named || !sourceIsShared { return .success(reading) }
        }
        var primaryFailure: ClaudeProbeFailure?
        if case .failure(let error) = primary {
            let failure = Self.probeFailure(from: error)
            if case .probe(.rateLimited) = failure { return .failure(failure) }
            primaryFailure = failure
        }

        for fallback in await probes.fallbackTiers(
            for: probeMode, cliFallbackEnabled: cliFallbackEnabled
        ) {
            let result: Result<UsageSnapshot, Error>
            do {
                result = .success(try await fallback.probe())
            } catch {
                result = .failure(error)
            }
            switch result {
            case .success(let reading):
                let named = ClaudeAccountIdentity(email: reading.accountEmail).hasIdentity
                if named || !sourceIsShared { return .success(reading) }
            case .failure(let error):
                let failure = Self.probeFailure(from: error)
                if case .probe(.rateLimited) = failure { return .failure(failure) }
                if primaryFailure == nil { primaryFailure = failure }
            }
        }

        if case .success = primary {
            // Every tier answered anonymously on a shared login.
            return .failure(.refusal(.ambiguousSource))
        }
        return .failure(primaryFailure ?? .refusal(.ambiguousSource))
    }

    private static func probeFailure(from error: Error) -> ClaudeProbeFailure {
        if let refusal = error as? ClaudeIdentityRefusal { return .refusal(refusal.reason) }
        if let probe = error as? ProbeError { return .probe(probe) }
        return .other(error.localizedDescription)
    }

    /// Display the quota immediately. A shared probe can have both background
    /// and interactive callers. Only the interactive ones need the JSONL scan.
    private func deliver(_ reading: UsageSnapshot, for accountId: String,
                         sourceKey: String, kind: RefreshKind) async throws -> UsageSnapshot {
        guard stillOnSource(accountId, sourceKey: sourceKey) else { throw ProbeError.noData }
        let carried = reading.carryingDailyReport(of: accountSnapshots[accountId])
        if carried != accountSnapshots[accountId] || accountRefreshStates[accountId] != .ready {
            publish(carried, for: accountId)
        }
        guard kind != .background, dailyUsageAnalyzer != nil else { return carried }
        let scan = ScanKey(source: sourceKey, account: accountId,
                           email: ClaudeAccountIdentity(email: reading.accountEmail).normalizedEmail)
        let reported = await enrich(carried, key: scan)
        // The slow scan cannot resurrect a removed account, replace a newer
        // quota, or publish under a profile that changed while it was running.
        guard stillOnSource(accountId, sourceKey: sourceKey),
              case .one(let owner) = claim(for: reading, on: sourceKey), owner == accountId,
              let current = accountSnapshots[accountId] else { throw ProbeError.noData }
        // A background tick can replace the meters while this scan runs.
        // Merge only the report into the same profile, without completing
        // a newer refresh, clearing its error or rolling back its timestamp.
        guard let report = reported.dailyUsageReport,
              current.dailyUsageReport == carried.dailyUsageReport,
              ClaudeAccountIdentity(email: current.accountEmail).normalizedEmail ==
                ClaudeAccountIdentity(email: reading.accountEmail).normalizedEmail else { return current }
        let enriched = current.withDailyUsageReport(report)
        if enriched != current {
            accountSnapshots[accountId] = enriched
            snapshot = activeSnapshot
        }
        return enriched
    }

    /// Stores a reading for `accountId`. The active-account check happens at
    /// publish time, never before the probe's await: a late answer from A
    /// after a switch to B must not appear under B. A removed account is not
    /// resurrected by its in-flight probe.
    private func publish(_ reading: UsageSnapshot, for accountId: String) {
        guard accounts.contains(where: { $0.accountId == accountId }) else { return }
        accountSnapshots[accountId] = reading
        accountRefreshStates[accountId] = .ready
        if accountId == activeAccount.accountId {
            lastError = nil
        }
        snapshot = activeSnapshot
    }

    /// The account's state after a REFUSED measure.
    ///
    /// A CONTRADICTION means the numbers on screen belong to an account this row
    /// no longer measures, so the previous reading is dropped — the active
    /// account included, through its provider-level `snapshot`.
    ///
    /// An ANONYMOUS reading (`ambiguousSource`) proves nothing about the account:
    /// no tier could name it, so the last ATTRIBUTED reading is KEPT and only
    /// the state changes. Clearing it blanked the bars on every refresh in API
    /// probe mode — that probe always reports no mailbox, so its reading is
    /// anonymous by construction, and the clear happened BEFORE the fallback
    /// tiers could name it. The account keeps its previous bars; `refreshAccount`
    /// still records the refusal as its failure.
    private func refuse(_ refusal: ClaudeReadingAttribution.Refusal, for accountId: String) {
        accountRefreshStates[accountId] = .failed(message: refusal.message)
        if accountId == activeAccount.accountId {
            lastError = ClaudeIdentityRefusal(reason: refusal)
        }
        guard refusal.isContradiction else { return }
        accountSnapshots[accountId] = nil
        snapshot = activeSnapshot
    }

    /// The shared rule's decision for one reading against one configured
    /// account. `sourceIsShared` counts the OTHER configured accounts probing
    /// the same source: a reading without identity can then be nobody's.
    private func attribution(
        of reading: UsageSnapshot,
        for accountId: String
    ) -> ClaudeReadingAttribution.Decision {
        guard let account = accounts.first(where: { $0.accountId == accountId }) else {
            return .refuse(.unconfiguredAccount)
        }
        let source = accountSources[accountId] ?? nil
        // Compared as LOGINS, not as stored strings: `nil`, the home directory
        // and `<home>/.claude` all probe the same default login.
        let shared = accounts.contains { other in
            other.accountId != accountId
                && ClaudeReadingAttribution.sourcesShareALogin(accountSources[other.accountId] ?? nil, source)
        }
        return ClaudeReadingAttribution.decide(
            reading: ClaudeAccountIdentity(email: reading.accountEmail),
            expected: ClaudeAccountIdentity(email: account.email),
            sourceIsShared: shared
        )
    }

    // MARK: - MultiAccountProvider Protocol

    @discardableResult
    public func switchAccount(to accountId: String) -> Bool {
        guard accounts.contains(where: { $0.accountId == accountId }) else {
            return false
        }
        activeAccount = accounts.first { $0.accountId == accountId } ?? activeAccount
        if let multiSettings = settingsRepository as? MultiAccountSettingsRepository {
            multiSettings.setActiveAccountId(accountId, forProvider: id)
        }
        // Surface the cached snapshot for the new active account if available.
        snapshot = activeSnapshot
        return true
    }

    @discardableResult
    public func refreshAccount(_ accountId: String) async throws -> UsageSnapshot {
        try await refreshAccount(accountId, kind: .interactive)
    }

    /// Group before launching work so even a synchronous answer runs only
    /// once per login. Independent profiles can still refresh in parallel.
    public func refreshAllAccounts(_ kind: RefreshKind) async {
        let keys = Set(accounts.map { Self.chainKey(for: accountSources[$0.accountId] ?? nil) })
        await withTaskGroup(of: Void.self) { group in
            for key in keys {
                group.addTask {
                    _ = try? await self.refreshSource(key, requested: nil, kind: kind)
                }
            }
        }
    }

    private func refreshSource(_ key: String, requested: String?, kind: RefreshKind) async throws -> UsageSnapshot {
        let members = accounts.compactMap { account -> String? in
            Self.chainKey(for: accountSources[account.accountId] ?? nil) == key ? account.accountId : nil
        }
        guard let first = members.first else { throw ProbeError.noData }
        let targets = requested.map { [$0] } ?? members
        let probes = accountProbes[requested ?? first] ?? activeProbes
        for id in targets { beginRefresh(id) }
        defer { for id in targets { endRefresh(id) } }
        try Task.checkCancellation()
        let outcome = await probeChain.measure(source: key) {
            await self.runProbeChain(probes: probes, sourceIsShared: members.count > 1)
        }
        try Task.checkCancellation()
        let present = targets.filter { stillOnSource($0, sourceKey: key) }
        guard !present.isEmpty else { throw ProbeError.noData }
        switch outcome {
        case .failure(.refusal(let reason)):
            for id in present { refuse(reason, for: id) }
            throw ClaudeIdentityRefusal(reason: reason)
        case .failure(let failure):
            for id in present { stamp(failure, for: id) }
            throw failure.error ?? ProbeError.executionFailed(failure.localizedDescription)
        case .success(let reading):
            // Decide every refusal before awaiting the owner's daily report.
            // No sibling ever passes through publication, even temporarily.
            let owner: String?
            switch claim(for: reading, on: key) {
            case .one(let id): owner = members.contains(id) ? id : nil
            case .none, .many: owner = nil
            }
            var rejection = ClaudeReadingAttribution.Refusal.ambiguousSource
            for id in present where id != owner {
                let reason: ClaudeReadingAttribution.Refusal
                switch attribution(of: reading, for: id) {
                case .refuse(let refusal): reason = refusal
                case .attribute: reason = .ambiguousSource
                }
                refuse(reason, for: id)
                if id == requested { rejection = reason }
            }
            guard let owner else {
                signedIn[key] = nil
                followedSources.remove(key)
                snapshot = activeSnapshot
                throw ClaudeIdentityRefusal(reason: rejection)
            }
            follow(owner, on: key, movingSelection: requested == nil)
            let result = try await deliver(reading, for: owner, sourceKey: key, kind: kind)
            if let requested, requested != owner { throw ClaudeIdentityRefusal(reason: rejection) }
            return result
        }
    }

    /// Only the signed-in account of a login can be read, so a selection on that
    /// login follows it on a full cycle: on the first reading and when the login
    /// changes. An account picked in between stays picked; the provider-level
    /// reading falls back to the signed-in account on the same login.
    private func follow(_ owner: String, on sourceKey: String, movingSelection: Bool) {
        let previous = signedIn.updateValue(owner, forKey: sourceKey)
        let loginChanged = previous != nil && previous != owner
        if movingSelection {
            if (loginChanged || !followedSources.contains(sourceKey)),
               owner != activeAccount.accountId,
               stillOnSource(activeAccount.accountId, sourceKey: sourceKey) {
                switchAccount(to: owner)
                lastError = nil
            }
            followedSources.insert(sourceKey)
        } else if loginChanged {
            followedSources.remove(sourceKey)
        }
        snapshot = activeSnapshot
    }

    @discardableResult
    public func addAccount(_ config: ProviderAccountConfig) -> Bool {
        guard !config.accountId.isEmpty,
              !config.label.isEmpty,
              let multiSettings = settingsRepository as? MultiAccountSettingsRepository else {
            return false
        }
        multiSettings.addAccount(config, forProvider: id)
        reloadAccounts()
        return true
    }

    /// Reloads account definitions from the settings repository and rebuilds
    /// per-account probes. Call this after adding/removing accounts.
    public func reloadAccounts() {
        guard let multiSettings = settingsRepository as? MultiAccountSettingsRepository else {
            // Repository doesn't support multi-account: keep the default single account.
            accounts = [defaultAccount()]
            activeAccount = accounts[0]
            accountProbes[ProviderAccount.defaultAccountId] = AccountProbes(
                cli: cliProbe, api: apiProbe, statusLine: statusLineProbeFactory?(nil)
            )
            accountRefreshStates = [ProviderAccount.defaultAccountId: accountRefreshStates[ProviderAccount.defaultAccountId] ?? .idle]
            applySources(configDirs: [ProviderAccount.defaultAccountId: nil])
            return
        }

        let configs = multiSettings.accounts(forProvider: id)
        if configs.isEmpty {
            accounts = [defaultAccount()]
            activeAccount = accounts[0]
            accountProbes = [ProviderAccount.defaultAccountId: AccountProbes(
                cli: cliProbe, api: apiProbe, statusLine: statusLineProbeFactory?(nil)
            )]
            accountRefreshStates = [ProviderAccount.defaultAccountId: accountRefreshStates[ProviderAccount.defaultAccountId] ?? .idle]
            applySources(configDirs: [ProviderAccount.defaultAccountId: nil])
            return
        }

        accounts = configs.map { $0.toProviderAccount(providerId: id) }
        accountProbes = [:]
        for config in configs {
            let configDir = config.probeConfig["claudeConfigDir"]
            accountProbes[config.accountId] = AccountProbes(
                cli: cliProbeFactory(configDir),
                api: apiProbeFactory(configDir),
                statusLine: statusLineProbeFactory?(configDir)
            )
        }

        let configuredIds = Set(configs.map(\.accountId))
        accountRefreshStates = accountRefreshStates
            .filter { configuredIds.contains($0.key) }
        for accountId in configuredIds where accountRefreshStates[accountId] == nil {
            accountRefreshStates[accountId] = .idle
        }

        let persistedActiveId = multiSettings.activeAccountId(forProvider: id)
        if let persistedActiveId,
           accounts.contains(where: { $0.accountId == persistedActiveId }) {
            activeAccount = accounts.first { $0.accountId == persistedActiveId } ?? accounts[0]
        } else {
            activeAccount = accounts[0]
            multiSettings.setActiveAccountId(activeAccount.accountId, forProvider: id)
        }

        applySources(configDirs: Dictionary(
            configs.map { ($0.accountId, $0.probeConfig["claudeConfigDir"]) },
            uniquingKeysWith: { first, _ in first }
        ))
    }

    /// Records the login each account reads, and drops the reading of any
    /// account that moved to another login or can no longer claim it.
    private func applySources(configDirs: [String: String?]) {
        let previous = accountSources
        accountSources = configDirs
        for (id, reading) in accountSnapshots {
            let key = Self.chainKey(for: configDirs[id] ?? nil)
            guard Self.chainKey(for: previous[id] ?? nil) == key,
                  case .one(let owner) = claim(for: reading, on: key), owner == id else {
                accountSnapshots[id] = nil
                if accountRefreshStates[id] == .ready { accountRefreshStates[id] = .idle }
                continue
            }
        }
        // Ensure the active account's snapshot is surfaced at the provider level.
        snapshot = activeSnapshot
    }

    private func defaultAccount() -> ProviderAccount {
        ProviderAccount(
            accountId: ProviderAccount.defaultAccountId,
            providerId: id,
            label: "Default"
        )
    }

    /// A daily report is per identity, independent of the quota capture.
    /// Two interactive ticks on the same profile share a pending scan.
    private struct ScanKey: Hashable {
        let source: String
        let account: String
        let email: String?
    }

    @ObservationIgnored private var scans: [ScanKey: Task<UsageSnapshot, Never>] = [:]

    private func enrich(_ reading: UsageSnapshot, key: ScanKey) async -> UsageSnapshot {
        if let current = scans[key] { return await current.value }
        let task = Task { await attachDailyReport(to: reading) }
        scans[key] = task
        defer { scans[key] = nil }
        return await task.value
    }

    /// Attaches daily usage report to snapshot if analyzer is available.
    private func attachDailyReport(to snapshot: UsageSnapshot) async -> UsageSnapshot {
        guard let analyzer = dailyUsageAnalyzer,
              let report = try? await analyzer.analyzeToday(),
              !report.today.isEmpty || !report.previous.isEmpty else {
            return snapshot
        }
        return snapshot.withDailyUsageReport(report)
    }

    private var cliFallbackEnabled: Bool {
        (settingsRepository as? ClaudeSettingsRepository)?
            .claudeCliFallbackEnabled() ?? true
    }

    // MARK: - Guest Pass

    /// Fetches the current guest pass information.
    /// Sets isFetchingPasses during fetch and captures any errors.
    @discardableResult
    public func fetchPasses() async throws -> ClaudePass {
        guard let passProbe else {
            throw PassError.probeNotConfigured
        }

        isFetchingPasses = true
        defer { isFetchingPasses = false }

        do {
            let pass = try await passProbe.probe()
            guestPass = pass
            passError = nil
            return pass
        } catch {
            passError = error
            throw error
        }
    }

    /// Dismisses the last guest pass error.
    public func clearPassError() {
        passError = nil
    }

    /// Whether the guest passes feature is available.
    /// Requires both a configured probe and a Max account — Anthropic issues
    /// invitation links to Max subscribers only, and an unknown tier is not
    /// evidence of one (issue #243).
    public var supportsGuestPasses: Bool {
        passProbe != nil && snapshot?.accountTier?.supportsGuestPasses == true
    }

    /// Whether API mode is available (API probe was provided)
    public var supportsApiMode: Bool {
        apiProbe != nil
    }
}

// MARK: - Pass Error

public enum PassError: Error, LocalizedError {
    case probeNotConfigured

    public var errorDescription: String? {
        switch self {
        case .probeNotConfigured:
            return "Guest pass probe is not configured"
        }
    }
}
