import Foundation
import Network
import StrikeCore

enum ConnectionFailure: Equatable {
    case closed
    case incompatibleVersion
    /// Usually a wrong room code: the TLS handshake fails before any message is exchanged.
    case handshake
    case unreachable
}

/// One framed, encrypted connection. All callbacks arrive on the main actor.
@MainActor
final class PeerConnection {
    var onReady: (() -> Void)?
    var onEnvelope: ((Envelope) -> Void)?
    var onClosed: ((ConnectionFailure) -> Void)?

    private let connection: NWConnection
    private var decoder = FrameDecoder()
    private var isFinished = false
    private(set) var bytesSent = 0
    private(set) var messagesSent = 0
    private(set) var messagesReceived = 0
    private(set) var bytesReceived = 0

    init(_ connection: NWConnection) { self.connection = connection }

    convenience init(to endpoint: NWEndpoint, roomCode: String) {
        self.init(NWConnection(to: endpoint, using: SecureParameters.make(roomCode: roomCode)))
    }

    func start() {
        connection.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated { self?.handle(state) }
        }
        connection.start(queue: .main)
    }

    func send(_ envelope: Envelope) {
        guard !isFinished, let frame = try? FrameCodec.encode(envelope) else { return }
        bytesSent += frame.count
        messagesSent += 1
        connection.send(content: frame, completion: .contentProcessed { [weak self] error in
            guard error != nil else { return }
            MainActor.assumeIsolated { self?.finish(.closed) }
        })
    }

    /// Lets queued data out before closing.
    func close() {
        guard !isFinished else { return }
        isFinished = true
        onClosed = nil
        let connection = connection
        connection.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    private func handle(_ state: NWConnection.State) {
        switch state {
        case .ready:
            onReady?()
            receive()
        case .waiting(let error), .failed(let error):
            // `waiting` would retry forever; the room session decides when to try again.
            if case .tls = error { finish(.handshake) } else { finish(.unreachable) }
        case .cancelled:
            finish(.closed)
        default:
            break
        }
    }

    private func receive() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, error in
            MainActor.assumeIsolated {
                guard let self, !self.isFinished else { return }
                if let data, !data.isEmpty, !self.decode(data) { return }
                if isComplete || error != nil { self.finish(.closed) } else { self.receive() }
            }
        }
    }

    private func decode(_ data: Data) -> Bool {
        bytesReceived += data.count
        do {
            for envelope in try decoder.append(data) where !isFinished {
                messagesReceived += 1
                onEnvelope?(envelope)
            }
            return !isFinished
        } catch FrameCodec.CodecError.incompatibleVersion {
            // The peer can read our version byte from this frame and show the same message.
            send(Envelope(matchID: 0, sender: 0, sequence: 1, message: .rejected(.incompatibleVersion)))
            finish(.incompatibleVersion)
        } catch {
            finish(.closed)
        }
        return false
    }

    private func finish(_ failure: ConnectionFailure) {
        guard !isFinished else { return }
        isFinished = true
        connection.cancel()
        let callback = onClosed
        onClosed = nil
        callback?(failure)
    }
}
