import Foundation

/// What the user wants to SEE of a module: automatic (as soon as it has data),
/// always shown, or hidden. A presentation decision, independent of FOLLOW
/// (collection): hiding does not stop collection.
public enum ModuleVisibility: String, Sendable, Equatable, CaseIterable, Codable {
    case automatic
    case visible
    case hidden

    public var displayLabel: String {
        switch self {
        case .automatic: "Auto"
        case .visible: "Show"
        case .hidden: "Hide"
        }
    }
}

/// Top-level modules exposed by the Comux settings.
public enum FeatureModule: String, Sendable, CaseIterable, Identifiable {
    /// Quota bars and state of the followed providers.
    case providers
    /// Sessions and activity of the AI tools.
    case sessions
    /// Usage and cost estimate.
    case usageCosts
    /// Local AI services and MCP servers.
    case localRuntime
    /// tmux, hooks and external notifications.
    case integrations

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .providers: "Quotas"
        case .sessions: "Sessions"
        case .usageCosts: "Usage & costs"
        case .localRuntime: "Local AI services"
        case .integrations: "Integrations"
        }
    }

    public var subtitle: String {
        switch self {
        case .providers:
            "Quota bars for tracked tools. Visible as soon as an account is configured."
        case .sessions:
            "Sessions of the last 24 h per tool, tmux and cmux. Hidden by default."
        case .usageCosts:
            "Usage summary and cost estimate. Collapsed while no cost source exists."
        case .localRuntime:
            "Configured local engines and MCP servers. Advanced detail, hidden by default."
        case .integrations:
            "tmux, hooks and external notifications. Optional."
        }
    }

    /// Default presentation when the user chose nothing.
    public var defaultVisibility: ModuleVisibility {
        switch self {
        case .providers, .usageCosts: .automatic
        case .sessions, .localRuntime, .integrations: .hidden
        }
    }
}

/// Presentation decision: pure, testable, no I/O.
public struct ModulePresentationResolver: Sendable {

    public init() {}

    /// Effective value: the stored choice wins, else the module default.
    public func effectiveVisibility(
        stored: ModuleVisibility?,
        default fallback: ModuleVisibility
    ) -> ModuleVisibility {
        stored ?? fallback
    }

    /// `hasEvidence` means the module really has something to show (a configured
    /// account, a detected tool, a cost source). In automatic mode a followed but
    /// empty module stays hidden: detection decides, never an assumption.
    public func isVisible(
        declared: ModuleVisibility,
        isFollowed: Bool,
        hasEvidence: Bool
    ) -> Bool {
        switch declared {
        case .visible: return true
        case .hidden: return false
        case .automatic: return isFollowed && hasEvidence
        }
    }
}

/// Read and write of the presentation settings. Implemented by the JSON store
/// (`display.<module>.visibility`), never duplicated elsewhere.
public protocol ModuleVisibilitySettingsRepository: Sendable {
    func moduleVisibility(forModule id: String, default fallback: ModuleVisibility) -> ModuleVisibility
    func setModuleVisibility(_ visibility: ModuleVisibility, forModule id: String)
}
