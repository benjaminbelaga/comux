import Foundation

/// What a provider can really do in Comux. Read by the UI (Features settings, `+`
/// catalogue) and by composition: a module is offered only on the dimensions it
/// supports.
public enum ProviderCapability: String, Sendable, Equatable, Hashable, CaseIterable {
    /// Produces quota or usage readings (bars, alerts).
    case quota
    /// Several isolated accounts (profiles, aliases or keys) followed separately.
    case accounts
    /// Profiles detectable on disk (automatic discovery).
    case discovery
    /// Observable sessions or activity (transcripts, local database).
    case sessions
    /// Usage history (transcript scan, daily reports).
    case history
    /// Theoretical spend estimate (price table times usage).
    case costEstimate
    /// Assisted reconnection (verified re-login).
    case reconnect
    /// Accounts enrolled by API key (live probe, then Keychain). The only source of
    /// truth for the add-by-key screens: no hard-coded id list.
    case apiKeyAccounts
}

/// What proves a tool is installed: a command on the PATH, a file or folder
/// (relative to the home directory unless absolute), or an environment variable.
public struct ProviderDetection: Sendable, Equatable, Hashable {
    public let executables: [String]
    public let paths: [String]
    public let environment: [String]

    public init(executables: [String] = [], paths: [String] = [], environment: [String] = []) {
        self.executables = executables
        self.paths = paths
        self.environment = environment
    }
}

/// Static description of a provider known to Comux. Composition instantiates AT
/// MOST one runtime provider per `id` from these fields (see
/// `ProviderComposition`). No I/O, no Infrastructure dependency: pure Domain.
public struct ProviderDescriptor: Sendable, Equatable, Hashable {
    public enum Category: String, Sendable, Equatable, CaseIterable {
        /// Adds an authenticated user account (Claude, Codex, ...).
        case account
        /// API, key or local connection that can be turned on and off.
        case integration
    }

    public let id: String
    public let name: String
    public let cliCommand: String
    public let dashboardURL: URL?
    public let statusPageURL: URL?
    public let category: Category
    /// Glyphe SF Symbol (4.x) de secours — le rendu officiel reste `ProviderIconView`.
    public let symbolName: String
    /// Dimensions actually supported (see `ProviderCapability`).
    public let capabilities: Set<ProviderCapability>
    /// What shows that the tool is on this Mac (first launch follows it).
    public let detection: ProviderDetection

    public init(
        id: String,
        name: String,
        cliCommand: String,
        dashboardURL: URL? = nil,
        statusPageURL: URL? = nil,
        category: Category,
        symbolName: String,
        capabilities: Set<ProviderCapability>,
        detection: ProviderDetection = ProviderDetection()
    ) {
        self.id = id
        self.name = name
        self.cliCommand = cliCommand
        self.dashboardURL = dashboardURL
        self.statusPageURL = statusPageURL
        self.category = category
        self.symbolName = symbolName
        self.capabilities = capabilities
        self.detection = detection
    }
}

/// Canonical catalogue of the providers known at release. It is constant until an
/// add or delete goes through the enrolment service.
///
/// One place declares existence, category, capabilities and detection.
/// Composition (`ProviderComposition`) and the UI (settings, `+` catalogue) derive
/// from it: adding a provider means adding a descriptor and its constructor.
public enum ProviderCatalog {

    // MARK: - Comptes

    public static let claude = ProviderDescriptor(
        id: "claude",
        name: "Claude",
        cliCommand: "claude",
        dashboardURL: URL(string: "https://console.anthropic.com/settings/billing"),
        statusPageURL: URL(string: "https://status.anthropic.com"),
        category: .account,
        symbolName: "sparkles",
        capabilities: [.quota, .accounts, .discovery, .sessions, .history, .costEstimate, .reconnect],
        detection: ProviderDetection(executables: ["claude"], paths: [".claude.json", ".claude/.credentials.json"])
    )

    public static let codex = ProviderDescriptor(
        id: "codex",
        name: "Codex",
        cliCommand: "codex",
        dashboardURL: URL(string: "https://platform.openai.com/usage"),
        statusPageURL: URL(string: "https://status.openai.com"),
        category: .account,
        symbolName: "chevron.left.forwardslash.chevron.right",
        capabilities: [.quota, .accounts, .discovery, .sessions, .costEstimate, .reconnect],
        detection: ProviderDetection(executables: ["codex"], paths: [".codex/auth.json"])
    )

    public static let qwenPlan = ProviderDescriptor(
        id: "qwen",
        name: "Alibaba Token Plan",
        cliCommand: "qwen",
        dashboardURL: URL(string: "https://modelstudio.console.alibabacloud.com/ap-southeast-1/subscription/token-plan/personal"),
        category: .account,
        symbolName: "globe",
        capabilities: [.quota, .sessions, .costEstimate],
        detection: ProviderDetection(executables: ["bl"])
    )

    // MARK: - Connexions

    public static let gemini = ProviderDescriptor(
        id: "gemini",
        name: "Gemini",
        cliCommand: "gemini",
        dashboardURL: URL(string: "https://aistudio.google.com/apikey"),
        category: .integration,
        symbolName: "star",
        capabilities: [.quota],
        detection: ProviderDetection(executables: ["gemini"], paths: [".gemini/oauth_creds.json"])
    )

    public static let antigravity = ProviderDescriptor(
        id: "antigravity",
        name: "Antigravity",
        cliCommand: "antigravity",
        category: .integration,
        symbolName: "atom",
        capabilities: [.quota],
        detection: ProviderDetection(executables: ["agy", "antigravity"], paths: ["/Applications/Antigravity.app"])
    )

    public static let copilot = ProviderDescriptor(
        id: "copilot",
        name: "Copilot",
        cliCommand: "gh",
        dashboardURL: URL(string: "https://github.com/settings/copilot"),
        category: .integration,
        symbolName: "airplane",
        capabilities: [.quota],
        detection: ProviderDetection(executables: ["copilot"], paths: [".config/github-copilot"])
    )

    /// The OpenCode Go row reads the CLI key through the official
    /// `/zen/go/v1/usage` API, falling back to the local database.
    public static let openCodeGo = ProviderDescriptor(
        id: "opencode-go",
        name: "OpenCode Go",
        cliCommand: "opencode",
        dashboardURL: URL(string: "https://opencode.ai/workspace"),
        category: .integration,
        symbolName: "curlybraces",
        capabilities: [.quota, .accounts, .apiKeyAccounts, .sessions],
        detection: ProviderDetection(executables: ["opencode"], paths: [".local/share/opencode/auth.json"], environment: ["OPENCODE_API_KEY"])
    )

    public static let commandCode = ProviderDescriptor(
        id: "commandcode",
        name: "Command Code",
        cliCommand: "cmd",
        dashboardURL: URL(string: "https://commandcode.ai"),
        category: .integration,
        symbolName: "command",
        capabilities: [.quota, .accounts, .apiKeyAccounts, .sessions],
        detection: ProviderDetection(executables: ["commandcode"], paths: [".commandcode/auth.json"], environment: ["COMMAND_CODE_API_KEY", "COMMANDCODE_API_KEY"])
    )

    /// Ollama Cloud: one API key per subscription, usage read from
    /// `GET ollama.com/api/usage` (consumed fractions per window).
    public static let ollama = ProviderDescriptor(
        id: "ollama",
        name: "Ollama Cloud",
        cliCommand: "ollama",
        dashboardURL: URL(string: "https://ollama.com/settings"),
        category: .integration,
        symbolName: "cloud.circle",
        capabilities: [.quota, .accounts, .apiKeyAccounts],
        detection: ProviderDetection(environment: ["OLLAMA_API_KEY"])
    )

        /// Kimi Code plan, read over HTTPS with the `kimi-auth` token.
    public static let kimi = ProviderDescriptor(
        id: "kimi",
        name: "Kimi",
        cliCommand: "kimi",
        dashboardURL: URL(string: "https://www.kimi.com/code/console"),
        category: .integration,
        symbolName: "moon",
        capabilities: [.quota],
        detection: ProviderDetection(environment: ["KIMI_AUTH_TOKEN"])
    )

    /// Z.ai GLM Coding Plan, read with the key Claude Code is configured with.
    public static let zai = ProviderDescriptor(
        id: "zai",
        name: "Z.ai",
        cliCommand: "claude",
        dashboardURL: URL(string: "https://z.ai/subscribe"),
        category: .integration,
        symbolName: "z.square",
        capabilities: [.quota]
    )

    public static let ampcode = ProviderDescriptor(
        id: "ampcode",
        name: "Amp Code",
        cliCommand: "amp",
        category: .integration,
        symbolName: "bolt.circle",
        capabilities: [.quota],
        detection: ProviderDetection(executables: ["amp"])
    )

    public static let kiro = ProviderDescriptor(
        id: "kiro",
        name: "Kiro",
        cliCommand: "kiro",
        category: .integration,
        symbolName: "circle.hexagongrid",
        capabilities: [.quota],
        detection: ProviderDetection(executables: ["kiro-cli"])
    )

    public static let cursor = ProviderDescriptor(
        id: "cursor",
        name: "Cursor",
        cliCommand: "cursor",
        category: .integration,
        symbolName: "cursorarrow",
        capabilities: [.quota],
        detection: ProviderDetection(paths: ["/Applications/Cursor.app", "Library/Application Support/Cursor/User/globalStorage/state.vscdb"])
    )

    public static let deepseek = ProviderDescriptor(
        id: "deepseek",
        name: "DeepSeek",
        cliCommand: "deepseek",
        category: .integration,
        symbolName: "water.waves",
        capabilities: [.quota],
        detection: ProviderDetection(environment: ["DEEPSEEK_API_KEY"])
    )

    public static let vercelGateway = ProviderDescriptor(
        id: "vercel-gateway",
        name: "Vercel AI Gateway",
        cliCommand: "vercel",
        category: .integration,
        symbolName: "triangle",
        capabilities: [.quota],
        detection: ProviderDetection(environment: ["AI_GATEWAY_API_KEY"])
    )

    public static let mistral = ProviderDescriptor(
        id: "mistral",
        name: "Mistral",
        cliCommand: "vibe",
        category: .integration,
        symbolName: "wind",
        capabilities: [.quota, .history],
        detection: ProviderDetection(executables: ["vibe"], paths: [".vibe"])
    )

    public static let omp = ProviderDescriptor(
        id: "omp",
        name: "Oh My Pi",
        cliCommand: "omp",
        category: .integration,
        symbolName: "function",
        capabilities: [.quota],
        detection: ProviderDetection(executables: ["omp"])
    )

    public static let grok = ProviderDescriptor(
        id: "grok",
        name: "Grok",
        cliCommand: "grok",
        category: .integration,
        symbolName: "xmark.circle",
        capabilities: [.quota],
        detection: ProviderDetection(executables: ["grok"], paths: [".grok/auth.json"])
    )

    /// Full catalogue in menu display order: accounts, then connections.
    /// Invariant: EVERY id here must have a composition decision, see
    /// `ProviderCompositionTests.catalogIsExhaustivelyMapped`. Adding a descriptor
    /// without a mapping fails that test; a provider must never disappear silently.
    public static let all: [ProviderDescriptor] = [
        claude, codex, qwenPlan,
        gemini, antigravity, copilot, openCodeGo, commandCode, ollama,
        kimi, zai,
        ampcode, kiro, cursor,
        deepseek, vercelGateway, mistral, omp, grok,
    ]

    /// All known ids, in catalogue order.
    public static var allIDs: [String] { all.map(\.id) }

    /// O(1) lookup. Returns `nil` when the id is not a known provider; composition
    /// must guard against an unknown provider coming from settings.json.
    public static func descriptor(forId id: String) -> ProviderDescriptor? {
        all.first { $0.id == id }
    }

    /// Providers whose accounts are enrolled by API key, in catalogue order.
    public static var apiKeyAccountIDs: [String] {
        all.filter { $0.capabilities.contains(.apiKeyAccounts) }.map(\.id)
    }

    /// Providers where the user can add an account (profile or key).
    public static var addableAccountIDs: [String] {
        all.filter { $0.capabilities.contains(.accounts) }.map(\.id)
    }
}
