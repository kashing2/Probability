import Foundation
@testable import StrikeCore

/// Floor plans drawn as text: one letter is a 0.5 m square.
/// `.` floor, `#` wall, `t` table, `D` a door in a wall, `W` a window, space unknown.
enum TestRooms {
    static let square = 5

    static func map(_ rows: [String], floor: Double = 0) -> SpaceMap {
        let width = rows.map(\.count).max() ?? 0
        var map = SpaceMap(floor: floor, from: Cell(0, 0), to: Cell(width * square - 1, rows.count * square - 1))
        for (z, row) in rows.enumerated() {
            for (x, letter) in row.enumerated() {
                for i in 0..<square {
                    for j in 0..<square {
                        let cell = Cell(x * square + i, z * square + j)
                        switch letter {
                        case ".": map.set(cell, .free, .floor)
                        case "#": map.set(cell, .blocked(height: 2.4), .wall)
                        case "t": map.set(cell, .blocked(height: 0.75), .table)
                        case "D": map.set(cell, .blocked(height: 2), .door)
                        case "W": map.set(cell, .blocked(height: 2.2), .window)
                        default: break
                        }
                    }
                }
            }
        }
        return map
    }

    /// Middle of a letter.
    static func at(_ x: Int, _ z: Int, y: Double = 0) -> Vec3 { Vec3((Double(x) + 0.5) * 0.5, y, (Double(z) + 0.5) * 0.5) }

    /// Two rooms with a doorway, furniture, a door and a window.
    static let flat = [
        "##########WW######",
        "#........#.......#",
        "#........#.......#",
        "#..ttt...#...t...#",
        "#..ttt...........#",
        "#................#",
        "#........#.......#",
        "#........#...tt..#",
        "#........#.......#",
        "####DD############"
    ]

    /// One small empty room.
    static let small = [
        "########",
        "#......#",
        "#......#",
        "#......#",
        "#......#",
        "#......#",
        "###DD###"
    ]
}
