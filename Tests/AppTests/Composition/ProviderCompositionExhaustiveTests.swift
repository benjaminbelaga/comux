import Testing
import Foundation
import Domain
import Infrastructure
@testable import Comux

/// Every catalogue descriptor leads to exactly one provider: none disappears
/// because someone added a `ProviderDescriptor` without a mapping.
@Suite("ProviderComposition exhaustive catalog mapping")
@MainActor
struct ProviderCompositionExhaustiveTests {

    private func makeRepository() -> (JSONSettingsRepository, URL) {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("comux-composition-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let store = JSONSettingsStore(
            fileURL: tempDir.appendingPathComponent("settings.json")
        )
        return (JSONSettingsRepository(store: store), tempDir)
    }

    @Test("Catalog ids and composition known ids are equal")
    func catalogIsExhaustivelyMapped() {
        #expect(Set(ProviderCatalog.all.map(\.id)) == ProviderComposition.knownCatalogIDs)
    }

    @Test("Every followed catalog id instantiates exactly one provider")
    func everyCatalogIdInstantiatesOnce() {
        let (repo, dir) = makeRepository()
        defer { try? FileManager.default.removeItem(at: dir) }
        for id in ProviderCatalog.allIDs {
            repo.setEnabled(true, forProvider: id)
        }

        let ids = ProviderComposition(settingsRepository: repo).compose().map(\.id)

        #expect(ids == ProviderCatalog.allIDs)
    }

    @Test("makeProvider(id:) instantiates any catalog id on demand")
    func makeProviderCoversEveryCatalogId() {
        let (repo, dir) = makeRepository()
        defer { try? FileManager.default.removeItem(at: dir) }
        let composition = ProviderComposition(settingsRepository: repo)

        for id in ProviderCatalog.allIDs {
            #expect(composition.makeProvider(id: id)?.id == id)
        }
        #expect(composition.makeProvider(id: "not-a-provider") == nil)
    }

    @Test("A provider that is not followed is skipped, so a removal sticks")
    func unfollowedProviderIsSkipped() {
        let (repo, dir) = makeRepository()
        defer { try? FileManager.default.removeItem(at: dir) }
        repo.setEnabled(false, forProvider: "claude")
        repo.setEnabled(false, forProvider: "qwen")

        let ids = ProviderComposition(settingsRepository: repo).compose().map(\.id)

        #expect(!ids.contains("claude"))
        #expect(!ids.contains("qwen"))
    }
}
