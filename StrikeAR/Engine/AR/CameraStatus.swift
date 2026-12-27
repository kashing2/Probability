import CoreGraphics
import Foundation
import Observation

/// Something the player should know about the camera. Ordered by urgency.
enum CameraWarning: Equatable {
    case permissionDenied
    case unsupported
    case failed
    case interrupted
    case initializing
    case lowLight
    case movingTooFast
    case lowDetail

    var message: String {
        switch self {
        case .permissionDenied: "CAMERA ACCESS IS OFF. ENABLE IT IN SETTINGS."
        case .unsupported: "AR IS NOT SUPPORTED ON THIS DEVICE."
        case .failed: "CAMERA STOPPED. RESTARTING."
        case .interrupted: "CAMERA INTERRUPTED"
        case .initializing: "STARTING TRACKING: MOVE THE PHONE SLOWLY"
        case .lowLight: "TOO DARK FOR RELIABLE TRACKING"
        case .movingTooFast: "MOVE THE PHONE MORE SLOWLY"
        case .lowDetail: "AIM AT AN AREA WITH MORE DETAIL"
        }
    }

    /// Hits cannot be judged at all in these states.
    var blocksShooting: Bool {
        switch self {
        case .permissionDenied, .unsupported, .failed, .interrupted: true
        default: false
        }
    }
}

struct SceneDiagnostics: Equatable {
    var framesPerSecond = 0.0
    var visionMilliseconds = 0.0
    var visionRate = 0.0
    var skippedFrames = 0
    var cameraResolution = CGSize.zero
    var hasDepth = false
}

@MainActor
@Observable
final class CameraStatus {
    var warning: CameraWarning?
    var diagnostics = SceneDiagnostics()
    /// Another phone sent map data this iOS version does not understand.
    var cannotReadSpace = false
}
