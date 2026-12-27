/// Fits the interface, drawn for a large iPhone in landscape, to any iPhone or iPad screen.
public struct ScreenLayout: Equatable, Sendable {
    /// Multiplier for fonts, controls and spacing.
    public let scale: Double
    /// iPads are far taller relative to their width than phones.
    public let isTall: Bool

    /// Size of the whole screen in points; the orientation does not matter.
    public init(width: Double, height: Double) {
        let long = max(width, height), short = min(width, height)
        isTall = short > 0 && long / short < 1.6
        if short >= 500 {
            scale = min(1.7, max(1, min(long / 870, short / 600)))
        } else {
            scale = min(1, max(0.85, min(long / 812, short / 375)))
        }
    }
}
