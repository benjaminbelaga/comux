import Foundation

/// A session observed in an AI tool. It is an **observation**, never a guess:
/// every field comes from a named source (transcript, local database, liveness
/// file) and may stay unknown.
public struct SessionObservation: Sendable, Equatable, Identifiable {
    /// What the source knows about the session state, strongest first.
    public enum Activity: String, Sendable, Equatable {
        /// A live process declared it (liveness file and verified PID).
        case open
        /// Very recent activity without an identifiable process (updated < 2 min ago).
        case working
        /// Session used within the retained window, with no activity in progress.
        case recent
        /// Activity too old to prove anything (never "closed").
        case unknown
    }

    public let id: String
    public let toolId: String
    public let title: String?
    public let directory: String?
    public let model: String?
    public let updatedAt: Date?
    public let activity: Activity
    public let isSubagent: Bool

    public var identifier: String { "\(toolId):\(id)" }

    public init(
        id: String,
        toolId: String,
        title: String? = nil,
        directory: String? = nil,
        model: String? = nil,
        updatedAt: Date? = nil,
        activity: Activity,
        isSubagent: Bool = false
    ) {
        self.id = id
        self.toolId = toolId
        self.title = title
        self.directory = directory
        self.model = model
        self.updatedAt = updatedAt
        self.activity = activity
        self.isSubagent = isSubagent
    }
}

/// Health of a collection: a failing source must say so, never return an empty
/// list that would read as "no session".
public struct SessionSourceReport: Sendable, Equatable {
    public let toolId: String
    public let observations: [SessionObservation]
    /// nil when the collection succeeded.
    public let failure: String?

    public init(toolId: String, observations: [SessionObservation], failure: String? = nil) {
        self.toolId = toolId
        self.observations = observations
        self.failure = failure
    }
}

/// Contract of a session source. Each tool (Claude Code, Codex, Kimi, Qwen,
/// OpenCode, Command Code) implements it from what it really exposes
/// (transcripts, local database, process files) and declares what it does not know
/// (`activity: .unknown`) instead of guessing.
public protocol SessionSource: Sendable {
    /// Tool id, aligned with `ProviderCatalog` (e.g. "opencode-go").
    var toolId: String { get }
    /// Whether the tool is present or configured on this machine. Used for detection:
    /// a tool that is only installed stays a suggestion.
    func isDetected() async -> Bool
    /// Bounded collection, most recent first. Never throws: a failure is reported in
    /// `SessionSourceReport.failure`.
    func collect(limit: Int, now: Date) async -> SessionSourceReport
}

public extension SessionCounts {
    /// Counts by state, over observations already deduplicated by the source.
    /// Subagents are counted apart and never as sessions.
    static func from(_ observations: [SessionObservation]) -> SessionCounts {
        SessionCounts(
            open: observations.filter { $0.activity == .open && !$0.isSubagent }.count,
            working: observations.filter { $0.activity == .working && !$0.isSubagent }.count,
            recent: observations.filter { $0.activity == .recent && !$0.isSubagent }.count,
            subagents: observations.filter(\.isSubagent).count
        )
    }
}

/// Counter of one window, kept separate so that "open" (live process), "working"
/// (recent activity) and "used in the window" (history) are never confused.
public struct SessionCounts: Sendable, Equatable {
    public let open: Int
    public let working: Int
    public let recent: Int
    public let subagents: Int

    public init(open: Int, working: Int, recent: Int, subagents: Int) {
        self.open = open
        self.working = working
        self.recent = recent
        self.subagents = subagents
    }
}
