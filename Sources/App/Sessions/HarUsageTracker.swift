import SwiftUI
import Observation
import Domain
import Infrastructure

/// Per-harness session counts for the panel: 24-hour transcript counts,
/// scanned at most every five minutes while the panel is open.
@MainActor
@Observable
public final class HarUsageTracker {

    // MARK: - Published state

    public private(set) var counts24h: HarTranscriptCounter.Counts?
    public private(set) var countsAt: Date?

    // MARK: - Plumbing

    private var tickTimer: Timer?
    private var lastScanAt: Date?
    /// Transcript scans happen at most every 5 minutes (they walk four
    /// directory trees).
    private static let scanInterval: TimeInterval = 300

    public init() {}

    /// Starts the 60 s tick. Call when the panel appears; stopping is
    /// optional (the timer dies with the runloop task) but `stop()` is
    /// provided for symmetry.
    public func start() {
        guard tickTimer == nil else { return }
        refresh(now: Date())
        let timer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refresh(now: Date())
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        tickTimer = timer
    }

    public func stop() {
        tickTimer?.invalidate()
        tickTimer = nil
    }

    /// One pass: guardian tail every call, transcript scan under the
    /// throttle. The heavy scan runs OFF the main actor.
    private func refresh(now: Date) {
        let scanDue = lastScanAt.map { now.timeIntervalSince($0) >= Self.scanInterval } ?? true
        guard scanDue else { return }
        lastScanAt = now
        let capturedAt = now
        Task { [weak self] in
            let counts = await Task.detached(priority: .utility) {
                HarTranscriptCounter.countActive(now: capturedAt)
            }.value
            guard let self else { return }
            self.counts24h = counts
            self.countsAt = capturedAt
        }
    }
}
