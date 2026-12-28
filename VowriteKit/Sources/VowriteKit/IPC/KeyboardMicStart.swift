import Foundation

/// A mailbox acknowledgement only means the app received the request.
public enum KeyboardMicStart: Equatable {
    case idle
    case waiting(UUID, allowDirect: Bool)
    case listening
    case retrying
    case failed
    case cancelled

    public static let unavailable = "Microphone unavailable"

    /// During startup a nil ID can also mean the app hasn't heard input yet.
    public struct Release {
        public static let limit = Duration.milliseconds(300)
        private var sawActive = false

        public init() {}

        public mutating func ready(activeID: String?, confirmed: Bool, elapsed: Duration) -> Bool {
            if activeID != nil { sawActive = true }
            return confirmed || (sawActive && activeID == nil) || elapsed >= Self.limit
        }
    }

    /// Terminal decisions consume the wait, so a late signal cannot start another microphone.
    public mutating func update(activeID: String?, elapsed: Duration, failure: String? = nil,
                                sameField: Bool, directAvailable: @autoclosure () -> Bool) {
        guard case let .waiting(id, allowDirect) = self else { return }
        if failure == nil, activeID == id.uuidString {
            self = .listening
        } else if failure == Self.unavailable || (failure == nil && elapsed >= .milliseconds(2300)) {
            guard sameField else { self = .cancelled; return }
            self = allowDirect && directAvailable() ? .retrying : .failed
        }
    }

    public mutating func continueRetry(sameField: Bool) -> Bool {
        guard self == .retrying else { return false }
        if !sameField { cancel(); return false }
        return true
    }

    public mutating func cancel() { self = .cancelled }
}
