//
//  WearHeadFit.swift
//  Face and head wear ride the HEAD, not the whole-body rigid carry. The carry (EyeMaskModel.Carry: centroid + best-fit rotation + ONE squash about the body centre) is right while
//  the body deforms as a whole, but in a sit or a spring crouch the belly squashes to ~0.66 while the head keeps its height and shifts back: the carry then puts glasses ~11 cm in
//  front of the face, a top hat / ears / bow 15-19 cm down in the head, caps and visors up in the air (wear-sweep-r1 audit, wear-fit-head-r1).
//  Every frame the head's own frame is fitted to the skin that is drawn (the upper egg vertices, rest -> skin: translation, rotation, a vertical squash), and head / face pieces use it
//  in place of the body carry as far as the carry misses the skin: a dead band (`deadband`) keeps every pose where the carry already fits (rest, walk, the stand) EXACTLY as it was.
//

import simd
import Foundation

nonisolated enum HeadFit {
    /// Master switch (tests compare before / after).
    nonisolated(unsafe) static var enabled = true
    /// Mean distance (m) between where the body carry puts the head and where the skin draws it: below `deadband` the carry is used untouched, at `deadband + ramp` the head frame is.
    nonisolated(unsafe) static var deadband: Float = 0.02, ramp: Float = 0.03
    /// The head frame only takes over where the body is really squashed (a sit, a crouch): it is off above `squashOn` (the carry's squash) and fully on `squashRamp` below it, so the walk, the stand and every
    /// pose that keeps the body near its rest height ride the body carry exactly as before.
    nonisolated(unsafe) static var squashOn: Float = 0.99, squashRamp: Float = 0.05
    /// Captures / tests: the largest miss seen (m), and `WEARFIT_BAND="deadband,ramp"` to tune the band without a rebuild.
    nonisolated(unsafe) static var maxMiss: Float = 0
    nonisolated(unsafe) static var lastMiss: Float = 0, lastWeight: Float = 0, lastGate: Float = 0, lowestSquash: Float = 9
    private static let bandEnv: Void = {
        if let e = ProcessInfo.processInfo.environment["WEARFIT_BAND"] { let v = e.split(separator: ",").compactMap { Float($0) }; if v.count == 2 { deadband = v[0]; ramp = v[1] } }
        if let e = ProcessInfo.processInfo.environment["WEARFIT_SQUASH"] { let v = e.split(separator: ",").compactMap { Float($0) }; if v.count == 2 { squashOn = v[0]; squashRamp = v[1] } }
    }()
    static let minSquash: Float = 0.7, maxSquash: Float = 1.3

    /// The carry head and face pieces ride.
    static func carry(_ c: EyeMaskModel.Carry, skin: UnsafePointer<Float>?, body: WearBody) -> EyeMaskModel.Carry {
        guard enabled, let skin, !body.headIndices.isEmpty else { return c }
        _ = bandEnv
        let gate = smooth((squashOn - c.squash) / squashRamp)
        lastGate = gate; lowestSquash = min(lowestSquash, c.squash)
        if gate <= 0 { lastMiss = 0; lastWeight = 0; return c }
        let idx = body.headIndices
        let n = Float(idx.count)
        // how far the body carry is from the drawn skin over the head
        var c1 = SIMD3<Float>.zero, miss: Float = 0
        for i in idx {
            let o = 6 * i
            let s = SIMD3(skin[o], skin[o + 1], skin[o + 2])
            if !(s.x.isFinite && s.y.isFinite && s.z.isFinite) { return c }
            c1 += s
            miss += simd_length(c.world(body.pos[i]) - s)
        }
        c1 /= n
        miss /= n
        let w = smooth((miss - deadband) / ramp) * gate
        lastMiss = miss; lastWeight = w; maxMiss = max(maxMiss, miss)
        if w <= 0 { return c }
        // rest -> skin: rotation by the polar factor of sum (skin - c1)(rest - c0)^T
        let c0 = body.headCentre
        var h = simd_float3x3(0)
        for i in idx {
            let o = 6 * i
            let ps = SIMD3(skin[o], skin[o + 1], skin[o + 2]) - c1, pr = body.pos[i] - c0
            h += simd_float3x3(columns: (ps * pr.x, ps * pr.y, ps * pr.z))
        }
        guard let R = polar(h) else { return c }
        // the head's vertical squash (least squares on y in the head frame)
        var num: Float = 0, den: Float = 1e-9
        let Rt = R.transpose
        for i in idx {
            let o = 6 * i
            let u = Rt * (SIMD3(skin[o], skin[o + 1], skin[o + 2]) - c1), pr = body.pos[i] - c0
            num += u.y * pr.y; den += pr.y * pr.y
        }
        let sh = min(maxSquash, max(minSquash, num / den))
        let sxz = 1 / sh.squareRoot()
        let rest = c.restCentroid
        let centroid = c1 + R * SIMD3(sxz * (rest.x - c0.x), sh * (rest.y - c0.y), sxz * (rest.z - c0.z))
        let q = simd_quatf(R)
        var out = c
        out.centroid = c.centroid + (centroid - c.centroid) * w
        out.rotation = simd_slerp(c.rotation, q, w)
        out.squash = c.squash + (sh - c.squash) * w
        return out
    }

    @inline(__always) private static func smooth(_ x: Float) -> Float { let t = min(max(x, 0), 1); return t * t * (3 - 2 * t) }

    /// The rotation of the polar decomposition of `m` (Newton iteration), nil when it is singular or a reflection.
    static func polar(_ m: simd_float3x3) -> simd_float3x3? {
        let d = simd_determinant(m)
        guard d.isFinite, d > 1e-9 else { return nil }
        var r = m
        for _ in 0..<12 {
            let inv = r.inverse.transpose
            let next = (r + inv) * 0.5
            let delta = (next - r)
            r = next
            if simd_length(delta.columns.0) + simd_length(delta.columns.1) + simd_length(delta.columns.2) < 1e-6 { break }
        }
        return r
    }

    // MARK: face pieces worn over a brim

    /// Aviator goggles sit across the brow, where a team cap's visor or the pirate hat's brim already is: the lenses were buried under it. Worn with one of those hats the goggles are seated
    /// on top of the hat instead (rest-space offset, head frame): up onto the crown and a little forward. nil = worn as authored.
    nonisolated(unsafe) static var goggleLift: [WearLook: SIMD3<Float>] = {
        var t: [WearLook: SIMD3<Float>] = [.capTeamPink: SIMD3(0, 0.12, 0.04), .capTeamSky: SIMD3(0, 0.12, 0.04), .pirateHat: SIMD3(0, 0.17, 0.04)]
        if let e = ProcessInfo.processInfo.environment["WEARFIT_GOGGLE_LIFT"] {          // (captures: "dy,dz,dyPirate")
            let v = e.split(separator: ",").compactMap { Float($0) }
            if v.count == 3 { t = [.capTeamPink: SIMD3(0, v[0], v[1]), .capTeamSky: SIMD3(0, v[0], v[1]), .pirateHat: SIMD3(0, v[2], v[1])] }
        }
        return t
    }()
    /// The seat offset of `face` worn with `hat` (fully on at `hatScale` 1; it eases with the hat's poof).
    static func faceOverHat(_ face: WearLook, hat: WearLook?, hatScale: Float) -> SIMD3<Float> {
        guard enabled, face == .gogglesAviator, let hat, let o = goggleLift[hat] else { return .zero }
        return o * smooth(hatScale)
    }
}
