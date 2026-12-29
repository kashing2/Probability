import XCTest
@testable import StrikeCore

final class SpaceTests: XCTestCase {
    private let flat = SpaceLayout(map: TestRooms.map(TestRooms.flat))

    // MARK: Map

    func testShotsStopAtWallsAndPassOverTables() {
        let map = flat.map
        let eye = TestRooms.at(1, 3, y: 1.4)
        // Straight over the table and through the open side of the room to the far wall.
        let wall = map.distance(along: Ray(origin: eye, direction: Vec3(1, 0, 0)), limit: 20)
        XCTAssertEqual(wall ?? 0, 3.75, accuracy: 0.11)
        // Down at the table: ends on its edge or top, not behind it.
        let low = map.distance(along: Ray(origin: eye, direction: Vec3(1, -0.6, 0)), limit: 20)
        XCTAssertEqual(low ?? 0, 0.65 / 0.6 * (1 + 0.36).squareRoot(), accuracy: 0.15)
        // Down at the free floor.
        let floor = map.distance(along: Ray(origin: TestRooms.at(6, 7, y: 1.4), direction: Vec3(0, -1, 0)), limit: 20)
        XCTAssertEqual(floor ?? 0, 1.4, accuracy: 1e-6)
        XCTAssertNil(map.distance(along: Ray(origin: eye, direction: Vec3(1, 0, 0)), limit: 2))
    }

    func testSightIsBlockedByWallsOnly() {
        let map = flat.map
        XCTAssertFalse(map.isClear(from: TestRooms.at(7, 2, y: 1.5), to: TestRooms.at(11, 2, y: 1.2)))
        XCTAssertTrue(map.isClear(from: TestRooms.at(1, 4, y: 1.5), to: TestRooms.at(7, 4, y: 1.4)))
        // Someone crouching behind the table cannot be seen.
        XCTAssertFalse(map.isClear(from: TestRooms.at(1, 4, y: 0.9), to: TestRooms.at(6, 4, y: 0.4)))
    }

    func testMapSurvivesSavingAndRejectsNonsense() throws {
        let data = try JSONEncoder().encode(flat.map)
        XCTAssertEqual(try JSONDecoder().decode(SpaceMap.self, from: data), flat.map)
        XCTAssertLessThan(data.count, 20_000)
        var broken = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        broken["w"] = 500
        XCTAssertThrowsError(try JSONDecoder().decode(SpaceMap.self, from: JSONSerialization.data(withJSONObject: broken)))
        broken["w"] = -3
        XCTAssertThrowsError(try JSONDecoder().decode(SpaceMap.self, from: JSONSerialization.data(withJSONObject: broken)))
    }

    func testBrokenPositionsAreHarmless() {
        XCTAssertFalse(flat.isWalkable(Vec3(.nan, 0, .infinity)))
        XCTAssertNil(flat.map.distance(along: Ray(origin: Vec3(.nan, 0, 0), direction: Vec3(1, 0, 0)), limit: 5))
        XCTAssertNil(SpaceLayout.empty.path(from: .zero, to: Vec3(1, 0, 1)))
        XCTAssertTrue(SpaceLayout.empty.rooms.isEmpty)
    }

    // MARK: Survey

    /// A 4 x 3 m room as triangles, the way the LiDAR mesh describes it, with the floor 1.4 m below the start.
    private func scan(withTable: Bool = true) -> SpaceSurvey {
        var patch = SpaceSurvey.Patch()
        func quad(_ a: Vec3, _ b: Vec3, _ c: Vec3, _ d: Vec3, _ kind: SurfaceKind) {
            patch.add(a, b, c, kind: kind)
            patch.add(a, c, d, kind: kind)
        }
        let f = -1.4, top = 1.0
        quad(Vec3(-2, f, -1.5), Vec3(2, f, -1.5), Vec3(2, f, 1.5), Vec3(-2, f, 1.5), .floor)
        quad(Vec3(-2, top, -1.5), Vec3(2, top, -1.5), Vec3(2, top, 1.5), Vec3(-2, top, 1.5), .ceiling)
        for x in [-2.0, 2.0] { quad(Vec3(x, f, -1.5), Vec3(x, f, 1.5), Vec3(x, top, 1.5), Vec3(x, top, -1.5), .wall) }
        quad(Vec3(-2, f, -1.5), Vec3(2, f, -1.5), Vec3(2, top, -1.5), Vec3(-2, top, -1.5), .wall)
        quad(Vec3(-0.5, f, 1.5), Vec3(0.4, f, 1.5), Vec3(0.4, 0.6, 1.5), Vec3(-0.5, 0.6, 1.5), .door)
        quad(Vec3(-2, f, 1.5), Vec3(-0.5, f, 1.5), Vec3(-0.5, top, 1.5), Vec3(-2, top, 1.5), .wall)
        quad(Vec3(0.4, f, 1.5), Vec3(2, f, 1.5), Vec3(2, top, 1.5), Vec3(0.4, top, 1.5), .wall)
        if withTable { quad(Vec3(1, f + 0.7, -1), Vec3(1.7, f + 0.7, -1), Vec3(1.7, f + 0.7, 0), Vec3(1, f + 0.7, 0), .table) }
        var survey = SpaceSurvey()
        survey.set(patch, for: UUID())
        survey.setFloor(f)
        return survey
    }

    func testScannedMeshBecomesAFloorPlan() {
        let map = scan().map()
        XCTAssertEqual(map.ground(SpaceMap.cell(at: .zero)), .free)
        guard case .blocked(let table) = map.ground(SpaceMap.cell(at: Vec3(1.3, 0, -0.5))) else { return XCTFail("The table is missing") }
        XCTAssertEqual(table, 0.75, accuracy: 0.11)
        guard case .blocked(let wall) = map.ground(SpaceMap.cell(at: Vec3(-1.99, 0, 0))) else { return XCTFail("The wall is missing") }
        XCTAssertGreaterThan(wall, 1.7)
        // The ceiling is not in the way.
        XCTAssertGreaterThan(map.freeArea, 9)
        let layout = SpaceLayout(map: map)
        XCTAssertEqual(layout.rooms.count, 1)
        let door = layout.entries.first { $0.kind == .door }
        XCTAssertEqual(door?.position.x ?? 9, -0.05, accuracy: 0.2)
        XCTAssertLessThan(door?.facing.z ?? 1, -0.7)
    }

    func testRemovedPiecesDisappearAndWalkedGroundStaysFree() {
        var survey = SpaceSurvey(), chair = SpaceSurvey.Patch()
        let id = UUID()
        chair.add(Vec3(0, 0.5, 0), Vec3(0.3, 0.5, 0), Vec3(0, 0.5, 0.3), kind: .seat)
        survey.set(chair, for: id)
        survey.setFloor(0)
        XCTAssertNotEqual(survey.map().ground(Cell(1, 1)), .free)
        survey.walk(at: Vec3(0.15, 1.4, 0.15))
        XCTAssertEqual(survey.map().ground(Cell(1, 1)), .free)
        let before = survey.revision
        survey.walk(at: Vec3(0.16, 1.4, 0.16))
        XCTAssertEqual(survey.revision, before)
        survey.remove(id)
        XCTAssertGreaterThan(survey.revision, before)
    }

    func testSavedPlanComesBack() {
        let first = scan(), map = first.map()
        var second = SpaceSurvey()
        second.restore(map, marks: [SpaceFeature(kind: .window, position: Vec3(0, 0, -1.4), facing: Vec3(0, 0, 1), width: 1)])
        let back = second.map()
        XCTAssertEqual(back.ground(SpaceMap.cell(at: .zero)), .free)
        XCTAssertNotEqual(back.ground(SpaceMap.cell(at: Vec3(1.3, 0, -0.5))), .free)
        XCTAssertEqual(back.freeArea, map.freeArea, accuracy: 0.6)
        XCTAssertEqual(second.markedEntries.count, 1)
    }

    func testPlanesGiveWallsWithoutLiDAR() {
        var survey = SpaceSurvey(), floor = SpaceSurvey.Patch(), wall = SpaceSurvey.Patch()
        floor.addHorizontal([Vec3(-1, -1.4, -1), Vec3(1, -1.4, -1), Vec3(1, -1.4, 1), Vec3(-1, -1.4, 1)], kind: .floor)
        // Only the upper part of the wall was seen.
        wall.addVertical([Vec3(-1, -0.2, -1.1), Vec3(1, -0.2, -1.1), Vec3(1, 0.8, -1.1), Vec3(-1, 0.8, -1.1)], kind: .wall, floor: -1.4)
        survey.set(floor, for: UUID())
        survey.set(wall, for: UUID())
        survey.setFloor(-1.4)
        let map = survey.map()
        XCTAssertFalse(map.isClear(from: Vec3(0, -1, 0), to: Vec3(0, -1, -1.6)))
        XCTAssertEqual(map.ground(SpaceMap.cell(at: .zero)), .free)
    }

    // MARK: Layout

    func testRoomsAndDoorwaysAreFound() {
        XCTAssertEqual(flat.rooms.count, 2)
        let left = flat.roomID(at: TestRooms.at(1, 1)), right = flat.roomID(at: TestRooms.at(16, 1))
        XCTAssertNotNil(left)
        XCTAssertNotNil(right)
        XCTAssertNotEqual(left, right)
        let kinds = flat.entries.map(\.kind)
        XCTAssertEqual(kinds.filter { $0 == .window }.count, 1)
        XCTAssertGreaterThanOrEqual(kinds.filter { $0 == .door }.count, 2)
        XCTAssertFalse(kinds.contains(.opening), "The flat is closed all around")
    }

    func testUnscannedEdgesAreOpenings() {
        let open = SpaceLayout(map: TestRooms.map(["####   ", "#.....", "#.....", "#.....", "####  "]))
        XCTAssertTrue(open.entries.contains { $0.kind == .opening })
    }

    func testPathsGoThroughTheDoorwayAndAroundTheTable() throws {
        let a = TestRooms.at(1, 2), b = TestRooms.at(15, 2)
        let path = try XCTUnwrap(flat.path(from: a, to: b))
        XCTAssertEqual((path[0] - a).length, 0, accuracy: 0.1)
        XCTAssertEqual((path[path.count - 1] - b).flat.length, 0, accuracy: 0.12)
        for (p, q) in zip(path, path.dropFirst()) { XCTAssertTrue(flat.canWalkStraight(from: p, to: q)) }
        // Through the gap in the wall between the rooms (rows 4 and 5).
        XCTAssertLessThan(path.count, 9)
        let walked = zip(path, path.dropFirst()).reduce(0) { $0 + ($1.1 - $1.0).length }
        XCTAssertGreaterThan(walked, 7)
        XCTAssertLessThan(walked, 9.5)
    }

    func testFieldLeadsEveryoneToThePlayer() throws {
        let goal = TestRooms.at(16, 8)
        let field = flat.field(to: [goal])
        var p = TestRooms.at(1, 1)
        for _ in 0..<600 {
            guard let way = field.direction(at: p) else { break }
            p = p + way * 0.05
            XCTAssertNotEqual(flat.map.ground(SpaceMap.cell(at: p)), .unknown)
        }
        XCTAssertLessThan((p - goal).flat.length, 0.35)
        XCTAssertNil(flat.field(to: []).direction(at: p))
    }

    func testCoverStandsNextToFurniture() {
        XCTAssertTrue(flat.cover.contains { $0.isLow })
        for spot in flat.cover { XCTAssertTrue(flat.isWalkable(spot.position)) }
    }

    func testLayoutOfALargeFlatIsQuick() {
        let rows = Array(repeating: String(repeating: ".", count: 40), count: 40)
        let map = TestRooms.map(rows)
        let start = Date()
        let layout = SpaceLayout(map: map)
        _ = layout.field(to: [TestRooms.at(3, 3)])
        // Debug build on a shared machine; phones run an optimised one in the background.
        XCTAssertLessThan(Date().timeIntervalSince(start), 3)
    }

    // MARK: Frames

    func testFramesTurnAndComeBack() {
        let mine = (position: Vec3(1, 0, 2), yaw: 0.4), theirs = (position: Vec3(-3, 0, 1), yaw: -1.1)
        let frame = SpaceFrame(from: theirs, to: mine)
        XCTAssertEqual((frame.map(theirs.position) - mine.position).length, 0, accuracy: 1e-9)
        let ahead = theirs.position + Vec3(heading: theirs.yaw) * 2
        XCTAssertEqual((frame.map(ahead) - (mine.position + Vec3(heading: mine.yaw) * 2)).length, 0, accuracy: 1e-9)
        let p = Vec3(4, 1, -7)
        XCTAssertEqual((frame.inverse.map(frame.map(p)) - p).length, 0, accuracy: 1e-9)
        XCTAssertEqual(Vec3(heading: 0.7).heading, 0.7, accuracy: 1e-9)
    }
}
