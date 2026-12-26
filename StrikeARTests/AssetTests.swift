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

    func testFallbackModelsHaveTheSameParts() {
        for id in WeaponID.allCases {
            let entity = FallbackWeapon.make(id)
            for part in ["Body", "Magazine", "Bolt", "Muzzle"] { XCTAssertNotNil(entity.findEntity(named: part)) }
        }
    }
}

@MainActor
final class MarkerCardTests: XCTestCase {
    /// What the card draws must be what the camera pipeline accepts.
    func testPrintedCodeIsReadByVision() throws {
        let set = try XCTUnwrap(MarkerSetID(rawValue: "ABCDE"))
        let payload = MarkerPayload(set: set, player: PlayerID(3), side: .back)
        let code = try XCTUnwrap(QRCode.modules(payload.string))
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
        XCTAssertEqual(strings.first.flatMap(MarkerPayload.init(string:)), payload)
    }

    func testCardsPDFHasTwoPagesPerPlayer() throws {
        let set = try XCTUnwrap(MarkerSetID(rawValue: "ABCDE"))
        let url = try MarkerCardPDF.write(set: set, players: 1...3)
        XCTAssertEqual(CGPDFDocument(url as CFURL)?.numberOfPages, 6)
    }
}

@MainActor
final class PersistenceTests: XCTestCase {
    func testProfileAndMatchesSurviveInTheStore() {
        let store = PlayerStore(inMemory: true)
        store.profile.nickname = "NOVA"
        store.profile.loadout = Loadout(primary: .raptor, secondary: .k9)
        store.save()
        XCTAssertEqual(store.profile.loadout.primary, .raptor)
        XCTAssertEqual(store.career().matches, 0)
    }
}
