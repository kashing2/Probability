#if canImport(CoreGraphics)
import CoreGraphics
#endif
import XCTest
@testable import StrikeCore

enum Figures {
    /// Upright person facing the camera; `height` is torso length in tracking units.
    static func pose(x: Double, y: Double = 0.5, height: Double = 0.24, confidence: Double = 0.9) -> BodyPose {
        let offsets: [BodyJoint: (Double, Double)] = [
            .leftShoulder: (0.35, -0.5), .rightShoulder: (-0.35, -0.5), .leftElbow: (0.5, 0), .rightElbow: (-0.5, 0),
            .leftWrist: (0.55, 0.45), .rightWrist: (-0.55, 0.45), .leftHip: (0.25, 0.5), .rightHip: (-0.25, 0.5),
            .leftKnee: (0.27, 1.3), .rightKnee: (-0.27, 1.3), .leftAnkle: (0.28, 2.1), .rightAnkle: (-0.28, 2.1)
        ]
        return BodyPose(joints: offsets.mapValues {
            JointSample(position: CGPoint(x: x + $0.0 * height, y: y + $0.1 * height), confidence: confidence)
        })
    }

    /// A phone held in front of the chest of a person standing at `x`. The default distance matches
    /// the default torso height.
    static func phone(_ player: UInt8, x: Double, y: Double = 0.48, distance: Double = 2) -> PhoneSighting {
        PhoneSighting(player: PlayerID(player), point: CGPoint(x: x, y: y), distance: distance, focal: 1)
    }

    static func color(_ r: Double, _ g: Double, _ b: Double) -> ColorSignature {
        ColorSignature(samples: Array(repeating: (r: r, g: g, b: b), count: 32))!
    }
}

final class TrackingTests: XCTestCase {
    private let center = CGPoint(x: 0.6, y: 0.5)

    private func tracker() -> PlayerTracker {
        var t = PlayerTracker()
        t.register(players: [PlayerID(1), PlayerID(2), PlayerID(3)], localPlayer: PlayerID(1))
        return t
    }

    /// Three sightings are enough evidence.
    private func identified(_ t: inout PlayerTracker, player: UInt8 = 2, x: Double = 0.6, from time: Double = 0) -> TrackingSnapshot {
        for i in 0..<2 {
            _ = t.update(detections: [PersonDetection(pose: Figures.pose(x: x))], phones: [Figures.phone(player, x: x)], timestamp: time + Double(i) * 0.08)
        }
        return t.update(detections: [PersonDetection(pose: Figures.pose(x: x))], phones: [Figures.phone(player, x: x)], timestamp: time + 0.16)
    }

    func testUnknownPersonIsNeverATarget() {
        var t = tracker()
        let snapshot = t.update(detections: [PersonDetection(pose: Figures.pose(x: 0.6))], phones: [], timestamp: 1)
        XCTAssertEqual(snapshot.people.first?.identity, .unknown)
        XCTAssertEqual(HitResolver().resolve(reticle: center, snapshot: snapshot, now: 1), .unidentifiedTarget)
    }

    func testPhoneIdentifiesAfterRepeatedSightings() {
        var t = tracker()
        let first = t.update(detections: [PersonDetection(pose: Figures.pose(x: 0.6))], phones: [Figures.phone(2, x: 0.6)], timestamp: 0)
        guard case .tentative = first.people[0].identity else { return XCTFail("One sighting must not be enough") }
        XCTAssertEqual(first.linkedPlayers, [PlayerID(2)])
        XCTAssertEqual(HitResolver().resolve(reticle: center, snapshot: first, now: 0), .unidentifiedTarget)
        let later = identified(&t, from: 0.08)
        guard case .hit(let claim) = HitResolver().resolve(reticle: center, snapshot: later, now: 0.3) else { return XCTFail("Expected a hit") }
        XCTAssertEqual(claim.target, PlayerID(2))
        XCTAssertEqual(claim.zone, .torso)
    }

    private func identity(of detection: PersonDetection, phones: [PhoneSighting]) -> TrackIdentity {
        var t = tracker()
        var s = TrackingSnapshot.empty
        for i in 0..<8 { s = t.update(detections: [detection], phones: phones, timestamp: Double(i) * 0.08) }
        return s.people[0].identity
    }

    func testUnregisteredAndOwnPhonesIgnored() {
        for player: UInt8 in [5, 1] {
            XCTAssertEqual(identity(of: PersonDetection(pose: Figures.pose(x: 0.6)), phones: [Figures.phone(player, x: 0.6)]), .unknown)
        }
    }

    func testPhoneMustBeWithinReachAndAtTheBodysDistance() {
        let person = PersonDetection(pose: Figures.pose(x: 0.6))
        XCTAssertEqual(identity(of: person, phones: [Figures.phone(2, x: 1.3)]), .unknown, "Beside the body")
        XCTAssertEqual(identity(of: person, phones: [Figures.phone(2, x: 0.6, distance: 6)]), .unknown, "A bystander in front of a player")
        XCTAssertEqual(identity(of: person, phones: [PhoneSighting(player: PlayerID(2), point: nil, distance: -2, focal: 1)]), .unknown, "Behind the camera")
        let measured = PersonDetection(pose: Figures.pose(x: 0.6), depth: 3.2)
        XCTAssertEqual(identity(of: measured, phones: [Figures.phone(2, x: 0.6)]), .unknown, "Measured depth is stricter than the size estimate")
        for y in [0.36, 0.48, 0.6] {
            XCTAssertEqual(identity(of: person, phones: [Figures.phone(2, x: 0.6, y: y)]).playerID, PlayerID(2), "Phone held at \(y)")
        }
    }

    func testPhoneBetweenTwoPeopleIdentifiesNeither() {
        var t = tracker()
        var s = TrackingSnapshot.empty
        for i in 0..<8 {
            s = t.update(detections: [PersonDetection(pose: Figures.pose(x: 0.45)), PersonDetection(pose: Figures.pose(x: 0.75))],
                         phones: [Figures.phone(2, x: 0.6)], timestamp: Double(i) * 0.08)
        }
        XCTAssertTrue(s.people.allSatisfy { $0.identity == .unknown })
    }

    func testNeighboursAreToldApart() {
        var t = tracker()
        var s = TrackingSnapshot.empty
        for i in 0..<8 {
            s = t.update(detections: [PersonDetection(pose: Figures.pose(x: 0.45)), PersonDetection(pose: Figures.pose(x: 0.8))],
                         phones: [Figures.phone(2, x: 0.45), Figures.phone(3, x: 0.8)], timestamp: Double(i) * 0.08)
        }
        let byPosition = s.people.sorted { $0.pose.torsoCenter!.x < $1.pose.torsoCenter!.x }
        XCTAssertEqual(byPosition.map(\.identity.playerID), [PlayerID(2), PlayerID(3)])
    }

    func testIdentityIsLostWhenThePhoneIsElsewhere() {
        var t = tracker()
        for i in 0..<4 { _ = identified(&t, from: Double(i) * 0.24) }
        var s = TrackingSnapshot.empty
        for i in 0..<3 {
            s = t.update(detections: [PersonDetection(pose: Figures.pose(x: 0.6))], phones: [Figures.phone(2, x: 1.3)], timestamp: 0.96 + Double(i) * 0.08)
        }
        if case .identified = s.people[0].identity { XCTFail("The player walked away from this body") }
    }

    func testIdentitySurvivesShortSignalLossThenExpires() {
        var t = tracker()
        for i in 0..<4 { _ = identified(&t, from: Double(i) * 0.24) }
        var time = 0.88
        func advance(to end: Double) -> TrackIdentity {
            var identity = TrackIdentity.unknown
            while time < end {
                time += 0.08
                identity = t.update(detections: [PersonDetection(pose: Figures.pose(x: 0.6))], phones: [], timestamp: time).people[0].identity
            }
            return identity
        }
        guard case .identified = advance(to: 1.5) else { return XCTFail("Should bridge half a second without a position") }
        let late = advance(to: 6)
        if case .identified = late { XCTFail("Identity must decay") }
        XCTAssertEqual(advance(to: 24), .unknown)
    }

    func testOverlapInvalidatesBothPlayersUntilPhonesTellThemApart() {
        var t = tracker()
        for i in 0..<4 {
            let time = Double(i) * 0.08 - 0.08
            _ = t.update(detections: [PersonDetection(pose: Figures.pose(x: 0.4)), PersonDetection(pose: Figures.pose(x: 0.8))],
                         phones: [Figures.phone(2, x: 0.4), Figures.phone(3, x: 0.8)], timestamp: time)
        }
        var snapshot = TrackingSnapshot.empty
        for i in 1...10 {
            let shift = Double(i) * 0.018
            snapshot = t.update(detections: [PersonDetection(pose: Figures.pose(x: 0.4 + shift)), PersonDetection(pose: Figures.pose(x: 0.8 - shift))],
                                phones: [], timestamp: 0.16 + Double(i) * 0.08)
        }
        XCTAssertTrue(snapshot.people.allSatisfy { $0.identity == .ambiguous })
        XCTAssertEqual(HitResolver().resolve(reticle: center, snapshot: snapshot, now: snapshot.timestamp), .ambiguousTarget)
        for i in 1...10 {
            let shift = 0.18 - Double(i) * 0.018
            snapshot = t.update(detections: [PersonDetection(pose: Figures.pose(x: 0.4 + shift)), PersonDetection(pose: Figures.pose(x: 0.8 - shift))],
                                phones: [], timestamp: 1 + Double(i) * 0.08)
        }
        XCTAssertTrue(snapshot.people.allSatisfy { $0.identity.playerID == nil }, "Separation alone must not restore identity")
        for i in 1...4 {
            snapshot = t.update(detections: [PersonDetection(pose: Figures.pose(x: 0.4)), PersonDetection(pose: Figures.pose(x: 0.8))],
                                phones: [Figures.phone(2, x: 0.4), Figures.phone(3, x: 0.8)], timestamp: 1.8 + Double(i) * 0.08)
        }
        XCTAssertEqual(Set(snapshot.people.compactMap(\.identity.playerID)), [PlayerID(2), PlayerID(3)])
    }

    func testTrackExpiresAndIdentityDoesNotTransfer() {
        var t = tracker()
        _ = identified(&t)
        let gap = t.update(detections: [], phones: [], timestamp: 0.4)
        XCTAssertEqual(gap.people.count, 1)
        XCTAssertEqual(HitResolver().resolve(reticle: center, snapshot: gap, now: 0.4), .miss, "Unseen bodies cannot be hit")
        XCTAssertTrue(t.update(detections: [], phones: [], timestamp: 0.8).people.isEmpty)
        let back = t.update(detections: [PersonDetection(pose: Figures.pose(x: 0.6))], phones: [], timestamp: 0.9)
        XCTAssertEqual(back.people[0].identity, .unknown)
    }

    func testClothingColorChangeRevokesIdentity() {
        var t = tracker()
        let red = Figures.color(0.9, 0.1, 0.1), blue = Figures.color(0.1, 0.1, 0.9)
        for i in 0..<3 {
            _ = t.update(detections: [PersonDetection(pose: Figures.pose(x: 0.6), color: red)], phones: [Figures.phone(2, x: 0.6)], timestamp: Double(i) * 0.08)
        }
        let s = t.update(detections: [PersonDetection(pose: Figures.pose(x: 0.6), color: blue)], phones: [], timestamp: 0.24)
        XCTAssertEqual(s.people[0].identity, .unknown)
        XCTAssertEqual(red.similarity(to: red), 1, accuracy: 1e-9)
    }

    func testDuplicateDetectionsCollapse() {
        var t = tracker()
        let s = t.update(detections: [PersonDetection(pose: Figures.pose(x: 0.6)), PersonDetection(pose: Figures.pose(x: 0.603, confidence: 0.6))], phones: [], timestamp: 0)
        XCTAssertEqual(s.people.count, 1)
    }

    func testStaleSnapshotRejected() {
        var t = tracker()
        let s = identified(&t)
        XCTAssertEqual(HitResolver().resolve(reticle: center, snapshot: s, now: 0.5), .trackingUnavailable)
        XCTAssertEqual(HitResolver().resolve(reticle: center, snapshot: .empty, now: 0.5), .trackingUnavailable)
    }

    func testObstacleInFrontBlocksHit() {
        var t = tracker()
        var s = TrackingSnapshot.empty
        for i in 0..<3 {
            s = t.update(detections: [PersonDetection(pose: Figures.pose(x: 0.6), depth: 5)], phones: [Figures.phone(2, x: 0.6, distance: 4.7)], timestamp: Double(i) * 0.08)
        }
        XCTAssertEqual(HitResolver().resolve(reticle: center, snapshot: s, reticleDepth: 2, now: 0.2), .obstructed)
        guard case .hit = HitResolver().resolve(reticle: center, snapshot: s, reticleDepth: 4.9, now: 0.2) else { return XCTFail() }
    }

    private func person(_ id: Int, x: Double, height: Double = 0.24, player: UInt8? = 2, seen: Double = 0, velocity: Double = 0) -> TrackedPerson {
        TrackedPerson(id: id, pose: Figures.pose(x: x, height: height), velocity: CGPoint(x: velocity, y: 0), confidence: 0.9,
                      identity: player.map { .identified(PlayerID($0), confidence: 0.9) } ?? .unknown, lastSeen: seen, distance: nil)
    }

    private func resolve(_ people: [TrackedPerson], x: Double = 0.6, y: Double = 0.5, tolerance: Double = HitResolver.standardTolerance) -> ShotResolution {
        HitResolver().resolve(reticle: CGPoint(x: x, y: y), snapshot: TrackingSnapshot(timestamp: 0, people: people, phones: []), tolerance: tolerance, now: 0)
    }

    private func isHit(_ resolution: ShotResolution, on player: UInt8 = 2) -> Bool {
        if case .hit(let claim) = resolution { claim.target == PlayerID(player) } else { false }
    }

    func testEdgeOfTheBodyCounts() {
        // Between the arm and the torso, and just outside the arm.
        for x in [0.6 + 0.24 * 0.72, 0.6 - 0.24 * 0.72] {
            XCTAssertTrue(isHit(resolve([person(1, x: 0.6)], x: x)))
            XCTAssertEqual(resolve([person(1, x: 0.6)], x: x, tolerance: 0), .miss)
        }
        XCTAssertEqual(resolve([person(1, x: 0.6)], x: 0.6 + 0.24 * 1.1), .miss)
        XCTAssertTrue(isHit(resolve([person(1, x: 0.6, height: 0.04)], x: 0.6 + 0.04 * 0.85)), "Far away the joints are less exact")
    }

    func testHeadIsNamedInsteadOfMissed() {
        XCTAssertEqual(resolve([person(1, x: 0.6)], y: 0.5 - 0.24 * 0.95), .headArea)
        XCTAssertEqual(resolve([person(1, x: 0.6)], y: 0.5 - 0.24 * 0.95, tolerance: 1), .headArea, "No tolerance reaches the head")
    }

    func testNearestPersonIsTheTarget() {
        let front = person(1, x: 0.6), far = person(2, x: 0.62, height: 0.12, player: 3)
        XCTAssertTrue(isHit(resolve([far, front])))
        XCTAssertEqual(resolve([person(1, x: 0.6, player: nil), far]), .unidentifiedTarget, "A bystander in front blocks the shot")
        XCTAssertEqual(resolve([front, person(2, x: 0.62, player: 3)]), .ambiguousTarget)
    }

    func testSomeoneInTheBackgroundDoesNotEraseIdentity() {
        var t = tracker()
        var s = TrackingSnapshot.empty
        for i in 0..<6 {
            s = t.update(detections: [PersonDetection(pose: Figures.pose(x: 0.6)), PersonDetection(pose: Figures.pose(x: 0.62, y: 0.45, height: 0.1))],
                         phones: [Figures.phone(2, x: 0.6)], timestamp: Double(i) * 0.05)
        }
        XCTAssertTrue(isHit(HitResolver().resolve(reticle: center, snapshot: s, now: s.timestamp)))
    }

    func testOneBadPhoneFrameKeepsIdentity() {
        var t = tracker()
        for i in 0..<3 { _ = identified(&t, from: Double(i) * 0.24) }
        let s = t.update(detections: [PersonDetection(pose: Figures.pose(x: 0.6))], phones: [Figures.phone(2, x: 1.3)], timestamp: 0.72)
        XCTAssertTrue(isHit(HitResolver().resolve(reticle: center, snapshot: s, now: 0.72)))
    }

    // MARK: Shots during movement

    /// A body crossing the picture at `speed`, detected every `interval` with `delay` until the result is known.
    private func fireWhileMoving(speed: Double, at fired: Double, offset: Double = 0, interval: Double = 0.05, delay: Double = 0.1) -> ShotResolution? {
        var queue = ShotQueue()
        var result: ShotResolution?
        let x = { (time: Double) in 0.6 + (time - fired) * speed }
        for i in 0..<120 {
            let now = Double(i) * 0.01
            let captured = ((now - delay) / interval).rounded(.down) * interval
            if captured >= 0 {
                queue.record(TrackingSnapshot(timestamp: captured, people: [person(1, x: x(captured), seen: captured)], phones: []))
            }
            if abs(now - fired) < 0.001 {
                queue.add(.shot(AimedShot(id: 1, weapon: .vx4, firedAt: now, pictureTime: now, reticle: CGPoint(x: 0.6 + offset, y: 0.5))))
            }
            for case .shot(_, let resolution) in queue.drain(now: now) { result = resolution }
        }
        return result
    }

    func testAimIsJudgedAgainstThePictureOnScreen() throws {
        // 1.6 picture heights a second: a brisk turn. The newest result is up to 0.15 s old, so the
        // body is still 0.2 away from the reticle there.
        XCTAssertEqual(resolve([person(1, x: 0.4)]), .miss, "What comparing with the newest result alone would say")
        for fired in stride(from: 0.5, through: 0.56, by: 0.01) {
            XCTAssertTrue(isHit(try XCTUnwrap(fireWhileMoving(speed: 1.6, at: fired))), "\(fired)")
            XCTAssertEqual(fireWhileMoving(speed: 1.6, at: fired, offset: 0.4), .miss)
        }
    }

    func testShotIsDecidedEvenWhenTrackingStops() {
        var queue = ShotQueue()
        queue.record(TrackingSnapshot(timestamp: 0, people: [person(1, x: 0.9)], phones: []))
        let shot = AimedShot(id: 1, weapon: .vx4, firedAt: 0.1, pictureTime: 0.1, reticle: center)
        queue.add(.shot(shot))
        queue.add(.reloadStarted(.vx4, at: 0.15))
        XCTAssertEqual(queue.drain(now: 0.2), [], "The reload may not overtake the shot")
        XCTAssertEqual(queue.drain(now: 0.36), [.shot(shot, .trackingUnavailable), .reloadStarted(.vx4, at: 0.15)])
        XCTAssertEqual(queue.drain(now: 0.4), [])
    }

    func testDroppedDetectionStillCounts() {
        var queue = ShotQueue()
        queue.record(TrackingSnapshot(timestamp: 0.05, people: [person(1, x: 0.6, seen: 0.05)], phones: []))
        queue.record(TrackingSnapshot(timestamp: 0.1, people: [person(1, x: 0.6, seen: 0.05)], phones: []))
        let shot = AimedShot(id: 1, weapon: .vx4, firedAt: 0.12, pictureTime: 0.1, reticle: center)
        XCTAssertTrue(isHit(queue.preview(shot, now: 0.12)))
        queue.record(TrackingSnapshot(timestamp: 0.4, people: [person(1, x: 0.6, seen: 0.05)], phones: []))
        XCTAssertEqual(queue.preview(shot, now: 0.4), .miss)
    }

    func testUnknownPersonStaysUnknownWhileMoving() {
        let before = TrackingSnapshot(timestamp: 0, people: [person(1, x: 0.5, player: nil)], phones: [])
        let after = TrackingSnapshot(timestamp: 0.1, people: [person(1, x: 0.7, player: nil, seen: 0.1)], phones: [])
        let middle = ShotQueue.between(before, after, at: 0.05)
        XCTAssertEqual(Double(middle.people[0].pose.torsoCenter!.x), 0.6, accuracy: 1e-9)
        XCTAssertEqual(HitResolver().resolve(reticle: center, snapshot: middle, now: 0.05), .unidentifiedTarget)
    }

    func testHeadIsExcludedAndLimbsScore() {
        let pose = Figures.pose(x: 0.6)
        XCTAssertNil(HitRegionBuilder.zone(at: CGPoint(x: 0.6, y: 0.5 - 0.24 * 0.95), pose: pose))
        XCTAssertEqual(HitRegionBuilder.zone(at: CGPoint(x: 0.6 + 0.24 * 0.27, y: 0.5 + 0.24 * 1.3), pose: pose), .leg)
        XCTAssertEqual(HitRegionBuilder.zone(at: CGPoint(x: 0.6 + 0.24 * 0.54, y: 0.5 + 0.24 * 0.3), pose: pose), .arm)
        var raised = pose
        raised.joints[.leftWrist] = JointSample(position: CGPoint(x: 0.6, y: 0.5 - 0.24 * 0.9), confidence: 1)
        XCTAssertNil(HitRegionBuilder.zone(at: CGPoint(x: 0.6, y: 0.5 - 0.24 * 0.9), pose: raised), "An arm in front of the face stays excluded")
    }
}

/// A seated player whose chest is hidden behind the tablet they hold.
final class HiddenTorsoTests: XCTestCase {
    private func run(_ poses: [BodyPose], phone: PhoneSighting, frames: Int = 6) -> TrackingSnapshot {
        var t = PlayerTracker()
        t.register(players: [PlayerID(1), PlayerID(2)], localPlayer: PlayerID(1))
        var s = TrackingSnapshot.empty
        for i in 0..<frames { s = t.update(detections: poses.map { PersonDetection(pose: $0) }, phones: [phone], timestamp: Double(i) * 0.08) }
        return s
    }

    private func resolve(_ s: TrackingSnapshot, _ x: Double, _ y: Double) -> ShotResolution {
        HitResolver().resolve(reticle: CGPoint(x: x, y: y), snapshot: s, now: s.timestamp)
    }

    private func keeping(_ joints: Set<BodyJoint>, of pose: BodyPose) -> BodyPose { BodyPose(joints: pose.joints.filter { joints.contains($0.key) }) }

    private var seated: BodyPose { keeping([.leftElbow, .rightElbow, .leftWrist, .rightWrist, .leftKnee, .rightKnee], of: Figures.pose(x: 0.6)) }
    private let tablet = Figures.phone(2, x: 0.62, y: 0.46)

    func testPlayerBehindATabletCanBeHit() {
        let s = run([seated], phone: tablet)
        guard case .hit(let claim) = resolve(s, 0.6, 0.55) else { return XCTFail("Got \(resolve(s, 0.6, 0.55))") }
        XCTAssertEqual(claim.target, PlayerID(2))
        XCTAssertEqual(claim.zone, .torso)
        XCTAssertEqual(resolve(s, 0.6, 0.3), .headArea, "The head stays excluded")
        XCTAssertEqual(resolve(s, 0.95, 0.55), .miss)
    }

    func testFoldedTorsoIsRestored() {
        var folded = Figures.pose(x: 0.6)
        for hip in [BodyJoint.leftHip, .rightHip] { folded.joints[hip]?.position.y = 0.45 }
        guard case .hit = resolve(run([folded], phone: tablet), 0.6, 0.55) else { return XCTFail() }
    }

    func testNeighbourWithoutPhoneIsNotHit() {
        let s = run([seated, Figures.pose(x: 0.95)], phone: tablet)
        guard case .hit = resolve(s, 0.6, 0.55) else { return XCTFail("Got \(resolve(s, 0.6, 0.55))") }
        XCTAssertEqual(resolve(s, 0.95, 0.5), .unidentifiedTarget)
    }

    func testNothingVisibleMeansNoTarget() {
        XCTAssertTrue(run([], phone: tablet).people.isEmpty, "A player behind a wall")
        var measured = tablet
        measured.visibleDistance = 1.2
        XCTAssertTrue(run([], phone: measured).people.isEmpty, "Something nearer hides the tablet")
        measured.visibleDistance = 2.05
        guard case .hit = resolve(run([], phone: measured), 0.62, 0.6) else { return XCTFail("The tablet itself is visible") }
    }

    func testArmsWithoutAPhoneStayUnknown() {
        XCTAssertTrue(run([seated], phone: Figures.phone(2, x: 1.2)).people.isEmpty)
    }
}

final class CoordinateMapperTests: XCTestCase {
    /// iPhone 15 Pro Max landscape points against a 4:3 camera image.
    private let mapper = CoordinateMapper(imageSize: CGSize(width: 1920, height: 1440), viewSize: CGSize(width: 932, height: 430), orientation: .sensorNative)

    func testCentersCoincide() {
        let tracking = mapper.tracking(fromVision: CGPoint(x: 0.5, y: 0.5))
        let screen = mapper.screen(fromTracking: tracking)
        XCTAssertEqual(Double(screen.x), 466, accuracy: 1e-6)
        XCTAssertEqual(Double(screen.y), 215, accuracy: 1e-6)
    }

    func testAspectFillCropsVertically() {
        XCTAssertEqual(Double(mapper.screen(fromTracking: CGPoint(x: 0, y: 0.5)).x), 0, accuracy: 1e-6)
        XCTAssertLessThan(Double(mapper.screen(fromTracking: CGPoint(x: 0, y: 0)).y), 0)
    }

    func testVisionYAxisIsFlipped() {
        XCTAssertEqual(Double(mapper.tracking(fromVision: CGPoint(x: 0, y: 1)).y), 0, accuracy: 1e-9)
        let r = mapper.tracking(fromVision: CGRect(x: 0.25, y: 0.1, width: 0.5, height: 0.2))
        XCTAssertEqual(Double(r.minY), 0.7, accuracy: 1e-9)
        XCTAssertEqual(Double(r.width), 0.5 * 4 / 3, accuracy: 1e-9)
    }

    func testScreenRoundTrip() {
        let p = CGPoint(x: 123, y: 321)
        let back = mapper.screen(fromTracking: mapper.tracking(fromScreen: p))
        XCTAssertEqual(Double(back.x), 123, accuracy: 1e-6)
        XCTAssertEqual(Double(back.y), 321, accuracy: 1e-6)
    }

    func testSensorRotation() {
        let flipped = CoordinateMapper(imageSize: mapper.imageSize, viewSize: mapper.viewSize, orientation: .rotated180)
        let p = CGPoint(x: 0, y: 0.25)
        XCTAssertEqual(Double(mapper.sensor(fromTracking: p).y), 0.25, accuracy: 1e-9)
        XCTAssertEqual(Double(flipped.sensor(fromTracking: p).x), 1, accuracy: 1e-9)
        XCTAssertEqual(Double(flipped.sensor(fromTracking: p).y), 0.75, accuracy: 1e-9)
    }
}

final class PhoneLocatorTests: XCTestCase {
    private let lens = CameraLens(focal: 1, center: CGPoint(x: 2.0 / 3, y: 0.5), aspect: 4.0 / 3, orientation: .sensorNative)
    private let space = UUID()

    private func pose(_ x: Double = 0) -> PhonePose { PhonePose(space: space, world: Vec3(x, 0, 0), camera: Vec3(0.5, 0.5, -2)) }

    func testLensMatchesTheSimulatedCameraInBothOrientations() throws {
        let p = try XCTUnwrap(lens.project(Vec3(0.5, 0.5, -2)))
        XCTAssertEqual(Double(p.x), 2.0 / 3 + 0.25, accuracy: 1e-9)
        XCTAssertEqual(Double(p.y), 0.25, accuracy: 1e-9)
        var rotated = lens
        rotated.orientation = .rotated180
        let q = try XCTUnwrap(rotated.project(Vec3(0.5, 0.5, -2)))
        XCTAssertEqual(Double(q.x), 2.0 / 3 - 0.25, accuracy: 1e-9)
        XCTAssertEqual(Double(q.y), 0.75, accuracy: 1e-9)
        XCTAssertNil(lens.project(Vec3(0, 0, 2)))
    }

    func testFrozenUnknownAndInvalidPhonesAreDropped() {
        var locator = PhoneLocator()
        XCTAssertTrue(locator.locate([pose()], lens: lens, at: 0).isEmpty)
        locator.register([PlayerID(2): space])
        XCTAssertEqual(locator.locate([pose()], lens: lens, at: 1).first?.distance, 2)
        XCTAssertEqual(locator.locate([pose()], lens: lens, at: 2.5).count, 1)
        XCTAssertTrue(locator.locate([pose()], lens: lens, at: 3.1).isEmpty)
        XCTAssertEqual(locator.locate([pose(0.01)], lens: lens, at: 3.2).count, 1)
        XCTAssertTrue(locator.locate([pose(.nan)], lens: lens, at: 3.3).isEmpty)
    }

    func testTwoPlayersClaimingOnePhoneAreBothRefused() {
        var locator = PhoneLocator()
        locator.register([PlayerID(2): space, PlayerID(3): space])
        XCTAssertTrue(locator.locate([pose()], lens: lens, at: 0).isEmpty)
    }
}

final class SkeletonSmootherTests: XCTestCase {
    private func snapshot(x: Double, at time: TimeInterval, speed: Double = 0, confidence: Double = 0.9) -> TrackingSnapshot {
        let pose = BodyPose(joints: [.leftWrist: JointSample(position: CGPoint(x: x, y: 0.5), confidence: confidence)])
        return TrackingSnapshot(timestamp: time, people: [TrackedPerson(id: 1, pose: pose, velocity: CGPoint(x: speed, y: 0), confidence: 1,
                                                                        identity: .unknown, lastSeen: time, distance: nil)], phones: [])
    }

    func testJointsGlideInsteadOfJumping() throws {
        var smoother = SkeletonSmoother()
        XCTAssertEqual(smoother.update(snapshot(x: 0.2, at: 1), now: 1).first?.joints[.leftWrist]?.x, 0.2)
        let next = snapshot(x: 0.4, at: 1.02)
        let x = try XCTUnwrap(smoother.update(next, now: 1.02).first?.joints[.leftWrist]?.x)
        XCTAssertTrue((0.25...0.35).contains(x), "\(x)")
        for i in 1...10 { _ = smoother.update(next, now: 1.02 + Double(i) / 60) }
        XCTAssertEqual(try XCTUnwrap(smoother.update(next, now: 1.2).first?.joints[.leftWrist]?.x), 0.4, accuracy: 0.005)
    }

    func testMovesAlongWithTheBodyAndHidesLostOrDoubtfulJoints() throws {
        var smoother = SkeletonSmoother()
        let moving = snapshot(x: 0.2, at: 1, speed: 1)
        XCTAssertEqual(try XCTUnwrap(smoother.update(moving, now: 1.1).first?.joints[.leftWrist]?.x), 0.3, accuracy: 1e-9)
        XCTAssertTrue(smoother.update(moving, now: 1.5).isEmpty)
        XCTAssertEqual(smoother.update(snapshot(x: 0.2, at: 2, confidence: 0.1), now: 2).first?.joints, [:])
    }
}

final class DamageDirectionTests: XCTestCase {
    func testAnglesAreClockwiseFromStraightAhead() {
        func angle(_ x: Double, _ z: Double, yaw: Double = 0) -> Double {
            DamageDirections.clockwiseAngle(from: Vec3(0, 1.5, 0), yaw: yaw, to: Vec3(x, 1, z)) * 180 / .pi
        }
        XCTAssertEqual(angle(0, -3), 0, accuracy: 1e-9)
        XCTAssertEqual(angle(3, 0), 90, accuracy: 1e-9)
        XCTAssertEqual(angle(-3, 0), -90, accuracy: 1e-9)
        XCTAssertEqual(abs(angle(0, 3)), 180, accuracy: 1e-9)
        // After turning left by 90 degrees, a player on the old left is in front.
        XCTAssertEqual(angle(-3, 0, yaw: .pi / 2), 0, accuracy: 1e-9)
    }

    func testHintsPointUpAndDownAsWell() {
        let eye = Vec3(0, 1.5, 0)
        func degrees(_ target: Vec3, yaw: Double = 0, pitch: Double = 0) -> Double {
            Viewpoint(position: eye, yaw: yaw, pitch: pitch).bearing(to: target).screenAngle * 180 / .pi
        }
        // On the ceiling and on the floor, straight ahead.
        XCTAssertEqual(degrees(Vec3(0, 3, -1)), 0, accuracy: 1e-9)
        XCTAssertEqual(abs(degrees(Vec3(0, 0, -1))), 180, accuracy: 1e-9)
        // Level with a phone that points at the floor: up.
        XCTAssertEqual(degrees(Vec3(0, 1.5, -2), pitch: -1), 0, accuracy: 1e-9)
        // To the right and higher: between up and right.
        XCTAssert((1.0...89.0).contains(degrees(Vec3(2, 3, -2))))
        XCTAssert((-179.0 ... -91.0).contains(degrees(Vec3(-2, 0, -2))))
        // Behind and lower: still turn round, not look at the feet.
        XCTAssertEqual(abs(degrees(Vec3(0.2, 1.0, 3))), 90, accuracy: 12)
        let bearing = Viewpoint(position: eye).bearing(to: Vec3(0, 0, -1))
        XCTAssertEqual(bearing.level, .below)
        XCTAssertFalse(bearing.isInView)
        XCTAssertTrue(Viewpoint(position: eye).bearing(to: Vec3(0.2, 1.4, -2)).isInView)
        XCTAssertEqual(bearing.distance, 3.25.squareRoot(), accuracy: 1e-9)
    }

    func testHintsNeedAPositionAndFade() {
        var directions = DamageDirections()
        directions.add(PlayerID(2), at: 10)
        directions.add(PlayerID(3), at: 10)
        // Behind the camera, so it has no place in the picture.
        let phones = [PhoneSighting(player: PlayerID(2), point: nil, distance: -3, focal: 1, world: Vec3(0, 1, 3))]
        let hints = directions.hints(phones: phones, from: Viewpoint(position: Vec3(0, 1.5, 0)), now: 11)
        XCTAssertEqual(hints.map(\.id), [PlayerID(2)])
        XCTAssertEqual(hints[0].strength, 0.5, accuracy: 1e-9)
        XCTAssertTrue(directions.hints(phones: phones, from: Viewpoint(), now: 12.1).isEmpty)
    }
}
