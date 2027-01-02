import Testing
import Foundation
import Domain
@testable import Infrastructure

@Suite("InstalledToolDetector")
struct InstalledToolDetectorTests {

    private func detector(
        files: Set<String> = [],
        environment: [String: String] = [:]
    ) -> InstalledToolDetector {
        InstalledToolDetector(
            homeDirectory: "/home/sam",
            environment: environment,
            searchPath: ["/opt/tools/bin"],
            fileExists: { files.contains($0) }
        )
    }

    @Test
    func `a command on the search path counts`() {
        let detection = ProviderDetection(executables: ["claude"])
        #expect(detector(files: ["/opt/tools/bin/claude"]).isInstalled(detection))
        #expect(!detector().isInstalled(detection))
    }

    @Test
    func `a path is relative to the home directory unless absolute`() {
        let detection = ProviderDetection(paths: [".codex/auth.json", "/Applications/Cursor.app"])
        #expect(detector(files: ["/home/sam/.codex/auth.json"]).isInstalled(detection))
        #expect(detector(files: ["/Applications/Cursor.app"]).isInstalled(detection))
        #expect(!detector(files: ["/home/sam/Applications/Cursor.app"]).isInstalled(detection))
    }

    @Test
    func `a non empty environment variable counts`() {
        let detection = ProviderDetection(environment: ["DEEPSEEK_API_KEY"])
        #expect(detector(environment: ["DEEPSEEK_API_KEY": "set"]).isInstalled(detection))
        #expect(!detector(environment: ["DEEPSEEK_API_KEY": ""]).isInstalled(detection))
    }

    @Test
    func `an empty detection never counts`() {
        #expect(!detector(files: ["/opt/tools/bin/claude"]).isInstalled(ProviderDetection()))
    }
}
