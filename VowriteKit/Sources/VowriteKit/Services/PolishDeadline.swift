import Foundation

/// A prepared request and its ordinary/native alternatives share one clock.
/// A nested service may shorten the limit, but cannot restart it.
enum PolishDeadline {
    @TaskLocal private static var current: ContinuousClock.Instant?

    static func run(seconds: TimeInterval, operation: @escaping () async throws -> String) async throws -> String {
        try Task.checkCancellation()
        let deadline = ContinuousClock.now + .seconds(seconds)
        if let current, current <= deadline {
            guard ContinuousClock.now < current else { throw URLError(.timedOut) }
            return try await operation()
        }
        do {
            let value = try await withThrowingTaskGroup(of: String.self) { group in
                defer { group.cancelAll() }
                group.addTask {
                    try Task.checkCancellation()
                    return try await $current.withValue(deadline, operation: operation)
                }
                group.addTask {
                    try await Task.sleep(until: deadline, clock: .continuous)
                    throw URLError(.timedOut)
                }
                guard let first = try await group.next() else { throw CancellationError() }
                return first
            }
            try Task.checkCancellation()
            guard ContinuousClock.now < deadline else { throw URLError(.timedOut) }
            return value
        } catch {
            // URLSession may report cancellation as URLError.cancelled.
            try Task.checkCancellation()
            if ContinuousClock.now >= deadline { throw URLError(.timedOut) }
            throw error
        }
    }

    /// After headers arrive, bytes(for:) has returned. Cancel the underlying
    /// task explicitly even while waiting for the next SSE line.
    static func consume(_ bytes: URLSession.AsyncBytes, body: () async throws -> String) async throws -> String {
        try await withTaskCancellationHandler {
            defer { bytes.task.cancel() } // The SSE terminator can precede HTTP EOF.
            try Task.checkCancellation()
            return try await body()
        } onCancel: {
            bytes.task.cancel()
        }
    }
}
