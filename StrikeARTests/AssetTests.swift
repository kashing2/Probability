import XCTest
import StrikeCore

final class AssetTests: XCTestCase {
    func testCatalogLoadsInsideAppBundle() throws {
        XCTAssertEqual(try WeaponCatalog.bundled().all.count, WeaponID.allCases.count)
    }
}
