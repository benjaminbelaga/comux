import Testing
import Foundation
import Domain
@testable import Comux
@testable import Infrastructure

/// Pins the first launch: only the tools found on the Mac are followed, the
/// others wait under "+", and a stored choice is never overwritten.
@MainActor
@Suite("First launch follows installed tools")
struct ProviderDefaultsSeedingTests {

    private func makeRepository() -> (JSONSettingsRepository, URL) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("seed-\(UUID().uuidString)")
        let store = JSONSettingsStore(fileURL: dir.appendingPathComponent("settings.json"))
        return (JSONSettingsRepository(store: store), dir)
    }

    private func detector(commands: Set<String>) -> InstalledToolDetector {
        InstalledToolDetector(
            homeDirectory: "/home/sam",
            environment: [:],
            searchPath: ["/bin-fixture"],
            fileExists: { path in commands.contains { path == "/bin-fixture/\($0)" } }
        )
    }

    private func followed(_ repo: JSONSettingsRepository) -> [String] {
        ProviderCatalog.allIDs.filter { repo.isEnabled(forProvider: $0, defaultValue: true) }
    }

    @Test("With only Claude Code installed, only Claude is followed")
    func onlyClaude() {
        let (repo, dir) = makeRepository()
        defer { try? FileManager.default.removeItem(at: dir) }

        ComuxApp.followInstalledToolsIfNeeded(settingsRepository: repo, detector: detector(commands: ["claude"]))

        #expect(followed(repo) == ["claude"])
    }

    @Test("A stored choice survives the next launch")
    func storedChoiceSurvives() {
        let (repo, dir) = makeRepository()
        defer { try? FileManager.default.removeItem(at: dir) }
        repo.setEnabled(false, forProvider: "claude")
        repo.setEnabled(true, forProvider: "kiro")

        ComuxApp.followInstalledToolsIfNeeded(settingsRepository: repo, detector: detector(commands: ["claude", "codex"]))

        #expect(followed(repo) == ["codex", "kiro"])
    }
}
