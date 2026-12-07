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
    /// wear-fit-walk-r1: a walk stride moves the head against the rigid carry (the carry's vertical stretch up to ~1.22, and ticks at squash exactly 1 where the crown is still 3-5 cm off the skin): a bow stood 13 cm over the head,
    /// ears and a top hat 3 cm. Pieces in `stretchFollow` ride the head frame whenever the carry misses the skin by more than `stretchDeadband` (WEARFIT_STRETCH="deadband,ramp" tunes it).
    /// The head's MEAN miss stays small while the crown is what is off (3-14 cm), so the stretch side has its own, much smaller dead band (above the rest / idle miss: 7.7 - 10 mm on every body in a 600-tick soak, MISSPROBE).
    nonisolated(unsafe) static var stretchDeadband: Float = 0.014, stretchRamp2: Float = 0.012
    /// Captures / tests: the largest miss seen (m), and `WEARFIT_BAND="deadband,ramp"` to tune the band without a rebuild.
    nonisolated(unsafe) static var maxMiss: Float = 0
    nonisolated(unsafe) static var lastMiss: Float = 0, lastWeight: Float = 0, lastGate: Float = 0, lowestSquash: Float = 9
    private static let bandEnv: Void = {
        if let e = ProcessInfo.processInfo.environment["WEARFIT_BAND"] { let v = e.split(separator: ",").compactMap { Float($0) }; if v.count == 2 { deadband = v[0]; ramp = v[1] } }
        if let e = ProcessInfo.processInfo.environment["WEARFIT_STRETCH"] { let v = e.split(separator: ",").compactMap { Float($0) }; if v.count == 2 { stretchDeadband = v[0]; stretchRamp2 = v[1] } }
        if let e = ProcessInfo.processInfo.environment["WEARFIT_SQUASH"] { let v = e.split(separator: ",").compactMap { Float($0) }; if v.count == 2 { squashOn = v[0]; squashRamp = v[1] } }
    }()
    static let minSquash: Float = 0.7, maxSquash: Float = 1.3

    /// The carry head and face pieces ride.
    /// wear-fit-walk-r1: the pieces that ride the head frame on the STRETCH side too (a walk stride). Perching pieces and the headbands / goggles worn on top of the head, which the rigid carry floated or sank in a stride;
    /// the hats the crown fit already seats (cowboy hat, caps, ...) and the face pieces on the eyes (monocle, glasses) keep the body carry exactly as on base.
    /// glasses-walk-fit-r1: every look in the face slot rides the head frame too (lens glasses, the open frames, the monocle). On the rigid carry a face piece drifted 0 to ~36 mm off the eyes with the stride
    /// (real-app recordings: both eyes bare under the shield lens, the eyes in front of the gold aviators' lenses; open frames sat small and sunk with the eyes hanging out of them). `FaceFollowGuardTests` fails when a face look is missing here.
    nonisolated(unsafe) static var stretchFollow: Set<WearLook> = [.hairBow, .catEars, .frogEars, .tophat, .headphones, .headphonesStudio, .heartBoppers, .laurelGold, .gogglesAviator, .visorTennis, .sweatband,
                                                                   .sunglassesStar, .heartShades, .catEyeShades, .wayfarerBlack, .wayfarerTortoise, .aviatorsGold, .catPastel, .heartGloss, .pixelShades, .retroRound, .shieldShades,
                                                                   .glassesRound, .nerdGlasses, .monocleGold,
                                                                   // packs3-final-r1: the packs-round-3 head and face pieces, and the filled-lens Shades-pack pieces (rigid carry moves a lens 0-36 mm against the eye over a stride)
                                                                   .earmuffsFluffy, .tiaraStar, .headbandKnit, .browlineShades, .ovalSlim, .rimlessSunset, .shadesStarstud]

    /// perf-wear-r1: what a body's head pieces share within ONE tick, so a hat and glasses on the same body fit the head once: the finite check, the skin's head centroid `c1` and the carry's mean miss (stage 1),
    /// and the polar factor `R` with its vertical squash `sh` (stage 2). Both depend only on the carry and the skin, never on the piece (`stretch` only enters the gate and the weight, which are
    /// recomputed per call, so every `lastGate` / `lastMiss` / `lastWeight` / `maxMiss` / `lowestSquash` write and every early return happen exactly as they did). Created per body per frame by the caller
    /// (`WornSet.frame`), `reset()` at the start of each body, nil = no caching; a stale entry is also refused by comparing the carry and skin pointer it was filled with.
    nonisolated final class Cache {
        fileprivate var key: (skin: UnsafePointer<Float>, centroid: SIMD3<Float>, rotation: simd_quatf, squash: Float, rest: SIMD3<Float>)?
        fileprivate var stage1 = false, finite = true, stage2 = false, polarOK = false
        fileprivate var c1 = SIMD3<Float>.zero, miss: Float = 0
        fileprivate var R = simd_float3x3(0), sh: Float = 1, q = simd_quatf()
        init() {}
        func reset() { key = nil; stage1 = false; stage2 = false }
        fileprivate func match(_ c: EyeMaskModel.Carry, _ skin: UnsafePointer<Float>) {
            if let k = key, k.skin == skin, k.centroid == c.centroid, k.rotation.vector == c.rotation.vector, k.squash == c.squash, k.rest == c.restCentroid { return }
            key = (skin, c.centroid, c.rotation, c.squash, c.restCentroid); stage1 = false; stage2 = false
        }
    }

    static func carry(_ c: EyeMaskModel.Carry, skin: UnsafePointer<Float>?, body: WearBody, stretch: Bool = false, cache: Cache? = nil) -> EyeMaskModel.Carry {
        guard enabled, let skin, !body.headIndices.isEmpty else { return c }
        _ = bandEnv
        let gateLow = smooth((squashOn - c.squash) / squashRamp)
        let gate = stretch ? 1 : gateLow
        lastGate = gate; lowestSquash = min(lowestSquash, c.squash)
        if gate <= 0 { lastMiss = 0; lastWeight = 0; return c }
        let idx = body.headIndices
        let n = Float(idx.count)
        cache?.match(c, skin)
        // how far the body carry is from the drawn skin over the head
        var c1 = SIMD3<Float>.zero, miss: Float = 0
        if let cache, cache.stage1 {
            if !cache.finite { return c }
            c1 = cache.c1; miss = cache.miss
        } else {
            for i in idx {
                let o = 6 * i
                let s = SIMD3(skin[o], skin[o + 1], skin[o + 2])
                if !(s.x.isFinite && s.y.isFinite && s.z.isFinite) { if let cache { cache.stage1 = true; cache.finite = false }; return c }
                c1 += s
                miss += simd_length(c.world(body.pos[i]) - s)
            }
            c1 /= n
            miss /= n
            if let cache { cache.stage1 = true; cache.finite = true; cache.c1 = c1; cache.miss = miss }
        }
        // (the stretch side is driven by the miss alone: the carry's squash sits at exactly 1 for ticks in mid-stride while the crown is still 3-5 cm off the skin, so no squash threshold can gate it)
        let w = max(smooth((miss - deadband) / ramp) * gateLow, stretch ? smooth((miss - stretchDeadband) / stretchRamp2) : 0)
        lastMiss = miss; lastWeight = w; maxMiss = max(maxMiss, miss)
        if w <= 0 { return c }
        let R: simd_float3x3, sh: Float, q: simd_quatf
        let c0 = body.headCentre
        if let cache, cache.stage2 {
            guard cache.polarOK else { return c }
            R = cache.R; sh = cache.sh; q = cache.q
        } else {
            // rest -> skin: rotation by the polar factor of sum (skin - c1)(rest - c0)^T
            var h = simd_float3x3(0)
            for i in idx {
                let o = 6 * i
                let ps = SIMD3(skin[o], skin[o + 1], skin[o + 2]) - c1, pr = body.pos[i] - c0
                h += simd_float3x3(columns: (ps * pr.x, ps * pr.y, ps * pr.z))
            }
            guard let R0 = polar(h) else { if let cache { cache.stage2 = true; cache.polarOK = false }; return c }
            // the head's vertical squash (least squares on y in the head frame)
            var num: Float = 0, den: Float = 1e-9
            let Rt = R0.transpose
            for i in idx {
                let o = 6 * i
                let u = Rt * (SIMD3(skin[o], skin[o + 1], skin[o + 2]) - c1), pr = body.pos[i] - c0
                num += u.y * pr.y; den += pr.y * pr.y
            }
            R = R0
            sh = min(maxSquash, max(minSquash, num / den))
            q = simd_quatf(R0)
            if let cache { cache.stage2 = true; cache.polarOK = true; cache.R = R; cache.sh = sh; cache.q = q }
        }
        let sxz = 1 / sh.squareRoot()
        let rest = c.restCentroid
        let centroid = c1 + R * SIMD3(sxz * (rest.x - c0.x), sh * (rest.y - c0.y), sxz * (rest.z - c0.z))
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

    // MARK: seat offsets of head pieces authored too high

    /// wear-fit-walk-r1: a head piece whose authored seat stands off the crown at rest (visible air under it from every side). Rest-space offset, carried with the head frame like `faceOverHat`
    /// (so walk, hop and sit keep the same seat). The hair bow stood 4.7 cm over the crown (now ~0.7 cm); this lowers it onto the head.
    nonisolated(unsafe) static var seatDrop: [WearLook: SIMD3<Float>] = {
        var t: [WearLook: SIMD3<Float>] = [.hairBow: SIMD3(0, -0.04, 0)]
        if let e = ProcessInfo.processInfo.environment["WEARFIT_BOW_DROP"], let v = Float(e) { t[.hairBow] = SIMD3(0, v, 0) }
        return t
    }()
    static func seatOffset(_ look: WearLook) -> SIMD3<Float> { enabled ? (seatDrop[look] ?? .zero) : .zero }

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
