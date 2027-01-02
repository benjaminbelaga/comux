import Foundation
import Domain
import Infrastructure

/// **ProviderComposition**: the only place where providers are instantiated and
/// assembled, from the canonical catalogue (`ProviderCatalog`). There is no
/// parallel list.
///
/// The composition builds instances; per-provider state (settings, snapshot,
/// accounts) belongs to the store and the monitor. Adding a provider means a
/// catalogue descriptor plus a native constructor when needed, otherwise
/// `knownCatalogIDs` and the `catalogIsExhaustivelyMapped` test fail.
///
/// Marked `@MainActor` because every provider type it builds
/// (`ClaudeProvider`, `GeminiProvider`, etc.) is `@MainActor`-isolated.
@MainActor
public struct ProviderComposition {

    private let settingsRepository: JSONSettingsRepository

    /// The settings file live-reload watchers observe. Nil under test, where a
    /// per-provider `DispatchSource` on rapidly created/destroyed fixtures adds
    /// no value and destabilises the shared App test host.
    private var watchedSettingsURL: URL? {
        ComuxRuntime.isTesting ? nil : settingsRepository.settingsFileURL
    }

    public init(settingsRepository: JSONSettingsRepository) {
        self.settingsRepository = settingsRepository
    }

    /// Assembles the followed providers. Fully synchronous and side-effect-free:
    /// configuration + catalogue gives providers.
    ///
    /// An optional descriptor is instantiated only when it is followed
    /// (`providers.<id>.isEnabled`), so no probe is paid at launch for an unused
    /// module. Other descriptors are always instantiated: turning follow off stops
    /// collection without removing the row or its last reading.
    public func compose() -> [any AIProvider] {
        ProviderCatalog.all.compactMap { instantiateIfFollowed(descriptor: $0) }
    }

    /// Builds ONE provider on demand, without the follow gate. Used for immediate
    /// activation from the `+` catalogue: composition already ran at launch, so the
    /// module must be instantiated and added to the monitor without a restart.
    public func makeProvider(id: String) -> (any AIProvider)? {
        guard let descriptor = ProviderCatalog.descriptor(forId: id) else {
            AppLog.providers.error(
                "makeProvider: unknown catalogue id “\(id)” — provider NOT instantiated"
            )
            return nil
        }
        return instantiate(descriptor)
    }

    /// The exact set of catalog ids this composition knows how to instantiate.
    /// C4 invariant (critique 2026-09-16): `ProviderCatalog.all` ids MUST equal
    /// this set — tested by `catalogIsExhaustivelyMapped`, and every id must
    /// instantiate once when followed (`everyCatalogIdInstantiatesWhenFollowed`).
    /// A catalog entry with no mapping fails CI instead of silently vanishing.
    public static let knownCatalogIDs: Set<String> = [
        "claude", "codex", "qwen",
        "gemini", "antigravity", "copilot", "opencode-go", "commandcode", "ollama",
        "kimi", "zai",
        "ampcode", "kiro", "cursor",
        "deepseek", "vercel-gateway", "mistral", "omp", "grok",
    ]

    // MARK: - Suivi (gate)

    private func instantiateIfFollowed(descriptor: ProviderDescriptor) -> (any AIProvider)? {
        // Honour `providers.<id>.isEnabled == false` for ANY provider, not only
        // optional connectors. This is what makes "Remove from Comux" stick: the
        // removal path persists the flag, and the next composition must skip the row
        // instead of resurrecting it. Default is `true`, so nothing changes until a
        // provider is explicitly disabled.
        if !isEnabled(id: descriptor.id) {
            AppLog.providers.debug(
                "Skipping provider \(descriptor.id) — isEnabled is false"
            )
            return nil
        }
        return instantiate(descriptor)
    }

    private func isEnabled(id: String) -> Bool {
        settingsRepository.isEnabled(forProvider: id, defaultValue: true)
    }

    // MARK: - Instantiation

    /// Constructors. The switch is keyed by catalog id and
    /// the `default` branch is LOUD: an unmapped descriptor is a programming
    /// error caught by `catalogIsExhaustivelyMapped` in CI, never a silent drop.
    private func instantiate(_ descriptor: ProviderDescriptor) -> (any AIProvider)? {
        switch descriptor.id {
        case "claude":
            return ClaudeProvider(
                cliProbe: ClaudeUsageProbe(),
                apiProbe: ClaudeAPIUsageProbe(),
                passProbe: ClaudePassProbe(),
                settingsRepository: settingsRepository,
                dailyUsageAnalyzer: ClaudeDailyUsageAnalyzer(),
                cliProbeFactory: { configDir in ClaudeUsageProbe(configDirectory: ClaudeProfileLocation.customDirectory(configDir)) },
                apiProbeFactory: { configDir in
                    if let configDir = ClaudeProfileLocation.customDirectory(configDir) {
                        ClaudeAPIUsageProbe(configDirectory: configDir)
                    } else {
                        ClaudeAPIUsageProbe()
                    }
                },
                statusLineProbeFactory: { [settingsRepository] configDir in
                    ClaudeStatusLineProbe(
                        configDir: (configDir as NSString?)?.expandingTildeInPath
                            ?? (NSHomeDirectory() as NSString).appendingPathComponent(".claude"),
                        settingsProvider: { [settingsRepository] in
                            settingsRepository.isClaudeStatusLineAdapterEnabled()
                        }
                    )
                }
            )
        case "codex":
            if settingsRepository.accounts(forProvider: "codex").isEmpty {
                return CodexProvider(probe: CodexUsageProbe(), settingsRepository: settingsRepository)
            }
            return AccountUsageProvider(id: descriptor.id, name: descriptor.name,
                cliCommand: descriptor.cliCommand, dashboardURL: descriptor.dashboardURL,
                settings: settingsRepository, settingsFileURL: watchedSettingsURL,
                makeProbe: { config in
                    CodexUsageProbe(client: DefaultCodexRPCClient(codexHome: config.probeConfig["codexHome"]))
                })
        case "qwen":
            return AccountUsageProvider(id: descriptor.id, name: descriptor.name,
                cliCommand: "bl", dashboardURL: descriptor.dashboardURL, settings: settingsRepository,
                defaultConfig: .init(accountId: "default", label: "Token Plan"),
                settingsFileURL: watchedSettingsURL, makeProbe: { config in
                    QwenPlanUsageProbe(profile: config.probeConfig["bailianProfile"] ?? "default",
                        site: config.probeConfig["consoleSite"] ?? "international",
                        region: config.probeConfig["consoleRegion"] ?? "ap-southeast-1")
                })
        case "gemini":
            return GeminiProvider(probe: GeminiUsageProbe(), settingsRepository: settingsRepository)
        case "antigravity":
            return AntigravityProvider(probe: AntigravityUsageProbe(), settingsRepository: settingsRepository)
        case "copilot":
            return CopilotProvider(
                billingProbe: CopilotUsageProbe(settingsRepository: settingsRepository),
                internalProbe: CopilotInternalAPIProbe(settingsRepository: settingsRepository),
                settingsRepository: settingsRepository
            )
        case "kimi":
            let reader = KimiCookieTokenProvider(pasted: { [settingsRepository] in
                settingsRepository.getKimiAuth()
            })
            return KimiProvider(probe: KimiUsageProbe(tokenProvider: reader),
                                settingsRepository: settingsRepository)
        case "zai":
            return ZaiProvider(probe: ZaiUsageProbe(settingsRepository: settingsRepository),
                               settingsRepository: settingsRepository)
        case "ampcode":
            return AmpCodeProvider(probe: AmpCodeUsageProbe(), settingsRepository: settingsRepository)
        case "kiro":
            return KiroProvider(probe: KiroUsageProbe(), settingsRepository: settingsRepository)
        case "cursor":
            return CursorProvider(probe: CursorUsageProbe(), settingsRepository: settingsRepository)
        case "deepseek":
            return DeepSeekProvider(
                probe: DeepSeekUsageProbe(settingsRepository: settingsRepository),
                settingsRepository: settingsRepository
            )
        case "vercel-gateway":
            return VercelProvider(
                probe: VercelUsageProbe(settingsRepository: settingsRepository),
                settingsRepository: settingsRepository
            )
        case "mistral":
            return MistralProvider(probe: MistralUsageProbe(), settingsRepository: settingsRepository)
        case "opencode-go", "commandcode", "ollama":
            return AccountUsageProvider(
                id: descriptor.id, name: descriptor.name, cliCommand: descriptor.cliCommand,
                dashboardURL: descriptor.dashboardURL, settings: settingsRepository,
                settingsFileURL: watchedSettingsURL,
                makeProbe: { config in APIAccountCredentials.probe(providerId: descriptor.id, config: config) }
            )
        case "omp":
            return OmpProvider(probe: OmpUsageProbe(), settingsRepository: settingsRepository)
        case "grok":
            return GrokProvider(probe: GrokUsageProbe(), settingsRepository: settingsRepository)
        default:
            assertionFailure(
                "Catalog id \(descriptor.id) has no native composition mapping — add it or remove the descriptor"
            )
            AppLog.providers.error(
                "Catalog id \(descriptor.id) has no native composition mapping — provider NOT instantiated"
            )
            return nil
        }
    }
}
