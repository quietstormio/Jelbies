//
//  MoveCrowd.swift
//  move-crowd-r1 (owner 11-24: "The collisions and crowding is killing the game"). Fewer bumps BY CONSTRUCTION for free, autonomous walkers (no job, no command, no social, no choreography).
//  ONE master switch: `MoveCrowd.on` (DevArgs `-MoveCrowd 0` or env MOVECROWD=0 = exactly the old steering). Parts, each its own sub-switch (env MOVECROWD_OFF=part,goal,... turns parts off
//  for a measurement; every number below has an env seam so a headless iteration needs no rebuild):
//    gap    one constant `gap` (1.45, just outside the 1.4 push radius) for the look-ahead trigger and the detour point (each walker clears the other's predicted spot by it alone)
//    goal   a roam goal is rejected if another body stands within `gap` of it or is walking to a spot within `gap` of it
//    yield  symmetric give-way: the one who is slower to the meeting / has less far to go waits (was always the lower id)
//    look   a walker on a waypoint leg looks ahead too
//    part   after a pair / group moment the members leave to different sides, staggered
//  The gait and the run are untouched (heading, route and start / stop timing only).
//

import Foundation
import simd

nonisolated enum MoveCrowd {
    private static let env = ProcessInfo.processInfo.environment
    private static func master() -> Bool {
        if let e = env["MOVECROWD"] { return e != "0" }
        guard DevArgs.enabled, let v = UserDefaults.standard.string(forKey: "MoveCrowd") else { return defaultOn }
        return !["0", "no", "false", "old", "off"].contains(v.lowercased())
    }
    static let defaultOn = true          // (`-MoveCrowd 0` / MOVECROWD=0 = the old steering)
    nonisolated(unsafe) static var on: Bool = master()
    private static let offParts = Set((env["MOVECROWD_OFF"] ?? "").split(separator: ",").map { String($0) })
    private static func part(_ k: String) -> Bool { !offParts.contains(k) }
    nonisolated(unsafe) static var gapOn = part("gap")
    nonisolated(unsafe) static var goalOn = part("goal")
    nonisolated(unsafe) static var yieldOn = part("yield")
    nonisolated(unsafe) static var lookOn = part("look")
    nonisolated(unsafe) static var partOn = part("part")
    /// speed is OFF by default (iteration 2: the real-speed look-ahead fired more often and raised hard stops ~70% at home); env MOVECROWD_ON=speed turns it on.
    nonisolated(unsafe) static var speedOn = (env["MOVECROWD_ON"] ?? "").contains("speed") && part("speed")
    nonisolated(unsafe) static var allOn = part("all")
    nonisolated(unsafe) static var legOn = part("leg")
    nonisolated(unsafe) static var spotOn = part("spot")
    /// reqcurve: a come / goTo walk (café customers, the Show line, the groomer, park calls; never a meal) curves round its route corners like a free walk (it used to stop and turn at every corner over 29 degrees).
    /// OFF by default (café landscape table 0, two 150 s takes each way: corner stops of the customers 16 -> 23, not fewer; the clearance rule refuses most corners beside seated bodies): env MOVECROWD_ON=reqcurve turns it on.
    nonisolated(unsafe) static var reqCurveOn = (env["MOVECROWD_ON"] ?? "").contains("reqcurve") && part("reqcurve")
    private static func num(_ k: String, _ d: Float) -> Float { Float(env[k] ?? "") ?? d }

    /// The one clearance (u, centre to centre): trigger, detour offset, goal rejection.
    nonisolated(unsafe) static var gap = num("MOVECROWD_GAP", 1.45)

    static var text: String { "MoveCrowd on=\(on) gap=\(gapOn) goal=\(goalOn) yield=\(yieldOn) look=\(lookOn) part=\(partOn) speed=\(speedOn) all=\(allOn) leg=\(legOn) spot=\(spotOn) reqcurve=\(reqCurveOn) travel=\(travelOn) gapU=\(gap)" }
}

/// Read by the scoreboard (tests): the switches as they stand.
enum MoveCrowdInfo { static var text: String { MoveCrowd.text } }

struct CrowdBook {
    var lookClock: Float = -10
    /// move-crowd-r2: a café customer on his walk in / out (set by GameCare+CafeCrowd): his goTo legs may curve (the requested-walk curve is otherwise off).
    var cafeCurve = false
}

extension MoveCrowd {
    /// part: the extra wait (s) per earlier-leaving mate after a moment, and the least angle between two strollers' directions (cos: below this).
    nonisolated(unsafe) static var partStagger = num("MOVECROWD_PART_STAGGER", 1.0)
    nonisolated(unsafe) static var partSplitCos = num("MOVECROWD_PART_SPLIT", -0.2)
    /// look: how often (s) a walker on a waypoint leg looks ahead.
    nonisolated(unsafe) static var lookEvery = num("MOVECROWD_LOOK_EVERY", 0.5)
    /// yield: the head-on walker with the right of way still veers by this share of `gap` to his right (the other clears by the whole gap alone).
    nonisolated(unsafe) static var headOnKeep = num("MOVECROWD_HEADON_KEEP", 0.25)
}

extension BlobBrain {
    /// A free, autonomous walker at home or on a park visit (no job, no command, no social, no toy / ball game, no race): the only bodies MoveCrowd steers.
    /// Meals never qualify (`homeRoom` is false while the tray is out), nor the café, the Show, the race or any choreographed walk.
    var crowdLive: Bool {
        MoveCrowd.on && (homeRoom || outingPlay) && roomFree && social == nil && !race.active && !volley.active && toy.waitUID < 0 && toy.chaseSpot == nil && bubbleLeash == nil && !tossBusy
    }
    /// goal: nobody stands within `gap` of the spot, and nobody is walking to a spot within `gap` of it.
    func crowdGoalFree(_ p: SIMD2<Float>) -> Bool {
        let g = MoveCrowd.gap
        if arrivalLaneBlocks(p) { return false }          // (arrival-lane-r1: a new Jelmiko is running in: nobody takes the lane, ArrivalLane.swift)
        if hopGoalOnCourt(p) { return false }          // (park-hopscotch-r2: nor the court of a hopscotch game that is on)
        for o in socialOthers() where o !== self {
            if simd_distance(o.position, p) < g { return false }
            if case .walk(let t, _) = o.script, simd_distance(t, p) < g { return false }
        }
        return true
    }
    /// yield: at a crossing, do I give way? The one who reaches the meeting second gives way (`roomAhead`); too close to call: the one with less far to go; then the lower id.
    func crowdGiveWay(his id: Int, at pos: SIMD2<Float>, vel: SIMD2<Float>, root: SIMD2<Float>, dir: SIMD2<Float>, vSelf: Float, myLeft: Float) -> Bool {
        let s = roomAhead(of: id, at: pos, vel: vel, root: root, dir: dir, vSelf: vSelf)
        if abs(s) > RoomTraffic.tieBand { return s > 0 }
        if let o = socialBrain(id), case .walk(let t, _) = o.script {
            let hisLeft = simd_distance(t, pos)
            if abs(hisLeft - myLeft) > 0.5 { return myLeft < hisLeft }
        }
        return steerID < id
    }
}

extension BlobBrain {
    /// look (from `steerTarget` while a waypoint is ahead): every `lookEvery` s the leg to the waypoint is looked at like a plain leg. nil = carry on to the waypoint;
    /// .some(nil) = stand this beat (give way); .some(w2) = a detour point put in front of the waypoint.
    func crowdWaypointLook(_ root: SIMD2<Float>, _ w: SIMD2<Float>) -> SIMD2<Float>?? {
        guard MoveCrowd.lookOn, crowdLive else { return nil }
        if yieldT > 0 {          // (already giving way on this leg: keep asking every step until clear)
        } else { guard peerClock - crowd.lookClock >= MoveCrowd.lookEvery else { return nil } }
        crowd.lookClock = peerClock
        switch lookAhead(root, w) {
        case .via(let w2):
            guard route.count < 4, simd_distance(w2, w) > 0.3 else { return nil }
            route.insert(w2, at: 0)
            return .some(w2)
        case .wait: return .some(nil)
        case .clear: return nil
        }
    }
}

extension BlobBrain {
    /// all: a detour point `w` is at least `gap` x 0.9 from every other body (but `except`, the one being passed), at its position now and where it will be when I get to `w`.
    func crowdDetourFree(_ w: SIMD2<Float>, root: SIMD2<Float>, vSelf: Float, except: Int) -> Bool {
        let t = min(simd_distance(root, w) / max(vSelf, 0.3), ContactTuning.lookTime)
        let r = MoveCrowd.gap * 0.9
        for p in steerPeers() where p.id != except {
            if simd_distance(p.pos, w) < r { return false }
            if p.id < Int.max / 4, let v = peerVel[p.id], simd_distance(p.pos + v * t, w) < r { return false }
        }
        return true
    }
}

extension BlobBrain {
    /// leg: my straight leg here -> cand, walked at my speed, keeps `gap` from every other body: a walker along its route and goal at its speed, a stander where he stands
    /// (pairs already closer than the gap at the start only must not get closer).
    func crowdLegFree(from here: SIMD2<Float>, to cand: SIMD2<Float>) -> Bool {
        let g = MoveCrowd.gap, L = simd_distance(here, cand), v = max(roomNominalWalk, 0.3)
        guard L > 0.05 else { return true }
        let T = L / v
        for o in socialOthers() where o !== self {
            var pts = [o.position]
            var ov: Float = 0
            if case .walk(let goal, _) = o.script { pts += o.steerRoute; pts.append(goal); ov = max(o.roomWalkSpeed, 0.3) }
            let d0 = simd_distance(here, o.position)
            var t: Float = 0.2
            while t <= T + 0.01 {
                let a = here + (cand - here) * min(1, t / T)
                var b = pts[0], left = ov * t
                if ov > 0 { for k in 1..<pts.count { let seg = simd_distance(pts[k - 1], pts[k]); if left <= seg { b = pts[k - 1] + (pts[k] - pts[k - 1]) * (seg > 1e-4 ? left / seg : 0); break }; left -= seg; b = pts[k] } }
                let dd = simd_distance(a, b)
                if dd < g && dd < d0 - 0.05 { return false }
                t += 0.2
            }
        }
        return true
    }
}

extension BlobBrain {
    /// The stand-off fix (the requested walk's standing patience is not reset while a peer holds the leg) applies to come / goTo / commanded walks only, never to a meal, drink or dining walk.
    var crowdStandOffKeep: Bool {
        switch job {
        case .eat?, .drink?, .dine?, .sip?: return false
        default: return true
        }
    }
}

extension BlobBrain {
    /// reqcurve: this body serves a come / goTo request (never eat / drink / dine / sip).
    var crowdCurveRequested: Bool {
        guard MoveCrowd.on, MoveCrowd.reqCurveOn || crowd.cafeCurve else { return false }
        switch job {
        case .goTo?, .come?: return true
        default: return false
        }
    }
    /// The shortcut root -> aim keeps from every other body at least the smaller of the gap and what the routed corner (root -> corner -> next) keeps.
    func crowdCornerClear(_ root: SIMD2<Float>, aim: SIMD2<Float>, corner: SIMD2<Float>, next: SIMD2<Float>) -> Bool {
        func segD(_ p: SIMD2<Float>, _ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Float {
            let ab = b - a, l2 = simd_dot(ab, ab)
            let t = l2 > 1e-6 ? min(max(simd_dot(p - a, ab) / l2, 0), 1) : 0
            return simd_distance(p, a + ab * t)
        }
        for o in socialOthers() where o !== self {
            let p = o.position
            let routed = min(segD(p, root, corner), segD(p, corner, next))
            if segD(p, root, aim) < min(MoveCrowd.gap, routed) - 0.02 { return false }
        }
        return true
    }
}

extension BlobBrain {
    /// move-crowd-r3 (café exit-leg stops): a café customer's leg can be 10 u long (out to the off-screen door); `peerOnLeg` held him for any standing body ANYWHERE on it (the stops: held, the
    /// nearest body 1.9-3.9 u away). For a café walker only the next `cafeHoldReach` u of the leg can hold him; the café's own proximity guard re-plans near bodies. Everyone else: the whole leg.
    func crowdHoldReach(_ root: SIMD2<Float>, _ target: SIMD2<Float>) -> SIMD2<Float> {
        guard crowd.cafeCurve, MoveCrowd.cafeHoldOn else { return target }
        let d = target - root, L = simd_length(d)
        return L > MoveCrowd.cafeHoldReach ? root + d / L * MoveCrowd.cafeHoldReach : target
    }
}

extension MoveCrowd {
    nonisolated(unsafe) static var cafeHoldReach = num("MOVECROWD_CAFE_HOLD_REACH", 2.5)
    nonisolated(unsafe) static var cafeHoldOn = part("cafehold")
}

extension MoveCrowd {
    /// move-crowd-r4: when every roam candidate is refused by goal / leg, the refused one with the most clearance that passes every other rule is taken (`MOVECROWD_OFF=fallback` = none).
    nonisolated(unsafe) static var fallbackOn = part("fallback")
    nonisolated(unsafe) static var fallbacks = 0
}
extension BlobBrain {
    /// How far a spot is from every other body and from where each is walking to (the smallest).
    func crowdClearance(_ p: SIMD2<Float>) -> Float {
        var m: Float = 9
        for o in socialOthers() where o !== self {
            m = min(m, simd_distance(o.position, p))
            if case .walk(let t, _) = o.script { m = min(m, simd_distance(t, p)) }
        }
        return m
    }
}

// MARK: travel-goals-r1 (owner 12-04: "Would you fix them bumping into each other"): a travel move starts only on a clear leg

extension MoveCrowd {
    /// travel: a slide / zoomies / run / scoot only starts when its straight leg keeps clear of every other body (standers where they stand, walkers along their predicted route) by the touch distance
    /// plus a margin, and when no such goal is found within the pick budget it is NOT started (the body does another idle). OFF (DevArgs `-MoveCrowdTravel 0`, env MOVECROWD_OFF=travel) = exactly the old picking.
    nonisolated(unsafe) static var travelOn: Bool = {
        if !part("travel") { return false }
        guard DevArgs.enabled, let v = UserDefaults.standard.string(forKey: "MoveCrowdTravel") else { return true }
        return !["0", "no", "false", "old", "off"].contains(v.lowercased())
    }()
    /// Added to `gap` (centre to centre, u) for the leg and the goal of a travel move; the same gap + `travelStartPad` must be free around the START (the lean-in of a dash is wider than a walk).
    nonisolated(unsafe) static var travelMargin = num("MOVECROWD_TRAVEL_MARGIN", 0.25)
    nonisolated(unsafe) static var travelStartPad = num("MOVECROWD_TRAVEL_START_PAD", 0.1)
    /// Counters for the room-watch summary (calls to the pick, picks that gave up, tries spent).
    nonisolated(unsafe) static var travelStats = (picks: 0, refusedStart: 0, noGoal: 0, tries: 0)
    /// A travel move whose walk script has run longer than this (s) ends at once; every such end is listed (clock, body, kind) for the room-watch summary.
    nonisolated(unsafe) static var travelMaxWalkT = num("MOVECROWD_TRAVEL_MAXWALK", 8.0)
    nonisolated(unsafe) static var travelAborts: [(Float, Int, String)] = []
}

extension BlobBrain {
    /// Nobody stands within the start clearance of `here` (gap + startPad): a dash leans and widens as it begins.
    func crowdTravelStartFree(_ here: SIMD2<Float>) -> Bool {
        let c = MoveCrowd.gap + MoveCrowd.travelStartPad
        for o in socialOthers() where o !== self { if simd_distance(o.position, here) < c { return false } }
        return true
    }

    /// The straight leg here -> cand, run at dash speed, keeps `gap + travelMargin` from every other body: a stander where he stands (the whole leg), a walker where he will be at each moment along his
    /// route (he stands at his goal afterwards, and the spot itself keeps clear of that goal). A pair already closer than the clearance at the start only must not get closer.
    func crowdTravelLegFree(from here: SIMD2<Float>, to cand: SIMD2<Float>) -> Bool {
        let c = MoveCrowd.gap + MoveCrowd.travelMargin, L = simd_distance(here, cand), v = max(roomNominalWalk * RoomTraffic.dashMul, 0.3)
        guard L > 0.05 else { return true }
        let T = L / v, ab = cand - here, l2 = simd_dot(ab, ab)
        func segDist(_ p: SIMD2<Float>) -> Float {
            let t = l2 > 1e-6 ? min(max(simd_dot(p - here, ab) / l2, 0), 1) : 0
            return simd_distance(p, here + ab * t)
        }
        for o in socialOthers() where o !== self {
            let d0 = simd_distance(here, o.position)
            guard case .walk(let goal, _) = o.script else {
                if segDist(o.position) < c && segDist(o.position) < d0 - 0.05 { return false }          // (a stander: the leg, and the spot at its end, keep clear of him)
                continue
            }
            if simd_distance(cand, goal) < c { return false }
            let pts = [o.position] + o.steerRoute + [goal], ov = max(o.roomWalkSpeed, 0.3)
            var total: Float = 0
            for k in 1..<pts.count { total += simd_distance(pts[k - 1], pts[k]) }
            let tEnd = max(T, min(total / ov, T + 4))
            var t: Float = 0.2
            while t <= tEnd + 0.01 {
                let a = here + ab * min(1, t / T)
                var b = pts[0], left = ov * t
                for k in 1..<pts.count { let seg = simd_distance(pts[k - 1], pts[k]); if left <= seg { b = pts[k - 1] + (pts[k] - pts[k - 1]) * (seg > 1e-4 ? left / seg : 0); break }; left -= seg; b = pts[k] }
                let dd = simd_distance(a, b)
                if dd < c && dd < d0 - 0.05 { return false }
                t += 0.2
            }
        }
        return true
    }
}

extension MoveCrowd {
    /// The ends are kept for the room-watch summary only: the last 32 (the app runs for a whole session).
    static func noteTravelAbort(_ t: Float, _ id: Int, _ kind: String) { travelAborts.append((t, id, kind)); if travelAborts.count > 32 { travelAborts.removeFirst(travelAborts.count - 32) } }
}

extension BlobBrain {
    /// travel-goals-r1: the travel rules (clear start / leg / goal, the 8 s end) are for a free, autonomous body in the HOME room only: nothing in the park, and never a player's command, a toy / bubble / race / volley / toss game or a social session (`crowdLive`).
    var travelGate: Bool { MoveCrowd.travelOn && homeRoom && crowdLive }
}
