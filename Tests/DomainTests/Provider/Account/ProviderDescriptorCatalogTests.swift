import Testing
import Foundation
@testable import Domain

/// Pins the canonical provider catalog: ids, order, categories, capabilities
/// and what proves each tool is installed.
@Suite("ProviderDescriptor catalog")
struct ProviderDescriptorCatalogTests {

    /// Every id the composition can build, in catalog (= display) order.
    private static let shipped = [
        "claude", "codex", "qwen",
        "gemini", "antigravity", "copilot", "opencode-go", "commandcode", "ollama",
        "kimi", "zai",
        "ampcode", "kiro", "cursor",
        "deepseek", "vercel-gateway", "mistral", "omp", "grok",
    ]

    @Test("All shipped provider ids are present in the catalog, in display order")
    func allIdsPresent() {
        #expect(ProviderCatalog.all.map(\.id) == Self.shipped)
    }

    @Test("Every provider declares quota support")
    func capabilitiesDeclared() {
        for descriptor in ProviderCatalog.all {
            #expect(descriptor.capabilities.contains(.quota), "\(descriptor.id)")
            if descriptor.capabilities.contains(.discovery) {
                #expect(descriptor.capabilities.contains(.accounts), "\(descriptor.id)")
            }
        }
    }

    @Test("Every provider says how it is detected")
    func detectionDeclared() {
        // Z.ai leaves no command or file of its own: it is a setting inside
        // Claude Code, so it is only offered under "+".
        for descriptor in ProviderCatalog.all where descriptor.id != "zai" {
            #expect(descriptor.detection != ProviderDetection(), "\(descriptor.id)")
        }
    }

    @Test("Account providers are exactly Claude, Codex and Alibaba")
    func categories() {
        let accounts = ProviderCatalog.all.filter { $0.category == .account }.map(\.id)
        #expect(accounts == ["claude", "codex", "qwen"])
    }

    @Test("Unknown provider id returns nil")
    func unknownIdReturnsNil() {
        #expect(ProviderCatalog.descriptor(forId: "mystery") == nil)
    }
}

@Suite("API-key account capability")
struct APIKeyAccountCapabilityTests {
    @Test func `api key providers are derived from the catalog`() {
        #expect(ProviderCatalog.apiKeyAccountIDs == ["opencode-go", "commandcode", "ollama"])
        #expect(ProviderCatalog.addableAccountIDs == ["claude", "codex", "opencode-go", "commandcode", "ollama"])
    }
}
