//
//  PlayScatter.swift
//  Where the Jelmiko stand while Play waits (play-spread-r1; owner 2026-11-23: "stop making them line up when playing they can be anywhere just in angle why do you keep doing that").
//  No row, no triangle, no fixed slots: every throw each Jelmiko gets a fresh free spot anywhere on the visible floor (front, back, left, right, near, far), drawn at random and kept apart.
//  The numbers are pure functions here (tests call them); `PlayToss.drawHomes` is the controller's glue and the bubble wand uses `draw` for its own area.
//

import Foundation
import simd

nonisolated enum PlayScatter {
    /// Every pair at least this far apart; when the floor cannot give it, the best of the draws that gave at least `floorDist`.
    static let wantDist: Float = 2.4
    static let floorDist: Float = 1.7
    /// The depths of two or more Jelmiko differ by at least this much (never a row: all within 0.5 of one depth).
    static let minDepthSpread: Float = 0.9
    /// A fresh spot is at least this far from where he stood last time.
    static let minMove: Float = 1.0

    /// The floor the Jelmiko may stand on: the z range, the most |x| at each depth, and a last test (HUD buttons, furniture, the net's keep-out).
    struct Region {
        var zLo: Float, zHi: Float
        var xHalf: (Float) -> Float
        var ok: (SIMD2<Float>) -> Bool
    }

    /// `n` spots in `r`: every pair >= wantDist (else the best draw), the depths spread (not a row), each >= minMove from the nearest of `prev`. `rnd` gives 0..<1.
    static func draw(count n: Int, region r: Region, prev: [SIMD2<Float>], rnd: () -> Float) -> [SIMD2<Float>] {
        guard n > 0 else { return [] }
        func one() -> SIMD2<Float>? {
            for _ in 0..<30 {
                let z = r.zLo + rnd() * max(r.zHi - r.zLo, 0)
                let h = r.xHalf(z)
                let p = SIMD2((rnd() * 2 - 1) * h, z)
                if r.ok(p) { return p }
            }
            return nil
        }
        var best: (score: Float, pts: [SIMD2<Float>])?
        for attempt in 0..<500 {
            var pts = [SIMD2<Float>]()
            for _ in 0..<n { if let p = one() { pts.append(p) } }
            guard pts.count == n else { continue }
            var mind: Float = 99
            for a in 0..<n { for b in (a + 1)..<max(n, a + 1) { mind = min(mind, simd_distance(pts[a], pts[b])) } }
            let zs = pts.map(\.y), spread = (zs.max() ?? 0) - (zs.min() ?? 0)
            if n >= 2, spread < minDepthSpread { continue }
            let needMove = attempt < 300
            if needMove, !prev.isEmpty, pts.contains(where: { p in (prev.map { simd_distance($0, p) }.min() ?? 9) < minMove }) { continue }
            if n == 1 || mind >= wantDist { return pts }
            if mind >= floorDist, best == nil || mind > best!.score { best = (mind, pts) }
        }
        if let b = best { return b.pts }
        // nothing met the floor distance (a narrow floor): the draw with the widest gaps, spread by a fixed fallback
        var fallback = [SIMD2<Float>]()
        for k in 0..<n { let f = (Float(k) + 0.5) / Float(n); let z = r.zLo + (k % 2 == 0 ? 0.3 : 0.7) * (r.zHi - r.zLo); fallback.append(SIMD2((f * 2 - 1) * r.xHalf(z) * 0.8, z)) }
        return fallback
    }
}
