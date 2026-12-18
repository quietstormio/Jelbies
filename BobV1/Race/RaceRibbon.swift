//
//  RaceRibbon.swift
//  The finish line's dressing, drawn per frame (the renderer's dynamic "ribbon" mesh): a thin pink-and-cream checkered tape strung across the track between the two
//  finish posts at a Jelmiko's belly height, and a checkered flag on top of each post flying OUTWARD, away from the track. Nothing hangs over a lane: the old overhead
//  banner stood between the camera and the runners.
//
//  The tape is whole until the first racer (the player or a rival) reaches the line. In that ONE frame it parts at his body: two halves, each pinned to its own post and
//  open to the edges of his lane. Each half is wound back into its post like a tape measure (half a second) while its free end sags a little; nothing is left on the track
//  for the later finishers, and both sides end the same way. The motion is a pure function of (finish position, break x, seconds since the break, racers in the way), so
//  every frame is the same wherever it is drawn and there is no state to carry.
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
    /// Half the gap the tape leaves round the racer that breaks it: his arms reach 0.83 to either side, so the free ends stop at the lane's edge.
    static let gap: Float = 0.9
    /// The tape parts when a racer's centre is this far short of the line (his front, a body radius ahead of his centre, touches it).
    static let reach: Float = 0.45
    /// Seconds the halves take to wind back into their posts.
    static let settle: Float = 0.5
    /// The flags: size and how far they wave (world units).
    static let flagW: Float = 0.62, flagH: Float = 0.42

    private static let ground: Float = 0.04

    /// One half of the tape, pinned to its post, `t` seconds after it parted. It is a straight length of tape that is wound back into its post like a tape measure while its
    /// free end sags a little: nothing stretches (the cells keep their size and are taken up at the post, so the pink / cream pattern slides toward the post with the free
    /// end), the free end always moves away from the racer that broke it and never goes lower than 0.25 above the track, and after `settle` seconds nothing is left. `clip`
    /// = the longest the half may be (a racer in the way: see `mesh`). Returns the nodes from the pin to the free end and each node's place along the ORIGINAL tape
    /// (`m`, from the pin: the pink / cream cells are `floor(m / cell)`); empty when the half is all wound in.
    static func halfNodes(pinX: Float, freeX: Float, t: Float, clip: Float? = nil) -> (pts: [SIMD3<Float>], m: [Float]) {
        let d: Float = freeX > pinX ? 1 : -1
        let L = abs(freeX - pinX)
        let e = ease(max(0, min(1, t / settle)))
        let ell = min(L * (1 - e), clip ?? .infinity)
        guard ell > 0.02 else { return ([], []) }
        let off = L - ell                                              // how much of the tape is wound in
        let k = ease(max(0, min(1, t / 0.20)))
        let theta = -asinf(min(1, (height - 0.25) / ell)) * k           // sag, in the plane of the posts
        var ms: [Float] = [off]
        var kk = Int((off / cell).rounded(.down)) + 1
        while Float(kk) * cell < L - 1e-4 { ms.append(Float(kk) * cell); kk += 1 }
        ms.append(L)
        let pts = ms.map { m -> SIMD3<Float> in let s = m - off; return SIMD3(pinX + d * s * cosf(theta), height + s * sinf(theta), 0) }
        return (pts, ms)
    }
    static func half(pinX: Float, freeX: Float, t: Float, clip: Float? = nil) -> [SIMD3<Float>] { halfNodes(pinX: pinX, freeX: freeX, t: t, clip: clip).pts }

    /// The tape and the flags at the finish line `(x, z)` (the course's finish centre), as a world-space mesh. `breakX` = the x (relative to the finish centre) of the body that
    /// broke it (nil = whole); `t` = seconds since it parted; `others` = every racer whose front has touched the tape (x, seconds since): each cuts the tape at his body too, and what he cuts off falls and is gone in a quarter of a second (a near tie in two lanes);
    /// `wave` = a clock for the flags (nil = still: Reduce Motion).
    static func mesh(finishX fx: Float, finishZ fz: Float, breakX: Float?, t: Float, others: [(x: Float, t: Float)] = [], wave: Float? = nil) -> RoomMesh {
        let b = RoomMeshBuilder()
        let pink = RaceModels.banner, cream = RaceModels.white
        let pinInner = postX - postHalf
        let cells = Int((2 * pinInner / cell).rounded())
        /// A strip along `pts` (`vertical`: its width hangs straight down, so a falling piece never reaches sideways past its own ends) (cell `i` between `pts[i]` and `pts[i + 1]` is pink or cream by `col(i)`), double-sided; its width runs "down" from the tape within the plane of the posts.
        func strip(_ pts: [SIMD3<Float>], left: Bool, vertical: Bool = false, col: (Int) -> Int) {
            for k in 1..<pts.count {
                let a = pts[k - 1], c = pts[k]
                let tg = simd_normalize(c - a)
                let w = vertical ? SIMD3<Float>(0, -width, 0) : (left ? SIMD3<Float>(tg.y, -tg.x, 0) : SIMD3<Float>(-tg.y, tg.x, 0)) * width
                b.color = col(k - 1) % 2 == 0 ? pink : cream
                b.flatQuad(a, c, c + w, a + w, normal: SIMD3(0, 0, 1))
                b.flatQuad(a, a + w, c + w, c, normal: SIMD3(0, 0, -1))
            }
        }
        if let bx = breakX {
            let x = max(-postX + 1.0, min(postX - 1.0, bx))
            for (pin, left) in [(-pinInner, true), (pinInner, false)] {
                let d: Float = left ? 1 : -1
                let free = x + d * -gap
                let clip = others.map { d * (max(-postX + 1.0, min(postX - 1.0, $0.x)) - pin) - gap }.min()
                let h = halfNodes(pinX: pin, freeX: free, t: t, clip: clip)
                let nodes = h.pts.map { SIMD3(fx + $0.x, $0.y, fz + $0.z) }
                if nodes.count > 1 {
                    // (the right half counts its cells from the right post: the same cells as the whole tape)
                    strip(nodes, left: left, col: { i in Int(((h.m[i] + h.m[i + 1]) / 2 / cell).rounded(.down)) + (left ? 0 : cells - 1) })
                }
                // what a later racer cut off the end of this half: it drops and is gone (his cut is the latest one touching this half)
                if let clip, let tc = others.filter({ d * (max(-postX + 1.0, min(postX - 1.0, $0.x)) - pin) - gap <= clip + 1e-4 }).map(\.t).min(), tc < 0.25 {
                    let full = halfNodes(pinX: pin, freeX: free, t: t)
                    let cutX = pin + d * max(clip + 2 * gap, 0)          // (his own gap is cleared: the piece is what is left beyond it)
                    var piece: [SIMD3<Float>] = [], pm: [Float] = []
                    for (k, p) in full.pts.enumerated() {
                        if d * (p.x - cutX) >= 0 {
                            if piece.isEmpty, k > 0 {
                                let a = full.pts[k - 1], u = abs(p.x - a.x) > 1e-5 ? (cutX - a.x) / (p.x - a.x) : 0
                                piece.append(a + (p - a) * u); pm.append(full.m[k - 1] + (full.m[k] - full.m[k - 1]) * u)
                            }
                            piece.append(p); pm.append(full.m[k])
                        }
                    }
                    let fall = (height - 0.1) * ease(max(0, min(1, tc / 0.22)))
                    let low = piece.map { SIMD3(fx + $0.x, max(0.06 + width, $0.y - fall), fz) }
                    if low.count > 1, simd_length(low.last! - low.first!) > 1e-3 {
                        strip(low, left: left, vertical: true, col: { i in Int(((pm[i] + pm[i + 1]) / 2 / cell).rounded(.down)) + (left ? 0 : cells - 1) })
                    }
                }
            }
        } else {
            let pts = (0...cells).map { k -> SIMD3<Float> in SIMD3(fx - pinInner + cell * Float(k), height, fz) }
            strip(pts, left: true, col: { $0 })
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
