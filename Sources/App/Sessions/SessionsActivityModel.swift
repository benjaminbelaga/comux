import Foundation
import Observation
import Domain
import Infrastructure

/// Gathers the session sources (Claude/Codex/Kimi/Qwen transcripts, OpenCode
/// local database, Command Code transcripts, cmux workspace state) into per-tool
/// observations with each source's collection state. A failing source stays
/// visible, never a false zero.
@MainActor
@Observable
public final class SessionsActivityModel {

    /// Latest report per tool (observations and failure, if any).
    public private(set) var reports: [String: SessionSourceReport] = [:]
    /// Time of the last collection, used to show its age.
    public private(set) var collectedAt: Date?
    public private(set) var isCollecting = false
    /// Tools whose session source exists on this Mac.
    public private(set) var detectedToolIds: Set<String> = []

    private let sources: [any SessionSource]

    public init(sources: [any SessionSource] = [
        OpenCodeSessionSource(),
        CommandCodeSessionSource(),
        CmuxSessionSource(),
    ]) {
        self.sources = sources
    }

    /// Bounded, parallel collection of every source. Never blocks the display: each
    /// source has its own budget.
    public func refresh(limit: Int = 60, now: Date = Date()) async {
        guard !isCollecting else { return }
        isCollecting = true
        defer { isCollecting = false }

        let sources = self.sources
        var detected: Set<String> = []
        for source in sources where await source.isDetected() { detected.insert(source.toolId) }
        detectedToolIds = detected
        let reports = await withTaskGroup(of: SessionSourceReport.self) { group in
            for source in sources {
                group.addTask { await source.collect(limit: limit, now: now) }
            }
            var collected: [SessionSourceReport] = []
            for await report in group { collected.append(report) }
            return collected
        }
        self.reports = Dictionary(uniqueKeysWithValues: reports.map { ($0.toolId, $0) })
        self.collectedAt = now
    }

    public func observations(for toolId: String) -> [SessionObservation] {
        reports[toolId]?.observations ?? []
    }

    public func counts(for toolId: String) -> SessionCounts {
        SessionCounts.from(observations(for: toolId))
    }

    public func failure(for toolId: String) -> String? {
        reports[toolId]?.failure
    }
}
