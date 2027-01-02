import Testing
import Foundation
@testable import Infrastructure
@testable import Domain

/// Pins `CommandCodeSessionSource`: activity classification (never "closed"),
/// dedup by native id, lineage (`parentSessionId`) reported, a broken line skipped
/// without killing the batch, and a missing folder reported. Synthetic fixtures in
/// a temporary folder: no live data is touched.
@Suite("Command Code session source")
struct CommandCodeSessionSourceTests {

    // MARK: - Fixtures

    private func makeTempDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("commandcode-source-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Writes a minimal transcript: a `type:session` header (cwd) and one assistant
    /// turn carrying the observed model.
    @discardableResult
    private func writeTranscript(
        in directory: URL,
        id: String,
        cwd: String = "/Users/test/repo",
        model: String? = "deepseek/deepseek-v4-flash"
    ) throws -> URL {
        var lines = [
            #"{"type":"session","version":3,"id":"\#(id)","timestamp":"2026-09-20T12:00:00.000Z","cwd":"\#(cwd)"}"#,
        ]
        if let model {
            lines.append(#"{"type":"message","id":"m1","parentId":null,"message":{"role":"assistant"},"model":"\#(model)"}"#)
        }
        let url = directory.appendingPathComponent("\(id).jsonl")
        try (lines.joined(separator: "\n") + "\n").write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    private func writeMeta(
        in directory: URL,
        id: String,
        title: String? = nil,
        model: String? = nil,
        parentId: String? = nil
    ) throws {
        var object: [String: Any] = [:]
        if let title { object["title"] = title }
        if let model { object["model"] = model }
        if let parentId {
            object["parentSessionId"] = parentId
            object["forkedAt"] = "2026-09-20T12:00:00.000Z"
        }
        let data = try JSONSerialization.data(withJSONObject: object)
        try data.write(to: directory.appendingPathComponent("\(id).meta.json"))
    }

    private func setModification(_ date: Date, of url: URL) throws {
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
    }

    private func projectDirectory(in root: URL, named name: String = "users-test") throws -> URL {
        let url = root.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    // MARK: - Tests

    @Test("Fresh activity is working, an hour old is recent, older is unknown")
    func activityClassification() async throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let project = try projectDirectory(in: root)
        let now = Date()

        let fresh = try writeTranscript(in: project, id: "ses_fresh", cwd: "/Users/test/fresh")
        try writeMeta(in: project, id: "ses_fresh", title: "En cours", parentId: nil)
        try setModification(now.addingTimeInterval(-30), of: fresh)

        let older = try writeTranscript(in: project, id: "ses_old", cwd: "/Users/test/old")
        try setModification(now.addingTimeInterval(-3_600), of: older)

        let stale = try writeTranscript(in: project, id: "ses_stale", cwd: "/Users/test/stale")
        try setModification(now.addingTimeInterval(-3 * 24 * 3_600), of: stale)

        let source = CommandCodeSessionSource(
            projectsDirectory: root.path,
            trackerDirectory: root.appendingPathComponent("no-trackers").path,
            processAlive: { _ in false }
        )
        let report = await source.collect(limit: 50, now: now)

        #expect(report.failure == nil)
        #expect(report.observations.count == 3)
        #expect(report.observations.first { $0.id == "ses_fresh" }?.activity == .working)
        #expect(report.observations.first { $0.id == "ses_old" }?.activity == .recent)
        // Too old to prove anything: never "closed".
        #expect(report.observations.first { $0.id == "ses_stale" }?.activity == .unknown)
        let freshObservation = try #require(report.observations.first { $0.id == "ses_fresh" })
        #expect(freshObservation.title == "En cours")
        #expect(freshObservation.directory == "/Users/test/fresh")
        #expect(freshObservation.model == "deepseek/deepseek-v4-flash")
    }

    @Test("A session seen in two folders is counted once")
    func deduplicationByNativeId() async throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let alpha = try projectDirectory(in: root, named: "alpha")
        let beta = try projectDirectory(in: root, named: "beta")
        try writeTranscript(in: alpha, id: "ses_dup")
        try writeTranscript(in: beta, id: "ses_dup")

        let source = CommandCodeSessionSource(
            projectsDirectory: root.path,
            trackerDirectory: root.appendingPathComponent("no-trackers").path,
            processAlive: { _ in false }
        )
        let report = await source.collect(limit: 50, now: Date())

        #expect(report.observations.count == 1)
        #expect(report.observations.first?.id == "ses_dup")
    }

    @Test("A forked session (parentSessionId) is reported as a sub-session")
    func subagentFlag() async throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let project = try projectDirectory(in: root)

        try writeTranscript(in: project, id: "ses_parent")
        try writeMeta(in: project, id: "ses_parent", title: "Session principale")
        try writeTranscript(in: project, id: "ses_child")
        try writeMeta(in: project, id: "ses_child", title: "Forked session", parentId: "ses_parent")

        let source = CommandCodeSessionSource(
            projectsDirectory: root.path,
            trackerDirectory: root.appendingPathComponent("no-trackers").path,
            processAlive: { _ in false }
        )
        let report = await source.collect(limit: 50, now: Date())

        let child = try #require(report.observations.first { $0.id == "ses_child" })
        #expect(child.isSubagent)
        #expect(report.observations.first { $0.id == "ses_parent" }?.isSubagent == false)
        #expect(SessionCounts.from(report.observations).subagents == 1)
    }

    @Test("A live tracker marks the session open; a dead PID does not")
    func livenessTracker() async throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let project = try projectDirectory(in: root)
        let trackers = root.appendingPathComponent("trackers", isDirectory: true)
        try FileManager.default.createDirectory(at: trackers, withIntermediateDirectories: true)

        try writeTranscript(in: project, id: "ses_live")
        try writeMeta(in: project, id: "ses_live", title: "Vivante")
        let payload: [String: Any] = ["tool": "commandcode", "session_id": "ses_live", "pid": 4321]
        try JSONSerialization.data(withJSONObject: payload)
            .write(to: trackers.appendingPathComponent("commandcode-4321.json"))

        let live = CommandCodeSessionSource(
            projectsDirectory: root.path,
            trackerDirectory: trackers.path,
            processAlive: { $0 == 4321 }
        )
        let liveReport = await live.collect(limit: 50, now: Date())
        #expect(liveReport.observations.first?.activity == .open)

        let dead = CommandCodeSessionSource(
            projectsDirectory: root.path,
            trackerDirectory: trackers.path,
            processAlive: { _ in false }
        )
        let deadReport = await dead.collect(limit: 50, now: Date())
        // Dead PID: no invented "open" state, fall back to mtime.
        #expect(deadReport.observations.first?.activity != .open)
    }

    @Test("A broken line is skipped without failing the batch")
    func malformedRecordIsSkipped() async throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let project = try projectDirectory(in: root)

        try writeTranscript(in: project, id: "ses_good")

        // A valid header, a broken line, then a valid turn: the session stays readable.
        let mixed = """
            {"type":"session","version":3,"id":"ses_mixed","timestamp":"2026-09-20T12:00:00.000Z","cwd":"/Users/test/mixed"}
            this is not JSON
            {"type":"message","id":"m1","message":{"role":"assistant"},"model":"deepseek/deepseek-v4-flash"}
            """
        try mixed.write(to: project.appendingPathComponent("ses_mixed.jsonl"), atomically: true, encoding: .utf8)

        // A file that is entirely broken is not a session: it disappears.
        try "no session here\n".write(
            to: project.appendingPathComponent("ses_garbage.jsonl"), atomically: true, encoding: .utf8
        )

        let source = CommandCodeSessionSource(
            projectsDirectory: root.path,
            trackerDirectory: root.appendingPathComponent("no-trackers").path,
            processAlive: { _ in false }
        )
        let report = await source.collect(limit: 50, now: Date())

        #expect(report.failure == nil)
        #expect(report.observations.map(\.id).sorted() == ["ses_good", "ses_mixed"])
    }

    @Test("A missing sessions folder is reported, never a false zero")
    func missingDirectoryReportsFailure() async throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let source = CommandCodeSessionSource(
            projectsDirectory: root.appendingPathComponent("absent").path,
            trackerDirectory: root.appendingPathComponent("no-trackers").path,
            processAlive: { _ in false }
        )
        let report = await source.collect(limit: 50, now: Date())

        #expect(report.failure != nil)
        #expect(report.observations.isEmpty)
    }
}
