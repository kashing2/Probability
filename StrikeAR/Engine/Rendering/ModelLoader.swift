import Foundation
import Observation
import RealityKit

/// Reads the bundled models. A game never waits for one without end: now and then the system does not answer,
/// and playing with a plain stand-in is better than being stuck before the start.
@MainActor
@Observable
final class ModelLoader {
    static let shared = ModelLoader()

    enum Outcome<Value: Sendable>: Sendable { case done(Value?), late }

    /// What did not arrive in time. Shown in the Simulator, so that a test picture tells what was missing.
    private(set) var late: [String] = []

    @ObservationIgnored private var running: [String: (id: Int, task: Task<Entity?, Never>)] = [:]
    @ObservationIgnored private var lastID = 0
    /// Set after a model stayed away twice, so that the others are not waited for as long.
    @ObservationIgnored private var isStuck = false

    private static let patience = 12.0
    private static let shortPatience = 4.0

    /// A copy of a model, by file name without ending. `nil` when it is missing, broken or does not arrive.
    ///
    /// Whoever asks for a model that is already being read gets it from the same reading.
    func load(_ name: String) async -> Entity? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "usdz") else { return nil }
        for wait in isStuck ? [Self.shortPatience] : [Self.patience, Self.patience] {
            let job = running[name] ?? start(name, url)
            switch await Self.wait(wait, for: { await job.task.value }) {
            case .done(let model):
                isStuck = false
                // The one that was read stays untouched, as several may have asked for it.
                return model?.clone(recursive: true)
            case .late:
                late.append(name)
                if running[name]?.id == job.id { running[name] = nil }
            }
        }
        isStuck = true
        return nil
    }

    /// Something else that is nice to have, but not worth waiting for forever.
    func attempt<Value: Sendable>(_ name: String, within seconds: Double, _ work: @escaping @MainActor () async -> Value?) async -> Value? {
        switch await Self.wait(seconds, for: work) {
        case .done(let value): return value
        case .late:
            late.append(name)
            return nil
        }
    }

    private func start(_ name: String, _ url: URL) -> (id: Int, task: Task<Entity?, Never>) {
        lastID += 1
        let id = lastID
        let task = Task { @MainActor [weak self] () -> Entity? in
            let model = try? await Entity(contentsOf: url)
            if self?.running[name]?.id == id { self?.running[name] = nil }
            return model
        }
        running[name] = (id, task)
        return (id, task)
    }

    /// Lets the work go on by itself when time is up: it may not listen to being cancelled.
    static func wait<Value: Sendable>(_ seconds: Double, for work: @escaping @MainActor () async -> Value?) async -> Outcome<Value> {
        let answer = Answer<Outcome<Value>>()
        return await withCheckedContinuation { continuation in
            answer.continuation = continuation
            let clock = Task { @MainActor in
                try? await Task.sleep(for: .seconds(seconds))
                if !Task.isCancelled { answer.give(.late) }
            }
            Task { @MainActor in
                let value = await work()
                clock.cancel()
                answer.give(.done(value))
            }
        }
    }

    /// Only the first answer counts.
    @MainActor
    private final class Answer<Value: Sendable> {
        var continuation: CheckedContinuation<Value, Never>?

        func give(_ value: Value) {
            continuation?.resume(returning: value)
            continuation = nil
        }
    }
}
