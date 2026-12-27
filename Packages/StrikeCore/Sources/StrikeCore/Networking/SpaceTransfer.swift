import Foundation

/// One piece of a shared-space update. Updates can be large, so they travel in pieces and
/// never hold up shots. The content is ARKit's own map data and is opaque here.
public struct SpaceChunk: Equatable, Sendable {
    public static let payloadSize = 16 * 1024
    /// 16 MB per update.
    static let maximumCount = 1024
    static let headerSize = 14

    /// Which shared space this belongs to. See `LobbyState.spaceGeneration`.
    public var generation: UInt32
    public var origin: PlayerID
    public var transfer: UInt32
    public var index: UInt16
    public var count: UInt16
    /// Critical updates must arrive; others are dropped when the connection is busy.
    public var isCritical: Bool
    public var payload: Data

    /// Empty when the data is empty or too large.
    public static func split(_ data: Data, generation: UInt32, origin: PlayerID, transfer: UInt32, isCritical: Bool) -> [SpaceChunk] {
        let count = (data.count + payloadSize - 1) / payloadSize
        guard (1...maximumCount).contains(count) else { return [] }
        return (0..<count).map { i in
            SpaceChunk(generation: generation, origin: origin, transfer: transfer, index: UInt16(i), count: UInt16(count),
                       isCritical: isCritical, payload: Data(data.dropFirst(i * payloadSize).prefix(payloadSize)))
        }
    }

    var encoded: Data {
        var data = Data(capacity: Self.headerSize + payload.count)
        func append(_ value: some FixedWidthInteger) { withUnsafeBytes(of: value.bigEndian) { data.append(contentsOf: $0) } }
        append(generation)
        append(origin.rawValue)
        append(transfer)
        append(index)
        append(count)
        append(UInt8(isCritical ? 1 : 0))
        data.append(payload)
        return data
    }

    init(generation: UInt32, origin: PlayerID, transfer: UInt32, index: UInt16, count: UInt16, isCritical: Bool, payload: Data) {
        self.generation = generation
        self.origin = origin
        self.transfer = transfer
        self.index = index
        self.count = count
        self.isCritical = isCritical
        self.payload = payload
    }

    init?(encoded: Data) {
        let bytes = [UInt8](encoded.prefix(Self.headerSize))
        guard bytes.count == Self.headerSize, encoded.count > Self.headerSize else { return nil }
        func number(_ range: Range<Int>) -> UInt32 { bytes[range].reduce(0) { $0 << 8 | UInt32($1) } }
        self.init(generation: number(0..<4), origin: PlayerID(bytes[4]), transfer: number(5..<9),
                  index: UInt16(number(9..<11)), count: UInt16(number(11..<13)), isCritical: bytes[13] == 1,
                  payload: Data(encoded.dropFirst(Self.headerSize)))
        guard index < count, Int(count) <= Self.maximumCount, payload.count <= Self.payloadSize else { return nil }
    }
}

/// Rebuilds updates. Each sender's pieces arrive in order; different senders may interleave.
public struct SpaceAssembler: Sendable {
    private struct Partial {
        var transfer: UInt32
        var next: UInt16
        var data: Data
    }
    private var partials: [PlayerID: Partial] = [:]

    public init() {}

    public mutating func add(_ chunk: SpaceChunk) -> Data? {
        var partial = Partial(transfer: chunk.transfer, next: 0, data: Data())
        if chunk.index > 0 {
            guard let known = partials[chunk.origin], known.transfer == chunk.transfer, known.next == chunk.index else {
                partials[chunk.origin] = nil
                return nil
            }
            partial = known
        }
        partial.data.append(chunk.payload)
        partial.next += 1
        let isComplete = partial.next == chunk.count
        partials[chunk.origin] = isComplete ? nil : partial
        return isComplete ? partial.data : nil
    }
}

/// Outgoing pieces for one connection. Skips whole optional updates while a backlog exists.
public struct SpaceQueue: Sendable {
    private struct Key: Hashable { var origin: PlayerID; var transfer: UInt32 }
    static let optionalBacklog = 8
    private var chunks: [SpaceChunk] = []
    private var skipped: Set<Key> = []

    public init() {}

    public mutating func enqueue(_ chunk: SpaceChunk) {
        let key = Key(origin: chunk.origin, transfer: chunk.transfer)
        if chunk.index == 0, !chunk.isCritical, chunks.count >= Self.optionalBacklog { skipped.insert(key) }
        if skipped.contains(key) {
            if chunk.index + 1 == chunk.count { skipped.remove(key) }
            return
        }
        chunks.append(chunk)
    }

    public mutating func next() -> SpaceChunk? { chunks.isEmpty ? nil : chunks.removeFirst() }
}
