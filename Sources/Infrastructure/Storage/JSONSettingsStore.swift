import Foundation
import Domain

/// Thread-safe JSON file I/O primitive for settings storage.
/// Supports dot-notation keys for nested access (e.g., "app.themeMode").
/// Preserves unknown keys on write (OCP-compliant).
///
/// File location: `~/Library/Application Support/app.comux.Comux/settings.json` (default)
public final class JSONSettingsStore: @unchecked Sendable {

    /// Shared instance using the default file path
    public static let shared = JSONSettingsStore()

    public let fileURL: URL
    private let lock = NSLock()
    private var tellSetAside: (@Sendable (URL) -> Void)?
    /// Put aside before anyone listened.
    private var untold: URL?

    /// Creates a store backed by a JSON file.
    /// - Parameter fileURL: Path to settings file. Defaults to `~/Library/Application Support/app.comux.Comux/settings.json`.
    public init(fileURL: URL? = nil) {
        self.fileURL = fileURL ?? Self.defaultFileURL()
    }

    // MARK: - Public API

    /// Reads a value for the given key path (dot-notation supported).
    /// Returns nil if key doesn't exist, file is missing, or type doesn't match.
    public func read<T>(key: String) -> T? {
        let dict = readFile()
        return resolveRead(dict: dict, keyPath: key.split(separator: ".").map(String.init)) as? T
    }

    /// Writes a value for the given key path (dot-notation supported).
    /// Pass nil to remove the key. Creates the file and parent directories if needed.
    public func write(value: Any?, key: String) {
        let told = lock.withLock { () -> (() -> Void)? in
            guard let aside = rewrite(value: value, key: key) else { return nil }
            guard let tellSetAside else { untold = aside; return nil }
            return { tellSetAside(aside) }
        }
        // Outside the lock: whoever listens may read the settings.
        told?()
    }

    /// Calls `tell` once for each unreadable settings file, with the place where
    /// it was put aside, on the thread that was writing.
    public func whenSetAside(_ tell: @escaping @Sendable (URL) -> Void) {
        let missed = lock.withLock { () -> URL? in
            tellSetAside = tell
            defer { untold = nil }
            return untold
        }
        if let missed { tell(missed) }
    }

    /// Must be called while holding the lock. Returns where an unreadable file
    /// was put aside.
    private func rewrite(value: Any?, key: String) -> URL? {
        var aside: URL?
        // Cross-process advisory lock (flock) around the whole read-modify-write,
        // so a concurrent CLI writer can't interleave and lose a key. The NSLock
        // above only serialises in-process; flock coordinates across processes.
        withExclusiveFileLock {
            guard var dict = contentsToRewrite(aside: &aside) else { return }
            let parts = key.split(separator: ".").map(String.init)
            resolveWrite(dict: &dict, keyPath: parts, value: value)
            writeFile(dict)
        }
        return aside
    }

    /// What a write starts from; nil when nothing may be written. Writing over a
    /// file that cannot be read would lose every setting: it is put aside, and
    /// the settings start again from their defaults.
    private func contentsToRewrite(aside: inout URL?) -> [String: Any]? {
        do {
            let data = try Data(contentsOf: fileURL)
            if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] { return json }
        } catch CocoaError.fileReadNoSuchFile {
            return [:]
        } catch CocoaError.fileReadNoPermission {
            // Out of reach, not lost: put aside like a broken one.
        } catch {
            // Too many open files, a failing disk: the settings may be intact.
            AppLog.ui.error("Setting not saved, the settings file cannot be read now: \(error.localizedDescription)")
            return nil
        }
        let clock = ISO8601DateFormatter()
        clock.timeZone = .current
        clock.formatOptions = [.withFullDate, .withTime]
        let place = fileURL.deletingLastPathComponent()
            .appendingPathComponent("settings-unreadable-\(clock.string(from: Date())).json")
        do {
            try FileManager.default.moveItem(at: fileURL, to: place)
        } catch {
            AppLog.ui.error("Setting not saved, the unreadable settings file cannot be put aside: \(error.localizedDescription)")
            return nil
        }
        AppLog.ui.error("Settings unreadable, put aside as \(place.lastPathComponent): back to the defaults")
        aside = place
        return [:]
    }

    /// Runs `body` while holding an exclusive advisory lock on the settings file.
    /// Fail-open: if the lock file cannot be opened, `body` still runs (a write
    /// must never be silently dropped over a locking hiccup).
    private func withExclusiveFileLock(_ body: () -> Void) {
        let parentDir = fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: parentDir, withIntermediateDirectories: true)
        // Lock a sibling `.lock` file, never the data file itself: the atomic
        // write replaces the data file's inode, which would drop a lock held on
        // it. A stable side-channel inode keeps the lock meaningful.
        let lockURL = fileURL.appendingPathExtension("lock")
        let fd = open(lockURL.path, O_CREAT | O_RDWR, 0o644)
        guard fd >= 0 else {
            body()
            return
        }
        defer { close(fd) }
        if flock(fd, LOCK_EX) != 0 {
            body()
            return
        }
        defer { flock(fd, LOCK_UN) }
        body()
    }

    /// Returns the full settings dictionary (for migration/debugging).
    public func readAll() -> [String: Any] {
        readFile()
    }

    // MARK: - Default Path

    public static func defaultFileURL() -> URL {
        if ComuxRuntime.isTesting { return ComuxRuntime.testDirectory.appendingPathComponent("settings.json") }
        return ComuxIdentity.dataDirectory().appendingPathComponent("settings.json")
    }

    // MARK: - File I/O

    private func readFile() -> [String: Any] {
        lock.lock()
        defer { lock.unlock() }
        return readFileUnsafe()
    }

    /// Must be called while holding the lock.
    private func readFileUnsafe() -> [String: Any] {
        guard let data = try? Data(contentsOf: fileURL),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return [:]
        }
        return json
    }

    /// Must be called while holding the lock.
    private func writeFile(_ dict: [String: Any]) {
        let parentDir = fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: parentDir, withIntermediateDirectories: true)

        if let data = try? JSONSerialization.data(withJSONObject: dict, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    // MARK: - Key Path Resolution

    private func resolveRead(dict: [String: Any], keyPath: [String]) -> Any? {
        guard let first = keyPath.first else { return nil }

        if keyPath.count == 1 {
            return dict[first]
        }

        guard let nested = dict[first] as? [String: Any] else { return nil }
        return resolveRead(dict: nested, keyPath: Array(keyPath.dropFirst()))
    }

    private func resolveWrite(dict: inout [String: Any], keyPath: [String], value: Any?) {
        guard let first = keyPath.first else { return }

        if keyPath.count == 1 {
            if let value = value {
                dict[first] = value
            } else {
                dict.removeValue(forKey: first)
            }
            return
        }

        var nested = (dict[first] as? [String: Any]) ?? [:]
        resolveWrite(dict: &nested, keyPath: Array(keyPath.dropFirst()), value: value)
        dict[first] = nested
    }
}
