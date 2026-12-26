import XCTest
@testable import StrikeCore

final class TrainingTests: XCTestCase {
    private let weapon = WeaponCatalog.standard[.vx4]

    private func aim(_ target: TrainingTarget, at time: TimeInterval) -> Ray {
        Ray(origin: .zero, direction: target.position(at: time))
    }

    func testSpawnsInFrontOfPlayer() {
        var session = TrainingSession(seed: 1)
        XCTAssertTrue(session.update(playerPosition: .zero, playerYaw: 0, now: 0).isEmpty, "Not started")
        session.start(now: 0)
        let spawned = session.update(playerPosition: .zero, playerYaw: 0, now: 0)
        XCTAssertEqual(spawned.count, 4)
        XCTAssertTrue(spawned.allSatisfy { $0.anchor.z < 0 })
    }

    func testDestroyingTargetRecordsStats() {
        var session = TrainingSession(seed: 2)
        session.start(now: 0)
        let target = session.update(playerPosition: .zero, playerYaw: 0, now: 0)[0]
        guard case .hit = session.fire(ray: aim(target, at: 1), weapon: weapon, now: 1) else { return XCTFail() }
        guard case .destroyed(target.id, _) = session.fire(ray: aim(target, at: 1.5), weapon: weapon, now: 1.5) else { return XCTFail() }
        XCTAssertEqual(session.fire(ray: Ray(origin: .zero, direction: Vec3(0, 0, 1)), weapon: weapon, now: 2), .miss)
        XCTAssertEqual(session.stats.accuracy, 2.0 / 3, accuracy: 1e-9)
        XCTAssertEqual(session.stats.averageReaction, 1.5)
        XCTAssertEqual(session.targets.count, 3)
    }

    func testTimerPauseAndFinish() {
        var session = TrainingSession(duration: 10, seed: 3)
        session.start(now: 0)
        session.pause(now: 4)
        XCTAssertEqual(session.remaining(now: 50), 6)
        session.resume(now: 50)
        XCTAssertEqual(session.remaining(now: 52), 4)
        XCTAssertTrue(session.isFinished(now: 56))
        XCTAssertEqual(session.fire(ray: Ray(origin: .zero, direction: Vec3(0, 0, -1)), weapon: weapon, now: 57), .miss)
        XCTAssertEqual(session.stats.shots, 0)
    }

    func testReloadTiming() {
        var session = TrainingSession(seed: 4)
        session.noteEmptyOrReloading(now: 1)
        session.noteEmptyOrReloading(now: 2)
        session.noteReady(now: 4)
        XCTAssertEqual(session.stats.averageReload, 3)
    }

    func testRaySphere() {
        let ray = Ray(origin: .zero, direction: Vec3(0, 0, -2))
        XCTAssertEqual(ray.distance(toSphereAt: Vec3(0, 0, -5), radius: 1) ?? 0, 4, accuracy: 1e-9)
        XCTAssertNil(ray.distance(toSphereAt: Vec3(0, 0, 5), radius: 1))
        XCTAssertNil(ray.distance(toSphereAt: Vec3(2, 0, -5), radius: 1))
    }
}
