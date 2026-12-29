import CoreGraphics
import Foundation
import Observation
import StrikeCore

/// The device behind the radar on the screen: keeps the plan, the fog and the contacts up to date.
@MainActor
@Observable
final class RadarUnit {
    struct Plan: Equatable {
        var image: CGImage
        /// Metres, corner with the smallest x and z.
        var x: Double
        var z: Double
        var width: Double
        var depth: Double

        static func == (a: Plan, b: Plan) -> Bool { a.image === b.image }
    }

    /// Everything in the coordinates of whoever feeds it.
    struct Picture: Equatable {
        var view = Viewpoint()
        var phase = 0.0
        var range = 6.0
        var blips: [RadarBlip] = []
        var nearest: Double?
    }

    private(set) var picture = Picture()
    private(set) var plan: Plan?
    /// Shown over the whole screen.
    var isExpanded = false
    /// Called for a tap on the large map.
    @ObservationIgnored var onMark: ((Vec3) -> Void)?
    /// The pulse starts again.
    @ObservationIgnored var onPulse: (() -> Void)?
    /// 0...1, how close something is.
    @ObservationIgnored var onAlarm: ((Double) -> Void)?
    let style: RadarStyle

    @ObservationIgnored private var radar: Radar
    @ObservationIgnored private var fog = FogOfWar()
    @ObservationIgnored private let hasFog: Bool
    @ObservationIgnored private var map: SpaceMap?
    @ObservationIgnored private var drawn: (revision: Int, map: SpaceMap)?
    @ObservationIgnored private var lastDrawn: TimeInterval = 0
    @ObservationIgnored private var lastLook: TimeInterval = 0
    @ObservationIgnored private var lastPicture: TimeInterval = 0

    init(style: RadarStyle) {
        self.style = style
        radar = Radar(style: style)
        hasFog = style == .tactical
    }

    func reset() {
        fog = FogOfWar()
        radar = Radar(style: style)
        radar.range = picture.range
        drawn = nil
    }

    func zoom() {
        radar.zoom()
        picture.range = radar.range
    }

    /// - Parameter eyes: everyone whose view lifts the fog.
    func update(_ contacts: [Radar.Contact], view: Viewpoint, eyes: [Viewpoint] = [], map: SpaceMap?, now: TimeInterval) {
        // The eye cannot follow more, and the camera picture needs the time.
        guard now - lastPicture > 1.0 / 24 else { return }
        lastPicture = now
        if radar.update(contacts, view: view, now: now) { onPulse?() }
        if let closeness = radar.alarm(now: now) { onAlarm?(closeness) }
        picture = Picture(view: view, phase: radar.phase, range: radar.range, blips: radar.blips, nearest: radar.nearest)
        guard let map, !map.isEmpty else { return }
        if hasFog, now - lastLook > 0.3 {
            lastLook = now
            for eye in [view] + eyes { fog.reveal(from: eye, in: map) }
        }
        guard now - lastDrawn > 0.6, drawn == nil || drawn?.revision != fog.revision || drawn?.map != map else { return }
        lastDrawn = now
        drawn = (fog.revision, map)
        guard let image = MapPicture.draw(map, fog: hasFog ? fog : nil, style: .radar) else { return }
        let corner = MapPicture.corner(of: map)
        plan = Plan(image: image, x: corner.x, z: corner.z, width: Double(map.width) * SpaceMap.cellSize, depth: Double(map.depth) * SpaceMap.cellSize)
    }

    func mark(at point: Vec3) { onMark?(point) }

    /// Where something is on a dial that is `radius` large, or on the large map, which does not turn.
    static func point(_ p: Vec3, _ picture: Picture, radius: CGFloat, turns: Bool) -> (offset: CGSize, isOutside: Bool) {
        var radar = Radar(style: .tactical)
        radar.range = picture.range
        let at = radar.place(p, from: picture.view, turnsWithPlayer: turns), scale = Double(radius) / picture.range
        return (CGSize(width: at.right * scale, height: -at.ahead * scale), at.isOutside)
    }
}
