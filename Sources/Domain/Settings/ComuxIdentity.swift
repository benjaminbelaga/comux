import Foundation

/// The app identity and the one folder it writes its own files to.
public enum ComuxIdentity {
    public static let bundleIdentifier = "app.comux.Comux"

    /// `~/Library/Application Support/app.comux.Comux`
    public static func dataDirectory(
        home: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> URL {
        home.appendingPathComponent("Library/Application Support/\(bundleIdentifier)", isDirectory: true)
    }
}
