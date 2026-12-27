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

    static func marker(_ player: UInt8, x: Double, y: Double = 0.5, set: MarkerSetID, size: Double = 0.08) -> MarkerObservation {
        MarkerObservation(payload: MarkerPayload(set: set, player: PlayerID(player), side: .front),
                          bounds: CGRect(x: x - size / 2, y: y - size / 2, width: size, height: size), confidence: 1)
    }

    static func color(_ r: Double, _ g: Double, _ b: Double) -> ColorSignature {
        ColorSignature(samples: Array(repeating: (r: r, g: g, b: b), count: 32))!
    }
}

final class TrackingTests: XCTestCase {
    private let set = MarkerSetID(rawValue: "ABCDE")!
    private let center = CGPoint(x: 0.6, y: 0.5)

    private func tracker() -> PlayerTracker {
        var t = PlayerTracker()
        t.register(markerSet: set, players: [PlayerID(1), PlayerID(2), PlayerID(3)], localPlayer: PlayerID(1))
        return t
    }

    /// Two sightings are enough evidence.
    private func identified(_ t: inout PlayerTracker, player: UInt8 = 2, x: Double = 0.6, from time: Double = 0) -> TrackingSnapshot {
        _ = t.update(detections: [PersonDetection(pose: Figures.pose(x: x))], markers: [Figures.marker(player, x: x, set: set)], timestamp: time)
        return t.update(detections: [PersonDetection(pose: Figures.pose(x: x))], markers: [Figures.marker(player, x: x, set: set)], timestamp: time + 0.08)
    }

    func testMarkerPayloadRoundTripAndCorruption() {
        let payload = MarkerPayload(set: set, player: PlayerID(4), side: .back)
        XCTAssertEqual(MarkerPayload(string: payload.string), payload)
        XCTAssertNil(MarkerPayload(string: payload.string.replacingOccurrences(of: "4B", with: "5B")))
        XCTAssertNil(MarkerPayload(string: "https://example.com"))
        XCTAssertNil(MarkerPayload(string: ""))
    }

    func testUnknownPersonIsNeverATarget() {
        var t = tracker()
        let snapshot = t.update(detections: [PersonDetection(pose: Figures.pose(x: 0.6))], markers: [], timestamp: 1)
        XCTAssertEqual(snapshot.people.first?.identity, .unknown)
        XCTAssertEqual(HitResolver().resolve(reticle: center, snapshot: snapshot, now: 1), .unidentifiedTarget)
    }

    func testMarkerIdentifiesAfterRepeatedSightings() {
        var t = tracker()
        let first = t.update(detections: [PersonDetection(pose: Figures.pose(x: 0.6))], markers: [Figures.marker(2, x: 0.6, set: set)], timestamp: 0)
        guard case .tentative = first.people[0].identity else { return XCTFail("One sighting must not be enough") }
        XCTAssertEqual(HitResolver().resolve(reticle: center, snapshot: first, now: 0), .unidentifiedTarget)
        let second = identified(&t, from: 0.08)
        guard case .hit(let claim) = HitResolver().resolve(reticle: center, snapshot: second, now: 0.2) else {
            return XCTFail("Expected a hit")
        }
        XCTAssertEqual(claim.target, PlayerID(2))
        XCTAssertEqual(claim.zone, .torso)
    }

    func testForeignUnregisteredAndOwnMarkersIgnored() {
        for marker in [Figures.marker(2, x: 0.6, set: MarkerSetID(rawValue: "ZZZZZ")!),
                       Figures.marker(5, x: 0.6, set: set), Figures.marker(1, x: 0.6, set: set)] {
            var t = tracker()
            for i in 0..<5 {
                let s = t.update(detections: [PersonDetection(pose: Figures.pose(x: 0.6))], markers: [marker], timestamp: Double(i) * 0.08)
                XCTAssertNil(s.people[0].identity.playerID)
            }
        }
    }

    func testMarkerOutsideTorsoIsNotAssociated() {
        var t = tracker()
        for i in 0..<5 {
            let s = t.update(detections: [PersonDetection(pose: Figures.pose(x: 0.6))], markers: [Figures.marker(2, x: 0.9, set: set)], timestamp: Double(i) * 0.08)
            XCTAssertEqual(s.people[0].identity, .unknown)
        }
    }

    func testIdentitySurvivesShortMarkerLossThenExpires() {
        var t = tracker()
        for i in 0..<4 { _ = identified(&t, from: Double(i) * 0.16) }
        var time = 0.56
        func advance(to end: Double) -> TrackIdentity {
            var identity = TrackIdentity.unknown
            while time < end {
                time += 0.08
                identity = t.update(detections: [PersonDetection(pose: Figures.pose(x: 0.6))], markers: [], timestamp: time).people[0].identity
            }
            return identity
        }
        guard case .identified = advance(to: 1.6) else { return XCTFail("Should bridge a second without a marker") }
        let late = advance(to: 6)
        if case .identified = late { XCTFail("Identity must decay") }
        XCTAssertEqual(advance(to: 14), .unknown)
    }

    func testOverlapInvalidatesBothPlayersUntilRemarked() {
        var t = tracker()
        for i in 0..<3 {
            let time = Double(i) * 0.08
            _ = t.update(detections: [PersonDetection(pose: Figures.pose(x: 0.4)), PersonDetection(pose: Figures.pose(x: 0.8))],
                         markers: [Figures.marker(2, x: 0.4, set: set), Figures.marker(3, x: 0.8, set: set)], timestamp: time)
        }
        var snapshot = TrackingSnapshot.empty
        for i in 1...10 {
            let shift = Double(i) * 0.018
            snapshot = t.update(detections: [PersonDetection(pose: Figures.pose(x: 0.4 + shift)), PersonDetection(pose: Figures.pose(x: 0.8 - shift))],
                                markers: [], timestamp: 0.16 + Double(i) * 0.08)
        }
        XCTAssertTrue(snapshot.people.allSatisfy { $0.identity == .ambiguous })
        XCTAssertEqual(HitResolver().resolve(reticle: center, snapshot: snapshot, now: snapshot.timestamp), .ambiguousTarget)
        for i in 1...10 {
            let shift = 0.18 - Double(i) * 0.018
            snapshot = t.update(detections: [PersonDetection(pose: Figures.pose(x: 0.4 + shift)), PersonDetection(pose: Figures.pose(x: 0.8 - shift))],
                                markers: [], timestamp: 1 + Double(i) * 0.08)
        }
        XCTAssertTrue(snapshot.people.allSatisfy { $0.identity.playerID == nil }, "Separation alone must not restore identity")
    }

    func testSameMarkerOnTwoPeopleIsAmbiguous() {
        var t = tracker()
        var s = TrackingSnapshot.empty
        for i in 0..<4 {
            s = t.update(detections: [PersonDetection(pose: Figures.pose(x: 0.4)), PersonDetection(pose: Figures.pose(x: 0.9))],
                         markers: [Figures.marker(2, x: 0.4, set: set), Figures.marker(2, x: 0.9, set: set)], timestamp: Double(i) * 0.08)
        }
        XCTAssertTrue(s.people.allSatisfy { $0.identity == .ambiguous })
    }

    func testTrackExpiresAndIdentityDoesNotTransfer() {
        var t = tracker()
        _ = identified(&t)
        let gap = t.update(detections: [], markers: [], timestamp: 0.4)
        XCTAssertEqual(gap.people.count, 1)
        XCTAssertEqual(HitResolver().resolve(reticle: center, snapshot: gap, now: 0.4), .miss, "Unseen bodies cannot be hit")
        XCTAssertTrue(t.update(detections: [], markers: [], timestamp: 0.8).people.isEmpty)
        let back = t.update(detections: [PersonDetection(pose: Figures.pose(x: 0.6))], markers: [], timestamp: 0.9)
        XCTAssertEqual(back.people[0].identity, .unknown)
    }

    func testClothingColorChangeRevokesIdentity() {
        var t = tracker()
        let red = Figures.color(0.9, 0.1, 0.1), blue = Figures.color(0.1, 0.1, 0.9)
        for i in 0..<3 {
            _ = t.update(detections: [PersonDetection(pose: Figures.pose(x: 0.6), color: red)], markers: [Figures.marker(2, x: 0.6, set: set)], timestamp: Double(i) * 0.08)
        }
        let s = t.update(detections: [PersonDetection(pose: Figures.pose(x: 0.6), color: blue)], markers: [], timestamp: 0.24)
        XCTAssertEqual(s.people[0].identity, .unknown)
        XCTAssertEqual(red.similarity(to: red), 1, accuracy: 1e-9)
    }

    func testDuplicateDetectionsCollapse() {
        var t = tracker()
        let s = t.update(detections: [PersonDetection(pose: Figures.pose(x: 0.6)), PersonDetection(pose: Figures.pose(x: 0.603, confidence: 0.6))], markers: [], timestamp: 0)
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
            s = t.update(detections: [PersonDetection(pose: Figures.pose(x: 0.6), depth: 5)], markers: [Figures.marker(2, x: 0.6, set: set)], timestamp: Double(i) * 0.08)
        }
        XCTAssertEqual(HitResolver().resolve(reticle: center, snapshot: s, reticleDepth: 2, now: 0.2), .obstructed)
        guard case .hit = HitResolver().resolve(reticle: center, snapshot: s, reticleDepth: 4.9, now: 0.2) else { return XCTFail() }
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
