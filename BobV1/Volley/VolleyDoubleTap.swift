//
//  VolleyDoubleTap.swift
//  Switching to your teammate in Jelly Volleyball by a double tap, as plain testable pieces: the timing of two taps (`VolleyDoubleTap`) and which Jelmiko a point on the screen means
//  (`VolleyPick`). The screen (VolleyChrome) feeds them every finger that lifts after a short, still touch, in the court layer's own coordinate space, so the same code serves the left
//  half (where the floating stick lives) and the right half. Whatever the auto-switch setting, a double tap on either of your two Jelmiko gives you that one.
//

import Foundation
import CoreGraphics
import simd

/// Two short taps close together in time and place.
struct VolleyDoubleTap {
    /// The most time between the two taps (touch-ups) and the most distance (points).
    static let window: TimeInterval = 0.3
    static let slop: CGFloat = 70
    /// A tap is a short, still touch: it lasts no longer than this and the finger moves no further than this.
    static let maxPress: TimeInterval = 0.3
    static let maxTravel: CGFloat = 16
    private var last: (at: CGPoint, time: TimeInterval)?

    /// A finger lifted at `at` / `time` after `press` seconds and `travel` points of movement. True when this tap completes a double tap (the pair is then used up).
    mutating func lift(at: CGPoint, time: TimeInterval, press: TimeInterval, travel: CGFloat) -> Bool {
        guard press <= Self.maxPress, travel <= Self.maxTravel else { last = nil; return false }
        if let l = last, time - l.time <= Self.window, time >= l.time, hypot(at.x - l.at.x, at.y - l.at.y) <= Self.slop {
            last = nil
            return true
        }
        last = (at, time)
        return false
    }
    mutating func reset() { last = nil }
}

enum VolleyPick {
    /// The screen point of a body's middle (its centre height is half its crown height).
    static func centre(_ body: SIMD3<Float>, size: CGSize) -> CGPoint? {
        GameCamera.screenPoint(floor: SIMD2(body.x, body.z), y: body.y * 0.5, size: size)
    }

    /// The screen reach of a body: how far from its upright axis (feet to crown) still counts as touching it (about a body and three quarters wide, measured from the projected
    /// court so it follows the portrait / landscape camera, never under 72 or over 170).
    static func reach(_ body: SIMD3<Float>, size: CGSize) -> CGFloat? {
        guard let w = width(body, size: size) else { return nil }
        return min(max(w * 1.75, 72), 170)
    }

    /// The projected width (points) of a body at its middle (a body is ~1.1 world units across).
    private static func width(_ body: SIMD3<Float>, size: CGSize) -> CGFloat? {
        // across the view, not along the court: the screen's right on the sand is (cos az, -sin az) (VolleyScene beachViewAzimuth), so end-on the width is measured in z, not in the depth axis x
        _ = GameCamera.screenPoint(floor: .zero, size: size)          // (sets the aspect the azimuth is read for)
        let az = GameCamera.beachViewAzimuth, rx = cosf(az) * 0.55, rz = -sinf(az) * 0.55
        guard let l = GameCamera.screenPoint(floor: SIMD2(body.x - rx, body.z - rz), y: body.y * 0.5, size: size),
              let r = GameCamera.screenPoint(floor: SIMD2(body.x + rx, body.z + rz), y: body.y * 0.5, size: size) else { return nil }
        return hypot(r.x - l.x, r.y - l.y)
    }

    /// The nearest of your two Jelmiko (0 or 1) to `at`, nil when the point is on neither. A body is its upright axis on the screen (feet to crown, a capsule round it), not its middle: in the
    /// diagonal view the two team-mates stand one behind the other, and a point just above the front one's head is nearer the back one's middle but is still the front one's head.
    /// Within the generous reach the nearer axis wins; where the point lies inside the silhouette of both (they overlap on the screen) the body nearer the camera wins, which is the one drawn on top.
    static func nearest(bodies: [SIMD3<Float>], at: CGPoint, size: CGSize) -> Int? {
        var best: (i: Int, d: CGFloat)?
        var front: (i: Int, depth: Float)?
        for i in 0..<min(2, bodies.count) {
            let b = bodies[i]
            guard let reach = reach(b, size: size), let w = width(b, size: size),
                  let feet = GameCamera.screenPoint(floor: SIMD2(b.x, b.z), y: 0, size: size),
                  let top = GameCamera.screenPoint(floor: SIMD2(b.x, b.z), y: b.y, size: size) else { continue }
            let d = segmentDistance(at, feet, top)
            guard d < reach else { continue }
            if d < (best?.d ?? .infinity) { best = (i, d) }
            if d <= w / 2 {          // inside this body's silhouette
                let depth = (GameCamera.camera(aspect: Float(size.width / size.height)).viewProj * SIMD4<Float>(b.x, b.y * 0.5, b.z, 1)).w          // (the distance along the view: smaller = nearer the camera)
                if depth < (front?.depth ?? .infinity) { front = (i, depth) }
            }
        }
        return front?.i ?? best?.i
    }

    private static func segmentDistance(_ p: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
        let abx = b.x - a.x, aby = b.y - a.y
        let l2 = abx * abx + aby * aby
        let t = l2 < 1e-6 ? 0 : min(1, max(0, ((p.x - a.x) * abx + (p.y - a.y) * aby) / l2))
        return hypot(p.x - (a.x + t * abx), p.y - (a.y + t * aby))
    }
}
