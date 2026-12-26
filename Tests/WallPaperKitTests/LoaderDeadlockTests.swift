import Testing
import Foundation
import AppKit
@testable import WallPaperKit

/// The gate limits concurrent work and must be cancellation-safe.
///
/// These target `AsyncGate` directly (not through networking) so the failure
/// mode is deterministic: a cancelled waiter that is never resumed leaks a slot,
/// and once every slot leaks, all later work hangs forever — which is exactly
/// how the preview appeared to "sit on loading".
@Suite("AsyncGate")
struct AsyncGateTests {
    @Test("limits concurrent entries to the configured count")
    func respectsLimit() async throws {
        let gate = AsyncGate(limit: 2)
        try await gate.acquire()
        try await gate.acquire()
        #expect(gate.activeCount == 2)
        #expect(gate.waiterCount == 0)

        // A third caller must queue rather than enter.
        let third = Task { try await gate.acquire() }
        try await Task.sleep(for: .milliseconds(60))
        #expect(gate.waiterCount == 1, "the third caller should be waiting")
        #expect(gate.activeCount == 2)

        gate.release()
        try await third.value
        #expect(gate.activeCount == 2, "the released slot transfers to the waiter")
        #expect(gate.waiterCount == 0)
    }

    @Test("acquire throws instead of hanging when the task is cancelled")
    func cancelledWaiterDoesNotHang() async throws {
        let gate = AsyncGate(limit: 1)
        try await gate.acquire()  // occupy the only slot

        let waiter = Task { () -> Bool in
            do {
                try await gate.acquire()
                return true  // should not happen: cancelled before a slot freed
            } catch {
                return false
            }
        }
        try await Task.sleep(for: .milliseconds(60))
        #expect(gate.waiterCount == 1)

        waiter.cancel()

        // Must resolve quickly; a leak would hang here forever.
        let entered = await waiter.value
        #expect(entered == false, "a cancelled waiter must not proceed")
        #expect(gate.waiterCount == 0, "the cancelled waiter must be removed")

        // Crucially, the gate must still be usable afterwards.
        gate.release()
        try await gate.acquire()
        #expect(gate.activeCount == 1)
    }

    @Test("a leaked slot cannot happen: repeated cancel/release keeps working")
    func repeatedCancellationKeepsGateHealthy() async throws {
        let gate = AsyncGate(limit: 1)

        for _ in 0..<20 {
            try await gate.acquire()
            let waiter = Task { try? await gate.acquire() }
            try await Task.sleep(for: .milliseconds(3))
            waiter.cancel()
            _ = await waiter.value
            gate.release()
        }

        #expect(gate.waiterCount == 0, "no orphaned waiters may accumulate")
        #expect(gate.activeCount == 0, "every slot must be returned")

        // And the gate still admits work.
        try await gate.acquire()
        #expect(gate.activeCount == 1)
    }

    @Test("release with no waiters decrements the count")
    func releaseDecrements() async throws {
        let gate = AsyncGate(limit: 3)
        try await gate.acquire()
        try await gate.acquire()
        #expect(gate.activeCount == 2)
        gate.release()
        #expect(gate.activeCount == 1)
    }

    @Test("releasing more than acquired never goes negative")
    func neverNegative() {
        let gate = AsyncGate(limit: 2)
        gate.release()
        gate.release()
        #expect(gate.activeCount == 0)
    }

    @Test("waiters are served in the order they queued")
    func fifoOrder() async throws {
        let gate = AsyncGate(limit: 1)
        try await gate.acquire()

        let order = OrderRecorder()
        // Queue sequentially (awaiting each acquirer's start) so the enqueue
        // order is deterministic — concurrent Task creation does not guarantee
        // that, which made the first version of this test flaky rather than
        // revealing a gate defect.
        var tasks: [Task<Void, Never>] = []
        for index in 0..<4 {
            let task = Task {
                try? await gate.acquire()
                await order.append(index)
                gate.release()
            }
            tasks.append(task)
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(gate.waiterCount == 4)

        gate.release()
        for task in tasks { await task.value }
        #expect(await order.values == [0, 1, 2, 3], "queued callers must be served in order")
    }

    @Test("limit is clamped to at least one")
    func limitClamped() async throws {
        let gate = AsyncGate(limit: 0)
        try await gate.acquire()
        #expect(gate.activeCount == 1)
    }
}

/// Records completion order for the FIFO test.
private actor OrderRecorder {
    private(set) var values: [Int] = []

    func append(_ value: Int) {
        values.append(value)
    }
}
