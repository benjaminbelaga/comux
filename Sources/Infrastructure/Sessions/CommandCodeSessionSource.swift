import Foundation
import Domain

/// **Command Code** (`cmd`) session source: read-only and bounded, never launching
/// the tool to detect it.
///
/// Layout it reads:
///   • `~/.commandcode/projects/<encoded-cwd>/<session>.jsonl`, the transcript:
///     the first line is a header `{"type":"session","id":…,"cwd":…,"timestamp":…}`;
///     the following lines are `message` (with `model`, `usage` and `effort` on
///     assistant turns) and `compaction`.
///   • `…/<session>.meta.json`: `title`, sometimes `model`, and for a fork
///     `parentSessionId` + `forkedAt`.
///   • `…/<session>.checkpoints.jsonl`: resume points, ignored here.
///
/// There is no live-process trace per session, neither PID nor lock file. The
/// "open" state is therefore never guessed: fresh activity (< 2 min) is
/// `.working`, the 24 h window is `.recent`, older is `.unknown`, never "closed".
/// An unreadable file is skipped; a missing folder is reported as a failure.
public struct CommandCodeSessionSource: SessionSource {

    public let toolId = "commandcode"

    /// History window kept (aligned with OpenCode).
    public static let historyWindow: TimeInterval = 24 * 60 * 60
    /// A session touched within this delay is working (recent activity).
    public static let workingWindow: TimeInterval = 120

    /// Read bounds: never more than these bytes per file.
    static let headBytes = 64 * 1024
    static let tailBytes = 64 * 1024
    static let metaMaxBytes = 512 * 1024
    static let maxFilesScan = 1024

    private let projectsDirectory: String
    private let trackerDirectory: String
    private let processAlive: @Sendable (Int32) -> Bool

    public init(
        projectsDirectory: String = CommandCodeSessionSource.defaultProjectsDirectory(),
        trackerDirectory: String = CommandCodeSessionSource.defaultTrackerDirectory(),
        processAlive: @escaping @Sendable (Int32) -> Bool = CommandCodeSessionSource.defaultProcessAlive
    ) {
        self.projectsDirectory = projectsDirectory
        self.trackerDirectory = trackerDirectory
        self.processAlive = processAlive
    }

    // MARK: - Defaults

    public static func defaultProjectsDirectory(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        home: String = NSHomeDirectory()
    ) -> String {
        if let override = environment["COMMANDCODE_DIR"].flatMap({ $0.isEmpty ? nil : $0 }) {
            return (override as NSString).appendingPathComponent("projects")
        }
        return (home as NSString).appendingPathComponent(".commandcode/projects")
    }

    /// Same tracker folder as the OpenCode plugin (`tmux-assistant-resurrect`). No
    /// `commandcode-*.json` tracker exists there today. The path stays injectable so
    /// tests never touch live data.
    public static func defaultTrackerDirectory(
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> String {
        let base = environment["TMPDIR"].flatMap { $0.isEmpty ? nil : $0 } ?? NSTemporaryDirectory()
        return (base as NSString).appendingPathComponent("tmux-assistant-resurrect")
    }

    /// `kill(pid, 0)`: alive when the signal passes, or on EPERM.
    public static let defaultProcessAlive: @Sendable (Int32) -> Bool = { pid in
        guard pid > 0 else { return false }
        if kill(pid, 0) == 0 { return true }
        return errno == EPERM
    }

    // MARK: - SessionSource

    public func isDetected() async -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: projectsDirectory, isDirectory: &isDirectory)
            && isDirectory.boolValue
    }

    public func collect(limit: Int, now: Date) async -> SessionSourceReport {
        let fm = FileManager.default
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: projectsDirectory, isDirectory: &isDirectory), isDirectory.boolValue else {
            return SessionSourceReport(
                toolId: toolId,
                observations: [],
                failure: "Command Code sessions folder not found"
            )
        }

        let projectDirectories: [String]
        do {
            projectDirectories = try fm.contentsOfDirectory(atPath: projectsDirectory)
        } catch {
            return SessionSourceReport(
                toolId: toolId,
                observations: [],
                failure: "Command Code sessions folder unreadable (\(error))"
            )
        }

        let liveIDs = liveSessionIDs()
        var bySession: [String: SessionObservation] = [:]
        var scanned = 0

        for project in projectDirectories.sorted() {
            let projectPath = (projectsDirectory as NSString).appendingPathComponent(project)
            var projectIsDirectory: ObjCBool = false
            guard fm.fileExists(atPath: projectPath, isDirectory: &projectIsDirectory),
                  projectIsDirectory.boolValue else { continue }
            guard let files = try? fm.contentsOfDirectory(atPath: projectPath) else { continue }

            for file in files.sorted() where file.hasSuffix(".jsonl") && !file.hasSuffix(".checkpoints.jsonl") {
                guard scanned < Self.maxFilesScan else { break }
                scanned += 1
                let stem = (file as NSString).deletingPathExtension
                guard bySession[stem] == nil else { continue }   // dedup by native id
                let transcript = (projectPath as NSString).appendingPathComponent(file)
                if let observation = observation(
                    sessionId: stem,
                    transcriptPath: transcript,
                    metaPath: (projectPath as NSString).appendingPathComponent("\(stem).meta.json"),
                    isLive: liveIDs.contains(stem),
                    now: now
                ) {
                    bySession[stem] = observation
                }
                // An unreadable file is simply skipped: the batch goes on.
            }
        }

        let observations = bySession.values.sorted { lhs, rhs in
            let lhsRank = Self.rank(lhs.activity)
            let rhsRank = Self.rank(rhs.activity)
            if lhsRank != rhsRank { return lhsRank < rhsRank }
            return (lhs.updatedAt ?? .distantPast) > (rhs.updatedAt ?? .distantPast)
        }
        return SessionSourceReport(
            toolId: toolId,
            observations: Array(observations.prefix(limit)),
            failure: nil
        )
    }

    // MARK: - One session

    private func observation(
        sessionId: String,
        transcriptPath: String,
        metaPath: String,
        isLive: Bool,
        now: Date
    ) -> SessionObservation? {
        let transcriptURL = URL(fileURLWithPath: transcriptPath)
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: transcriptPath) else {
            return nil
        }
        // A transcript without a `type:session` header is not a session: skip it (broken
        // line, truncated file) without killing the batch.
        guard let header = Self.firstSessionHeader(url: transcriptURL) else { return nil }
        let updatedAt = attributes[.modificationDate] as? Date

        // Model: `meta.json` first, else the last `model` seen in a bounded tail window.
        let meta = Self.readJSONObject(url: URL(fileURLWithPath: metaPath), maxBytes: Self.metaMaxBytes)
        let model = (meta?["model"] as? String) ?? Self.lastModel(url: transcriptURL)

        let live = isLive
        let activity: SessionObservation.Activity
        if live {
            activity = .open
        } else if let updatedAt {
            let age = now.timeIntervalSince(updatedAt)
            if age < Self.workingWindow { activity = .working }
            else if age < Self.historyWindow { activity = .recent }
            else { activity = .unknown }
        } else {
            activity = .unknown
        }

        // Sub-session reported by the data: `meta.json` carries `parentSessionId` (and
        // `forkedAt`). Command Code has no separate subagent marker, so the lineage is
        // reported as is.
        let parentId = (meta?["parentSessionId"] as? String)?.trimmingCharacters(in: .whitespaces)
        let isSubagent = parentId?.isEmpty == false

        return SessionObservation(
            id: sessionId,
            toolId: toolId,
            title: (meta?["title"] as? String) ?? header.title,
            directory: header.cwd,
            model: model,
            updatedAt: updatedAt,
            activity: activity,
            isSubagent: isSubagent
        )
    }

    private static func rank(_ activity: SessionObservation.Activity) -> Int {
        switch activity {
        case .open: 0
        case .working: 1
        case .recent: 2
        case .unknown: 3
        }
    }

    // MARK: - Liveness (optional: no tracker exists today)

    private func liveSessionIDs() -> Set<String> {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(atPath: trackerDirectory) else { return [] }
        var ids = Set<String>()
        for name in entries.sorted() where name.hasPrefix("commandcode-") && name.hasSuffix(".json") {
            let url = URL(fileURLWithPath: trackerDirectory).appendingPathComponent(name)
            guard let values = try? url.resourceValues(forKeys: [.fileSizeKey]),
                  (values.fileSize ?? 0) <= Self.metaMaxBytes,
                  let data = try? Data(contentsOf: url),
                  let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
            let sessionId = (root["session_id"] as? String) ?? (root["sessionId"] as? String)
            let pid = Int32((root["pid"] as? Int) ?? 0)
            if let sessionId, !sessionId.isEmpty, processAlive(pid) { ids.insert(sessionId) }
        }
        return ids
    }

    // MARK: - Bounded reads

    private struct Header {
        let cwd: String?
        let title: String?
    }

    /// First `type:session` line found in the head window.
    private static func firstSessionHeader(url: URL) -> Header? {
        guard let data = readWindow(url: url, maxBytes: headBytes, fromEnd: false) else { return nil }
        for object in jsonLines(in: data) where (object["type"] as? String) == "session" {
            return Header(cwd: object["cwd"] as? String, title: object["title"] as? String)
        }
        return nil
    }

    /// Last non-empty `model` in the tail window (the latest assistant turn carries the
    /// observed model).
    private static func lastModel(url: URL) -> String? {
        guard let data = readWindow(url: url, maxBytes: tailBytes, fromEnd: true) else { return nil }
        var model: String?
        for object in jsonLines(in: data) {
            if let value = object["model"] as? String, !value.isEmpty { model = value }
        }
        return model
    }

    private static func readJSONObject(url: URL, maxBytes: Int) -> [String: Any]? {
        guard let data = readWindow(url: url, maxBytes: maxBytes, fromEnd: false),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return object
    }

    private static func jsonLines(in data: Data) -> [[String: Any]] {
        guard let text = String(data: data, encoding: .utf8) else { return [] }
        var objects: [[String: Any]] = []
        for line in text.split(separator: "\n", omittingEmptySubsequences: true) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("{"), let lineData = trimmed.data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: lineData) as? [String: Any] else { continue }
            objects.append(object)
        }
        return objects
    }

    /// Reads at most `maxBytes` from the start or the end of a file (never all of it).
    private static func readWindow(url: URL, maxBytes: Int, fromEnd: Bool) -> Data? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        if fromEnd, size > UInt64(maxBytes) {
            try? handle.seek(toOffset: size - UInt64(maxBytes))
        } else {
            try? handle.seek(toOffset: 0)
        }
        return try? handle.read(upToCount: maxBytes)
    }
}
