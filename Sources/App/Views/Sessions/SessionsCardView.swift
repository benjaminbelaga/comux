import SwiftUI
import Domain
import Infrastructure

/// Sessions card: 24h session counts per harness, the REAL
/// tmux session count, and the Claude lifecycle timeline (forks, compactions)
/// (tmux is the source of truth).
struct SessionsCardView: View {
    let tracker: HarUsageTracker
    let sessionMonitor: SessionMonitor

    @Environment(\.appTheme) private var theme
    @State private var tmuxCount: Int?
    @State private var isExpanded = false
    @State private var settings = AppSettings.shared
    @State private var sessionsActivity = SessionsActivityModel()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "point.3.connected.trianglepath.dotted")
                    .font(theme.font(size: 11))
                    .foregroundStyle(theme.textSecondary)
                Text("Sessions")
                    .font(theme.font(size: 12, weight: .semibold))
                    .foregroundStyle(theme.textSecondary)
                Spacer()
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) { isExpanded.toggle() }
                } label: {
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(theme.font(size: 10, weight: .semibold))
                        .foregroundStyle(theme.textTertiary)
                }
                .buttonStyle(.plain)
                .help(isExpanded ? "Collapse activity" : "Show activity details")
            }

            // The big number per harness is the 24h transcript count; only
            // Identity glyphs: ◆ (Claude), ◎ (Codex), K (Kimi), Q (Qwen) and
            // `tmux` for the terminal sessions counter.
            HStack(spacing: 0) {
                ForEach(transcriptCells, id: \.id) { cell in
                    harnessCell(cell.name, glyph: cell.glyph, providerId: cell.id,
                                live: nil, day: cell.count)
                }
                if let tmuxCount, tmuxCount > 0 {
                    harnessCell("tmux", glyph: "tmux", providerId: nil,
                                live: nil, day: tmuxCount, windowLabel: "sessions")
                }
                if CmuxSessionSource.isInstalled() {
                    harnessCell("cmux", glyph: "cmux", providerId: nil,
                                live: nil, day: cmuxPaneCount, windowLabel: "panes")
                }
            }
            .task {
                // The tmux truth (default socket + configured extras),
                // cached 30 s — distinct from transcript counts.
                tmuxCount = await TmuxSessionCounter.count(
                    socketNames: settings.tmuxSocketNames
                )
                // Starts the cmux collection even when collapsed: its top cell reads the same
                // model as the detailed section.
                await sessionsActivity.refresh()
            }
            .help("Count per tool = sessions that wrote a transcript in the last 24h (one .jsonl file per session/folder). tmux = live tmux sessions · cmux = cmux terminal panes present.")

            // OpenCode: sessions actually open (liveness file and verified PID) and local
            // history, including the observed backend. Nothing is inferred: a session
            // without a process stays "recent", never "closed".
            if showsOpenCodeSessions {
                Divider().overlay(theme.glassBorder)
                openCodeSection
                    .task { await activityRefreshLoop() }
            }

            // Command Code and cmux: same states, cadence and honesty as the OpenCode
            // section. A missing source says so and never counts as zero.
            if showsCommandCodeSessions {
                Divider().overlay(theme.glassBorder)
                activitySection(
                    toolId: "commandcode",
                    label: "Command Code",
                    icon: "chevron.left.forwardslash.chevron.right",
                    help: "Open = live tracker (none today) · working = transcript touched < 2 min · over 24 h = local history. Activity too old stays “unknown”, never “closed”."
                )
                .task { await activityRefreshLoop() }
            }

            if showsCmuxSessions {
                Divider().overlay(theme.glassBorder)
                activitySection(
                    toolId: "cmux",
                    label: "cmux",
                    icon: "rectangle.split.3x1",
                    help: "Terminal panes present in the cmux session state. Working = an agent is running in it (fresh Running status < 1h). Open = the state is still fresh; a state too old to prove life stays “unknown”, never “closed”."
                )
                .task { await activityRefreshLoop() }
            }

            if isExpanded, !sessionMonitor.recentNotableEvents.isEmpty {
                Divider().overlay(theme.glassBorder)
                ForEach(Array(sessionMonitor.recentNotableEvents.prefix(6).enumerated()), id: \.offset) { _, event in
                    timelineRow(event)
                }
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(theme.glassBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(theme.glassBorder, lineWidth: 1)
        )
    }

    // MARK: - Cells

    /// Claude first, then the tools that were used in the last 24 hours.
    private var transcriptCells: [(id: String, name: String, glyph: String, count: Int?)] {
        let counts = tracker.counts24h
        let cells: [(id: String, name: String, glyph: String, count: Int?)] = [
            ("claude", "Claude", "◆", counts?.claude),
            ("codex", "Codex", "◎", counts?.codex),
            ("kimi", "Kimi", "K", counts?.kimi),
            ("qwen", "Qwen", "Q", counts?.qwen),
        ]
        return cells.filter { $0.id == "claude" || ($0.count ?? 0) > 0 }
    }

    private func harnessCell(
        _ name: String,
        glyph: String,
        providerId: String?,
        live: Int?,
        day: Int?,
        windowLabel: String = "24h"
    ) -> some View {
        // Render the harness identity as a single Text line (e.g. "◆" or
        // "K" or the literal "tmux") so the cell matches the same alphabet
        // tmux uses in IDENTITY_GLYPH (BMP Plane 0, no Nerd Font PUA per
        // anthropics/claude-code#49270).
        VStack(spacing: 3) {
            Text(glyph)
                .font(theme.font(size: 14, weight: .semibold))
                .foregroundStyle(day.map { _ in theme.textPrimary } ?? theme.textTertiary)
            Text(name)
                .font(theme.font(size: 9))
                .foregroundStyle(theme.textTertiary)
            Text(windowLabel)
                .font(theme.font(size: 8))
                .foregroundStyle(theme.textTertiary.opacity(0.6))
            Text(day.map(String.init) ?? "—")
                .font(theme.font(size: 13, weight: .bold))
                .foregroundStyle(theme.textPrimary)
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - OpenCode (real sessions)

    /// A section the user chose to show always appears. Otherwise it appears only
    /// when its tool exists on this Mac, so nobody reads errors about a tool they
    /// do not use.
    private func showsSection(moduleId: String, toolId: String) -> Bool {
        switch settings.moduleVisibility(id: moduleId, fallback: .automatic) {
        case .hidden: false
        case .visible: true
        case .automatic: sessionsActivity.detectedToolIds.contains(toolId)
        }
    }

    private var showsOpenCodeSessions: Bool {
        showsSection(moduleId: "opencode-go", toolId: "opencode-go")
    }

    private var showsCommandCodeSessions: Bool {
        showsSection(moduleId: "commandcode", toolId: "commandcode")
    }

    private var showsCmuxSessions: Bool {
        CmuxSessionSource.isInstalled() && showsSection(moduleId: "cmux", toolId: "cmux")
    }

    /// cmux terminal panes present (open or working), read by the session source; the
    /// top cell and the section share this number. nil when the source failed: the
    /// cell then shows "—", never a false zero.
    private var cmuxPaneCount: Int? {
        SessionsCounterPresentation.count(sessionsActivity, toolId: "cmux")
    }

    /// Shared cadence of the activity sources: 30 s, never blocking.
    private func activityRefreshLoop() async {
        await sessionsActivity.refresh()
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(30))
            await sessionsActivity.refresh()
        }
    }

    /// Compact section per activity source (Command Code, cmux): same states (open,
    /// working, recent) and same honesty rule as the OpenCode section. The failure
    /// line stays visible, never a false zero.
    @ViewBuilder
    private func activitySection(toolId: String, label: String, icon: String, help: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(theme.font(size: 10))
                    .foregroundStyle(theme.textSecondary)
                Text(label)
                    .font(theme.font(size: 11, weight: .semibold))
                    .foregroundStyle(theme.textSecondary)
                Spacer(minLength: 0)
                Text(activitySummary(toolId: toolId))
                    .font(theme.font(size: 9, weight: .medium))
                    .foregroundStyle(theme.textTertiary)
                    .monospacedDigit()
                    .help(help)
            }

            if let failure = sessionsActivity.failure(for: toolId) {
                Text(failure)
                    .font(theme.font(size: 8, weight: .medium))
                    .foregroundStyle(theme.statusColor(for: .warning))
                    .lineLimit(2)
            }

            if isExpanded {
                ForEach(
                    Array(sessionsActivity.observations(for: toolId).prefix(6)),
                    id: \.identifier
                ) { observation in
                    openCodeRow(observation)
                }
            }
        }
    }

    private func activitySummary(toolId: String) -> String {
        SessionsCounterPresentation.headline(sessionsActivity, toolId: toolId)
    }

    private var openCodeSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "curlybraces")
                    .font(theme.font(size: 10))
                    .foregroundStyle(theme.textSecondary)
                Text("OpenCode")
                    .font(theme.font(size: 11, weight: .semibold))
                    .foregroundStyle(theme.textSecondary)
                Spacer(minLength: 0)
                Text(openCodeSummary)
                    .font(theme.font(size: 9, weight: .medium))
                    .foregroundStyle(theme.textTertiary)
                    .monospacedDigit()
                    .help("Working = tracker or transcript rewritten < 2 min (wins over “open”) · open = live process verified at rest · over 24 h = local history. Sub-agents are counted separately.")
            }

            if let failure = sessionsActivity.failure(for: "opencode-go") {
                Text(failure)
                    .font(theme.font(size: 8, weight: .medium))
                    .foregroundStyle(theme.statusColor(for: .warning))
                    .lineLimit(2)
            }

            if isExpanded {
                ForEach(
                    Array(sessionsActivity.observations(for: "opencode-go").prefix(6)),
                    id: \.identifier
                ) { observation in
                    openCodeRow(observation)
                }
            }
        }
    }

    private var openCodeSummary: String {
        SessionsCounterPresentation.headline(sessionsActivity, toolId: "opencode-go")
    }

    private func openCodeRow(_ observation: SessionObservation) -> some View {
        HStack(spacing: 5) {
            Image(systemName: Self.activitySymbol(observation.activity))
                .font(theme.font(size: 8))
                .foregroundStyle(theme.textTertiary)
            Text(observation.title ?? observation.directory ?? observation.id)
                .font(theme.font(size: 9, weight: .medium))
                .foregroundStyle(theme.textSecondary)
                .lineLimit(1)
                .truncationMode(.middle)
            if let model = observation.model {
                Text(model)
                    .font(theme.font(size: 8))
                    .foregroundStyle(theme.textTertiary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            if let updatedAt = observation.updatedAt {
                Text(updatedAt, style: .relative)
                    .font(theme.font(size: 8))
                    .foregroundStyle(theme.textTertiary)
            }
        }
    }

    private static func activitySymbol(_ activity: SessionObservation.Activity) -> String {
        switch activity {
        case .open: "circle.fill"
        case .working: "circle.dotted"
        case .recent: "clock"
        case .unknown: "questionmark.circle"
        }
    }

    // MARK: - Timeline

    @ViewBuilder
    private func timelineRow(_ event: SessionEvent) -> some View {
        let presentation: (label: String, icon: String) = switch event.eventName {
        case .preCompact:
            ("Compaction…", "arrow.down.circle")
        case .postCompact:
            ("Compaction complete", "checkmark.circle")
        case .sessionStart where event.source == "fork":
            ("Session forked", "arrow.triangle.branch")
        default:
            (event.eventName.rawValue, "circle")
        }
        HStack(spacing: 6) {
            Image(systemName: presentation.icon)
                .font(theme.font(size: 9))
                .foregroundStyle(theme.textTertiary)
            Text(presentation.label)
                .font(theme.font(size: 10, weight: .medium))
                .foregroundStyle(theme.textSecondary)
            Spacer()
            Text(event.receivedAt, style: .relative)
                .font(theme.font(size: 9))
                .foregroundStyle(theme.textTertiary)
        }
    }
}

/// Honest rendering of the session counters. The model already distinguishes a
/// source that FAILED to read from one that read fine and returned nothing
/// (`SessionsActivityModel.failure(for:)`); the headline honours that: a failed
/// (or not-yet-collected) source reads "—", never a fabricated all-zero. A source
/// that read fine keeps its real count, including a legitimate 0.
@MainActor
enum SessionsCounterPresentation {

    /// A reading is trustworthy once the source has reported AND did not fail.
    static func isTrustworthy(_ model: SessionsActivityModel, toolId: String) -> Bool {
        model.reports[toolId] != nil && model.failure(for: toolId) == nil
    }

    /// The big count cell ("panes"/"sessions"/"24h"): nil → rendered "—" when
    /// there is no trustworthy reading.
    static func count(_ model: SessionsActivityModel, toolId: String) -> Int? {
        guard isTrustworthy(model, toolId: toolId) else { return nil }
        return model.observations(for: toolId).count
    }

    /// The "N open · N working · N over 24 h" headline: "—" when there is no
    /// trustworthy reading, never an all-zero line for a source that failed.
    static func headline(_ model: SessionsActivityModel, toolId: String) -> String {
        guard isTrustworthy(model, toolId: toolId) else { return "—" }
        let counts = model.counts(for: toolId)
        var parts = [
            "\(counts.open) open",
            "\(counts.working) working",
            "\(counts.recent) over 24 h",
        ]
        if counts.subagents > 0 { parts.append("+\(counts.subagents) sub-agents") }
        return parts.joined(separator: " · ")
    }
}
