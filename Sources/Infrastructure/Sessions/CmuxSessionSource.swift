import Foundation
import Domain

/// **cmux** session source (a workspace and terminal app). Read-only access to its
/// session state file, never launching the app or talking to its socket.
///
/// cmux persists its live state in
/// `~/Library/Application Support/cmux/session-com.cmuxterm.app.json`, shaped as
/// `windows[] → tabManager.workspaces[] → panels[]`:
///   • each workspace has `workspaceId`, `currentDirectory`, `customTitle` and
///     `processTitle` (the focused pane's process title, e.g.
///     "⌘ Command Code · acme · deepseek-v4-flash-(latest)");
///   • each panel (pane) has `id`, `stableSurfaceId`, `type`
///     (`terminal`/`browser`/`filepreview`), `title`, `directory` and
///     `terminal.workingDirectory`.
///
/// A **terminal** pane present in that state is an open session
/// (`activity: .open`), with its folder and title. The file's freshness is the
/// proof of life: cmux writes no PID to disk and its control socket is password
/// protected. A state too old to prove life is never shown as open: it stays
/// `.unknown`.
///
/// Nothing is invented: `browser`/`filepreview` panes are dropped, and a missing
/// file is reported as a failure, never as a false zero.
public struct CmuxSessionSource: SessionSource {

    public let toolId = "cmux"

    /// cmux is shown only on a Mac where it has written its session state.
    public static func isInstalled(snapshotPath: String = CmuxSessionSource.defaultSnapshotPath()) -> Bool {
        FileManager.default.fileExists(atPath: snapshotPath)
    }

    /// Past this delay the session state no longer proves a pane is open: it becomes
    /// `.unknown` again (never "closed"). cmux rewrites the file on every change; the
    /// window is deliberately wide.
    public static let livenessWindow: TimeInterval = 30 * 60

    /// A `Running` status entry proves an agent is working in the workspace: cmux's
    /// agent integration writes `Running` at the start of a turn and `Idle` at the
    /// end. Past this window a `Running` never cleared (crash) no longer counts as
    /// working; the session stays open.
    public static let workingWindow: TimeInterval = 60 * 60

    /// The state file stays small (a few hundred KB); the read is bounded anyway.
    static let maxSnapshotBytes = 8 * 1024 * 1024

    private let snapshotPath: String
    private let livenessWindow: TimeInterval

    public init(
        snapshotPath: String = CmuxSessionSource.defaultSnapshotPath(),
        livenessWindow: TimeInterval = CmuxSessionSource.livenessWindow
    ) {
        self.snapshotPath = snapshotPath
        self.livenessWindow = livenessWindow
    }

    // MARK: - Defaults

    /// `~/Library/Application Support/cmux/session-<bundle-id>.json`, the app's
    /// bundle id being `com.cmuxterm.app`.
    public static func defaultSnapshotPath(
        home: String = NSHomeDirectory(),
        bundleId: String = "com.cmuxterm.app"
    ) -> String {
        let support = (home as NSString).appendingPathComponent("Library/Application Support/cmux")
        return (support as NSString).appendingPathComponent("session-\(bundleId).json")
    }

    // MARK: - SessionSource

    public func isDetected() async -> Bool {
        FileManager.default.fileExists(atPath: snapshotPath)
    }

    public func collect(limit: Int, now: Date) async -> SessionSourceReport {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: snapshotPath) else {
            return SessionSourceReport(
                toolId: toolId,
                observations: [],
                failure: "cmux session state not found"
            )
        }
        let modifiedAt = attributes[.modificationDate] as? Date
        let url = URL(fileURLWithPath: snapshotPath)
        guard let values = try? url.resourceValues(forKeys: [.fileSizeKey]),
              (values.fileSize ?? 0) <= Self.maxSnapshotBytes,
              let data = try? Data(contentsOf: url),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return SessionSourceReport(
                toolId: toolId,
                observations: [],
                failure: "cmux session state unreadable (\(snapshotPath))"
            )
        }

        let isLive = modifiedAt.map { now.timeIntervalSince($0) < livenessWindow } ?? false
        let observations = Self.panes(in: root, updatedAt: modifiedAt, isLive: isLive, now: now)
        return SessionSourceReport(
            toolId: toolId,
            observations: Array(observations.prefix(limit)),
            failure: nil
        )
    }

    // MARK: - Parsing

    private static func panes(in root: [String: Any], updatedAt: Date?, isLive: Bool, now: Date) -> [SessionObservation] {
        var byPane: [String: SessionObservation] = [:]
        var order: [String] = []
        guard let windows = root["windows"] as? [[String: Any]] else { return [] }
        for window in windows {
            guard let tabManager = window["tabManager"] as? [String: Any],
                  let workspaces = tabManager["workspaces"] as? [[String: Any]] else { continue }
            for workspace in workspaces {
                let workspaceDirectory = workspace["currentDirectory"] as? String
                let processTitle = workspace["processTitle"] as? String
                // A fresh `Running` means an agent works in this workspace; it wins over the
                // plain "open" of its terminal panes.
                let isWorking = isLive && isWorkspaceWorking(workspace, now: now)
                guard let panels = workspace["panels"] as? [[String: Any]] else { continue }
                for panel in panels {
                    guard (panel["type"] as? String) == "terminal" else { continue }
                    let identifier = (panel["stableSurfaceId"] as? String) ?? (panel["id"] as? String)
                    guard let identifier, !identifier.isEmpty, byPane[identifier] == nil else { continue }
                    let terminal = panel["terminal"] as? [String: Any]
                    let title = panel["title"] as? String
                    byPane[identifier] = SessionObservation(
                        id: identifier,
                        toolId: "cmux",
                        title: title,
                        directory: (panel["directory"] as? String)
                            ?? (terminal?["workingDirectory"] as? String)
                            ?? workspaceDirectory,
                        // Best effort: the model only exists in the focused pane's title ("… · <model>").
                        model: modelToken(from: title) ?? modelToken(from: processTitle),
                        updatedAt: updatedAt,
                        // A pane present in the live state is open; working if an agent runs in it
                        // (fresh `Running` status); a state too old to prove it stays `.unknown`.
                        activity: !isLive ? .unknown : (isWorking ? .working : .open),
                        isSubagent: false
                    )
                    order.append(identifier)
                }
            }
        }
        return order.compactMap { byPane[$0] }
    }

    /// A workspace is working when one of its status entries is `Running` and fresh.
    /// Entries without a usable timestamp are ignored: without proof of freshness,
    /// never a false "working".
    private static func isWorkspaceWorking(_ workspace: [String: Any], now: Date) -> Bool {
        guard let entries = workspace["statusEntries"] as? [[String: Any]] else { return false }
        return entries.contains { entry in
            guard (entry["value"] as? String) == "Running",
                  let timestamp = (entry["timestamp"] as? NSNumber)?.doubleValue else { return false }
            return now.timeIntervalSince1970 - timestamp < workingWindow
        }
    }

    /// Extracts the last "· <model>" segment of a pane or process title, never guessing
    /// when there is no separator.
    private static func modelToken(from title: String?) -> String? {
        guard let title, title.contains("·") else { return nil }
        guard let last = title.split(separator: "·").last?.trimmingCharacters(in: .whitespaces),
              !last.isEmpty else { return nil }
        // A model identifier carries a digit or a dash ("v4", "gpt-4"): a plain word is
        // never taken for a model.
        let looksLikeModel = last.contains("-") || last.contains(where: \.isNumber)
        return looksLikeModel ? last : nil
    }
}
