import Combine
import Foundation

/// Coordinates a single active Realtime/polling subscription per couple session.
/// Prevents duplicate subscriptions on tab switches, handles reconnect backfill,
/// and tears down immediately on device revocation or pair disconnect (AC03/AC13).
@MainActor
public final class RealtimeCoordinator: ObservableObject {
    @Published public private(set) var isSubscribed: Bool = false
    @Published public private(set) var activeCoupleId: UUID?
    @Published public private(set) var refreshSequence: Int64 = 0
    public var onRefreshSignal: (() async -> Void)?

    private var pollingTask: Task<Void, Never>?

    public init() {}

    public func attach(coupleId: UUID) {
        if activeCoupleId == coupleId && isSubscribed {
            return // Prevent duplicate subscriptions when switching tabs
        }
        detach()
        activeCoupleId = coupleId
        isSubscribed = true

        // Lightweight delta refresh loop (complements Supabase Realtime change notifications,
        // ensuring zero missed events if socket drops or runs in Core/low-power mode).
        pollingTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(12))
                guard !Task.isCancelled, let self, self.isSubscribed else { break }
                await self.onRefreshSignal?()
                self.refreshSequence &+= 1
            }
        }
    }

    public func detach() {
        pollingTask?.cancel()
        pollingTask = nil
        isSubscribed = false
        activeCoupleId = nil
    }
}
