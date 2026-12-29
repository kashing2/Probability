import Foundation

public enum QualityPreset: String, Codable, CaseIterable, Sendable { case auto, low, medium, high, ultra }

public enum ReticleColor: String, Codable, CaseIterable, Sendable { case white, amber, green, cyan, red }

public enum HUDElement: String, Codable, CaseIterable, Sendable {
    case fire, aim, reload, switchWeapon, skill, gadget
}

/// Button centres relative to the safe area, 0...1, for the right-handed layout.
public struct HUDPlacement: Codable, Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var scale: Double

    public init(x: Double, y: Double, scale: Double = 1) {
        self.x = x
        self.y = y
        self.scale = scale
    }

    /// Keeps a control reachable and out of the central aiming area.
    public func constrained() -> HUDPlacement {
        guard x.isFinite, y.isFinite, scale.isFinite else { return HUDPlacement(x: 0.9, y: 0.7) }
        var p = HUDPlacement(x: min(0.96, max(0.04, x)), y: min(0.92, max(0.2, y)), scale: min(1.5, max(0.7, scale)))
        if abs(p.x - 0.5) < 0.16, p.y < 0.75 { p.x = p.x < 0.5 ? 0.34 : 0.66 }
        return p
    }
}

public struct HUDLayout: Codable, Equatable, Sendable {
    public var placements: [HUDElement: HUDPlacement]
    public var opacity: Double

    public static let standard = HUDLayout(placements: [
        .fire: HUDPlacement(x: 0.9, y: 0.66), .aim: HUDPlacement(x: 0.78, y: 0.82),
        .reload: HUDPlacement(x: 0.94, y: 0.36), .switchWeapon: HUDPlacement(x: 0.68, y: 0.9),
        .skill: HUDPlacement(x: 0.08, y: 0.58), .gadget: HUDPlacement(x: 0.17, y: 0.44)
    ], opacity: 0.85)

    /// Hands hold an iPad lower down, so the controls sit closer together near the bottom.
    public static let tablet = HUDLayout(placements: [
        .fire: HUDPlacement(x: 0.9, y: 0.74), .aim: HUDPlacement(x: 0.8, y: 0.86),
        .reload: HUDPlacement(x: 0.94, y: 0.56), .switchWeapon: HUDPlacement(x: 0.7, y: 0.92),
        .skill: HUDPlacement(x: 0.07, y: 0.72), .gadget: HUDPlacement(x: 0.14, y: 0.63)
    ], opacity: 0.85)

    public static func standard(isTall: Bool) -> HUDLayout { isTall ? .tablet : .standard }

    /// Switches untouched placements to the ones for this screen shape; edited layouts stay.
    public mutating func adopt(isTall: Bool) {
        // Layouts saved by earlier versions lack newer buttons.
        for element in HUDElement.allCases where placements[element] == nil { placements[element] = Self.standard(isTall: isTall).placements[element] }
        guard placements == Self.standard(isTall: !isTall).placements else { return }
        placements = Self.standard(isTall: isTall).placements
    }

    public func placement(for element: HUDElement, leftHanded: Bool) -> HUDPlacement {
        var p = placements[element] ?? Self.standard.placements[element] ?? HUDPlacement(x: 0.9, y: 0.7)
        if leftHanded { p.x = 1 - p.x }
        return p
    }

    public mutating func move(_ element: HUDElement, toX x: Double, y: Double, leftHanded: Bool) {
        let scale = placement(for: element, leftHanded: false).scale
        placements[element] = HUDPlacement(x: leftHanded ? 1 - x : x, y: y, scale: scale).constrained()
    }

    public mutating func resize(_ element: HUDElement, scale: Double) {
        var p = placement(for: element, leftHanded: false)
        p.scale = scale
        placements[element] = p.constrained()
    }
}

public struct GameSettings: Codable, Equatable, Sendable {
    public var masterVolume = 0.9
    public var weaponVolume = 0.9
    public var interfaceVolume = 0.7
    public var hapticsEnabled = true
    public var reducedMotion = false
    public var reducedFlash = false
    public var leftHanded = false
    /// Draws the detected bones over every person in view.
    public var showsSkeleton = false
    public var quality = QualityPreset.auto
    /// Weapon sway response, 0...2.
    public var swaySensitivity = 1.0
    public var reticleColor = ReticleColor.white
    /// nil uses each weapon's own reticle.
    public var reticleStyle: ReticleStyle?
    public var hud = HUDLayout.standard

    public init() {}

    /// Unknown or missing keys fall back to defaults, so old saves keep working.
    public static func decode(_ data: Data?) -> GameSettings {
        guard let data,
              let saved = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let base = try? JSONEncoder().encode(GameSettings()),
              var merged = try? JSONSerialization.jsonObject(with: base) as? [String: Any] else { return GameSettings() }
        merged.merge(saved) { _, new in new }
        guard let combined = try? JSONSerialization.data(withJSONObject: merged),
              let settings = try? JSONDecoder().decode(GameSettings.self, from: combined) else { return GameSettings() }
        return settings
    }
}
