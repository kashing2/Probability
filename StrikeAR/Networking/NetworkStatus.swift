import Network
import Observation

/// Whether this phone is on Wi-Fi, for the main menu. Rooms are reached over the local network only.
@MainActor
@Observable
final class NetworkStatus {
    private(set) var isOnWiFi = false
    @ObservationIgnored private let monitor = NWPathMonitor(requiredInterfaceType: .wifi)

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let isOnWiFi = path.status == .satisfied
            MainActor.assumeIsolated { self?.isOnWiFi = isOnWiFi }
        }
        monitor.start(queue: .main)
    }
}
