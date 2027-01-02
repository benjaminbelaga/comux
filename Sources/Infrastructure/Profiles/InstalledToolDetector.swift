import Foundation
import Domain

/// Says whether a catalogue provider's tool is on this Mac, from its
/// `ProviderDetection`. Reads names only: no file content, no credential.
public struct InstalledToolDetector: Sendable {
    private let homeDirectory: String
    private let environment: [String: String]
    private let searchPath: [String]
    private let fileExists: @Sendable (String) -> Bool

    public init(
        homeDirectory: String = NSHomeDirectory(),
        environment: [String: String] = ProcessInfo.processInfo.environment,
        searchPath: [String]? = nil,
        fileExists: @escaping @Sendable (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }
    ) {
        self.homeDirectory = homeDirectory
        self.environment = environment
        // One login-shell lookup for the whole catalogue, plus the usual
        // install folders an app launched from Finder does not have on PATH.
        self.searchPath = searchPath
            ?? BinaryLocator.shellPath().split(separator: ":").map(String.init) + BinaryLocator.commonPaths
        self.fileExists = fileExists
    }

    public func isInstalled(_ detection: ProviderDetection) -> Bool {
        if detection.environment.contains(where: { !(environment[$0] ?? "").isEmpty }) {
            return true
        }
        if detection.paths.contains(where: { path in
            fileExists(path.hasPrefix("/") ? path : (homeDirectory as NSString).appendingPathComponent(path))
        }) {
            return true
        }
        return detection.executables.contains { name in
            searchPath.contains { fileExists(($0 as NSString).appendingPathComponent(name)) }
        }
    }
}
