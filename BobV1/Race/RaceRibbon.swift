//
//  RaceRibbon.swift
//  The finish line's dressing, drawn per frame (the renderer's dynamic "ribbon" mesh): a thin pink-and-cream checkered tape strung across the track between the two
//  finish posts at a Jelmiko's belly height, and a checkered flag on top of each post flying OUTWARD, away from the track. Nothing hangs over a lane: the old overhead
//  banner stood between the camera and the runners.
//
//  The tape is whole until the first racer (the player or a rival) reaches the line. In that ONE frame it parts at his body: two halves, each pinned to its own post,
//  made of fixed-length links (a rope: it never stretches). Each half is thrown back toward its post, swings down on its pin and is gathered into a small heap at the
//  foot of its post (outside the lanes), stays there for the later finishers. The motion is a pure function of (finish position, break x, seconds since the break):
//  the rope is re-run from the break at a fixed 1/120 s step, so every frame is the same wherever it is drawn and there is no state to carry.
//

import Foundation
import simd

nonisolated enum RaceRibbon {
    /// Height of the tape's top edge above the track, its width, and the length of one pink / cream cell.
    static let height: Float = 0.50, width: Float = 0.10
    /// One pink / cream cell: the span between the posts' inner faces cut into 26 (so a whole tape and its two halves share their cell edges).
    static let cell: Float = 2 * (postX - postHalf) / 26
    /// The posts stand just inside the clay's edge, outside the lanes (the outer lane's edge is 2.4); the tape is pinned on their inner faces.
    static let postX: Float = 2.62
    static let postHalf: Float = 0.06, postHeight: Float = 1.15
    /// Half the gap the tape leaves round the racer that breaks it (a body's half width, and a little).
    static let gap: Float = 0.52
    /// The tape parts when a racer's centre is this far short of the line (his front, a body radius ahead of his centre, touches it).
    static let reach: Float = 0.45
    /// Seconds after which the halves are at rest.
    static let settle: Float = 2.2
    /// The flags: size and how far they wave (world units).
    static let flagW: Float = 0.62, flagH: Float = 0.42

    private static let ground: Float = 0.04

    /// One half of the tape, pinned to its post, `t` seconds after it parted: a straight length of tape that rewinds toward its post like a tape measure (the cells keep
    /// their size and are taken up one by one at the post; nothing stretches) while its free end drops, until a short streamer hangs from the post. The end is always
    /// above the ground and always moves away from the racer that broke it. Returns the nodes from the pin to the free end (every one a point of the tape).
    static func half(pinX: Float, freeX: Float, t: Float) -> [SIMD3<Float>] {
        let d: Float = freeX > pinX ? 1 : -1
        let L = abs(freeX - pinX)
        let stub = min(L, 0.34)
        let e = ease(max(0, min(1, (t - 0.05) / 0.60)))
        let ell = L + (stub - L) * e                                  // length of tape still out
        let k = ease(max(0, min(1, t / 0.30)))                      // how far the end has dropped
        let drop = ell > 1e-4 ? min(1, (height - 0.12) / ell) : 1    // the end never goes lower than 0.12 above the track
        let theta = -asinf(drop) * k
        let ramp = ease(max(0, min(1, t / 0.15)))
        let n = max(1, Int((ell / cell).rounded(.up)))
        return (0...n).map { i in
            let s = ell * Float(i) / Float(n)
            let u = ell > 1e-4 ? s / ell : 0
            var p = SIMD3<Float>(pinX + d * s * cosf(theta), height + s * sinf(theta), 0)
            p.z = 0.10 * ramp * u * sinf(13 * t - 6 * u) * expf(-2.2 * t)
            return p
        }
    }

    /// The tape and the flags at the finish line `(x, z)` (the course's finish centre), as a world-space mesh. `breakX` = the x (relative to the finish centre) of the body that
    /// broke it (nil = whole); `t` = seconds since it parted; `wave` = a clock for the flags (nil = still: Reduce Motion).
    static func mesh(finishX fx: Float, finishZ fz: Float, breakX: Float?, t: Float, wave: Float? = nil) -> RoomMesh {
        let b = RoomMeshBuilder()
        let pink = RaceModels.banner, cream = RaceModels.white
        let pinInner = postX - postHalf
        let cells = Int((2 * pinInner / cell).rounded())
        /// A strip along `pts` (one pink / cream cell per link), double-sided; the width runs down from the node, flat on the ground where the tape lies.
        func strip(_ pts: [SIMD3<Float>], index: (Int) -> Int) {
            for k in 1..<pts.count {
                let a = pts[k - 1], c = pts[k]
                let tg = c - a
                let gr = max(0, min(1, 1 - (min(a.y, c.y) - ground) / 0.22))
                let face = simd_normalize(SIMD3<Float>(0, gr, 1 - gr))
                let wv = simd_cross(tg, face)
                let w = simd_length(wv) > 1e-5 ? simd_normalize(wv) * width : SIMD3<Float>(0, -width, 0)
                let w2 = w.y > 0 && gr < 0.5 ? -w : w          // (down from the line when upright)
                let col = index(k - 1) % 2 == 0 ? pink : cream
                let nrm = simd_normalize(simd_cross(tg, w2))
                b.color = col
                b.flatQuad(a, c, c + w2, a + w2, normal: nrm)
                b.flatQuad(a, a + w2, c + w2, c, normal: -nrm)
            }
        }
        if let bx = breakX {
            let x = max(-postX + 1.0, min(postX - 1.0, bx))
            for (pin, freeX, left) in [(-pinInner, x - gap, true), (pinInner, x + gap, false)] {
                let nodes = half(pinX: pin, freeX: freeX, t: t).map { SIMD3(fx + $0.x, $0.y, fz + $0.z) }
                strip(nodes, index: { left ? $0 : cells - 1 - $0 })
            }
        } else {
            let pts = (0...cells).map { k -> SIMD3<Float> in SIMD3(fx - pinInner + cell * Float(k), height, fz) }
            strip(pts, index: { $0 })
        }
        // flags: a checkered cloth on top of each post, flying away from the track
        let cols = 6, rows = 4
        for s in [Float(-1), 1] {
            let px = fx + s * postX
            func pt(_ i: Int, _ j: Int) -> SIMD3<Float> {
                let u = Float(i) / Float(cols), v = Float(j) / Float(rows)
                let wz: Float = wave.map { 0.07 * u * sinf(6 * $0 - 5 * u + (s > 0 ? 0 : 1.3)) } ?? 0
                let droop: Float = -0.04 * u * u
                return SIMD3(px + s * (postHalf + flagW * u), postHeight - 0.02 - flagH * (1 - v) + droop, fz + wz)
            }
            for i in 0..<cols { for j in 0..<rows {
                let a = pt(i, j), c = pt(i + 1, j), d2 = pt(i + 1, j + 1), e = pt(i, j + 1)
                b.color = (i + j) % 2 == 0 ? pink : cream
                let nrm = SIMD3<Float>(0, 0, 1)
                b.flatQuad(a, c, d2, e, normal: nrm)
                b.flatQuad(a, e, d2, c, normal: -nrm)
            } }
        }
        return b.mesh
    }

    @inline(__always) private static func ease(_ x: Float) -> Float { x * x * (3 - 2 * x) }
}
