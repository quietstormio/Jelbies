//
//  BlobBrain+Decor.swift
//  Things he does with the store's decor (Room/DecorModel.swift), all built from the existing moves and postures (no new limb poses, no new gait: the
//  arms stay thumbs and the feet stay under him in every one of them):
//    decorSit    walks onto a beanbag / floor cushion (the one piece he may stand inside) and sits: the sit posture, a little lower, the bag sinks
//    decorBoop   walks up to the potted plant, leans in (the LOOK posture with a forward lean) and nudges it: a jelly kick, the leaves wiggle
//    decorKick   walks into the ball: it is booted and rolls away; if it stops nearby he walks after it for a second kick
//    decorHop    walks onto the bouncy mat and bounces (the happy bounce), the mat dips on every landing
//    decorPeek   goes to the toy box and leans over to peek in (the LOOK posture, a deeper lean); the toys jump
//  Picked by the idle scheduler like the other antics (weights in `IdleTable.decorWeights`, a per-kind cooldown, never while sleepLocked / racing).
//

import Foundation
import simd

extension BlobBrain {
    static let decorKinds: Set<IdleKind> = [.decorSit, .decorBoop, .decorKick, .decorHop, .decorPeek, .decorSlide, .decorHopscotch, .soccerKick]

    /// The interactions the room offers right now (a piece nobody is using).
    static func decorOffers() -> Set<IdleKind> {
        let f = DecorField.shared
        var s = Set<IdleKind>()
        for p in f.feet where f.available(p) {
            if p.kind == .slide, p.uid != ParkToys.slideUID, !SlideZones.clear(p, among: f.feet) { continue }          // (no-clip-r1: on his own he does not take a home slide that has other furniture on its climb or landing floor: his arms would go through it. The park's slide, a voice command and a tap are not gated)
            if let k = p.kind.activeInteraction { s.insert(k) }
        }
        return s
    }

    /// Releases the piece he was using (called by `idleEnd`).
    func decorRelease() {
        let uid = idleState.decorUID
        if uid >= 0 {
            HopscotchLine.shared.remove(uid, steerID)
            if let sf = DecorField.shared.foot(uid), sf.kind == .kickscooter { scooterParked(sf) }          // (cut short mid-ride: the scooter is parked again)
            if EmoteSpot.logOn { NSLog("[toyend] t=%.1f id=%d uid=%d", variety.now, steerID, uid) }          // (toy-audit-r1 log)
            DecorField.shared.leave(uid, by: steerID)
            DecorField.shared.toyPlayed(uid)          // (his turn is over: the piece's pull starts to recover)
            toy.lastUID = uid
            if outingPlay, ParkPlayTuning.toyRateNew, let sf = DecorField.shared.foot(uid) { parkToyUsed(sf.kind) }          // (the park's per-creature cooldown on the slide / hopscotch)
            idleState.decorUID = -1
        }
        // he may still be standing in the beanbag he sat in: it stays soft for him until he has walked out of it
        if uid >= 0, idleState.kind == .decorSit || idleState.kind == .sleep, let f = DecorField.shared.foot(uid), f.distance(position) < footprint * f.spec.reach { decorIgnore = uid } else if decorIgnore == uid { decorIgnore = nil }
    }
    /// Every step with no behaviour running: the piece he sat in is a wall again once he is out of it. A Jelly whose spot ends up inside any solid piece's
    /// footprint (a piece put down, dragged or turned onto him, or a push) is soft to that piece and, after a moment, walks out to the nearest free floor
    /// (before, he stayed standing inside it: "stuck behind the table").
    func decorExitCheck(dt: Float = 0) {
        hopCrossCheck()
        hopNoRestCheck(dt)          // (park-hopscotch-r1: nobody stands about at a court with a game on)
        slideFootCheck()          // (first: a stander on the slide's foot is inside its footprint, so the walk-out branch below returns before the end)
        var inside: DecorFoot?
        for f in DecorField.shared.feet where f.spec.solid && f.distance(position) < footprint * f.spec.reach - 0.05 { inside = f; break }
        if hopCross { insideDecorT = 0; insideStuckT = 0; return }          // (hop-leave-r1: he is crossing on his own walk)
        if let f = inside {
            // (park-slide-r3: the park slide turns soft only when his CENTRE is inside its box, which no walk can leave with it solid. A body only over its edge (a walk that came near, a
            // spot placed beside it) keeps it solid: his next step is pushed off it. Soft, the walk he was on went on straight through the slide: the real-app probe saw one cut the
            // slide's front corner at 0.25 from the box)
            let rimOnly = (f.kind == .slide && Self.slideSoftEndEnabled && f.distance(position) > 0) || (f.kind == .hopscotch && f.distance(position) > 0)          // (park-hopscotch-r1: the court's margin, like the slide's rim: only a centre ON the court turns it soft; a body in the margin is pushed out and walks off with the wall solid)
            if decorIgnore == nil, !rimOnly { decorIgnore = f.uid }
            let footOwned = rimOnly && slideFootWaiting          // (r4: he waits on the slide's foot for his leg to clear, his own pick walks him: no straight ease-out, no walk-out that is held)
            insideDecorT += dt
            if let s = walkOutFrom, simd_distance(position, s) > 0.05 { insideStuckT = 0; walkOutFrom = nil }
            insideStuckT += dt
            // the walk-out below finds no route from inside a piece (the planner steers round solids, and he is in one): after 3 s he is eased out in a straight line, feet with him
            if insideStuckT > 3, !footOwned, !held, !decorLocked, !(f.kind == .hopscotch && hopJoining(f)), case .none = script, let out = (f.kind == .hopscotch ? hopWalkOut(f) : nil) ?? decorFreeSpot(near: position) {
                let d = out - position, len = simd_length(d)
                let m = len > 0.02 ? d / len * min(len, 1.3 * dt) : SIMD2<Float>.zero
                if len > 0.02, !steerPeers().contains(where: { simd_distance($0.pos, position + m) < peerGap }) {          // (never into a friend)
                    unstickNudge(m, maxStep: StuckWatchdog.nudgeSpeed * dt)          // (through resolve, stepRoot0 and the feet together: the leash never has to pull a foot back)
                    yaw = atan2f(d.x, d.y)
                }
            }
            if insideDecorT > (f.kind == .hopscotch ? 0.3 : 1.2), !footOwned, !held, !decorLocked, pending == nil, !(f.kind == .hopscotch && (social != nil || hopJoining(f))), let out = (f.kind == .hopscotch ? hopWalkOut(f) : nil) ?? decorFreeSpot(near: position) {          // (park-hopscotch-r1: off a court with a game on at once, never out of a social that is running)
                insideDecorT = -1.5
                walkOutFrom = position          // (the ease-out waits for a fresh 3 s once this walk has really moved him)
                if walkOutSoftens(f), !(f.kind == .hopscotch && f.distance(position) > 0) { decorIgnore = f.uid }          // (r4: a centre outside the slide's box walks out with it solid; park-hopscotch-r1: so does a body in the court's margin)
                if f.kind == .hopscotch { hopStepOffRequest(out) } else { requestNow(.goTo(out)) }          // (park-hopscotch-r2: see hopStepOffRequest)
            }
            return
        }
        insideDecorT = 0; insideStuckT = 0; walkOutFrom = nil
        guard let uid = decorIgnore else { return }
        if let f = DecorField.shared.foot(uid), f.distance(position) < footprint * f.spec.reach + 0.05 { return }
        decorIgnore = nil
    }

    /// The nearest floor spot to `p` that no solid piece (and no wall) pushes him off: rings outward, then the one with the least move.
    func decorFreeSpot(near p: SIMD2<Float>) -> SIMD2<Float>? {
        func free(_ q: SIMD2<Float>) -> Bool {
            let r = GameCamera.constrain(SIMD3(q.x, 0, q.y), radius: footprint)
            guard simd_distance(SIMD2(r.x, r.z), q) < 0.03 else { return false }
            for f in DecorField.shared.feet where f.spec.solid && f.distance(q) < footprint * f.spec.reach + 0.12 { return false }
            return true
        }
        for k in 1...40 {
            let r = Float(k) * 0.1
            let n = max(12, Int(2 * Float.pi * r / 0.12))
            var best: SIMD2<Float>?
            for j in 0..<n {
                let a = Float(j) / Float(n) * 2 * .pi
                let q = p + SIMD2(sinf(a), cosf(a)) * r
                if free(q), peerFree(q), best == nil || simd_distance(q, p) < simd_distance(best!, p) { best = q }
            }
            if let b = best { return b }
        }
        return nil
    }

    /// Pieces with a front only: he stands in front of them (a bookshelf is not walked round to look at its back).
    static let frontOnly: Set<DecorKind> = Set<DecorKind>([.bookshelf, .wardrobe, .divider]).union(DecorKind.batch3FrontOnly)
    /// The candidate spots in front of a seat: straight in front first, then to either side.
    func hopStandSpots(_ f: DecorFoot, seat: Int) -> [SIMD2<Float>] {
        let sp = f.kind.sitPoints[min(seat, f.kind.sitPoints.count - 1)]
        let c = f.centre
        let dz = f.kind.spec.half.y - sp.z + Self.bagHopGap          // (piece-local, then turned)
        var spots = [Float(0), 0.35, -0.35, 0.7, -0.7].map { c + f.turned(SIMD2(sp.x + $0, sp.z + dz)) }
        // a rocker long on its runners may sit where its front has no floor (the near edge of the room): he climbs on from behind it too
        if f.kind.rockRide { spots += [Float(0), 0.35, -0.35].map { c + f.turned(SIMD2(sp.x + $0, sp.z - dz)) } }
        // a piece in a corner or against a wall has no floor in front of it: he climbs on from either side, or from behind, the same way
        spots += [Float(0), 0.35, -0.35].map { c + f.turned(SIMD2(f.kind.spec.half.x + Self.bagHopGap, sp.z + $0)) }
        spots += [Float(0), 0.35, -0.35].map { c + f.turned(SIMD2(-f.kind.spec.half.x - Self.bagHopGap, sp.z + $0)) }
        if !f.kind.rockRide { spots += [Float(0), 0.35, -0.35].map { c + f.turned(SIMD2(sp.x + $0, sp.z - dz)) } }
        return spots
    }
    /// The first spot in front of the seat he can stand on, nil when there is none.
    func hopStand(_ f: DecorFoot, seat: Int) -> SIMD2<Float>? {
        for p in hopStandSpots(f, seat: seat) {
            let q = fixed(p)
            if simd_distance(p, q) < 0.06, peerFree(q) { return p }
        }
        return nil
    }
    /// A spot `gap` from the piece's edge on the side he comes from (a rounded-box piece: found by walking out from its centre).
    func edgeStand(_ f: DecorFoot, from here: SIMD2<Float>, gap: Float) -> SIMD2<Float>? {
        let c = DecorField.shared.position(f)
        var angles: [Float]
        if Self.frontOnly.contains(f.kind) { angles = [0, 0.3, -0.3, 0.6, -0.6, 0.95, -0.95, 1.4, -1.4, 1.9, -1.9, 2.5, -2.5, .pi].map { $0 + f.yaw } }          // (the sides only as a fallback: a piece at the front edge has no floor in front of it)
        else {
            let base = simd_length(here - c) > 1e-3 ? simd_normalize(here - c) : SIMD2<Float>(0, 1)
            let a0 = atan2f(base.x, base.y)
            // (spelled out step by step: Xcode 27.1's type checker timed out on the one-line closure)
            angles = []
            for k in 0..<9 {
                let step = Float((k + 1) / 2) * 0.5
                let side: Float = k % 2 == 0 ? 1 : -1
                angles.append(a0 + step * side)
            }
        }
        for a in angles {
            let u = SIMD2(sinf(a), cosf(a))
            var t: Float = 0.2
            var g = f; g.centre = c
            while t < 4, g.distance(c + u * t) < gap { t += 0.05 }
            var p = c + u * t
            var q = fixed(p)
            if simd_distance(p, q) >= 0.06 {
                // toy-sweep-r1 ("They just stared at the drums"): the floor rules keep a body a hair further off a ROUND solid piece than `gap` (the drum: 0.07), so no spot at exactly
                // `gap` was ever accepted and nobody could walk up to it to play it. Step out to the nearest spot the floor rules leave alone.
                var t2 = t
                while t2 < t + 0.4 {
                    t2 += 0.03
                    let p2 = c + u * t2, q2 = fixed(p2)
                    if simd_distance(p2, q2) < 0.06 { p = p2; q = q2; break }
                }
            }
            if simd_distance(p, q) < 0.06, peerFree(q) { return q }
        }
        return nil
    }

    /// The spot to stand at for a piece, or nil when there is none he can reach.
    /// The stand spot clamped onto walkable floor (depth walkMinZ...walkMaxZ, on-screen x); nil when the piece sits so far out that the clamp moves it far (the piece is skipped in decor play).
    func decorStand(_ kind: IdleKind, _ f: DecorFoot, from here: SIMD2<Float>, seat: Int = 0) -> SIMD2<Float>? {
        guard let p = decorStandRaw(kind, f, from: here, seat: seat) else { return nil }
        let z = min(max(p.y, GameCamera.walkMinZ + 0.1), GameCamera.walkMaxZ - 0.1)
        let hw = max(0, GameCamera.visibleHalfWidthAtBody(z: z) * 0.93 - 0.2)
        let q = SIMD2(min(max(p.x, -hw), hw), z)
        if q == p { return p }
        guard simd_distance(p, q) < 1.2 else { return nil }
        let r = fixed(q)
        return simd_distance(q, r) < 0.1 && peerFree(r) ? r : nil
    }
    private func decorStandRaw(_ kind: IdleKind, _ f: DecorFoot, from here: SIMD2<Float>, seat: Int = 0) -> SIMD2<Float>? {
        let c = DecorField.shared.position(f)
        switch kind {
        case .decorSit where f.kind.hopSit && f.kind != .beanbag:
            return f.kind == .seesaw ? seesawFreeSpot(f, seat: seat, from: here) : hopStand(f, seat: seat)          // (the seesaw's own spots: Park/SeesawRide.swift)
        case .decorSlide where f.kind == .kickscooter:
            return scooterStand(f, from: here)
        case .decorSlide:
            // behind the slide, where the steps start (the JSON's approach point); the slide itself is soft for this lookup (the spot is 0.42 behind its back edge)
            let keepIgnore = decorIgnore
            decorIgnore = f.uid
            defer { decorIgnore = keepIgnore }
            let p = c + f.turned(SIMD2(0, -DecorKind.slideApproach))
            let q = fixed(p)
            if simd_distance(p, q) < 0.08 && peerFree(q) { return q }
            // the exact spot is taken or blocked (a friend, a wall): the nearest free floor a step from it, BEHIND the slide's back edge, will do (the hop to the first step starts from there)
            let toward = simd_length(here - p) > 1e-3 ? simd_normalize(here - p) : SIMD2<Float>(0, 1)
            let park = f.uid == ParkToys.slideUID          // (the park's slide: the fallback stays behind its back edge; the home slide keeps the old wide search)
            for r: Float in park ? [0.35, 0.7] : [0.35, 0.7, 1.0, 1.5, 2.0] {
                for a: Float in [0, 0.8, -0.8, 1.6, -1.6, 2.4, -2.4, .pi] {
                    let c0 = cosf(a), s0 = sinf(a)
                    let d = SIMD2(toward.x * c0 - toward.y * s0, toward.x * s0 + toward.y * c0) * r
                    let cand = p + d, fq = fixed(cand)
                    if simd_distance(cand, fq) < 0.06, peerFree(fq), f.distance(fq) > 0.3, !park || slideBehind(f, fq) > 0.1 { return fq }
                }
            }
            return nil
        case .soccerKick: return soccerStand(f, from: here)
        case .decorHopscotch: return hopscotchStand(f)
        case .decorKick where f.kind.isBallLike || f.kind == .blocks:          // (toy-sweep-r1: the block stack too: he stands just off it, not at its middle)
            // balls are solid: he stands just outside its contact circle on the side he comes from (the toe reaches from there: the kick lands inside 1.12)
            let base = simd_length(here - c) > 1e-3 ? simd_normalize(here - c) : SIMD2<Float>(0, 1)
            let gap = (f.kind == .blocks ? max(f.spec.radius - 0.06, 0.1) + 0.23 : f.kind.rollRadius) + RoomLayout.ballBodyGap(footprint) + 0.12          // (the stack: 1.0 from its middle, inside the 1.12 reach and clear of the blocks that fly out)
            for k in 0..<9 {
                let a = atan2f(base.x, base.y) + Float((k + 1) / 2) * 0.5 * (k % 2 == 0 ? 1 : -1)
                let p = c + SIMD2(sinf(a), cosf(a)) * gap
                let q = fixed(p)
                if simd_distance(p, q) < 0.06, peerFree(q) { return q }
            }
            return nil
        case .decorPeek where f.kind == .playtunnel: return tunnelEntry(f, from: here)
        case .decorSit where f.kind == .beanbag, .decorBoop, .decorPeek:
            if !DecorKind.original.contains(f.kind) { return edgeStand(f, from: here, gap: max(0.8, footprint * f.spec.reach + 0.06)) }
            // a spot just outside the piece, on the side he comes from (he walks straight up to it and turns little); the beanbag: close enough to hop up
            let base = simd_length(here - c) > 1e-3 ? simd_normalize(here - c) : SIMD2<Float>(0, 1)
            let gap = f.spec.radius + (kind == .decorSit ? Self.bagHopGap : 0.78)
            let a0 = atan2f(base.x, base.y)
            for k in 0..<9 {
                let off = Float((k + 1) / 2) * 0.5 * (k % 2 == 0 ? 1 : -1)
                let a = a0 + off
                let p = c + SIMD2(sinf(a), cosf(a)) * gap
                let q = fixed(p)
                if simd_distance(p, q) < 0.06 || kind == .decorSit, peerFree(q) { return kind == .decorSit ? p : q }
            }
            return nil
        case .decorSit, .decorHop: return c
        case .decorKick: return c
        default: return nil
        }
    }

    /// How far behind the slide's back edge line the point is, in the slide's own frame (positive = behind).
    func slideBehind(_ f: DecorFoot, _ p: SIMD2<Float>) -> Float {
        let hz = f.quarter & 1 == 0 ? f.spec.half.y : f.spec.half.x
        return -f.local(p - f.centre).y - hz
    }
    /// The hops may start from here: close to the climb spot and behind the back edge line.
    func slideHopReady(_ f: DecorFoot) -> Bool {
        simd_distance(position, f.centre + f.turned(SIMD2(0, -DecorKind.slideApproach))) <= 0.9 && slideBehind(f, position) > 0
    }
    /// `fixed` on the ROOM's solids only (walls, pond, pieces; the park slide always counts, even while it is soft for him). BODIES DO NOT COUNT: `resolve` (so `fixed`,
    /// `intrusion`, `legClear` too) also pushes him off the other Jelbies (the stage wraps the floor rule with `keepApart`), and the gate, the corners and the later legs
    /// of the way round the slide are reached seconds from now, when the friends stand somewhere else.
    private func slideWallFixed(_ p: SIMD2<Float>, margin: Float = 0) -> SIMD2<Float> {
        let r = GameCamera.constrain(SIMD3(p.x, 0, p.y), radius: footprint + margin, lowPropScale: RoomLayout.lowPropRadiusScale, ignoreDecor: decorIgnore == ParkToys.slideUID ? nil : decorIgnore)
        return SIMD2(r.x, r.z)
    }
    private func slideWallDepth(_ p: SIMD2<Float>) -> Float { simd_length(slideWallFixed(p, margin: steerMargin) - p) }
    /// `legClear` against the room's solids only (same sampling and tolerances; bodies are not looked at).
    private func slideLegFree(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Bool {
        let d = b - a, L = simd_length(d)
        if L < 1e-3 { return true }
        let n = max(2, Int(L / 0.07)), a0 = slideWallDepth(a)
        for i in 1...n {
            let p = a + d * (Float(i) / Float(n))
            if simd_length(b - p) < 0.3 { break }
            if slideWallDepth(p) > max(0.012, a0 + 0.004) { return false }
        }
        return true
    }
    /// The first leg of the walk to the slide's ladder, with the slide SOLID: (spot, leg). Leg 2 = already behind and close (straight to the climb spot, the slide soft),
    /// leg 1 = a gate spot behind the slide that he walks round to. nil = no way to the back right now.
    private func slideFirstLeg(_ f: DecorFoot, climb: SIMD2<Float>, from here: SIMD2<Float>, avoid: [SIMD2<Float>] = []) -> (SIMD2<Float>, Int)? {
        if simd_distance(here, climb) <= 0.9, slideBehind(f, here) > 0 { return (climb, 2) }
        let need = footprint * f.spec.reach + 0.05
        var cands: [SIMD2<Float>] = []
        for dx: Float in [0, 0.25, -0.25, 0.5, -0.5] { for dz: Float in [0, 0.15, 0.3, 0.45, 0.6, 0.8, 1.0, 1.3] { cands.append(SIMD2(dx, -DecorKind.slideApproach - dz)) } }
        cands.sort { simd_length($0 - SIMD2(0, -DecorKind.slideApproach)) < simd_length($1 - SIMD2(0, -DecorKind.slideApproach)) }
        var gate: SIMD2<Float>?
        for l in cands {
            let p = f.centre + f.turned(l)
            guard slideBehind(f, p) > 0.1, f.distance(p) >= need else { continue }
            let q = slideWallFixed(p)
            guard simd_distance(p, q) < 0.06, f.distance(q) >= need else { continue }
            gate = q; break
        }
        guard let gate else { return nil }
        if simd_distance(here, gate) < Self.standTolerance { return (climb, 2) }
        if slideLegFree(here, gate), avoid.allSatisfy({ simd_distance($0, gate) > 0.3 }) { return (gate, 1) }          // (`avoid`: the leg that has stood still behind a friend is not taken again: round the slide the other way)
        // round the slide: the corners of its footprint, a body's width off the edge (both sides, front and back); the walk's own planner does not go round a slide that long
        let h = f.quarter & 1 == 0 ? f.spec.half : SIMD2(f.spec.half.y, f.spec.half.x)
        let lat = h.x + footprint * f.spec.reach + 0.1 + RoomLayout.padNow + RoomLayout.slidePad(f), zf = h.y + footprint * f.spec.reach + 0.1 + RoomLayout.padNow          // (no-clip-r1: the corners stand outside the pads the floor rules keep walkers off the slide by, or no leg round it is free)
        var corners: [SIMD2<Float>] = []
        for sx: Float in [-1, 1] {
            for wide: Float in [0, 1.0, 2.0] {          // (the same corners further out: a friend standing beside the way round is gone round on his far side)
                for z in [zf, -zf] {
                    let p = f.centre + f.turned(SIMD2(sx * (lat + wide), z))
                    let q = slideWallFixed(p)
                    if simd_distance(p, q) < 0.4, f.distance(q) >= footprint * f.spec.reach - 0.05, avoid.allSatisfy({ simd_distance($0, q) > 0.3 }) { corners.append(q) }          // (a wall or the pond may nudge a corner a little; bodies do not count, they will have moved)
                }
            }
        }
        // every leg must be free of the room (the slide solid, walls, pond); friends never veto a leg (the walk side-steps and waits), but a leg with a friend on it costs more, so a way round
        // on his other side is taken when there is one; the next leg is planned again at each corner
        func cost(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Float { simd_distance(a, b) + (legClear(a, b, margin: steerMargin) ? 0 : 4) }
        var best: (SIMD2<Float>, Float)?
        for w in corners where simd_distance(here, w) > 0.3 && slideLegFree(here, w) {
            var len: Float?
            if slideLegFree(w, gate) { len = cost(here, w) + cost(w, gate) }
            for w2 in corners where simd_distance(w2, w) > 0.3 && slideLegFree(w, w2) && slideLegFree(w2, gate) {
                let l = cost(here, w) + cost(w, w2) + cost(w2, gate)
                if len == nil || l < len! { len = l }
            }
            if let len, best == nil || len < best!.1 { best = (w, len) }
        }
        if let best { return (best.0, 3) }
        return nil
    }

    /// The slide is a wall again for a leg of the way round (the gate, a corner): a Jelbie who has just ridden it still carries the slide as his soft piece (`decorIgnore`, until he is clear of it),
    /// and the walk's friend side-steps and route planner then went straight through the frame. Only while he is outside its footprint (inside it, the floor rules walk him out as before).
    private func slideSolidAgain(_ f: DecorFoot) {
        if decorIgnore == f.uid, f.distance(position) > 0 { decorIgnore = nil }
    }
    /// Distance from `p` to the segment a-b.
    private func slideSegmentDistance(_ p: SIMD2<Float>, _ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Float {
        let ab = b - a, l2 = max(simd_dot(ab, ab), 1e-6)
        let t = min(max(simd_dot(p - a, ab) / l2, 0), 1)
        return simd_distance(p, a + ab * t)
    }
    /// Capture / test aid: a line per re-plan decision of the way round (nil in the game).
    nonisolated(unsafe) static var slideLog: ((String) -> Void)?
    /// Per Jelbie (steerID), for the attempt in hand: the legs that stood still (never taken again) and how many times a leg stood still.
    nonisolated(unsafe) private static var slideBans: [Int: (banned: [SIMD2<Float>], fails: Int)] = [:]
    /// A leg of the way round (stage -1 / -3) that stands still, waiting for a friend who stands on it. First stand: a side-step round the friend; else the other way round; the leg that stood
    /// still is never planned again in this attempt; the third stand ends the attempt (he is free). (The walk waits up to 2 s for a standing friend on these legs, BlobBrain.steerTarget; before,
    /// the re-plan only banned the current leg and flipped between the two corners every 0.8 s for 12 s.)
    private func slideStallReplan(_ f: DecorFoot, dt: Float, skinner: Skinner) {
        guard case .walk = script, steerStall > 0.9 || steerWait > 0.9 || walkStallT > 1.2, idleState.slideS < 8, Int(scriptT * 4) != Int((scriptT - dt) * 4) else { return }          // (asked four times a second at most)
        var st = Self.slideBans[steerID] ?? (banned: [], fails: 0)
        Self.slideLog?("stall body \(steerID) stage \(idleState.slideStage) at \(position) target \(idleState.target) banned \(st.banned) fails \(st.fails) steerWait \(steerWait) steerStall \(steerStall) walkStallT \(walkStallT) slideS \(idleState.slideS)")
        if st.fails >= 2 {
            guard idleState.slideStage == -3 else { return }          // (the gate leg: a friend in the queue at the ladder is waited for, as before; only the corners drop the attempt)
            // the third stall: dropped only while a standing friend is still within 1.6 m or on the next leg; else one more re-plan (four at most)
            let standingFriend = steerPeers().contains { $0.id >= Int.max / 4 && (simd_distance($0.pos, position) < Self.slideStandingFriendDrop || slideSegmentDistance($0.pos, position, idleState.target) < 0.8) }
            if st.fails >= 4 || standingFriend {
                Self.slideLog?("replan body \(steerID) fail \(st.fails + 1): drop the attempt at \(position) stage \(idleState.slideStage) target \(idleState.target) friend \(standingFriend)")
                Self.slideBans[steerID] = nil
                idleFinish(skinner)
                return
            }
        }
        st.banned.append(idleState.target)          // (kept only when a different leg is really taken: with none to take he waits as before)
        var chosen: (SIMD2<Float>, Int)?
        // 1. round the standing friend on the leg
        let toward = idleState.target - position
        let tl = simd_length(toward)
        if tl > 0.5, let fr = steerPeers().filter({ simd_distance($0.pos, position) < 2.5 && simd_dot($0.pos - position, toward / tl) > 0 }).min(by: { simd_distance($0.pos, position) < simd_distance($1.pos, position) }) {
            var best: SIMD2<Float>?
            for k in 0..<16 {
                let a = Float(k) * .pi / 8
                let c = fr.pos + SIMD2(sinf(a), cosf(a)) * 1.1
                guard ParkClearSpot.clear(c, radius: footprint) == c, simd_distance(slideWallFixed(c), c) < 0.06, f.distance(c) >= footprint * f.spec.reach, slideLegFree(position, c),
                      simd_distance(c, idleState.target) < tl - 0.3, slideSegmentDistance(fr.pos, position, c) >= 0.8, !steerPeers().contains(where: { simd_distance($0.pos, c) < 0.9 }) else { continue }
                if best == nil || simd_distance(c, idleState.target) < simd_distance(best!, idleState.target) { best = c }
            }
            if let best { chosen = (best, 3) }
        }
        // 2. the other way round the slide (the banned legs are not planned again)
        if chosen == nil, let climb = decorStand(.decorSlide, f, from: position), let next = slideFirstLeg(f, climb: climb, from: position, avoid: st.banned), simd_distance(next.0, idleState.target) > 0.3 { chosen = next }
        guard let next = chosen else { Self.slideLog?("replan body \(steerID) no other leg from \(position), target \(idleState.target) stays"); return }
        st.fails += 1; Self.slideBans[steerID] = st
        Self.slideLog?("replan body \(steerID) fail \(st.fails): from \(position) target \(idleState.target) -> \(next.0) leg \(next.1)")
        idleState.slideS += 1
        idleState.slideStage = -next.1; idleState.target = next.0; idleState.decorRetry = 0
        if next.1 == 2 { decorIgnore = f.uid } else { slideSolidAgain(f) }
        scriptT = 0; stuckT = 0; bestDist = .infinity; route = []; steerStall = 0; steerWait = 0; walkStallT = 0
        script = .walk(target: next.0, then: .none); activity = .walking
    }

    func decorStart(_ kind: IdleKind, _ sim: SoftBody, only: DecorKind? = nil, uid onlyUID: Int? = nil) -> Bool {
        let probe = PerfProbe.begin(); defer { PerfProbe.end("decorStart", probe) }
        guard !decorLocked else { return false }
        let here = SIMD2(px, pz)
        let field = DecorField.shared
        let exiting = decorIgnore          // (still standing in the bag he sat in: that stays soft for him)
        let wanted = field.feet.filter { $0.kind.offers(kind) && field.available($0) && (commanded || ParkVisitPlan.allows($0.kind, outing: outingPlay)) && (only == nil || $0.kind == only) && (onlyUID == nil || $0.uid == onlyUID) && parkToyGate($0) }
        guard !wanted.isEmpty else { return false }
        // nearest first, with a little luck in it, then the first one he can walk to
        let ranked = wanted.map { f -> (DecorFoot, Float) in (f, simd_distance(here, field.position(f)) + rand(0, 1.6) - (anticsEnabled ? 2.5 * field.toyPull(f.uid) : 0) + (f.uid == toy.lastUID ? 6 : 0)) }.sorted { $0.1 < $1.1 }          // (the fresher / less played toy wins over a nearer stale one)
        for (f, _) in ranked {
            if kind == .decorKick || kind == .soccerKick, field.anim[f.uid]?.moving == true || field.anim[f.uid]?.tumbling == true { continue }
            let seat = f.kind.hopSit ? (field.freeSeat(f, preferring: here.x - f.centre.x) ?? 0) : 0
            let roundSlide = kind == .decorSlide && f.kind == .slide          // (no-clip-r1: the home slide too: it was soft from the start, so he walked straight through it to its ladder: body up to 72 cm, arms 50 cm inside)
            //          // (the park's slide is a wall on the way to its ladder: legs round it, see slideFirstLeg; the home slide has no room behind it for a gate, it keeps the old walk)
            decorIgnore = (kind == .decorSit || kind == .decorHop || (kind == .decorSlide && !roundSlide) || (kind == .decorHopscotch && HopscotchTuning.guardOn)) ? f.uid : exiting          // (a slide that is not the park's: soft from the start, as before)
            var slideLeg = 0
            var standSpot = kind == .soccerKick && (mix.sessKick != nil || mix.sessDribbleTo != nil || mix.sessFetch || mix.sessShoot) ? soccerStand(f, from: here) : decorStand(kind, f, from: here, seat: seat)          // (soccer-room-r1: a session's directed kick stands exactly where the director planned it: the camera clamp of `decorStand` must not move or refuse it)
            if roundSlide {
                guard let climb = standSpot, simd_distance(here, climb) > 0.35 || onlyUID != nil, let first = slideFirstLeg(f, climb: climb, from: here) else { decorIgnore = exiting; continue }
                standSpot = first.0; slideLeg = first.1
                if slideLeg == 2 { decorIgnore = f.uid } else { slideSolidAgain(f) }
            }
            guard let stand = standSpot,
                  roundSlide || simd_distance(here, stand) > 0.35 || onlyUID != nil || kind == .decorHop || kind == .decorHopscotch || (kind == .decorSit && f.kind.hopSit) || kind == .soccerKick,
                  roundSlide || reachable(here, stand) else { decorIgnore = exiting; continue }
            idleBegin(kind)
            if roundSlide { Self.slideBans[steerID] = nil }
            idleState.decorUID = f.uid; idleState.decorGo = true; idleState.decorKicked = false; idleState.decorBooped = false
            idleState.target = stand; idleState.decorRetry = 0
            idleState.seat = seat; idleState.seatShift = .zero; idleState.cuddle = 0
            idleState.slideStage = roundSlide ? -slideLeg : 0; idleState.slideS = 0; idleState.slideStep = 0          // (-1 = round to the gate, -2 = the last step to the climb spot)
            idleState.soccer = kind == .soccerKick ? soccerPlan : SoccerIdle()
            idleState.reps = kind == .decorKick && f.kind.rolls && idleMood != .grumpy ? 1 + (rand() < 0.5 ? 1 : 0) : 0          // (a grumpy go is one kick, not a run of them)
            if f.kind.hopSit { field.take(f.uid, seat: seat, by: steerID) } else { field.use(f.uid, by: steerID) }
            if f.kind == .playtunnel { tunnelCommit(f, stand: stand) }
            if f.kind == .hopscotch { hopscotchCommit(f) }
            if BlobBrain.audienceOn, BlobBrain.audienceKinds.contains(f.kind) { field.toys.shows[f.uid] = (steerID, field.toys.clock) }          // (toy-audit-r1: a housemate may come and watch / dance)
            if EmoteSpot.logOn { NSLog("[toyuse] t=%.1f id=%d uid=%d kind=%@ move=%@", variety.now, steerID, f.uid, f.kind.rawValue, "\(kind)") }          // (toy-audit-r1 log)
            script = .walk(target: stand, then: .none); activity = .walking
            return true
        }
        decorIgnore = exiting
        return false
    }

    /// Every step while a decor behaviour runs (before the gait): the kick lands when the ball is within reach.
    func decorTick(_ sim: SoftBody, _ skinner: Skinner, _ dt: Float) {
        guard let kind = idleState.kind, idleState.decorUID >= 0, let f = DecorField.shared.foot(idleState.decorUID) else { return }
        if kind == .decorSlide, f.kind == .slide, idleState.slideStage == -1 || idleState.slideStage == -3 { slideStallReplan(f, dt: dt, skinner: skinner) }          // (the way round the park slide)
        if kind == .soccerKick { soccerTick(sim, skinner, dt, f); return }
        if kind == .decorKick, idleState.decorGo, !idleState.decorKicked {
            let ball = DecorField.shared.position(f)
            let d = simd_distance(position, ball)
            if d < 1.12 {
                idleState.decorKicked = true
                let away = ball - position
                let a = atan2f(away.x, away.y) + rand(-0.3, 0.3)
                if f.kind == .blocks {
                    DecorField.shared.tumble(f.uid, direction: SIMD2(sinf(a), cosf(a)))          // the tower flies apart
                    AudioHub.shared.play(.boop, jelly: steerID, x: px, volume: 0.8, rate: 0.8)
                    AudioHub.shared.play(.wobble, jelly: steerID, x: px, volume: 0.5)
                } else {
                    DecorField.shared.kickBall(f.uid, direction: SIMD2(sinf(a), cosf(a)), speed: rand(2.5, 3.3))
                    AudioHub.shared.play(.boop, jelly: steerID, x: px, volume: 0.7)
                }
                DecorField.shared.kick(f.uid, 0.6)
                jellyKick = max(jellyKick, 1.4)
                if f.kind != .blocks { postEvent(.booped, piece: f.kind, at: ball) }
            }
        }
    }

    /// toy-sweep-r1 ("They just stared at the drums"): a drum is PLAYED, not looked at. Facing it from where he stands he hits it in time, a thump every half second for the whole go
    /// (the body dips and nods into each hit, the head of the drum dips and the thump sounds); a hoop gets three shots a beat apart. No arm goes near the piece: the body does the playing.
    func toyBeat(_ uid: Int, _ kind: DecorKind, _ k: Float) {
        guard idleState.phase == 1 else { return }
        let drum = kind == .drum
        let gap: Float = drum ? 0.5 : 0.9, first: Float = drum ? 0.3 : 0.6, limit = drum ? 99 : 3
        idleState.slideS += runDt
        let since = idleState.slideS          // (seconds since his last hit)
        // each hit: a quick dip and nod, then back up
        let hit = idleState.decorBooped ? max(0, 1 - since / 0.28) : 0
        squash *= 1 - 0.07 * k * hit
        pitch += 0.07 * k * hit
        let due = idleState.decorBooped ? since >= gap : idleState.phaseT >= first
        guard due, idleState.reps < limit, idleState.phaseT < idleState.hold - 0.35 else { return }
        if !idleState.decorBooped { postEvent(.booped, piece: kind) }
        idleState.decorBooped = true; idleState.slideS = 0; idleState.reps += 1
        jellyKick = max(jellyKick, drum ? 1.5 : 1.2)
        DecorField.shared.kick(uid, drum ? 1 : 0.9)
        let n = idleState.reps
        if drum {
            AudioHub.shared.play(.boop, jelly: steerID, x: px, volume: 0.9, rate: [0.5, 0.58, 0.5, 0.66][n % 4])
            AudioHub.shared.play(.wobble, jelly: steerID, x: px, volume: 0.4, rate: 0.6)
        } else {
            AudioHub.shared.play(.boop, jelly: steerID, x: px, volume: 0.6, rate: 1.3)
            if n == 3 { AudioHub.shared.play(.sparkle, jelly: steerID, x: px, volume: 0.45, rate: 1.1) }
        }
    }

    /// How far from his stand the walk to a seat may end and still count as arriving (a step's worth).
    static let slideStandingFriendDrop: Float = 1.0       // r13: a standing friend nearer than this drops the slide attempt; farther gets the side-step re-plan (was 1.6)
    static let standTolerance: Float = 0.6
    /// How many times the walk to a seat is re-planned after a given-up leg before the sit is dropped.
    static let standRetries = 3

    /// The walk to the piece is over.
    func decorArrived(_ sim: SoftBody, _ skinner: Skinner) {
        guard let kind = idleState.kind, let f = DecorField.shared.foot(idleState.decorUID) else { idleFinish(skinner); return }
        // a walk to a seat that was given up short (a blocked leg ends the walk too) is not an arrival: a hop from here would sail across the
        // room (3+ u) through whoever stands in between. He walks the rest of the way (a few tries, each waiting its turn on the blocked leg:
        // the blocker is usually the friend about to hop onto the other seat), else drops the sit.
        if kind == .decorSit, f.kind == .beanbag || f.kind.hopSit, simd_distance(position, idleState.target) > Self.standTolerance {
            guard idleState.decorRetry < Self.standRetries else { idleFinish(skinner); return }
            idleState.decorRetry += 1
            script = .walk(target: idleState.target, then: .none); activity = .walking
            return
        }
        // the slide: leg 1 (-1) ends at the gate behind it, leg 2 (-2) at the climb spot. A walk given up short is retried, never hopped from (a hop from the front sails across the frame).
        if kind == .decorSlide, f.kind != .kickscooter, idleState.slideStage < 0 {
            let leg2 = idleState.slideStage == -2
            if simd_distance(position, idleState.target) > Self.standTolerance || (leg2 && !slideHopReady(f)) {
                // a corner and the gate are waypoints: a walk that stopped short (a friend in the way) first asks the plan from where he stands; a different next leg is taken at once
                if !leg2, idleState.slideS < 8, let climb = decorStand(.decorSlide, f, from: position), let next = slideFirstLeg(f, climb: climb, from: position), simd_distance(next.0, idleState.target) > 0.3 {
                    idleState.slideS += 1
                    idleState.slideStage = -next.1; idleState.target = next.0; idleState.decorRetry = 0
                    if next.1 == 2 { decorIgnore = f.uid } else { slideSolidAgain(f) }
                    scriptT = 0; stuckT = 0; bestDist = .infinity; route = []; steerStall = 0
                    script = .walk(target: next.0, then: .none); activity = .walking
                    return
                }
                guard idleState.decorRetry < Self.standRetries else { idleFinish(skinner); return }
                idleState.decorRetry += 1
                script = .walk(target: idleState.target, then: .none); activity = .walking
                return
            }
            if idleState.slideStage == -3 {
                // at a corner of the way round: the next leg from here (the gate, or the next corner)
                idleState.slideS += 1
                let climb = decorStand(.decorSlide, f, from: position)
                guard idleState.slideS <= 8, let climb, let next = slideFirstLeg(f, climb: climb, from: position) else { idleFinish(skinner); return }
                idleState.slideStage = -next.1; idleState.target = next.0; idleState.decorRetry = 0
                if next.1 == 2 { decorIgnore = f.uid } else { slideSolidAgain(f) }
                scriptT = 0; stuckT = 0; bestDist = .infinity; route = []; steerStall = 0
                script = .walk(target: next.0, then: .none); activity = .walking
                return
            }
            if !leg2 {
                guard slideBehind(f, position) > 0, let climb = decorStand(.decorSlide, f, from: position) else { idleFinish(skinner); return }
                decorIgnore = f.uid          // (soft only for the last short step, straight from behind it)
                idleState.slideStage = -2; idleState.target = climb; idleState.decorRetry = 0
                scriptT = 0; stuckT = 0; bestDist = .infinity; route = []; steerStall = 0
                script = .walk(target: climb, then: .none); activity = .walking
                return
            }
        }
        if kind == .decorHopscotch { hopscotchWalkDone(f, skinner); return }
        if kind == .decorPeek, f.kind == .playtunnel, idleState.slideStage == 30 { idleState.decorGo = false; tunnelEnd(skinner); return }          // (out the other end)
        idleState.decorGo = false
        idleState.phase = 0; idleState.phaseT = 0; idleState.t = 0; idleState.steps = 0
        script = .idle; activity = .lookingAround
        let c = DecorField.shared.position(f)
        if kind == .decorPeek, f.kind == .playtunnel, tunnelAtMouth(f) { tunnelBegin(f); return }          // (at the mouth: in he goes)
        switch kind {
        case .decorSit:
            idleState.hold = rand(7, 14)
            idleState.goalYaw = faceCameraYaw() + idleState.sign * rand(0.1, 0.5)
            if f.kind == .beanbag { let d = c - position; idleState.goalYaw = atan2f(d.x, d.y); idleState.bagStage = 0 }
            else if f.kind.hopSit, let sw = DecorField.shared.seatWorld(f.uid, seat: idleState.seat) { let d = SIMD2(sw.x, sw.z) - position; idleState.goalYaw = atan2f(d.x, d.y); idleState.bagStage = 0 }
        case .decorSlide: slideArrived(sim, skinner, f)
        case .soccerKick: soccerArrived(sim, skinner, f)
        case .decorBoop:
            if EmoteSpot.logOn { NSLog("[toyarrive] id=%d kind=%@ species=%d pos=%.2f,%.2f edgeDist=%.2f stand=%.2f,%.2f centre=%.2f,%.2f", steerID, f.kind.rawValue, species, position.x, position.y, f.distance(position), idleState.target.x, idleState.target.y, c.x, c.y) }          // (toy-fix-r1 capture log: how close his body stands to the piece's footprint edge)
            idleState.hold = f.kind.plushHug ? vDur(rand(4.2, 6.0)) : (f.kind == .drum ? vDur(3.8) : (f.kind == .hoop ? vDur(3.4) : vDur(2.6)))          // (toy-sweep-r1: a drummer keeps a beat going, a hoop gets a few shots)
            idleState.reps = 0
            idleState.slideS = 0
            let d = c - position
            idleState.goalYaw = atan2f(d.x, d.y)
        case .decorPeek:
            idleState.hold = vDur(3.4)
            let d = c - position
            idleState.goalYaw = atan2f(d.x, d.y)
        case .decorHop:
            // become the happy bounce, on the mat
            idleState.kind = .bounce
            idleState.target = position
            idleState.reps = idleMood == .grumpy ? 2 : 4 + Int(rand() * 3)          // (a grumpy go: fewer bounces)
            idleState.hop = 0; idleState.landT = 0
            script = .idle; activity = .playing
            idleState.phase = 1; idleState.phaseT = 0
            decorIgnore = nil
            idleScootHop(sim)
        case .decorKick:
            idleState.phase = 0
            activity = .lookingAround
        default: idleFinish(skinner)
        }
    }

    /// After a kick: wait for the ball to stop, then walk after it for the second one, or finish.
    func runDecorKick(_ sim: SoftBody, _ skinner: Skinner, _ dt: Float) {
        guard let f = DecorField.shared.foot(idleState.decorUID) else { idleFinish(skinner); return }
        gaitPose(sway: 0.05, bob: 0.0, rock: 0.2)
        let a = DecorField.shared.anim[f.uid]
        let t = idleState.phaseT
        if a?.moving == true && t < 4.5 { return }
        guard !feet.active else { return }
        if idleState.reps > 0, t < 5 {
            let ball = DecorField.shared.position(f)
            let here = position
            if simd_distance(here, ball) > 0.9, simd_distance(here, ball) < 4.2, reachable(here, ball) {
                idleState.reps -= 1
                idleState.decorGo = true; idleState.decorKicked = false
                idleState.target = ball
                scriptT = 0; stuckT = 0; bestDist = .infinity; route = []; steerStall = 0
                script = .walk(target: ball, then: .none); activity = .walking
                return
            }
        }
        if t > 0.6 { idleFinish(skinner) }
    }

    /// The postures' decor hooks: called from the sit / look postures while they run.
    func decorPose(_ skinner: Skinner, k: Float) {
        guard let kind = idleState.kind, idleState.decorUID >= 0 else { return }
        let uid = idleState.decorUID
        switch kind {
        case .decorSit:
            decorSitPress(uid, k)               // (the cushion; the beanbag and the furniture are sat on top of, see runBagSit)
            if k > 0.55, !idleState.decorBooped { idleState.decorBooped = true; AudioHub.shared.play(.beanbagSit, jelly: steerID, x: px) }
            squash *= 1 - 0.10 * k          // lower in the bag
            pitch -= 0.13 * k               // and leaning back into it
        case .decorBoop:
            if let bk = DecorField.shared.foot(uid)?.kind, bk == .drum || bk == .hoop { toyBeat(uid, bk, k); break }
            if idleState.phase == 1, idleState.phaseT > 0.7, !idleState.decorBooped {
                idleState.decorBooped = true
                jellyKick = max(jellyKick, 1.6)
                DecorField.shared.kick(uid, 1)
                postEvent(.booped, piece: DecorField.shared.foot(uid)?.kind)
                switch DecorField.shared.foot(uid)?.kind {
                case .duck?: AudioHub.shared.play(.squish, jelly: steerID, x: px, volume: 0.7, rate: 1.9); AudioHub.shared.play(.boop, jelly: steerID, x: px, volume: 0.35, rate: 1.8)     // a rubber squeak
                case .drum?: AudioHub.shared.play(.boop, jelly: steerID, x: px, volume: 0.9, rate: Float(0.5 + 0.08 * Double(Int(rand() * 4)))); AudioHub.shared.play(.wobble, jelly: steerID, x: px, volume: 0.4, rate: 0.6)
                case .spintop?: DecorField.shared.spinTop(uid); AudioHub.shared.play(.wobble, jelly: steerID, x: px, volume: 0.5, rate: 1.4)
                // batch 3: the pinwheel spins (the top's `spin`), the others play their own little sound
                case .pinwheel?: DecorField.shared.spinTop(uid); AudioHub.shared.play(.wobble, jelly: steerID, x: px, volume: 0.5, rate: 1.9)
                case .bubblemachine?: AudioHub.shared.play(.bubblepop, jelly: steerID, x: px, volume: 0.6, rate: 1.0); DecorField.shared.toyPostBurst(uid, by: steerID, at: DecorField.shared.foot(uid)?.centre ?? position)
                case .jackinbox?: AudioHub.shared.play(.jump, jelly: steerID, x: px, volume: 0.6, rate: 1.5); AudioHub.shared.play(.squish, jelly: steerID, x: px, volume: 0.5, rate: 1.6)
                case .toypiano?: AudioHub.shared.play(.sparkle, jelly: steerID, x: px, volume: 0.7, rate: Float(0.85 + 0.1 * Double(Int(rand() * 5))))
                case .plushbear?: AudioHub.shared.play(.squish, jelly: steerID, x: px, volume: 0.7, rate: 1.1)
                case .rockinghorse?: AudioHub.shared.play(.wobble, jelly: steerID, x: px, volume: 0.5, rate: 0.7)
                // batch 4: the dino squishes, the rocket whooshes softly, the rings clink, the scooter's bell dings
                case .plushdino?: AudioHub.shared.play(.squish, jelly: steerID, x: px, volume: 0.7, rate: 0.95)
                case .toyrocket?: AudioHub.shared.play(.wobble, jelly: steerID, x: px, volume: 0.5, rate: 0.6)
                case .ringstacker?: AudioHub.shared.play(.wobble, jelly: steerID, x: px, volume: 0.45, rate: 1.7); AudioHub.shared.play(.boop, jelly: steerID, x: px, volume: 0.3, rate: 1.6)
                case .kickscooter?: AudioHub.shared.play(.sparkle, jelly: steerID, x: px, volume: 0.8, rate: 1.35)
                case .clock?: AudioHub.shared.play(.boop, jelly: steerID, x: px, volume: 0.9, rate: 0.45)
                default: AudioHub.shared.play(.boop, jelly: steerID, x: px, volume: 0.6)
                }
            }
            if idleState.phase == 1, idleState.phaseT > 1.7, idleState.decorBooped, idleState.decorKicked == false {
                idleState.decorKicked = true
                DecorField.shared.kick(uid, 0.7)
            }
            if let pf = DecorField.shared.foot(uid), pf.kind.plushHug, idleState.phase == 1, idleState.decorBooped {
                // a hug: he leans into it and gives it a squeeze every so often (two huggers: both squeeze, a beat apart)
                pitch += 0.10 * k
                squash *= 1 - 0.05 * k
                idleState.slideS += runDt
                if idleState.slideS > 1.05 {
                    idleState.slideS = 0
                    jellyKick = max(jellyKick, 0.9)
                    DecorField.shared.kick(uid, 0.8)
                    AudioHub.shared.play(.squish, jelly: steerID, x: px, volume: 0.45, rate: 1.0 + 0.12 * Float(steerID & 3))
                }
            }
        case .decorPeek:
            DecorField.shared.peek(uid, idleState.phase == 1 ? 1 : 0)
            if idleState.phase == 1, idleState.phaseT > 1.0, !idleState.decorBooped {
                idleState.decorBooped = true
                DecorField.shared.kick(uid, 0.8)
                AudioHub.shared.play(.boop, jelly: steerID, x: px, volume: 0.35)
            }
        default: break
        }
    }
}

extension IdleTable {
    /// What the decor adds to a mood's table, for the interactions the room offers.
    static func decorWeights(_ m: IdleMood, offers: Set<IdleKind>) -> [(kind: IdleKind, weight: Float)] {
        let table: [(IdleKind, Float)]
        switch m {
        case .happy: table = [(.decorSit, 2.0), (.decorBoop, 1.6), (.decorKick, 2.4), (.decorHop, 2.2), (.decorPeek, 1.3), (.decorSlide, 2.2), (.decorHopscotch, 2.4), (.soccerKick, 2.6)]
        case .okay: table = [(.decorSit, 3.0), (.decorBoop, 1.4), (.decorKick, 1.0), (.decorHop, 0.8), (.decorPeek, 1.2), (.decorSlide, 0.8), (.decorHopscotch, 1.2), (.soccerKick, 1.1)]
        case .grumpy: table = [(.decorSit, 1.6), (.decorBoop, 0.5)]          // (toy-audit-r1: no kick / hop rows for a grumpy one here: they play through the direct pick only, ToyTuning.grumpyShare, so the boop toys are not displaced)
        }
        // a stuck soccer ball (20 s against a wall / under furniture) wants rescuing: the soccer pick dominates until it is out
        return table.filter { offers.contains($0.0) }.map { (kind: $0.0, weight: $0.0 == .soccerKick && SoccerState.shared.anyStuck ? BlobBrain.soccerRescueWeight : $0.1) }
    }
}

// MARK: - the beanbag and the furniture: hop on, rest on top, hop off

extension BlobBrain {
    /// Gap between the bag's edge and where he stands to hop up (his body radius is ~0.5).
    static let bagHopGap: Float = 0.42
    /// Apex of the hop up (over the edge of the bag) and of the hop down.
    /// How far his feet slide forward onto the bag's front slope as he sits down (they stay attached; the bag's crest is behind him).
    static let bagFootReach: Float = 0.27
    static let bagApexUp: Float = 0.18, bagApexDown: Float = 0.14

    /// The piece he is using is one he hops onto (the beanbag, the pouf, the chairs, the sofa, the stools, the swing; the cushion keeps the old sit).
    /// On a seat right now (the hop up, or sat on top; not the hop down): the piece stands in for him on the floor (BlobBrain.steerPeers).
    var isPerched: Bool { isBagSit && (idleState.bagStage == 1 || idleState.bagStage == 2) }

    var isBagSit: Bool {
        guard idleState.kind == .decorSit, idleState.decorUID >= 0, let f = DecorField.shared.foot(idleState.decorUID) else { return false }
        return f.kind.hopSit
    }
    /// He is on a seat piece with no backrest (`DecorKind.standsOn`): he stands on it instead of sitting.
    var isStanding: Bool { isBagSit && sitPiece?.kind.standsOn == true }
    var sitPiece: DecorFoot? { idleState.decorUID >= 0 ? DecorField.shared.foot(idleState.decorUID) : nil }

    /// The press of his seat: the beanbag / cushion / pouf / armchair use one sink, the multi-seat pieces a sink per seat.
    func decorSitPress(_ uid: Int, _ k: Float) {
        guard let f = DecorField.shared.foot(uid) else { return }
        if f.kind.sitPoints.count > 1 { DecorField.shared.sit(uid, seat: idleState.seat, k) } else { DecorField.shared.sit(uid, k) }
    }

    /// His floor: the seat's top while he is on a piece (it squishes, wobbles, rocks under him, so it follows), the slide's step / chute while he is on it, else the room's.
    /// Every step, so a behaviour that is cut short (grab, come-here, sleep, race) can never leave him on a phantom floor. Only HIS sim changes (every Jelly has its own).
    func applyBagFloor(_ sim: SoftBody, _ skinner: Skinner) {
        var y: Float = 0
        if bagFloorOn, idleState.kind == .decorSit, idleState.decorUID >= 0, let sw = DecorField.shared.seatWorld(idleState.decorUID, seat: idleState.seat) { y = sw.y }
        else if bagFloorOn, idleState.kind == .decorSlide { y = slideY }
        else if bagFloorOn, idleState.kind == .sleep, sleep.bed >= 0, let f = DecorField.shared.foot(sleep.bed) { y = DecorModels.bedFloor(DecorField.shared.anim[f.uid] ?? DecorAnim(), lift: f.lift) }
        else { bagFloorOn = false }
        if sim.floorY != y { sim.floorY = y; skinner.jelly.floorY = y }
    }

    /// One hop between the floor and a seat / step (`ground` = the height he lands on).
    func bagHop(_ sim: SoftBody, to goal: SIMD2<Float>, ground: Float, apex: Float, facing: Float? = nil) {
        AudioHub.shared.play(.jump, jelly: steerID, x: px, volume: 0.6)
        sim.targets = []; beanHold = 0; feetInit = false; feet.reset(); stepLive = false
        gait.wander = false
        let pose = sim.bodyPose(iterations: 6)
        gait.facingYaw = facing ?? faceCameraYaw()
        gait.home = SIMD2(pose.centroid.x, pose.centroid.z)
        poseW = 0; poseOn = false
        gait.hopApex = apex
        gait.hopDuration = 0.26 * sqrtf(apex / 0.10) * (1 + 5.0 * max(0, abs(ground - sim.floorY) - 0.41))          // (a taller seat: a slower rise, so the soles keep up with the body)
        gait.hopToGround = ground
        gait.hop(sim, to: goal, reduceMotion: amplitude < 0.7, chained: false)
        idleState.landT = 0
    }

    /// The seat's neutral spot (xz) and its height now.
    private func seatGoal(_ f: DecorFoot) -> (xz: SIMD2<Float>, y: Float) {
        if f.kind == .beanbag { return (f.centre + SIMD2(0, DecorModels.bagSeatZ), DecorField.shared.topY(f.uid) ?? 0.4) }
        let sw = DecorField.shared.seatWorld(f.uid, seat: idleState.seat) ?? SIMD3(f.centre.x, f.spec.height, f.centre.y)
        // (a rocking seat is hopped onto where it rests: the neutral spot)
        let sp = f.kind.sitPoints[min(idleState.seat, f.kind.sitPoints.count - 1)]
        return (f.centre + f.turned(SIMD2(sp.x, sp.z)), sw.y)
    }

    /// While he sits on a rocking chair / swing the seat carries him: his root and planted feet move by the seat's change.
    func seatFollow(_ f: DecorFoot) {
        guard f.kind == .rockingchair || f.kind == .swing || f.kind.parkRocker || f.kind.rockRide, let sw = DecorField.shared.seatWorld(f.uid, seat: idleState.seat) else { return }
        let sp = f.kind.sitPoints[min(idleState.seat, f.kind.sitPoints.count - 1)]
        let rs = f.turned(SIMD2(sp.x, sp.z))
        let want = SIMD2<Float>(sw.x - (f.centre.x + rs.x), sw.z - (f.centre.y + rs.y))
        let d = want - idleState.seatShift
        guard simd_length(d) > 1e-6 else { return }
        px += d.x; pz += d.y
        feet.pos[0] += d; feet.pos[1] += d
        idleState.seatShift = want
    }

    /// Stage 0 (turn to the seat, then hop up) and stage 2 (on top: rests, then hops off), run as the posture.
    func runBagSit(_ sim: SoftBody, _ skinner: Skinner, _ dt: Float) {
        guard let f = DecorField.shared.foot(idleState.decorUID) else { idleFinish(skinner); return }
        if f.kind == .seesaw { seesawRunBagSit(sim, skinner, dt, f); return }          // (the seesaw's ride: Park/SeesawRide.swift)
        let c = f.centre
        // From the hop up until he is down again the gait and the seat have the body, not a pose: his floor spot (px, pz: what the others steer
        // around, GameCare.floorPos) follows the body, or they would see him where he stood BEFORE the hop and walk straight over the seat.
        if idleState.bagStage >= 1, poseW <= 0 { let cen = sim.centroid(); px = cen.x; pz = cen.z }
        switch idleState.bagStage {
        case 0:
            let turning = turnSteps(goal: idleState.goalYaw, tol: 0.08)
            gaitPose(sway: 0.04, bob: 0.0, rock: 0.2)
            if !turning && !feet.active && idleState.phaseT > 0.1 {
                let g = seatGoal(f)
                // the seat must be clear of anyone walking past (a Jelly sitting on, or coming to, this piece - the other seat - does not count); he waits a
                // little for them to pass, else the sit is given up: nobody lands beside a passer-by
                let here = position
                let others = socialOthers().filter { o in o !== self && !(o.idleState.kind == .decorSit && o.idleState.decorUID == f.uid) && !(social.map { $0.a === o || $0.b === o } ?? false) }          // (the other seat's sitter, seated or on his way, and the partner of a sit-together are no passers-by)
                let crowded = others.contains { o in
                    if simd_distance(o.position, g.xz) < peerGap { return true }
                    // on the hop line (point-to-segment distance under 0.6 x the peer gap)
                    let d = g.xz - here, l2 = simd_length_squared(d)
                    let t = l2 > 1e-6 ? max(0, min(1, simd_dot(o.position - here, d) / l2)) : 0
                    return simd_distance(o.position, here + d * t) < peerGap * 0.6
                }
                if crowded { if idleState.phaseT > 3 { idleFinish(skinner) }; return }
                idleState.bagStage = 1; idleState.phaseT = 0; idleState.decorBooped = false
                bagHop(sim, to: g.xz, ground: g.y, apex: Self.bagApexUp, facing: f.quarter == 0 ? f.kind.seatFacing(idleState.seat) : f.yaw + (f.kind.seatFacing(idleState.seat) ?? 0))
            }
        case 2:
            // in the seat: sits down (two feet slide forward over the lip, the body lowers and leans back), rests, gets up, hops off.
            // A piece with no backrest: he STANDS (no slide, no lowering, no lean back): a short settle, the balance pose, a short unsettle, the hop off.
            var k = idleState.k
            let phT = idleState.phaseT
            let stand = f.kind.standsOn
            switch idleState.phase {
            case 1:
                k = smooth01(phT / (stand ? 0.45 : 1.15))
                if !stand, !feet.active && idleState.steps < 2 && phT > Float(idleState.steps) * 0.35 { idleFootStep(reach: Self.bagFootReach); idleState.steps += 1 }
                if phT >= (stand ? 0.45 : 1.15) && !feet.active { idleState.phase = 2; idleState.phaseT = 0 }
            case 2:
                k = 1
                if phT >= idleState.hold { idleState.phase = 3; idleState.phaseT = 0; idleState.steps = 0 }
            default:
                k = 1 - smooth01(phT / (stand ? 0.4 : 1.0))
                if !stand, !feet.active && idleState.steps < 2 && phT > Float(idleState.steps) * 0.3 { idleFootStep(reach: 0); idleState.steps += 1 }
                if phT >= (stand ? 0.4 : 1.0) && !feet.active && (stand || idleState.steps >= 2) {
                    idleState.k = 0; if stand { standPose(skinner, 0, f) } else { sitPose(skinner, 0, slump: false) }
                    idleState.bagStage = 3; idleState.phaseT = 0
                    let goal = hopExitSpot(f)          // forward (toward the camera) when it is clear, else the nearest clear side: never onto the plant / cushion beside the piece
                    bagHop(sim, to: goal, ground: 0, apex: Self.bagApexDown + max(0, seatGoal(f).y - 0.45) * 0.3)
                    return
                }
            }
            idleState.k = k
            gaitPose(sway: 0.04, bob: 0.0, rock: 0.2)
            if stand {
                standPose(skinner, k, f)
                seatMotion(f, k: k, ride: Self.standRide)
            } else {
                sitPose(skinner, k, slump: false)
                skinner.setEyeOpenness(1 - 0.25 * k)
                seatMotion(f, k: k)
            }
        default: break
        }
    }

    /// What the seat does to a sitter: a rocking chair / swing rocks (and carries him), a loveseat with a friend on the other cushion leans him toward them.
    /// How much of the seat's lean a stander takes (a sitter takes all of it): he looks balanced, not tipped about.
    static let standRide: Float = 0.6

    /// The stand: upright on the seat (no sit squash, no lowering, no lean back; the soles stay where the hop landed them, so the seat carries them), a small happy
    /// knee-bob and sway, arms out a little for balance.
    func standPose(_ skinner: Skinner, _ k: Float, _ f: DecorFoot) {
        let t = idleState.t
        let bob = 0.5 - 0.5 * cosf(2 * .pi * t / 1.3)
        squash *= 1 - 0.04 * k * bob
        roll += 0.035 * k * sinf(2 * .pi * t / 2.6)
        decorSitPress(f.uid, 0.3 * k)
        if k > 0.55, !idleState.decorBooped { idleState.decorBooped = true; AudioHub.shared.play(.beanbagSit, jelly: steerID, x: px) }
        let sway = sinf(2 * .pi * t / 2.6)
        armDirW = smooth01(k)
        armDirEl = [0.42 + 0.06 * sway, 0.42 - 0.06 * sway]; armDirSa = [0.10, 0.10]; armDirOut = 0.12
    }

    private func seatMotion(_ f: DecorFoot, k: Float, ride: Float = 1) {
        let pitch0 = pitch, roll0 = roll
        // (a stander leans with a swinging / bouncing seat `ride` as much as a sitter; on a TILTING plank or saddle (seesaw, horse, rocket) he tilts with it fully, so both soles stay flat on it)
        let flat = f.kind.standsOn && f.kind.rockRide
        defer { if ride != 1 { pitch = pitch0 + (pitch - pitch0) * ride; if !flat { roll = roll0 + (roll - roll0) * ride } } }
        let uid = f.uid
        if f.kind == .sandbox { DecorField.shared.rock(uid, idleState.phase == 2 ? 1 : 0.4) }          // (digging: the sand puffs)
        if f.kind.rockRide {
            // astride the horse / rocket: it rocks on its runners and carries him; he leans with it (about the piece's z axis, which is his pitch: he faces its nose)
            let on = k > 0.5 && idleState.phase == 2 || idleState.phase == 1 && k > 0.3
            DecorField.shared.rock(uid, on ? 1 : 0.35)
            seatFollow(f)
            let th = DecorModels.arcTheta(DecorField.shared.anim[uid] ?? DecorAnim())
            if f.kind.standsOn { roll -= th } else { pitch += th * 0.9 }          // (a stander faces the camera: the rock about the piece's z axis is his roll)
        }
        if f.kind == .rockingchair || f.kind == .swing {
            let on = k > 0.5 && idleState.phase == 2 || idleState.phase == 1 && k > 0.3
            let level: Float = on ? max(0.45, 1 - 0.06 * idleState.phaseT) : 0.3
            DecorField.shared.rock(uid, f.kind == .swing ? level : max(level, 0.6))
            seatFollow(f)
            let a = DecorField.shared.anim[uid] ?? DecorAnim()
            pitch += (f.kind == .swing ? DecorModels.swingAngle(a) : DecorModels.rockAngle(a)) * 0.9
        }
        if f.kind == .armchair || f.kind == .loveseat { pitch += 0.12 * k }          // (upright against the backrest: leaning back sank his rear and a tall hat into it)
        if f.kind == .loveseat {
            // both seats taken and both settled: lean toward each other (the snuggle lean), a hair closer
            var want: Float = 0
            if idleState.phase == 2, let o = cuddlePartner(f) { want = o.sign }
            idleState.cuddle += (abs(want) - idleState.cuddle) * 0.06
            if idleState.cuddle > 0.001 {
                // toward the middle: the piece's side turned by its quarter, read against the way he faces (the lean is about his own axis)
                let localSide: Float = f.kind.sitPoints[idleState.seat].x < 0 ? 1 : -1
                let mid = f.turned(SIMD2<Float>(localSide, 0))
                let sgn: Float = (mid.x * cosf(yaw) - mid.y * sinf(yaw)) >= 0 ? 1 : -1
                roll += -sgn * 0.12 * idleState.cuddle
                let want = f.turned(SIMD2<Float>(sgn * 0.03 * idleState.cuddle, 0))
                let d = want - idleState.seatShift
                px += d.x; feet.pos[0] += d; feet.pos[1] += d
                idleState.seatShift = want
            }
        }
    }
    /// The other Jelly on the same loveseat, settled on his cushion.
    private func cuddlePartner(_ f: DecorFoot) -> (brain: BlobBrain, sign: Float)? {
        for o in socialOthers() where o !== self {
            if o.idleState.kind == .decorSit, o.idleState.decorUID == f.uid, o.idleState.bagStage == 2, o.idleState.phase == 2, o.idleState.seat != idleState.seat { return (o, 1) }
        }
        return nil
    }

    /// Where he hops down to: in front of his seat when that is clear (the spot he came from), else to either side; the first spot the floor rules leave alone. A bag in
    /// a crowded corner used to throw him forward onto the plant beside it.
    func hopExitSpot(_ f: DecorFoot) -> SIMD2<Float> {
        if f.kind != .beanbag {
            let ignore = decorIgnore
            for p in hopStandSpots(f, seat: idleState.seat) {
                let q = fixed(p)
                if simd_distance(p, q) < 0.05, peerFree(q) { return p }
            }
            decorIgnore = ignore
            return fixed(hopStandSpots(f, seat: idleState.seat)[0])
        }
        return bagExitSpot(f.centre, radius: f.spec.radius)
    }
    func bagExitSpot(_ c: SIMD2<Float>, radius: Float) -> SIMD2<Float> {
        let d = radius + Self.bagHopGap
        let dirs: [SIMD2<Float>] = [SIMD2(0, 1), SIMD2(0.7071, 0.7071), SIMD2(-0.7071, 0.7071), SIMD2(1, 0), SIMD2(-1, 0), SIMD2(0.7071, -0.7071), SIMD2(-0.7071, -0.7071), SIMD2(0, -1)]
        let ignore = decorIgnore
        for u in dirs {
            let p = c + u * d
            let q = fixed(p)
            if simd_distance(p, q) < 0.05, peerFree(q) { return p }
        }
        decorIgnore = ignore
        return fixed(c + SIMD2<Float>(0, 1) * d)
    }

    /// The two hops of the seat sit (they own the body like the bounce): true = this step is handled.
    func bagBodyTick(_ sim: SoftBody, _ skinner: Skinner, _ dt: Float) -> Bool {
        guard isBagSit, idleState.bagStage == 1 || idleState.bagStage == 3, case .idle = script else { return false }
        if sitPiece?.kind == .seesaw { return seesawBodyTick(sim, skinner, dt) }          // (the seesaw's two hops: Park/SeesawRide.swift)
        let uid = idleState.decorUID
        activity = .playing
        mouthOpen = 0
        idleState.phaseT += dt
        let hopGoal: Float = -hopTipBack * attentionPitch * amplitude
        pitchBase += max(-1.2 * dt, min(1.2 * dt, hopGoal - pitchBase))
        gait.basePitch = pitchBase
        gait.tick(sim, held: false, reduce: amplitude < 0.7)
        if poseW <= 0 { let cen = sim.centroid(); px = cen.x; pz = cen.z }          // his floor spot follows the hop (what the others steer around, GameCare.floorPos)
        if idleState.bagStage == 1 {
            if gait.phase == .land, !bagFloorOn {
                // landed ON TOP: his floor is the seat's top from now on; it squishes, wobbles, settles
                bagFloorOn = true
                applyBagFloor(sim, skinner)
                DecorField.shared.kick(uid, 1)
                if !idleState.decorBooped { idleState.decorBooped = true; AudioHub.shared.play(.beanbagSit, jelly: steerID, x: px) }
            }
            if bagFloorOn { decorSitPress(uid, 0.5) }
        } else {
            decorSitPress(uid, gait.phase == .crouch ? 1 : 0)
            if gait.phase == .air || gait.phase == .land { bagFloorOn = false; applyBagFloor(sim, skinner) }
        }
        armWalkWant = 1
        let flap = sinf(2 * .pi * 5 * idleState.phaseT)
        armDirW = 1; armDirEl = [0.45 + 0.1 * flap, 0.45 - 0.1 * flap]; armDirSa = [0.1, 0.1]; armDirOut = 0.05
        driveBeansRigid(sim, skinner, dt, tuck: gait.tuck)
        driveArms(sim, skinner, dt)
        if !gait.isBusy {
            gait.basePitch = 0
            gait.hopApex = 0.10; gait.hopDuration = 0.26
            currentPose(sim)
            armDirW = 0; armDirOut = 0
            if idleState.bagStage == 1 {
                idleState.bagStage = 2; idleState.phaseT = 0; idleState.phase = 1; idleState.steps = 0; idleState.k = 0
                idleState.seatShift = .zero
                script = .idle; activity = .lookingAround
                idleState.hold = rand(7, 14)
            } else {
                idleFinish(skinner)
            }
        }
        return true
    }
}
