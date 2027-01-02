import Foundation

/// Counts harness sessions by transcript freshness — the "traquer ce que
/// j'utilise" data point. One file-count per harness directory, throttled
/// and never run on the render path.
public enum HarTranscriptCounter {

    public struct Counts: Sendable, Equatable {
        public let claude: Int
        public let codex: Int
        public let kimi: Int
        public let qwen: Int
    }

    private static let home = FileManager.default.homeDirectoryForCurrentUser

    /// Harness transcript roots. KeyPath-free on purpose: storing keypaths
    /// in a static tuple exists as `any KeyPath & Sendable` under strict
    /// concurrency, which then can't convert back for the write.
    static var roots: [URL] {
        [
            home.appendingPathComponent(".claude/projects"),
            home.appendingPathComponent(".codex/sessions"),
            home.appendingPathComponent(".kimi-code/sessions"),
            home.appendingPathComponent(".qwen/projects"),
        ]
    }

    /// Counts transcripts modified within `window` (default 24 h) across the
    /// harness roots. Cheap enough at 5-minute cadence; never call per-frame.
    public static func countActive(within window: TimeInterval = 86_400, now: Date = Date()) -> Counts {
        let cutoff = now.addingTimeInterval(-window)
        return Counts(
            claude: countJSONL(in: roots[0], modifiedAfter: cutoff),
            codex: countJSONL(in: roots[1], modifiedAfter: cutoff),
            kimi: countJSONL(in: roots[2], modifiedAfter: cutoff),
            qwen: countJSONL(in: roots[3], modifiedAfter: cutoff)
        )
    }

    /// Walks `dir` (two levels — enough for ~/.claude/projects/<munged-cwd>/
    /// and ~/.codex/sessions/YYYY/MM/) counting recent .jsonl files.
    static func countJSONL(in dir: URL, modifiedAfter cutoff: Date) -> Int {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: dir,
            includingPropertiesForKeys: [.contentModificationDateKey, .isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else { return 0 }

        var count = 0
        for case let url as URL in enumerator {
            guard url.pathExtension == "jsonl" else { continue }
            guard let values = try? url.resourceValues(forKeys: [.contentModificationDateKey]),
                  let modified = values.contentModificationDate else { continue }
            if modified > cutoff { count += 1 }
        }
        return count
    }
}
