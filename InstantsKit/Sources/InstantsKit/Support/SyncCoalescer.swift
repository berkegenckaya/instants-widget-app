import Foundation

/// Collapses overlapping `FriendInstantsSyncService.sync()` calls.
///
/// Launch alone used to fire three syncs at once (RootView, Capture's
/// friend-count chip, the Social feed), and every post fired a couple
/// more via `InstantsChangeSignal` — each one 5+ network round trips.
///
/// Plain "join the in-flight run" would be wrong here: a push for a
/// friend's brand-new post could join a sync that started *before* that
/// post existed and never see it. So the rule is:
/// - nothing running → start a run;
/// - a run is in flight → wait for the *next* run, which starts only
///   after the current one finishes; every caller arriving meanwhile
///   shares that same next run.
/// Every caller therefore gets a result from a sync that began after it
/// asked, and at most two runs ever exist at once.
actor SyncCoalescer<Value: Sendable> {
    private var inFlight: Task<Value, Error>?
    private var queued: Task<Value, Error>?

    func run(_ operation: @escaping @Sendable () async throws -> Value) async throws -> Value {
        if let queued {
            return try await queued.value
        }
        let previous = inFlight
        let task = Task<Value, Error> {
            if let previous {
                _ = try? await previous.value
                self.promoteQueued()
            }
            do {
                let value = try await operation()
                self.finish()
                return value
            } catch {
                self.finish()
                throw error
            }
        }
        if previous == nil {
            inFlight = task
        } else {
            queued = task
        }
        // Deliberately not cancelled with the caller: other callers may be
        // sharing this run (e.g. a tab's `.task` restarting mid-sync).
        return try await task.value
    }

    private func promoteQueued() {
        inFlight = queued
        queued = nil
    }

    private func finish() {
        inFlight = nil
    }
}
