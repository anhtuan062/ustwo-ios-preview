import Network
import SwiftUI

@MainActor final class ConnectivityMonitor: ObservableObject {
    @Published private(set) var isConnected = false
    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "vn.lexora.connectivity")

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let connected = path.status == .satisfied
            Task { @MainActor [weak self] in self?.isConnected = connected }
        }
        monitor.start(queue: queue)
    }

    deinit { monitor.cancel() }
}
