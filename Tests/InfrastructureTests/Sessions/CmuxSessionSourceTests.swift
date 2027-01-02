import Testing
import Foundation
@testable import Infrastructure
@testable import Domain

/// Pins `CmuxSessionSource`: a terminal pane in the session state is "open" while
/// the state is fresh, "unknown" otherwise (never "closed"); dedup per pane;
/// non-terminal panes dropped; missing state reported.
/// Synthetic fixtures: no live data is read.
@Suite("cmux session source")
struct CmuxSessionSourceTests {

    // MARK: - Fixtures

    private func makeTempDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("cmux-source-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func terminalPanel(surface: String, title: String, directory: String) -> [String: Any] {
        [
            "id": surface,
            "stableSurfaceId": surface,
            "type": "terminal",
            "title": title,
            "directory": directory,
            "terminal": ["workingDirectory": directory, "isRemoteTerminal": false],
        ]
    }

    private func browserPanel(surface: String, title: String) -> [String: Any] {
        ["id": surface, "stableSurfaceId": surface, "type": "browser", "title": title]
    }

    private func workspace(
        id: String,
        directory: String,
        title: String,
        processTitle: String? = nil,
        statusEntries: [[String: Any]]? = nil,
        panels: [[String: Any]]
    ) -> [String: Any] {
        var object: [String: Any] = [
            "workspaceId": id,
            "currentDirectory": directory,
            "customTitle": title,
            "panels": panels,
        ]
        if let processTitle { object["processTitle"] = processTitle }
        if let statusEntries { object["statusEntries"] = statusEntries }
        return object
    }

    @discardableResult
    private func writeSnapshot(at url: URL, workspaces: [[String: Any]]) throws -> URL {
        let root: [String: Any] = [
            "createdAt": Date().timeIntervalSince1970,
            "version": 1,
            "windows": [[
                "windowId": "WIN-1",
                "tabManager": ["selectedWorkspaceIndex": 0, "workspaces": workspaces],
            ]],
        ]
        let data = try JSONSerialization.data(withJSONObject: root, options: [.sortedKeys])
        try data.write(to: url)
        return url
    }

    // MARK: - Tests

    @Test("A terminal pane in the live state is an open session with its observed folder and model")
    func openTerminalPanes() async throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let snapshot = root.appendingPathComponent("session-com.cmuxterm.app.json")
        try writeSnapshot(at: snapshot, workspaces: [
            workspace(
                id: "WS-1", directory: "/Users/test/one", title: "design",
                processTitle: "⌘ Command Code · acme · deepseek-v4-flash-(latest)",
                panels: [
                    terminalPanel(surface: "S-1", title: "cmd · gpt-4", directory: "/Users/test/one"),
                    browserPanel(surface: "S-2", title: "Analyse en ligne"),
                ]
            ),
            workspace(
                id: "WS-2", directory: "/Users/test/two", title: "backend",
                panels: [terminalPanel(surface: "S-3", title: "~", directory: "/Users/test/two")]
            ),
        ])

        let source = CmuxSessionSource(snapshotPath: snapshot.path)
        #expect(await source.isDetected())
        let report = await source.collect(limit: 50, now: Date())

        #expect(report.failure == nil)
        // The "browser" pane is not a terminal session.
        #expect(report.observations.map(\.id).sorted() == ["S-1", "S-3"])
        let first = try #require(report.observations.first { $0.id == "S-1" })
        #expect(first.activity == .open)
        #expect(first.directory == "/Users/test/one")
        #expect(first.model == "gpt-4")
        let plain = try #require(report.observations.first { $0.id == "S-3" })
        #expect(plain.directory == "/Users/test/two")
        #expect(plain.model == nil)
    }

    @Test("A state too old to prove life stays unknown, never closed")
    func staleSnapshotIsUnknown() async throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let snapshot = root.appendingPathComponent("session-com.cmuxterm.app.json")
        try writeSnapshot(at: snapshot, workspaces: [
            workspace(id: "WS-1", directory: "/Users/test", title: "old", panels: [
                terminalPanel(surface: "S-1", title: "~", directory: "/Users/test"),
            ]),
        ])
        let now = Date()
        try FileManager.default.setAttributes(
            [.modificationDate: now.addingTimeInterval(-3 * 3_600)], ofItemAtPath: snapshot.path
        )

        let source = CmuxSessionSource(snapshotPath: snapshot.path)
        let report = await source.collect(limit: 50, now: now)

        #expect(report.observations.first?.activity == .unknown)
        #expect(SessionCounts.from(report.observations).open == 0)
    }

    @Test("A workspace with a fresh Running status is working")
    func runningWorkspaceIsWorking() async throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let snapshot = root.appendingPathComponent("session-com.cmuxterm.app.json")
        let now = Date()
        try writeSnapshot(at: snapshot, workspaces: [
            workspace(
                id: "WS-1", directory: "/Users/test/run", title: "mission",
                statusEntries: [[
                    "key": "claude_code", "value": "Running",
                    "timestamp": now.timeIntervalSince1970,
                ]],
                panels: [terminalPanel(surface: "S-1", title: "~", directory: "/Users/test/run")]
            ),
            workspace(
                id: "WS-2", directory: "/Users/test/idle", title: "repos",
                statusEntries: [[
                    "key": "opencode", "value": "Idle",
                    "timestamp": now.timeIntervalSince1970,
                ]],
                panels: [terminalPanel(surface: "S-2", title: "~", directory: "/Users/test/idle")]
            ),
        ])

        let source = CmuxSessionSource(snapshotPath: snapshot.path)
        let report = await source.collect(limit: 50, now: now)

        #expect(report.observations.first { $0.id == "S-1" }?.activity == .working)
        #expect(report.observations.first { $0.id == "S-2" }?.activity == .open)
        let counts = SessionCounts.from(report.observations)
        #expect(counts.working == 1)
        #expect(counts.open == 1)
    }

    @Test("A Running status older than an hour no longer counts as working")
    func staleRunningIsOpen() async throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let snapshot = root.appendingPathComponent("session-com.cmuxterm.app.json")
        let now = Date()
        try writeSnapshot(at: snapshot, workspaces: [
            workspace(
                id: "WS-1", directory: "/Users/test", title: "abandoned",
                statusEntries: [[
                    "key": "claude_code", "value": "Running",
                    "timestamp": now.addingTimeInterval(-2 * 3_600).timeIntervalSince1970,
                ]],
                panels: [terminalPanel(surface: "S-1", title: "~", directory: "/Users/test")]
            ),
        ])

        let source = CmuxSessionSource(snapshotPath: snapshot.path)
        let report = await source.collect(limit: 50, now: now)

        #expect(report.observations.first?.activity == .open)
        #expect(SessionCounts.from(report.observations).working == 0)
    }

    @Test("A pane seen in two workspaces is counted once")
    func deduplicationByPaneId() async throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let snapshot = root.appendingPathComponent("session-com.cmuxterm.app.json")
        try writeSnapshot(at: snapshot, workspaces: [
            workspace(id: "WS-1", directory: "/a", title: "a", panels: [
                terminalPanel(surface: "S-dup", title: "~", directory: "/a"),
            ]),
            workspace(id: "WS-2", directory: "/b", title: "b", panels: [
                terminalPanel(surface: "S-dup", title: "~", directory: "/b"),
            ]),
        ])

        let source = CmuxSessionSource(snapshotPath: snapshot.path)
        let report = await source.collect(limit: 50, now: Date())

        #expect(report.observations.map(\.id) == ["S-dup"])
    }

    @Test("A missing session state is reported, never a false zero")
    func missingSnapshotReportsFailure() async throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = CmuxSessionSource(snapshotPath: root.appendingPathComponent("absent.json").path)

        #expect(await source.isDetected() == false)
        let report = await source.collect(limit: 50, now: Date())

        #expect(report.failure != nil)
        #expect(report.observations.isEmpty)
    }
}
