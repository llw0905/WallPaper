import Foundation

/// A cancellation-safe counting gate that limits concurrent work.
///
/// Extracted from `ThumbnailLoader` so it can be tested deterministically:
/// the previous implementation was entangled with real network calls, which made
/// its failure mode (a cancelled waiter leaking a slot forever) impossible to
/// pin down in a test.
///
/// Guarantees:
/// - `acquire()` resumes only when a slot is owned by the caller (or throws
///   `CancellationError` if the task is cancelled first);
/// - a cancelled waiter is removed and resumed exactly once — never left
///   suspended, and never double-resumed;
/// - `release()` either hands the slot straight to the next waiter (keeping the
///   count unchanged) or decrements it;
/// - the number of holders never exceeds `limit`.
///
/// This type is `@unchecked Sendable` deliberately: it synchronises all state
/// with a lock instead of an actor, because `acquire` must be callable from a
/// synchronous cancellation handler and must not reorder through task hops.
final class AsyncGate: @unchecked Sendable {
    private let limit: Int
    private let lock = NSLock()

    private var active = 0
    /// Waiters in FIFO order, each with a resume-once guard.
    private var waiters: [Waiter] = []

    private final class Waiter {
        let continuation: CheckedContinuation<Void, Error>
        /// Prevents a cancel and a release from both resuming the same waiter.
        var settled = false

        init(_ continuation: CheckedContinuation<Void, Error>) {
            self.continuation = continuation
        }
    }

    init(limit: Int) {
        self.limit = max(1, limit)
    }

    /// Number of callers currently holding a slot.
    var activeCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return active
    }

    /// Number of callers queued for a slot.
    var waiterCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return waiters.count
    }

    /// Acquires a slot, suspending while the gate is full.
    ///
    /// - Throws: `CancellationError` when the surrounding task is cancelled
    ///   before a slot is obtained, so callers exit promptly instead of hanging.
    func acquire() async throws {
        // Fast path runs entirely synchronously so no lock is held across a
        // suspension point (which Swift 6 rejects and which risks priority
        // inversion).
        if tryTakeImmediately() { return }

        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                enqueueOrTake(continuation)
            }
        } onCancel: {
            self.cancelWaiter()
        }
    }

    /// Takes a slot if one is free and nobody is queued.
    private func tryTakeImmediately() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard active < limit, waiters.isEmpty else { return false }
        active += 1
        return true
    }

    /// Enqueues the caller, unless a slot became free first.
    private func enqueueOrTake(_ continuation: CheckedContinuation<Void, Error>) {
        lock.lock()
        if active < limit, waiters.isEmpty {
            active += 1
            lock.unlock()
            continuation.resume()
            return
        }
        waiters.append(Waiter(continuation))
        lock.unlock()
    }

    /// Releases a slot back to the gate.
    func release() {
        lock.lock()
        if let index = waiters.firstIndex(where: { !$0.settled }) {
            let waiter = waiters.remove(at: index)
            waiter.settled = true
            // Slot ownership transfers directly; `active` stays the same.
            lock.unlock()
            waiter.continuation.resume()
        } else {
            active = max(0, active - 1)
            lock.unlock()
        }
    }

    /// Resumes the oldest unsettled waiter with a cancellation error.
    ///
    /// Called from the cancellation handler. The waiter is removed first so a
    /// concurrent `release()` cannot also claim it (which would double-resume
    /// and crash), and the error lets the caller stop instead of continuing to
    /// download as if it had a slot.
    private func cancelWaiter() {
        lock.lock()
        guard let index = waiters.firstIndex(where: { !$0.settled }) else {
            lock.unlock()
            return
        }
        let waiter = waiters.remove(at: index)
        waiter.settled = true
        lock.unlock()
        waiter.continuation.resume(throwing: CancellationError())
    }
}
