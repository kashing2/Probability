import AVFoundation
import CoreImage
import RealityKit
import StrikeCore
import UIKit
import XCTest
@testable import StrikeAR

@MainActor
final class AssetTests: XCTestCase {
    func testCatalogLoadsInsideAppBundle() throws {
        XCTAssertEqual(try WeaponCatalog.bundled().all.count, WeaponID.allCases.count)
    }

    func testEveryWeaponModelLoadsWithItsAnimatedParts() async throws {
        for id in WeaponID.allCases {
            let url = try XCTUnwrap(Bundle.main.url(forResource: id.rawValue, withExtension: "usdz"), "\(id) is missing")
            let entity = try await Entity(contentsOf: url)
            for part in ["Body", "Magazine", "Bolt", "Muzzle"] {
                XCTAssertNotNil(entity.findEntity(named: part), "\(id) has no \(part)")
            }
            let muzzle = try XCTUnwrap(entity.findEntity(named: "Muzzle")).position(relativeTo: nil)
            XCTAssertLessThan(muzzle.z, -0.05, "\(id) must point along -Z")
            let size = entity.visualBounds(relativeTo: nil).extents
            XCTAssertTrue((0.12...1.2).contains(size.z), "\(id) is \(size.z) m long; expected metres")
        }
    }

    func testEveryWeaponHasAPicture() throws {
        for id in WeaponID.allCases {
            let image = try XCTUnwrap(WeaponThumbnail.picture(id), "\(id) has no picture")
            XCTAssertGreaterThan(image.size.width, image.size.height)
        }
    }

    func testEveryRecordedSoundIsBundledAndReadable() throws {
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1))
        for name in SoundCue.all.flatMap(\.recordings) {
            let buffer = try XCTUnwrap(AudioPlayer.recording(name, format: format), "\(name) is missing")
            XCTAssertGreaterThan(buffer.frameLength, 4_000, name)
        }
    }

    func testEveryMonsterLoadsWithItsPartsAndPicture() async throws {
        let parts: [MonsterKind: [String]] = [
            .drone: ["Ring", "FinL", "FinR", "GlowEye"], .crawler: ["Leg0", "Leg5", "JawL", "GlowSac"], .wisp: ["Shard0", "Shard4", "GlowCore"],
            .spitter: ["Head", "Petal0", "Petal4", "GlowThroat"], .mender: ["Ring", "Arm0", "Arm2", "GlowCore"],
            .brute: ["ArmL", "LegR", "ShutterT", "GlowCore"], .pylon: ["Ring", "GlowCore"], .warden: ["Ring", "Plate0", "Plate5", "Tail2", "GlowEye"],
            .broodmother: ["Leg0", "Leg7", "Abdomen", "JawR", "GlowSac"]
        ]
        for kind in MonsterKind.allCases {
            let url = try XCTUnwrap(Bundle.main.url(forResource: kind.rawValue, withExtension: "usdz"), "\(kind) is missing")
            let entity = try await Entity(contentsOf: url)
            for part in ["Body"] + (parts[kind] ?? []) where !(kind == .wisp && part == "Body") {
                XCTAssertNotNil(entity.findEntity(named: part), "\(kind) has no \(part)")
            }
            let size = entity.visualBounds(relativeTo: nil).extents
            XCTAssertTrue((0.15...1.5).contains(max(size.x, size.y, size.z)), "\(kind) measures \(size)")
            XCTAssertNotNil(MonsterPortrait.picture(kind), "\(kind) has no picture")
        }
        // The glowing front must point along -Z, where enemies look.
        let warden = try await Entity(contentsOf: try XCTUnwrap(Bundle.main.url(forResource: "warden", withExtension: "usdz")))
        XCTAssertLessThan(try XCTUnwrap(warden.findEntity(named: "GlowEye")).position(relativeTo: nil).z, -0.2)
    }

    func testEveryPersonHasASkeletonTheAnimatorKnows() async throws {
        let models = Set(FoeKind.allCases.map(\.traits.model) + ["hostage", "operator"])
        await HumanoidEntity.load(models)
        defer { HumanoidEntity.unload() }
        for model in models.sorted() {
            XCTAssertNotNil(Bundle.main.url(forResource: model, withExtension: "usdz"), "\(model) is missing")
            XCTAssertTrue(HumanoidEntity(model: model).isAnimated, "\(model) cannot move")
        }
    }

    func testTheSameModelCanBeAskedForSeveralTimesAtOnce() async throws {
        async let first = ModelLoader.shared.load("k9")
        async let second = ModelLoader.shared.load("k9")
        let (a, b) = await (first, second)
        let one = try XCTUnwrap(a), other = try XCTUnwrap(b)
        XCTAssertFalse(one === other, "Both would be the same object in the scene")
        for model in [one, other] { XCTAssertNotNil(model.findEntity(named: "Muzzle")) }
        let missing = await ModelLoader.shared.load("no such model")
        XCTAssertNil(missing)
    }

    func testNothingIsWaitedForWithoutEnd() async {
        let start = Date.now
        // Does not listen to being cancelled, like a reading that got stuck.
        let outcome = await ModelLoader.wait(0.3) { () -> Int? in await withCheckedContinuation { stuck in
            DispatchQueue.main.asyncAfter(deadline: .now() + 20) { stuck.resume(returning: 1) }
        } }
        guard case .late = outcome else { return XCTFail("Waited for something that did not come") }
        XCTAssertLessThan(Date.now.timeIntervalSince(start), 15)
        guard case .done(let value) = await ModelLoader.wait(15, for: { 7 }) else { return XCTFail("Did not take the answer") }
        XCTAssertEqual(value, 7)
    }

    func testTheHangarIsComplete() async {
        let hangar = await Hangar.load()
        XCTAssertNotNil(hangar)
        let size = hangar?.visualBounds(relativeTo: nil).extents ?? .zero
        XCTAssertGreaterThan(size.x, 10)
        XCTAssertLessThan(size.y, 25)
    }

    func testMenuPicturesExist() {
        for choice in [RaidChoice.survival, .mission] + RaidMap.allCases.map({ .raid($0) }) {
            for name in choice.pictures { XCTAssertNotNil(UIImage(named: name), name) }
        }
    }

    func testTheMapCanBeDrawn() {
        XCTAssertNotNil(MapPicture.draw(SpaceMap.practice, fog: nil, style: .radar))
        XCTAssertNotNil(MapPicture.draw(SpaceMap.practice, fog: nil, style: .scan))
    }

    func testEffectPicturesCanBeDrawn() {
        for shape in SpriteShape.allCases { XCTAssertNotNil(SpriteAtlas.image(shape), "\(shape)") }
    }

    func testEveryAttachmentHasAModel() {
        for id in AttachmentID.allCases {
            XCTAssertFalse(AttachmentPiece.make(id, muzzle: [0, -0.05, -0.4], port: [0.02, -0.05, -0.05], hasOptic: false).children.isEmpty, "\(id) is invisible")
        }
    }

    func testFallbackModelsHaveTheSameParts() {
        for id in WeaponID.allCases {
            let entity = FallbackWeapon.make(id)
            for part in ["Body", "Magazine", "Bolt", "Muzzle"] { XCTAssertNotNil(entity.findEntity(named: part)) }
        }
    }
}

@MainActor
final class InvitationTests: XCTestCase {
    /// What the lobby shows must be what the join screen accepts.
    func testInvitationCodeIsReadable() throws {
        let invitation = RoomInvitation(serviceName: "NOVA 42", code: "ABC234")
        let code = try XCTUnwrap(QRCode.modules(invitation.payload))
        let size = CGSize(width: 480, height: 480)
        let image = UIGraphicsImageRenderer(size: size).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            context.cgContext.interpolationQuality = .none
            context.cgContext.draw(code, in: CGRect(x: 80, y: 80, width: 320, height: 320))
        }
        let detector = try XCTUnwrap(CIDetector(ofType: CIDetectorTypeQRCode, context: nil, options: nil))
        // The context above is flipped, so flip back before decoding.
        let upright = try XCTUnwrap(CIImage(image: image)).transformed(by: CGAffineTransform(scaleX: 1, y: -1))
        let strings = detector.features(in: upright).compactMap { ($0 as? CIQRCodeFeature)?.messageString }
        XCTAssertEqual(strings.first.flatMap(RoomInvitation.init(payload:)), invitation)
    }
}

@MainActor
final class PersistenceTests: XCTestCase {
    func testProfileAndMatchesSurviveInTheStore() {
        let store = PlayerStore(inMemory: true)
        store.profile.nickname = "NOVA"
        var loadout = Loadout(primary: .raptor, secondary: .k9, skill: .jammer)
        loadout[fitting: .raptor][.sight] = .scope
        store.profile.loadout = loadout
        store.save()
        XCTAssertEqual(store.profile.loadout, loadout)
        XCTAssertEqual(store.profile.loadout.primary, .raptor)
        XCTAssertEqual(store.career().matches, 0)
        XCTAssertEqual(store.career().level.level, 1)
    }

    func testCoinsAndPurchasesAreKept() {
        let app = AppModel()
        let before = app.progress.coins
        XCTAssertEqual(app.earn(1000, isAgainstBots: false), 1000)
        XCTAssertTrue(app.buy(.compensator) || app.progress.attachments.contains(.compensator))
        XCTAssertLessThanOrEqual(app.progress.coins, before + 1000)
        XCTAssertEqual(PlayerProgress.decode(app.profile.progressData), app.progress)
    }

    func testMatchesBuildACareer() throws {
        let store = PlayerStore(inMemory: true)
        let me = PlayerID(1)
        var engine = MatchEngine(config: MatchConfig(scoreLimit: 1), roster: [me, PlayerID(2)].map {
            RosterEntry(id: $0, nickname: "N", accent: .amber, team: .alpha, loadout: Loadout(primary: .raptor))
        }, now: 0)
        _ = engine.tick(now: 5)
        for i in 1...2 {
            let now = 6 + Double(i) * 2
            let claim = HitClaim(target: PlayerID(2), zone: .torso, identityConfidence: 1, snapshotAge: 0)
            _ = engine.handleShot(ShotReport(shotID: UInt32(i), weapon: .raptor, firedAt: now, claim: claim), from: me, now: now)
        }
        store.record(try XCTUnwrap(engine.result), for: me)
        XCTAssertEqual(store.recentMatches().map(\.isVictory), [true])
        XCTAssertEqual(store.career().wins, 1)
        XCTAssertEqual(store.career().bestStreak, 1)
        XCTAssertEqual(store.career().experience, 100 + 100 + 10 + 250)
    }
}
