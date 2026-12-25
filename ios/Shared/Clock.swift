import Foundation

/// Injectable clock for deterministic time testing (live GPS expiry, timezone day math, letter unlock, 30s miss matching).
public protocol ClockProtocol: Sendable {
    var now: Date { get }
}

public struct SystemClock: ClockProtocol {
    public init() {}
    public var now: Date { Date() }
}

public final class FixedClock: ClockProtocol, @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date

    public init(_ initial: Date) {
        self.current = initial
    }

    public var now: Date {
        lock.lock()
        defer { lock.unlock() }
        return current
    }

    public func advance(by seconds: TimeInterval) {
        lock.lock()
        current = current.addingTimeInterval(seconds)
        lock.unlock()
    }

    public func set(_ date: Date) {
        lock.lock()
        current = date
        lock.unlock()
    }
}
