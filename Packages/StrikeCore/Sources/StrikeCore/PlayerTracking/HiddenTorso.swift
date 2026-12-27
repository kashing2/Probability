#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

/// Fills in a torso that is hidden behind the phone or tablet its owner is holding, or folded up
/// because they are sitting. The position of the device says where the torso must be.
///
/// Something of the player must be visible: arms or shoulders next to the device, or the device
/// itself as measured by a depth sensor. Players behind a wall therefore never get a torso.
enum HiddenTorso {
    private static let arms: [BodyJoint] = [.leftWrist, .rightWrist, .leftElbow, .rightElbow, .leftShoulder, .rightShoulder]

    static func completed(_ detections: [PersonDetection], phones: [PhoneSighting], config: TrackingConfig) -> [PersonDetection] {
        var result = detections
        for phone in phones {
            guard let point = phone.point, phone.distance > 0.3 else { continue }
            let reaches = detections.indices.compactMap { index -> (index: Int, reach: Double)? in
                let reach = arms.compactMap { detections[index].pose.point($0)?.distance(to: point) }.min().map { $0 / phone.scale }
                guard let reach, reach <= config.holdingReach else { return nil }
                return (index, reach)
            }
            .sorted { $0.reach < $1.reach }

            if let holder = reaches.first {
                // Two people equally close to the device: do not guess.
                if reaches.count > 1, reaches[1].reach - holder.reach < 0.12 { continue }
                complete(&result[holder.index], phone: phone, at: point, config: config)
            } else if let visible = phone.visibleDistance, abs(visible - phone.distance) < 0.3 {
                var detection = PersonDetection(pose: BodyPose(joints: [:]), depth: phone.distance)
                complete(&detection, phone: phone, at: point, config: config)
                result.append(detection)
            }
        }
        return result
    }

    private static func complete(_ detection: inout PersonDetection, phone: PhoneSighting, at point: CGPoint, config: TrackingConfig) {
        let expected = config.torsoMetres * phone.scale
        if let length = detection.pose.torsoLength, length >= expected * 0.7 { return }
        var joints = detection.pose.joints
        func place(_ joint: BodyJoint, _ center: CGPoint, _ offset: Double, _ down: Double) {
            joints[joint] = JointSample(position: CGPoint(x: Double(center.x) + offset * phone.scale, y: Double(center.y) + down),
                                        confidence: config.minimumJointConfidence)
        }
        if detection.pose.shoulderCenter == nil {
            // People hold a device in front of the upper chest, between their hands.
            let hands = [detection.pose.point(.leftWrist), detection.pose.point(.rightWrist)].compactMap { $0 }
            let x = hands.count == 2 ? hands[0].midpoint(to: hands[1]).x : point.x
            let chest = CGPoint(x: x, y: point.y)
            place(.leftShoulder, chest, 0.17, 0.05 * phone.scale)
            place(.rightShoulder, chest, -0.17, 0.05 * phone.scale)
        }
        guard let shoulders = BodyPose(joints: joints).shoulderCenter else { return }
        place(.leftHip, shoulders, 0.13, expected)
        place(.rightHip, shoulders, -0.13, expected)
        detection.pose = BodyPose(joints: joints)
    }
}
