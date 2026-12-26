import Foundation
import Network
import Observation
import StrikeCore

struct DiscoveredRoom: Identifiable, Hashable {
    var name: String
    var endpoint: NWEndpoint
    var id: String { name }
}

/// Finds rooms advertised on the local network.
@MainActor
@Observable
final class RoomBrowser {
    private(set) var rooms: [DiscoveredRoom] = []
    /// Set when browsing fails, most often because local network access is off.
    private(set) var problem: String?
    @ObservationIgnored private var browser: NWBrowser?

    func start() {
        guard browser == nil else { return }
        let parameters = NWParameters()
        parameters.includePeerToPeer = true
        let browser = NWBrowser(for: .bonjour(type: StrikeProtocol.bonjourType, domain: nil), using: parameters)
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            let found = results.compactMap { result -> DiscoveredRoom? in
                guard case .service(let name, _, _, _) = result.endpoint else { return nil }
                return DiscoveredRoom(name: name, endpoint: result.endpoint)
            }
            MainActor.assumeIsolated { self?.rooms = found.sorted { $0.name < $1.name } }
        }
        browser.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated {
                switch state {
                case .ready: self?.problem = nil
                case .waiting, .failed: self?.problem = "Local network access is unavailable. Check Settings > STRIKE AR > Local Network, and that Wi-Fi is on."
                default: break
                }
            }
        }
        browser.start(queue: .main)
        self.browser = browser
    }

    func stop() {
        browser?.cancel()
        browser = nil
        rooms = []
    }

    static func endpoint(forServiceNamed name: String) -> NWEndpoint {
        .service(name: name, type: StrikeProtocol.bonjourType, domain: "local.", interface: nil)
    }
}

/// Accepts players on the hosting device.
@MainActor
final class RoomListener {
    var onConnection: ((PeerConnection) -> Void)?
    var onAdvertised: ((String) -> Void)?
    var onFailure: ((String) -> Void)?
    private var listener: NWListener?

    func start(name: String, roomCode: String) {
        do {
            let listener = try NWListener(using: SecureParameters.make(roomCode: roomCode))
            listener.service = NWListener.Service(name: name, type: StrikeProtocol.bonjourType)
            listener.newConnectionHandler = { [weak self] connection in
                MainActor.assumeIsolated { self?.onConnection?(PeerConnection(connection)) }
            }
            listener.serviceRegistrationUpdateHandler = { [weak self] change in
                // Bonjour may rename the service when another room has the same name.
                guard case .add(let endpoint) = change, case .service(let actual, _, _, _) = endpoint else { return }
                MainActor.assumeIsolated { self?.onAdvertised?(actual) }
            }
            listener.stateUpdateHandler = { [weak self] state in
                guard case .failed = state else { return }
                MainActor.assumeIsolated { self?.onFailure?("The room could not be advertised. Check local network access and Wi-Fi.") }
            }
            listener.start(queue: .main)
            self.listener = listener
        } catch {
            onFailure?("The room could not be created on this network.")
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }
}
