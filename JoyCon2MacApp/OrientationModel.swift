import Foundation
import simd

// Pose math for the Gyro pane's 3D view. The orientation itself is
// tracked in the daemon (OrientationTracker.h); this file only shows it.
//
// Body frame: +X out of the Joy-Con's right edge, +Y out of its top, +Z out of
// its face. World frame: +X to the user's right, +Y away from the user (towards
// the screen), +Z up. Both are right-handed.

enum JoyConPose {
    struct Angles {
        var pitch: Double   // top edge up is positive
        var roll: Double    // right edge down is positive
        var yaw: Double     // turned left is positive, like the gyro's Z axis
    }

    /// Degrees. Pitch runs the full ±180°, so holding the Joy-Con upright (90°)
    /// is an ordinary pose: turning it there is yaw, leaning it there is roll.
    static func angles(of q: simd_quatd) -> Angles {
        let right = q.act(SIMD3(1, 0, 0))
        let top = q.act(SIMD3(0, 1, 0))
        let face = q.act(SIMD3(0, 0, 1))
        let degrees = 180.0 / Double.pi
        return Angles(pitch: atan2(top.z, face.z) * degrees,
                      roll: asin(max(-1, min(1, -right.z))) * degrees,
                      yaw: heading(of: q) * degrees)
    }

    /// Radians, left positive.
    static func heading(of q: simd_quatd) -> Double {
        let right = q.act(SIMD3(1, 0, 0))
        if hypot(right.x, right.y) > 0.01 { return atan2(right.y, right.x) }
        // Standing on its long edge: the right edge has no heading, the top does.
        let top = q.act(SIMD3(0, 1, 0))
        return atan2(-top.x, top.y)
    }

    /// The pose reined in: one for one at first, then never past `limit` radians.
    /// Going through the sine keeps it continuous for a Joy-Con turned upside down.
    static func restrained(_ q: simd_quatd, limit: Double) -> simd_quatd {
        let length = simd_length(q.imag)
        guard length > 1e-9 else { return simd_quatd(ix: 0, iy: 0, iz: 0, r: 1) }
        let angle = limit * tanh(2 * q.real * length / limit)
        return simd_quatd(angle: angle, axis: q.imag / length)
    }

    /// The same pose with `heading` treated as straight ahead. Tilt is kept,
    /// because gravity makes that absolute.
    static func recentered(_ q: simd_quatd, heading: Double) -> simd_quatd {
        simd_quatd(angle: -heading, axis: SIMD3(0, 0, 1)) * q
    }
}

/// The heading one Joy-Con counts as straight ahead. Nothing measures where the
/// screen is, so this starts as wherever the Joy-Con points when its data starts
/// and then follows small errors: held still close to straight ahead, it is
/// taken to be pointing straight ahead. One per Joy-Con, because each one's
/// heading starts and drifts on its own.
///
/// A class that views do not observe: it changes with every report, and the
/// report itself already redraws the view.
final class HeadingReference {
    static let stillAngle = 1.5 * Double.pi / 180   // stays within this of one pose...
    static let stillSeconds = 1.0                   // ...for this long to be still
    static let captureAngle = 15.0 * Double.pi / 180
    static let easeSeconds = 1.0
    /// Below this the right edge is close to vertical and has no steady heading.
    private static let minimumHorizontal = 0.3

    /// Still easing towards straight ahead, so it needs further reports.
    private(set) var isSettling = false
    private var zero: Double?
    private var anchor: (pose: simd_quatd, time: Double)?
    private var lastTime = 0.0

    /// Wherever the next report points becomes straight ahead.
    func reset() {
        zero = nil
        anchor = nil
        isSettling = false
    }

    func apply(to q: simd_quatd) -> simd_quatd {
        JoyConPose.recentered(q, heading: zero ?? JoyConPose.heading(of: q))
    }

    /// Takes one report, nil when the Joy-Con stopped sending. `time` in seconds.
    func update(_ q: simd_quatd?, at time: Double) {
        guard let q else { return reset() }
        let heading = JoyConPose.heading(of: q)
        let step = min(max(time - lastTime, 0), 0.25)
        lastTime = time
        guard let zero, let anchor else {
            self.zero = zero ?? heading
            anchor = (q, time)
            return
        }
        let turned = 2 * acos(min(1, abs(simd_dot(anchor.pose.vector, q.vector))))
        isSettling = false
        guard turned <= Self.stillAngle else {
            self.anchor = (q, time)
            return
        }
        let right = q.act(SIMD3(1, 0, 0))
        guard time - anchor.time >= Self.stillSeconds,
              hypot(right.x, right.y) >= Self.minimumHorizontal else { return }
        let offset = remainder(heading - zero, 2 * .pi)
        if abs(offset) <= Self.captureAngle {
            self.zero = zero + offset * (1 - exp(-step / Self.easeSeconds))
            isSettling = abs(offset) > 0.5 * .pi / 180
        }
    }
}
