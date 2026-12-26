import Foundation

/// Estimates the host clock from ping/pong round trips, trusting the fastest recent sample
/// because it has the least queueing error.
public struct ClockSync: Sendable {
    private struct Sample {
        var offset: TimeInterval
        var roundTrip: TimeInterval
    }

    private var samples: [Sample] = []
    private let capacity = 12
    public private(set) var smoothedRoundTrip: TimeInterval?

    public init() {}

    public mutating func record(sentAt: TimeInterval, hostTime: TimeInterval, receivedAt: TimeInterval) {
        let roundTrip = receivedAt - sentAt
        guard roundTrip >= 0, roundTrip < 5 else { return }
        samples.append(Sample(offset: hostTime - (sentAt + roundTrip / 2), roundTrip: roundTrip))
        if samples.count > capacity { samples.removeFirst() }
        smoothedRoundTrip = smoothedRoundTrip.map { $0 * 0.8 + roundTrip * 0.2 } ?? roundTrip
    }

    public var isSynchronized: Bool { !samples.isEmpty }
    /// Host time minus local time.
    public var offset: TimeInterval { samples.min { $0.roundTrip < $1.roundTrip }?.offset ?? 0 }
    public func hostTime(local: TimeInterval) -> TimeInterval { local + offset }
    public func localTime(host: TimeInterval) -> TimeInterval { host - offset }
}

public enum NetworkQuality: String, Sendable {
    case excellent, good, poor, lost

    public init(roundTrip: TimeInterval?, silence: TimeInterval) {
        guard silence < 3, let roundTrip else { self = .lost; return }
        switch roundTrip {
        case ..<0.06: self = .excellent
        case ..<0.15: self = .good
        default: self = .poor
        }
    }
}
