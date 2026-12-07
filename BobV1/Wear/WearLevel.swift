//
//  WearLevel.swift
//  Encircling wearables (a bandana string, a sweatband, a bow-tie band, a scarf wrap, a necklace string, a waistband, a collar ...) must read as a straight, level
//  loop round the body, whatever the skin underneath does. Bound to a single skin triangle they rode its jiggle (a wavy string), the neck lift raised the sides
//  into a U, and the limb push slid a vertex up or down the wall around an arm (a dip).
//
//  Here such a part is LEVELLED: every vertex keeps its authored height and its azimuth round the body's own vertical axis (x = 0, z = WearBody.axisZ, in the rest
//  frame the carry maps to the world), and only its RADIUS follows the current skin (the skin's radius under it, plus the authored stand-off). The loop therefore
//  tilts with the body as a whole and never waves. Where a limb is out at the loop's height, the loop clears it by a smooth, symmetric RADIAL bulge (the same
//  outward amount over a window of azimuth, falling off C1-smoothly), never vertically.
//
//  What is levelled: the vertices of every thin, bound, non-hanging ring part (azimuth coverage >= 24/36 bins, height span <= 0.21) and, for the rest of that piece,
//  every bound vertex (a bandana's cloth and knot, a scarf's tails, a necklace's pearls and pendant), so the hanging bits stay attached to their loop. Small
//  rigid parts (pearl, link, knot, dot) are levelled by their centre and stay rigid. A future item with such a part inherits all of this through `classify`.
//

import simd
import Foundation

nonisolated enum WearLevel {
    nonisolated(unsafe) static var enabled = ProcessInfo.processInfo.environment["WEARBAND_LEVEL"] != "off"
    /// Bulge mode: true = the loop leaves an arm by a radial bulge; false = it passes the arm (the arm is drawn over it).
    nonisolated(unsafe) static var bulge = ProcessInfo.processInfo.environment["WEARBAND_MODE"] != "pass"
    /// Half-width of the bulge (rad of azimuth) and its vertical reach (m): the smooth window every limb clearance is spread over.
    static let window: Float = 0.62, reachY: Float = 0.16
    /// neck-fit-r1: the most (m) the arm-clearance bulge of one vertex / rigid part may change from one drawn frame to the next. A swinging arm used to switch a bandana's bulge between 7.5 cm and 0 in ONE frame (the string
    /// jumped across the arm); now it moves in at most this step (neck pieces only: a hoodie's hem is a body-slot loop and keeps the old clearance). 0 = off (WEARBAND_BULGERATE=0, for before captures).
    nonisolated(unsafe) static var bulgeRate: Float = envF("WEARBAND_BULGERATE", 0.0099)
    /// wear-audit-r1 2026-11-22: these two are env-overridable for sweeps (WEARBAND_BULGEFULL / WEARBAND_BULGENONE). 0.16 / 0.30 was tried: pearls 9.7 -> 3.2 cm inside an arm, Diamond J 11 -> 7, bandana 6 -> 1.3,
    /// but the bulge then flips by up to 17 cm in one frame (testBandsDoNotPop 7.7 -> 16.8 cm), chain links stretch to 1.9x and a hoodie sinks 9 cm into Pip's tail: REJECTED, shipped values unchanged.
    /// Radius (m) over which the skin radius is dilated and averaged; a clearance up to `bulgeFull` is bulged around fully, beyond `bulgeNone` the limb is left to pass (an arm
    /// pointing straight out would need a tent as long as the arm): the amount fades smoothly between them.
    static let neighbourhood: Float = 0.06
    nonisolated(unsafe) static var bulgeFull: Float = envF("WEARBAND_BULGEFULL", 0.07), bulgeNone: Float = envF("WEARBAND_BULGENONE", 0.15)

    // MARK: the necklace tilt
    /// Necklace-class pieces (chains, pearl strings, the Diamond J) are kept on a TILTED loop in the body frame instead of a level one. The front centre keeps its authored height
    /// (`WearPrepared.tiltFrontY`: the pendant does not move on the chest); from `tiltFrom` rad of azimuth off the front (just past the mouth keep-out) the loop rises smoothly (C1,
    /// smoothstep) to `tiltSideY` over the arm tops (complete at `tiltSideAt`, the arm roots), and on to `tiltBackY` at the very back (slightly higher than at the sides). Over the
    /// rising part the authored height variation fades out (the art was drawn with its own sag) so every body sees the same clean curve. Bands, scarves, collars and waistbands stay level.
    nonisolated(unsafe) static var tiltOn = ProcessInfo.processInfo.environment["WEARBAND_TILT"] != "off"
    /// Absolute loop heights (m, body frame) at the sides and at the back, and the azimuths (rad off the front) where the rise starts (never lower than 0.44: past the mouth keep-out, the
    /// pendant does not move) and where it reaches the side height. Round 3 (candidate A, chosen by eye on the chain_r2 renders): the string runs clearly above the arm tops at rest (side 0.685,
    /// complete at 1.25 rad), back unchanged at 0.665, front / pendant unchanged. Round 1 (bd9be370) was 0.645 / 0.665 / 0.44 / 1.48 (`useLegacyTilt`). Everything is overridable from the
    /// environment (WEARBAND_TILT_SIDEY / _BACKY / _FROM / _SIDEAT) for sweeps and before / after captures.
    nonisolated(unsafe) static var tiltSideY: Float = envF("WEARBAND_TILT_SIDEY", 0.685), tiltBackY: Float = envF("WEARBAND_TILT_BACKY", 0.665)
    nonisolated(unsafe) static var tiltFrom: Float = envF("WEARBAND_TILT_FROM", 0.44), tiltSideAt: Float = envF("WEARBAND_TILT_SIDEAT", 1.25)
    // MARK: wear-fit-neck-r1: follow the skin's vertical slide
    /// In a sit (and the crouch before a super-jump) the skin under the mouth slides DOWN the body frame by up to 6 cm (the chin tucks, the chest folds) while the rigid fit the levelled loops and rigid parts ride
    /// (rotation + squash) does not: a bandana / Diamond J / medal disc / scarf knot then touched the open mouth. A neck piece's nodes (and rigid parts) are lowered by the skin's own drop under them,
    /// beyond a dead band (the rest pose's own settle, a few mm to 1 cm, moves nothing: rest frames are identical) and only downwards (the pieces never rise toward the mouth).
    /// WEARNECK_FOLLOW=off restores the old behaviour for before / after captures; WEARNECK_DEAD / WEARNECK_GAIN tune it.
    nonisolated(unsafe) static var followY = ProcessInfo.processInfo.environment["WEARNECK_FOLLOW"] != "off"
    nonisolated(unsafe) static var followDead: Float = envF("WEARNECK_DEAD", 0.03), followGain: Float = envF("WEARNECK_GAIN", 1)
    /// Only the front of the loop follows (the mouth is there; the sides ride the arm roots, the back is never seen with a face): full weight within `followFull` rad of the front, none from `followNone`.
    nonisolated(unsafe) static var followFull: Float = envF("WEARNECK_FULL", 0.8), followNone: Float = envF("WEARNECK_NONE", 1.3)
    @inline(__always) static func followWindow(az: Float) -> Float { 1 - smooth((abs(az) - followFull) / (followNone - followFull)) }
    /// The follow only acts on a body that is folded down (a sit, the crouch before a jump: squash well under 1): from `squashFull` (and under) in full, none from `squashNone` (a walk, a run, a lean, a bounce, the rest pose, which is squash 1: exactly zero there),
    /// so the "loops stay level" rule (testBandsStayLevelAndUnbroken) holds in every ordinary motion. A drop never exceeds `followMax`.
    nonisolated(unsafe) static var squashFull: Float = envF("WEARNECK_SQFULL", 0.85), squashNone: Float = envF("WEARNECK_SQNONE", 0.95), followMax: Float = envF("WEARNECK_MAX", 0.07)
    @inline(__always) static func followDrop(_ dy: Float, az: Float, squash: Float, follow: Float) -> Float {
        let g = (1 - smooth((squash - squashFull) / (squashNone - squashFull))) * follow
        guard g > 0 else { return 0 }
        return max(min(dy + followDead, 0) * followGain, -followMax) * followWindow(az: az) * g
    }
    /// Tests: the last piece's raw (before the dead band) vertical skin slide, per node.
    nonisolated(unsafe) static var recDy: [Float] = []
    static func envF(_ k: String, _ d: Float) -> Float { Float(ProcessInfo.processInfo.environment[k] ?? "") ?? d }
    static func useLegacyTilt() { tiltSideY = 0.645; tiltBackY = 0.665; tiltFrom = 0.44; tiltSideAt = 1.48 }   // (tiltFrom is const-equal in all rounds)
    /// The inner edge of a rigid link / gem / pearl is brought to this distance (m) from the skin at rest (the chain hugs the body).
    static let hugGap: Float = 0.002
    /// The side height is per piece: the chain takes `tiltSideY`; the tall rigid pieces (the Diamond J's gems stand 4.9 cm above their loop point, the pearls 4.6 cm) are capped so their TOP stays under
    /// the 0.72 neck-crease bound (J 0.670, pearls 0.672; the cap is the bound minus the piece's half-height, not a loosened bound). Never above `tiltSideY`.
    nonisolated(unsafe) static var capJ: Float = envF("WEARBAND_TILT_CAPJ", 0.670), capPearls: Float = envF("WEARBAND_TILT_CAPPEARLS", 0.672)
    static func sideY(_ l: WearLook) -> Float { l == .diamondJ ? (WearRules.diamondArc < 900 ? jSideY : min(tiltSideY, capJ)) : l == .pearls ? min(tiltSideY, capPearls) : tiltSideY }
    static func tilts(_ l: WearLook) -> Bool { tiltOn && (l == .diamondJ || l == .pearls || l == .bandanaCoral || l == .bandanaMint || l == .bandanaSun) }
    @inline(__always) private static func smooth(_ x: Float) -> Float { let u = min(max(x, 0), 1); return u * u * (3 - 2 * u) }
    /// 0 at the front (up to `tiltFrom`), 1 from the arm roots round the back. `from` / `at` replace the global window for one piece (the front-only Diamond J, `jWindow`).
    static func tiltWeight(az: Float, from: Float? = nil, at: Float? = nil) -> Float { let f = from ?? tiltFrom, a = at ?? tiltSideAt; return smooth((abs(az) - f) / (a - f)) }
    /// The height of the tilted loop at azimuth `az` (0 = front centre, +-pi = back centre) for a loop whose front centre is at `yFront`.
    static func loopY(az: Float, yFront: Float, side: Float? = nil, from: Float? = nil, at: Float? = nil) -> Float {
        let sy = side ?? tiltSideY
        let w1 = tiltWeight(az: az, from: from, at: at), w2 = smooth((abs(az) - (at ?? tiltSideAt)) / (Float.pi - (at ?? tiltSideAt)))
        return yFront + (sy - yFront) * w1 + (tiltBackY - sy) * w2
    }
    /// Where a point authored at height `y0` and azimuth `az` goes: a hanging part (a pendant) keeps its authored offset below the loop point; the loop itself fades its authored sag out.
    static func targetY(y0: Float, az: Float, yFront: Float, hanging: Bool, side: Float? = nil, from: Float? = nil, at: Float? = nil) -> Float {
        let rise = loopY(az: az, yFront: yFront, side: side, from: from, at: at) - yFront
        return hanging ? y0 + rise : yFront + rise + (y0 - yFront) * (1 - tiltWeight(az: az, from: from, at: at))
    }
    /// necklace-r1: the front-only Diamond J rises from the pendant to the neck crease over ITS OWN arc (from just past the mouth keep-out to the last stone), not over the whole body.
    /// nil = the global window (the old closed loop, WEAR_J_ARC=off, and every other piece).
    /// (the rise starts at `jFromRad` just past the mouth keep-out, is complete at `jAtRad`, and tops out at `jSideY`: only the first ~0.54 rad of it is drawn, so the last stones lift 4-5 cm)
    nonisolated(unsafe) static var jFromRad: Float = envF("WEARBAND_J_FROM", 0.15), jAtRad: Float = envF("WEARBAND_J_AT", 0.75), jSideY: Float = envF("WEARBAND_J_SIDEY", 0.64)
    static func jWindow(_ l: WearLook) -> (from: Float, at: Float)? {
        guard l == .diamondJ, WearRules.diamondArc < 900 else { return nil }
        return (jFromRad, jAtRad)
    }

    /// Tests: when set, `emit` records per vertex of the last piece how far the bulge moved it (`recBulge`) and how far the limb would have had to be cleared (`recRaw`; >= `bulgeFull` = an arm swallows it and is drawn over it).
    nonisolated(unsafe) static var record = false
    nonisolated(unsafe) static var recBulge: [Float] = [], recRaw: [Float] = []
    static let bins = 36, minBins = 24, maxSpan: Float = 0.21

    /// Finds the encircling parts of a prepared piece (before any lift) and flags the vertices to level. Sets `levelPiece`, `level`, `lvY0`.
    static func classify(_ p: WearPrepared, body: WearBody) {
        let n = p.rest.count
        p.level = [Bool](repeating: false, count: n); p.lvY0 = p.rest.map(\.y)
        p.lvDir = [SIMD2<Float>](repeating: .zero, count: n); p.lvExcess = [Float](repeating: 0, count: n)
        p.clusterLevel = [Bool](repeating: false, count: p.partNames.count)
        p.clusterY0 = [Float](repeating: 0, count: p.partNames.count); p.clusterDir = [SIMD2<Float>](repeating: .zero, count: p.partNames.count); p.clusterExcess = [Float](repeating: 0, count: p.partNames.count)
        p.levelPiece = false
        guard enabled, p.anyBound else { return }
        let zc = body.axisZ
        func bin(_ q: SIMD3<Float>) -> Int { min(bins - 1, Int((atan2(q.x, q.z - zc) + .pi) / (2 * .pi) * Float(bins))) }
        var byPart = [[Int]](repeating: [], count: p.partNames.count)
        for i in 0..<n where Int(p.partOfVertex[i]) < byPart.count { byPart[Int(p.partOfVertex[i])].append(i) }
        var ring = false
        var smallBins = Set<Int>(), smallCount = 0
        p.lvRing = [Bool](repeating: false, count: n)
        for vs in byPart where vs.count >= 8 {
            guard vs.allSatisfy({ p.w[$0] > 0.99 && p.h[$0] == 0 }) else { continue }
            var c = SIMD3<Float>.zero, lo = Float.infinity, hi = -Float.infinity
            for v in vs { c += p.rest[v]; lo = min(lo, p.rest[v].y); hi = max(hi, p.rest[v].y) }
            c /= Float(vs.count)
            if vs.allSatisfy({ simd_distance(p.rest[$0], c) <= 0.07 }) { smallBins.insert(bin(c)); smallCount += 1; continue }
            if vs.allSatisfy({ simd_distance(p.rest[$0], c) <= 0.12 }) { smallBins.insert(bin(c)); smallCount += 1 }                  // (a chain link: counts for the chain, is levelled per vertex)
            var b = Set<Int>()
            for v in vs { b.insert(bin(p.rest[v])) }
            if b.count >= minBins, hi - lo <= maxSpan { ring = true; for v in vs { p.lvRing[v] = true } }
        }
        let chain = (smallCount >= 8 && smallBins.count >= minBins) || (p.look == .diamondJ && WearRules.diamondArc < 900 && smallCount >= 3)          // (the front-only Diamond J: a short chain still levels and hugs)
        guard ring || chain else { return }
        p.levelPiece = true
        for i in 0..<n where p.w[i] > 0.001 { p.level[i] = true }
    }

    /// After the clusters are found: each levelled vertex's azimuth direction, its authored height and its stand-off outside the REST skin at that same height and azimuth
    /// (the skin point is found by a radial ray, so the loop never rides a lift up the wall); `lvBind` is that skin point, bound for the runtime.
    static func finalize(_ p: WearPrepared, body: WearBody) {
        guard p.levelPiece else { return }
        let zc = body.axisZ
        let floorOff: Float = -0.004                                            // (as the old seat: a string may sit 4 mm into the skin)
        /// The stand-off is read at the AUTHORED height (it is the piece's own thickness), the skin point it is bound to at the loop's (tilted) height.
        func dirExcess(_ r: SIMD3<Float>, hang: Bool, fallback: SurfaceBind, lift liftIn: Float? = nil) -> (dir: SIMD2<Float>, excess: Float, bind: SurfaceBind) {
            let o = SIMD2(r.x, r.z - zc), l = max(simd_length(o), 1e-5), d = o / l
            let lift = liftIn ?? lifted(r, hang: hang)
            if let h = body.radialHit(dir: d, y: r.y) {
                if lift != 0, let h2 = body.radialHit(dir: d, y: r.y + lift) { return (d, max(l - h.rho, floorOff), h2.bind) }
                return (d, max(l - h.rho, floorOff), h.bind)
            }
            let f = body.restFoot(fallback)
            return (d, l - simd_length(SIMD2(f.x, f.z - zc)), fallback)
        }
        // the tilted loop: where its front centre is (the mean authored height of the loop's own, non-hanging vertices within 0.3 rad of the front)
        if p.tilted {
            var sum: Float = 0, cnt: Float = 0
            for i in 0..<p.rest.count where p.level[i] && p.h[i] == 0 && abs(atan2(p.rest[i].x, p.rest[i].z - zc)) < 0.3 { sum += p.rest[i].y; cnt += 1 }
            p.tiltFrontY = cnt > 0 ? sum / cnt : p.pivot.y
        }
        /// How far the tilt moves a point authored at `q` (0 for a level piece).
        func lifted(_ q: SIMD3<Float>, hang: Bool) -> Float { p.tilted ? targetY(y0: q.y, az: atan2(q.x, q.z - zc), yFront: p.tiltFrontY, hanging: hang, side: p.tiltSide, from: p.tiltFromP, at: p.tiltAtP) - q.y : 0 }
        // a bandana's string is a TUBE: every vertex of a cross-section takes the lift of the tube's centreline there (the mean authored height of the string's vertices at that azimuth), so the
        // sag fade moves the tube as a whole and never flattens its round section into a ribbon / point
        var vLift = [Float?](repeating: nil, count: p.rest.count), vOut = [Float](repeating: 0, count: p.rest.count)
        if p.tilted, p.tubeKeep {
            var byPart: [Int: [Int]] = [:]
            for i in 0..<p.rest.count where p.lvRing[i] && p.level[i] && p.h[i] == 0 { byPart[Int(p.partOfVertex[i]), default: []].append(i) }
            for (_, vs) in byPart {
                let azs = vs.map { atan2(p.rest[$0].x, p.rest[$0].z - zc) }
                for (a, i) in vs.enumerated() {
                    var s: Float = 0, c: Float = 0, lo = Float.infinity, hi = -Float.infinity
                    for (b, j) in vs.enumerated() {
                        var d = abs(azs[a] - azs[b]); if d > .pi { d = 2 * .pi - d }
                        if d < 0.05 { s += p.rest[j].y; c += 1; lo = min(lo, p.rest[j].y); hi = max(hi, p.rest[j].y) }
                    }
                    let cy = c > 0 ? s / c : p.rest[i].y
                    vLift[i] = targetY(y0: cy, az: azs[a], yFront: p.tiltFrontY, hanging: false, side: p.tiltSide) - cy
                    if c > 0 { vOut[i] = (hi - lo) / 2 * tiltWeight(az: azs[a]) }          // (the tube's lower half now follows the rising centreline: stand it off by its radius on the rising part so it does not sink into the shoulder)
                }
            }
        }
        p.lvBind = [SurfaceBind](repeating: SurfaceBind(), count: p.rest.count)
        p.clusterLvBind = [SurfaceBind](repeating: SurfaceBind(), count: p.partNames.count)
        for i in 0..<p.rest.count where p.level[i] {
            let hang = p.h[i] > 0
            let r = dirExcess(p.rest[i], hang: hang, fallback: p.bind[i], lift: vLift[i]); p.lvDir[i] = r.dir; p.lvExcess[i] = r.excess + vOut[i]; p.lvBind[i] = r.bind; p.lvY0[i] = p.rest[i].y + (vLift[i] ?? lifted(p.rest[i], hang: hang))
        }
        if p.tilted {
            // a chain link that is levelled per vertex (too big to be a rigid cluster) hugs too: its whole vertex set moves in by what its innermost vertex stands off the skin
            for k in p.partNames.indices where p.partNames[k].hasPrefix("link") && !(p.clusterRep.indices.contains(k) && p.clusterRep[k] >= 0) {
                let vs = (0..<p.rest.count).filter { Int(p.partOfVertex[$0]) == k && p.level[$0] && p.h[$0] == 0 }
                guard vs.count >= 8, let lo = vs.map({ p.lvExcess[$0] }).min(), lo > hugGap else { continue }
                for v in vs { p.lvExcess[v] = max(p.lvExcess[v] - (lo - hugGap), floorOff) }
            }
        }
        for k in p.partNames.indices where p.clusterRep.indices.contains(k) && p.clusterRep[k] >= 0 && p.level[Int(p.clusterRep[k])] {
            let c = p.clusterCentre[k]
            let hang = p.h[Int(p.clusterRep[k])] > 0
            let r = dirExcess(c, hang: hang, fallback: p.clusterBind[k])
            var excess = r.excess
            if p.tilted {
                // hug: the rigid part's inner edge (its lowest vertex above the rest skin, radially) is brought to `hugGap` from the skin, IN or OUT. (Round 3: it used to be capped at the authored
                // stand-off, which `dirExcess` floors at -4 mm for a part authored inside the skin; at the arm roots the raised pearl / gem is authored inside the shoulder nub, so the cap kept it
                // 4 mm into the skin with its 4.6 / 4.9 cm half-size sunk 2 / 5 cm deep. The hug now pushes it out by what it needs.)
                // (measured where the part ends up: raised by the tilt, the part rides the rest skin at its new height - on the sloping shoulder too)
                let lift = lifted(c, hang: hang)
                let lc = simd_length(SIMD2(c.x, c.z - zc))
                if !hang, let hc = body.radialHit(dir: r.dir, y: c.y + lift) {
                    var low = Float.infinity                                          // (how far the lowest vertex of the part sits outside the skin when the centre stands ON the skin)
                    for v in 0..<p.rest.count where Int(p.partOfVertex[v]) == k {
                        let o = SIMD2(p.rest[v].x, p.rest[v].z - zc), l = simd_length(o)
                        guard l > 1e-4, let h = body.radialHit(dir: o / l, y: p.rest[v].y + lift) else { continue }
                        low = min(low, hc.rho + (l - lc) - h.rho)
                    }
                    if low.isFinite { excess = max(hugGap - low, floorOff) }
                }
            }
            p.clusterLevel[k] = true; p.clusterDir[k] = r.dir; p.clusterExcess[k] = excess; p.clusterLvBind[k] = r.bind; p.clusterY0[k] = c.y + lifted(c, hang: hang)
        }
        // the nodes: levelled vertices outside the rigid small parts, plus each rigid small part's centre
        p.nodeVertex = []; p.nodeCluster = []; p.nodeBind = []; p.nodeY0 = []; p.nodeDir = []; p.nodeRho0 = []
        p.lvNode = [Int32](repeating: -1, count: p.rest.count); p.clusterNode = [Int32](repeating: -1, count: p.partNames.count)
        var pos: [SIMD3<Float>] = []
        for k in p.partNames.indices where p.clusterLevel[k] {
            p.clusterNode[k] = Int32(p.nodeBind.count)
            p.nodeVertex.append(-1); p.nodeCluster.append(Int32(k)); p.nodeBind.append(p.clusterLvBind[k]); p.nodeY0.append(p.clusterY0[k]); p.nodeDir.append(p.clusterDir[k]); pos.append(p.clusterCentre[k] + SIMD3(0, lifted(p.clusterCentre[k], hang: p.h[Int(p.clusterRep[k])] > 0), 0))
        }
        for i in 0..<p.rest.count where p.level[i] {
            let k = Int(p.partOfVertex[i])
            if p.clusterLevel.indices.contains(k), p.clusterLevel[k] { continue }
            p.lvNode[i] = Int32(p.nodeBind.count)
            p.nodeVertex.append(Int32(i)); p.nodeCluster.append(-1); p.nodeBind.append(p.lvBind[i]); p.nodeY0.append(p.lvY0[i]); p.nodeDir.append(p.lvDir[i]); pos.append(p.rest[i] + SIMD3(0, vLift[i] ?? lifted(p.rest[i], hang: p.h[i] > 0), 0))
        }
        for b in p.nodeBind { let f = body.restFoot(b); p.nodeRho0.append(simd_length(SIMD2(f.x, f.z - zc))) }          // (the rest skin radius under each node)
        // neighbours (a uniform grid on the authored positions)
        let R = neighbourhood
        p.nodeNbr = [[Int32]](repeating: [], count: pos.count)
        var grid: [SIMD3<Int32>: [Int32]] = [:]
        func cell(_ q: SIMD3<Float>) -> SIMD3<Int32> { SIMD3(Int32((q.x / R).rounded(.down)), Int32((q.y / R).rounded(.down)), Int32((q.z / R).rounded(.down))) }
        for (j, q) in pos.enumerated() { grid[cell(q), default: []].append(Int32(j)) }
        for (j, q) in pos.enumerated() {
            let c0 = cell(q)
            var out: [(Float, Int32)] = []
            for dz in -1...1 { for dy in -1...1 { for dx in -1...1 {
                for m in grid[SIMD3(c0.x + Int32(dx), c0.y + Int32(dy), c0.z + Int32(dz))] ?? [] {
                    let d = simd_distance(q, pos[Int(m)])
                    if d < R { out.append((d, m)) }
                }
            } } }
            out.sort { $0.0 < $1.0 }
            p.nodeNbr[j] = out.prefix(64).map { $0.1 }
            if !p.nodeNbr[j].contains(Int32(j)) { p.nodeNbr[j].append(Int32(j)) }
        }
        p.nodeNbrOff = [Int32](repeating: 0, count: pos.count + 1); p.nodeNbrIdx = []
        for j in 0..<pos.count { p.nodeNbrIdx.append(contentsOf: p.nodeNbr[j]); p.nodeNbrOff[j + 1] = Int32(p.nodeNbrIdx.count) }
    }

    /// The skin's radius (about the body axis, in the body frame) at the node's height, from its current skin point carried along the skin's slope; dilated then averaged over the
    /// node's neighbours, so the loop is a clean curve above the skin's ripple and never dips under it.
    /// perf-wear-r1: the same arithmetic, in the same order, as before, but into the reusable buffers of `S` (`S.rho`, `S.drop`, valid for the first `p.nodeBind.count` entries) with the neighbours read
    /// from the flat CSR (`nodeNbrOff` / `nodeNbrIdx`): no allocation per piece per frame.
    static func skinRadii(into S: WearScratch, _ p: WearPrepared, skin: UnsafePointer<Float>, zc: Float, carry c: EyeMaskModel.Carry, M: simd_float3x3, Minv: simd_float3x3, follow: Float = 1) {
        let n = p.nodeBind.count
        S.reserve(n)
        let raw = S.raw, drop = S.drop, dil = S.dil, out = S.rho
        let nodeBind = p.nodeBind, nodeDir = p.nodeDir, nodeY0 = p.nodeY0, nodeRho0 = p.nodeRho0
        let tilted = p.tilted
        p.nodeNbrOff.withUnsafeBufferPointer { off in p.nodeNbrIdx.withUnsafeBufferPointer { idx in
            // (neck pieces) how far the skin under each node has slid down the body frame against the rigid fit: averaged over the neighbours, then dead-banded
            for j in 0..<n { drop[j] = 0 }
            if followY, follow > 0, p.look.slot == .neck {
                let body = WearBody.shared
                let dy = S.dy
                for j in 0..<n { dy[j] = (Minv * (WearBody.footPoint(nodeBind[j], skin: skin) - c.centroid) + c.restCentroid).y - body.restFoot(nodeBind[j]).y }
                if record { recDy = Array(UnsafeBufferPointer(start: dy, count: n)) }
                for j in 0..<n {
                    var s: Float = 0
                    let lo = Int(off[j]), hi = Int(off[j + 1])
                    for q in lo..<hi { s += dy[Int(idx[q])] }
                    drop[j] = followDrop(s / Float(max(hi - lo, 1)), az: atan2(nodeDir[j].x, nodeDir[j].y), squash: c.squash, follow: follow)
                }
            }
            for j in 0..<n {
                let (foot, nW) = WearBody.worldWithNormal(nodeBind[j], skin: skin)
                let b = Minv * (foot - c.centroid) + c.restCentroid
                var rho = simd_length(SIMD2(b.x, b.z - zc))
                // the radius at the node's own height and azimuth: where the skin's tangent plane at the foot meets the horizontal line there (carries the foot back
                // along a ripple, up or down the wall AND sideways round it)
                let nb = M.transpose * nW, d = nodeDir[j]
                let nd = nb.x * d.x + nb.z * d.y
                let t = min(max((abs(nd) - 0.15) / 0.25, 0), 1)                          // (blended in smoothly: a plane that is nearly vertical is no use)
                if t > 0 {
                    let num = nb.x * b.x + nb.z * (b.z - zc) - nb.y * (nodeY0[j] + drop[j] - b.y)
                    let plane = max(-0.07, min(0.07, num / (abs(nd) > 1e-3 ? nd : 1e-3) - rho))
                    rho += t * t * (3 - 2 * t) * plane
                }
                raw[j] = max(nodeRho0[j] - 0.06, min(nodeRho0[j] + 0.06, rho))          // (a ring never strays more than 6 cm from the rest skin radius: a hem on the steep underside cannot sink)
            }
            // what is smoothed is the CHANGE of the skin's radius from its rest value (so the rest shape is exact and a steep wall - the head - is not flared): dilated (never under any
            // neighbour's skin) then averaged over the neighbours
            for j in 0..<n { raw[j] = raw[j] - nodeRho0[j] }          // (now `delta`)
            // (a necklace HUGS the skin: it is only averaged, not dilated to the highest skin bump within reach - the dilation would hold it up to 2 cm off the chest while the belly squashes)
            let src: UnsafeMutablePointer<Float>
            if !tilted {
                for j in 0..<n { var m = raw[j]; for q in Int(off[j])..<Int(off[j + 1]) { m = max(m, raw[Int(idx[q])]) }; dil[j] = m }
                src = dil
            } else { src = raw }
            for j in 0..<n {
                var s: Float = 0
                let lo = Int(off[j]), hi = Int(off[j + 1])
                for q in lo..<hi { s += src[Int(idx[q])] }
                out[j] = nodeRho0[j] + s / Float(max(hi - lo, 1))
            }
        } }
    }

    /// The same, as arrays (tests / probes). Allocates; `WornSet.emit` uses the buffered form.
    static func skinRadii(_ p: WearPrepared, skin: UnsafePointer<Float>, zc: Float, carry c: EyeMaskModel.Carry, M: simd_float3x3, Minv: simd_float3x3, follow: Float = 1) -> (rho: [Float], drop: [Float]) {
        let S = WearScratch.shared, n = p.nodeBind.count
        skinRadii(into: S, p, skin: skin, zc: zc, carry: c, M: M, Minv: Minv, follow: follow)
        return (Array(UnsafeBufferPointer(start: S.rho, count: n)), Array(UnsafeBufferPointer(start: S.drop, count: n)))
    }

    /// The levelled world position: authored height `y`, azimuth `dir`, radius `rho` (the skin's radius there + the stand-off), through the carry.
    @inline(__always)
    static func position(rho: Float, y: Float, dir: SIMD2<Float>, zc: Float, carry c: EyeMaskModel.Carry, M: simd_float3x3) -> SIMD3<Float> {
        let r = max(rho, 0.01)
        return c.centroid + M * (SIMD3<Float>(dir.x * r, y, zc + dir.y * r) - c.restCentroid)
    }
    /// Fade of a limb clearance: 1 up to `bulgeFull`, 0 from `bulgeNone` (smoothstep).
    @inline(__always) static func fade(_ e: Float) -> Float { let u = min(max((e - bulgeFull) / (bulgeNone - bulgeFull), 0), 1); return 1 - u * u * (3 - 2 * u) }

    /// C1-smooth window: 1 at 0, 0 at and beyond `w`.
    @inline(__always) static func bump(_ d: Float, _ w: Float) -> Float { let u = min(abs(d) / w, 1); let v = 1 - u * u; return v * v }
}

/// perf-wear-r1: reusable per-frame buffers for the wear emitter (main thread only, like `WornSet.scratchQ`): grown, never shrunk, so a frame allocates nothing for them once warm.
nonisolated final class WearScratch {
    nonisolated(unsafe) static let shared = WearScratch()
    private(set) var cap = 0
    /// Per node: `raw` (then the change from rest), the dilated `dil`, the result `rho`, the neck follow `drop` and its raw slide `dy`.
    private(set) var raw = UnsafeMutablePointer<Float>.allocate(capacity: 1), dil = UnsafeMutablePointer<Float>.allocate(capacity: 1), rho = UnsafeMutablePointer<Float>.allocate(capacity: 1)
    private(set) var drop = UnsafeMutablePointer<Float>.allocate(capacity: 1), dy = UnsafeMutablePointer<Float>.allocate(capacity: 1)
    /// Per part of a neck piece: how far the skin under it has dropped (valid when `partDropOn`).
    private(set) var partDrop = UnsafeMutablePointer<Float>.allocate(capacity: 1)
    private(set) var partCap = 0
    typealias Xf = (c: SIMD3<Float>, R: simd_float3x3, wall: SIMD3<Float>)
    /// Per cluster: the rigid frame a small part rides, nil until computed this piece.
    private(set) var xf = UnsafeMutablePointer<Xf?>.allocate(capacity: 1)
    private(set) var xfCap = 0
    init() { cap = 1; partCap = 1; xfCap = 1 }
    func reserve(_ n: Int) {
        guard n > cap else { return }
        raw.deallocate(); dil.deallocate(); rho.deallocate(); drop.deallocate(); dy.deallocate()
        cap = max(n, cap * 2)
        raw = .allocate(capacity: cap); dil = .allocate(capacity: cap); rho = .allocate(capacity: cap); drop = .allocate(capacity: cap); dy = .allocate(capacity: cap)
    }
    func reservePart(_ n: Int) {
        guard n > partCap else { return }
        partDrop.deallocate(); partCap = max(n, partCap * 2); partDrop = .allocate(capacity: partCap)
    }
    /// `count` clusters, all nil.
    func resetXf(_ count: Int) -> UnsafeMutablePointer<Xf?> {
        if count > xfCap { xf.deallocate(); xfCap = max(count, xfCap * 2); xf = .allocate(capacity: xfCap) }
        xf.initialize(repeating: nil, count: count)
        return xf
    }
}
