import Foundation

/// Viewer-private, couple & pairVersion scoped persistent store for:
/// 1) Per-moment seen IDs (independent of Chat read receipts, bookmarks, or one-time opens — V6 Section 4.2)
/// 2) Per-viewer bookmarked/saved moment IDs (persisted across app relaunch & shared with Album "Đã lưu" — V6 Section 4.3)
public final class MomentSeenStore: @unchecked Sendable {
    private let defaults: UserDefaults
    private let lock = NSLock()

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    private func seenKey(viewerId: UUID, coupleId: UUID, pairVersion: Int) -> String {
        "ustwo.v6.seen.\(viewerId.uuidString.lowercased()).\(coupleId.uuidString.lowercased()).v\(pairVersion)"
    }

    private func savedKey(viewerId: UUID, coupleId: UUID, pairVersion: Int) -> String {
        "ustwo.v6.saved.\(viewerId.uuidString.lowercased()).\(coupleId.uuidString.lowercased()).v\(pairVersion)"
    }

    public func seenIds(viewerId: UUID, coupleId: UUID, pairVersion: Int) -> Set<UUID> {
        lock.lock()
        defer { lock.unlock() }
        let raw = defaults.stringArray(forKey: seenKey(viewerId: viewerId, coupleId: coupleId, pairVersion: pairVersion)) ?? []
        return Set(raw.compactMap(UUID.init(uuidString:)))
    }

    @discardableResult
    public func markSeen(momentId: UUID, viewerId: UUID, coupleId: UUID, pairVersion: Int) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        let key = seenKey(viewerId: viewerId, coupleId: coupleId, pairVersion: pairVersion)
        var current = Set((defaults.stringArray(forKey: key) ?? []).compactMap(UUID.init(uuidString:)))
        let inserted = current.insert(momentId).inserted
        if inserted {
            defaults.set(current.map(\.uuidString), forKey: key)
        }
        return inserted
    }

    public func mergeServerSeenIds(_ ids: Set<UUID>, viewerId: UUID, coupleId: UUID, pairVersion: Int) {
        guard !ids.isEmpty else { return }
        lock.lock()
        defer { lock.unlock() }
        let key = seenKey(viewerId: viewerId, coupleId: coupleId, pairVersion: pairVersion)
        var current = Set((defaults.stringArray(forKey: key) ?? []).compactMap(UUID.init(uuidString:)))
        current.formUnion(ids)
        defaults.set(current.map(\.uuidString), forKey: key)
    }

    public func replaceSeenIds(_ ids: Set<UUID>, viewerId: UUID, coupleId: UUID, pairVersion: Int) {
        lock.lock()
        defer { lock.unlock() }
        let key = seenKey(viewerId: viewerId, coupleId: coupleId, pairVersion: pairVersion)
        defaults.set(ids.map(\.uuidString), forKey: key)
    }

    public func savedIds(viewerId: UUID, coupleId: UUID, pairVersion: Int) -> Set<UUID> {
        lock.lock()
        defer { lock.unlock() }
        let raw = defaults.stringArray(forKey: savedKey(viewerId: viewerId, coupleId: coupleId, pairVersion: pairVersion)) ?? []
        return Set(raw.compactMap(UUID.init(uuidString:)))
    }

    public func setSaved(_ isSaved: Bool, momentId: UUID, viewerId: UUID, coupleId: UUID, pairVersion: Int) {
        lock.lock()
        defer { lock.unlock() }
        let key = savedKey(viewerId: viewerId, coupleId: coupleId, pairVersion: pairVersion)
        var current = Set((defaults.stringArray(forKey: key) ?? []).compactMap(UUID.init(uuidString:)))
        if isSaved {
            current.insert(momentId)
        } else {
            current.remove(momentId)
        }
        defaults.set(current.map(\.uuidString), forKey: key)
    }

    public func wipe(viewerId: UUID, coupleId: UUID, pairVersion: Int) {
        lock.lock()
        defer { lock.unlock() }
        defaults.removeObject(forKey: seenKey(viewerId: viewerId, coupleId: coupleId, pairVersion: pairVersion))
        defaults.removeObject(forKey: savedKey(viewerId: viewerId, coupleId: coupleId, pairVersion: pairVersion))
    }
}

/// Pure deterministic visibility qualification gate for V6 Section 4.2 (V6-02 / V6-03 / V6-04):
/// Requires ALL conditions continuously for `requiredSeconds` (default 1.0s):
/// - imageLoaded == true
/// - isPrimaryOrFullScreen == true (NEVER thumbnails or prefetches)
/// - appActive && isUnlocked && !isObscuredBySheet
/// - visibleFraction >= 0.60
public struct MomentVisibilityGate: Equatable, Sendable {
    public let requiredSeconds: TimeInterval
    public private(set) var trackedMomentId: UUID?
    public private(set) var startedAt: Date?
    public private(set) var qualifiedMomentId: UUID?

    public init(requiredSeconds: TimeInterval = 1.0) {
        self.requiredSeconds = requiredSeconds
    }

    public mutating func reset() {
        trackedMomentId = nil
        startedAt = nil
        qualifiedMomentId = nil
    }

    /// Evaluates current visibility snapshot at `now`. Returns the qualified `momentId` ONLY once continuous
    /// visibility reaches `requiredSeconds`.
    @discardableResult
    public mutating func evaluate(
        momentId: UUID?,
        imageLoaded: Bool,
        isPrimaryOrFullScreen: Bool,
        appActive: Bool,
        isUnlocked: Bool,
        isObscuredBySheet: Bool,
        visibleFraction: Double,
        now: Date
    ) -> UUID? {
        guard let momentId,
              imageLoaded,
              isPrimaryOrFullScreen,
              appActive,
              isUnlocked,
              !isObscuredBySheet,
              visibleFraction >= 0.60 else {
            reset()
            return nil
        }

        if trackedMomentId != momentId {
            trackedMomentId = momentId
            startedAt = now
            return nil
        }

        guard let start = startedAt else {
            startedAt = now
            return nil
        }

        if now.timeIntervalSince(start) >= requiredSeconds {
            guard qualifiedMomentId != momentId else { return nil }
            qualifiedMomentId = momentId
            return momentId
        }
        return nil
    }
}
