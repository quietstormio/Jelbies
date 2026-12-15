//
//  BlobBrain+Hopscotch.swift
//  Hopscotch on the Park's court (2026-11-04). Jelbies have short closed bean legs and cannot stride from square to square, so they HOP: a bouncy two-footed hop from each square's
//  centre to the next (the existing hop machinery of the slide's steps: `bagHop` + the gait's crouch / air / land, so the landing squash is the body's own and the feet stay
//  under him), 1, 2, 3, 4 ... 8 in order, then two happy little hops on the spot and a walk off to the side.
//    NOTICE   the first one to start posts the court as news; every free Jelbie rolls once (`HopscotchTuning.joinChance`) to join (BlobBrain+ToyPlay.swift).
//    QUEUE    a joiner walks to a spot behind square 1 (spots 1.7 apart in a fan) and waits; he steps up to the start once the one ahead is a couple of squares in.
//    SPACING  he hops to square s only when the one ahead has landed on s + 2 or later, and no one stands within a body of the landing. The line breaks up at the end because everyone
//             walks off to a different free spot as the next one comes in.
//  Stages (`idleState.slideStage`): 0 walking to the queue spot, 5 waiting / turning there, 4 stepping up to the start, 6 settled on a square (the next hop's gate),
//  1 hopping (`hopscotchBodyTick`), 3 walking off. `idleState.slideStep` is the square he hops to next (8 and 9 = the two happy hops on the spot).
//

import Foundation
import simd

extension BlobBrain {
    /// The world spot of piece-local `p`.
    private func hopscotchWorld(_ f: DecorFoot, _ p: SIMD2<Float>) -> SIMD2<Float> { f.centre + f.turned(p) }
    private func hopscotchFacing(_ f: DecorFoot) -> Float { f.quarter == 0 ? faceCameraYaw() : f.yaw }

    /// Where he walks to join the court: the start spot when he is the first, else the next queue spot (nil when the line is full or the spot is blocked).
    func hopscotchStand(_ f: DecorFoot) -> SIMD2<Float>? {
        let line = HopscotchLine.shared
        guard line.players(f.uid).count < HopscotchTuning.maxPlayers || line.contains(f.uid, steerID) else { return nil }
        let slot = line.players(f.uid).first { $0.id == steerID }?.slot ?? line.nextSlot(f.uid)
        guard slot < HopscotchTuning.maxPlayers else { return nil }
        let base = HopscotchCourt.queueSpot(slot: slot)
        for off in [SIMD2<Float>(0, 0), SIMD2(0, 0.45), SIMD2(0.45, 0.45), SIMD2(0, -0.45)] {
            let p = hopscotchWorld(f, base + off), q = fixed(p)
            if simd_distance(p, q) < 0.5, peerFree(q) { return q }          // (a spot the room moves a little - a friend's gap, the seesaw's edge - is still the queue)
        }
        return nil
    }

    /// `decorStart` committed: he joins the line (the first one opens it and tells the others).
    func hopscotchCommit(_ f: DecorFoot) {
        let line = HopscotchLine.shared
        Self.hopApproach[steerID] = nil
        let first = line.players(f.uid).isEmpty
        let slot = line.enroll(f.uid, steerID)
        idleState.seat = slot; idleState.slideStage = 0; idleState.slideStep = 0
        if first { DecorField.shared.hopscotchInvite(f.uid, at: f.centre) }
    }

    /// A walk of the behaviour is over (`decorArrived`).
    func hopscotchWalkDone(_ f: DecorFoot, _ skinner: Skinner) {
        idleState.decorGo = false
        idleState.phase = 0; idleState.phaseT = 0; idleState.t = 0; idleState.steps = 0
        script = .idle; activity = .lookingAround
        switch idleState.slideStage {
        case 3: idleFinish(skinner)
        case 4 where idleState.slideStep == 7:
            // (the sideways leg is done: down the side to the row of the start, then the last straight leg (stage 5 sends him in))
            let side: Float = f.local(position - f.centre).x < 0 ? -1 : 1
            let b = f.centre + f.turned(SIMD2(side * HopscotchTuning.laneClear, HopscotchCourt.queueSpot(slot: 0).y))
            hopscotchWalk(to: fixed(b), step: 8)
        case 4 where idleState.slideStep == 8:
            idleState.slideStep = 0; idleState.slideStage = 5          // (not a blocked start: no try is used up)
        default:
            // (stepped up (slot 0) but the walk stopped over 0.5 short of the start - a friend on it: a bounded number of tries, then he gives the game up)
            let short = idleState.seat == 0 ? simd_distance(position, hopscotchWorld(f, HopscotchCourt.queueSpot(slot: 0))) : 0          // (the same start and 0.5 as stage 5 measures)
            if short > 0.5, short < HopscotchTuning.startBlockedWithin {          // (a walk that is still far from the start - round the slide, past the queue - is travelling, not blocked: only a stop near the start counts)
                idleState.decorRetry += 1
                if idleState.decorRetry > HopscotchTuning.startTries { idleFinish(skinner); return }
            }
            idleState.slideStage = 5          // (at the queue spot or the start: turn to face the court, then see whether it is his turn)
        }
    }

    /// park-hopscotch-r1: the bodies who are not in the line and stand on the court or in its margin (the park's wall is on). Nobody with the guard off.
    func hopscotchOthersOn(_ f: DecorFoot) -> [BlobBrain] {
        guard HopscotchTuning.guardOn else { return [] }
        let line = HopscotchLine.shared
        return socialOthers().filter { $0 !== self && !line.contains(f.uid, $0.steerID) && !$0.hopJoining(f) && f.distance($0.position) < $0.footprint * HopscotchTuning.wallReach }          // (a body on his way to join is about to be a player, not an obstacle: the leader waited 12 s for him)
    }

    /// park-hopscotch-r1: he is on the line's route to this court (told about it and on his way, queued for it, enrolled: the queue spot, the hops, the happy hops, the walk out). The wall is no wall to him and the
    /// step-off walk leaves him alone. It ends on the tick he quits (`decorRelease` leaves the line, the notice / wait is cleared): from then on he is a bystander like anyone else.
    func hopJoining(_ f: DecorFoot) -> Bool { toy.noticeUID == f.uid || toy.waitUID == f.uid || HopscotchLine.shared.contains(f.uid, steerID) }
    /// The piece the floor rules do not push him out of because he is on the line's route (nil = none; read by the brain's `resolve`).
    var hopPass: Int? {
        guard HopscotchTuning.walled else { return nil }
        let u = ParkToys.hopscotchUID
        return toy.noticeUID == u || toy.waitUID == u || HopscotchLine.shared.contains(u, steerID) || hopCross ? u : nil
    }

    /// hop-leave-r1: a walker already on the court when the wall comes up is never shoved (`resolve` pushing him out sideways while his gait went on forward: a slide). He keeps his own walk through the
    /// margin (exempt from the push); a walk that was to END on the court is re-planned at once as a normal walk out the nearest side (`hopWalkOut`). Off once he is out of the margin or the walk ends:
    /// a body then standing inside gets the usual walk-out (a short walk, `decorExitCheck`). Called every step with no behaviour running.
    func hopCrossCheck() {
        guard HopscotchTuning.walled, let f = DecorField.shared.foot(ParkToys.hopscotchUID), social == nil, !held, case .walk(let target, _) = script, !hopJoining(f) else { hopCross = false; return }
        let reach = footprint * HopscotchTuning.wallReach
        if hopCross { if f.distance(position) > reach + 0.3 { hopCross = false }; return }
        guard f.distance(position) < reach else { return }
        hopCross = true
        if f.distance(target) < reach + 0.1, let out = hopWalkOut(f) { requestNow(.goTo(out)) }
    }

    /// park-hopscotch-r1: nobody stands about at the court's edge while a game is on. A bystander who has stood still within `noRest` of the wall for `restMax` (no behaviour, no social, no job) is sent
    /// on a short walk to the nearest free floor beyond it (`decorExitCheck` calls this every step with no behaviour running).
    func hopNoRestCheck(_ dt: Float) {
        guard HopscotchTuning.walled, let f = DecorField.shared.foot(ParkToys.hopscotchUID), social == nil, !held, !decorLocked, pending == nil, job == nil, !hopJoining(f), idleState.kind == nil, scriptIsNone,
              f.distance(position) < footprint * HopscotchTuning.wallReach + HopscotchTuning.noRest else { hopRestT = 0; return }
        hopRestT += dt
        guard hopRestT > HopscotchTuning.restMax else { return }
        hopRestT = 0
        if let out = hopWalkOut(f, beyond: HopscotchTuning.noRest + 0.1) { hopStepOffRequest(out) }
    }

    /// park-hopscotch-r2: the step-off walk. `idleGate` runs after the tick's `interruptScript` check and before the pending request is started, so a `requestNow` made there from a standing body
    /// (script none) started the walk in the same tick and the NEXT tick's interrupt aborted it again: every step-off walk of a standing body lasted one tick, and the body stood on the court until a
    /// random roam pick (or the 1.8 s retry) moved him, often the long way round. A standing body is given the plain request (no interrupt); one already walking is re-planned as before.
    func hopStepOffRequest(_ out: SIMD2<Float>) {
        if scriptIsNone { request(.goTo(out)) } else { requestNow(.goTo(out)) }
    }

    /// park-hopscotch-r2: a goal on the court or in its margin (plus the rest band) while a game is on: no social, roam, run or idle pick takes it.
    func hopGoalOnCourt(_ p: SIMD2<Float>) -> Bool { hopCourtWithin(p, footprint * HopscotchTuning.wallReach + HopscotchTuning.noRest) }

    /// park-hopscotch-r2: `decorExitCheck` only runs between behaviours, and a chain of idles (look-around, flop) leaves it no gap: a body who is not in the line and stays in an idle on the court or its
    /// margin while a game is on is asked to end it after `HopscotchTuning.idleMax` (the idle's own soft yield where it has one, else it stops); `decorExitCheck` then walks him off. A joiner who has noticed the game
    /// joins at once (his notice is due now) or, once the join comes to nothing, steps off like any other; one queuing at the court keeps his place (the queue's own deadline ends it) but is no longer held in an idle. True = the idle was cut and this tick is over.
    func hopIdleKeepOut(_ sim: SoftBody, _ skinner: Skinner, _ dt: Float) -> Bool {
        guard HopscotchTuning.walled, let f = DecorField.shared.foot(ParkToys.hopscotchUID), let kind = idleState.kind, social == nil, !held, !decorLocked, pending == nil, job == nil, !commanded, commandedIdle == nil,          // (an idle the player asked for runs to its end)
              !idleState.yielding, !Self.decorKinds.contains(kind), kind != .sleep, !HopscotchLine.shared.contains(f.uid, steerID),
              f.distance(position) < footprint * HopscotchTuning.wallReach else { hopIdleT = 0; return false }
        if case .walk = script { hopIdleT = 0; return false }          // (a walk is `hopCrossCheck`'s)
        hopIdleT += dt
        guard hopIdleT > HopscotchTuning.idleMax else { return false }
        hopIdleT = 0
        // (a joiner who has noticed keeps his own notice time: pulling it forward to "now" sent him for a queue slot while the friend ahead was still walking to the start, his decorStart failed, and he sat in the slow queue wait 3 s longer than on the base: ParkHopscotchKeepOutTests.testJoinTimeMatchesTheBase)
        switch kind {
        case .sit, .slump, .look, .yawn, .stretch, .window, .sway, .stopLook, .lieDown:
            idleState.yielding = true; idleState.yieldT = 0; feet.reset(); stepLive = false
            return false
        default:
            abortAll(sim, skinner); return true
        }
    }

    /// park-hopscotch-r1: the court's wall (the margin) is within `radius` of the floor point `c` while a game is on.
    func hopCourtWithin(_ c: SIMD2<Float>, _ radius: Float) -> Bool {
        guard HopscotchTuning.walled, let f = DecorField.shared.foot(ParkToys.hopscotchUID) else { return false }
        return f.distance(c) < radius
    }

    /// park-hopscotch-r1: where a body on the court (or in its margin) walks off to when a game is on: the nearest free floor beyond the wall whose straight leg never comes nearer the court than
    /// he is now (a walk off the court's edge goes away from it, along it at most, never across it: the slide's `slideLegClear` rule). nil = none within 4.5 (the caller falls back).
    func hopWalkOut(_ f: DecorFoot, beyond: Float = 0.12) -> SIMD2<Float>? {
        let from = position
        let floorD = min(f.distance(from), 0.15) - 0.02
        let clear = footprint * HopscotchTuning.wallReach + beyond
        func free(_ q: SIMD2<Float>) -> Bool {
            guard f.distance(q) >= clear else { return false }
            let r = GameCamera.constrain(SIMD3(q.x, 0, q.y), radius: footprint)
            guard simd_distance(SIMD2(r.x, r.z), q) < 0.03, peerFree(q) else { return false }
            for g in DecorField.shared.feet where g.uid != f.uid && g.spec.solid && g.distance(q) < footprint * g.spec.reach + 0.12 { return false }
            return true
        }
        func legOK(_ q: SIMD2<Float>) -> Bool {
            let n = max(1, Int(simd_distance(from, q) / 0.1))
            for i in 1...n where f.distance(from + (q - from) * (Float(i) / Float(n))) < floorD { return false }
            return true
        }
        for k in 1...70 {
            let r = Float(k) * 0.1
            let n = max(12, Int(2 * Float.pi * r / 0.12))
            var best: SIMD2<Float>?
            for j in 0..<n {
                let a = Float(j) / Float(n) * 2 * .pi
                let q = from + SIMD2(sinf(a), cosf(a)) * r
                if free(q), legOK(q), best == nil || simd_distance(q, from) < simd_distance(best!, from) { best = q }
            }
            if let b = best { return b }
        }
        return nil
    }

    /// Of the ones still queued (slot != 0) he is at the lowest slot, the nearest to the start: one steps up at a time, and nobody walks past a waiting friend to get there
    /// (a nearest-by-distance test cannot see friends who stand still: the roster hands those out under a placeholder id).
    private func hopscotchIsFront(_ uid: Int) -> Bool {
        let queued = HopscotchLine.shared.players(uid).filter { $0.slot != 0 }
        return queued.min { $0.slot < $1.slot }?.id == steerID
    }
    /// r13: the way to the start must not run down the court's lane (a hopper standing on a square waits while anyone is within a body of it, and the court is a straight lane: the two stood
    /// 32 s). When the straight walk to the start would pass within `laneClear` of the court's centre line beside or past the squares, his first leg goes sideways out of the lane
    /// (`slideStep` 7), the second down the side to the row of the start (8), the last straight in. nil = the straight walk is clear of the lane or no side is clear.
    private func hopscotchSideLeg(_ f: DecorFoot, to start: SIMD2<Float>) -> (a: SIMD2<Float>, b: SIMD2<Float>)? {
        let from = f.local(position - f.centre), to = f.local(start - f.centre)
        let z0 = HopscotchCourt.squares[0].y - 0.4
        var inLane = false
        for i in 0...12 {
            let p = from + (to - from) * (Float(i) / 12)
            if abs(p.x) < HopscotchTuning.laneClear, p.y > z0 { inLane = true; break }
        }
        guard inLane else { return nil }
        let rowZ = to.y, endZ = HopscotchCourt.squares[HopscotchCourt.count - 1].y + 0.6
        let slide = DecorField.shared.foot(ParkToys.slideUID)
        var best: (a: SIMD2<Float>, b: SIMD2<Float>, score: Float)?
        for side: Float in [1, -1] {
            let sx = side * HopscotchTuning.laneClear
            let aL = SIMD2<Float>(sx, min(max(from.y, rowZ), endZ)), bL = SIMD2<Float>(sx, rowZ)
            let a = f.centre + f.turned(aL), b = f.centre + f.turned(bL)
            var ok = true
            for k in 0...6 {          // (the sideways step, the way down the side and the end of it: clear floor, off the bench's path strip, outside the slide's box)
                let p = k <= 2 ? a + (b - a) * (Float(k) / 2) : a + (b - a) * (Float(k - 3) / 3)
                if ParkClearSpot.blocked(p, radius: 0.5, ignoring: f.uid) || abs(p.x - ParkScenery.pathX(p.y)) < HopscotchTuning.pathKeepOut { ok = false; break }
                if let slide, slide.distance(p) < 0.9 { ok = false; break }
            }
            guard ok else { continue }
            let score = slide.map { simd_distance(a, $0.centre) } ?? 0
            if best == nil || score > best!.score { best = (a, b, score) }
        }
        return best.map { ($0.a, $0.b) }
    }
    private func hopscotchWalk(to spot: SIMD2<Float>, step: Int) {
        idleState.slideStage = 4; idleState.slideStep = step; idleState.decorGo = true; idleState.target = spot
        route = []; scriptT = 0; stuckT = 0; bestDist = .infinity; steerStall = 0
        script = .walk(target: spot, then: .none); activity = .walking
    }
    private func hopscotchStepUp(_ start: SIMD2<Float>) {
        if let f = DecorField.shared.foot(idleState.decorUID), let leg = hopscotchSideLeg(f, to: start) {
            hopscotchWalk(to: fixed(leg.a), step: 7)
            return
        }
        let spot = fixed(start)
        idleState.slideStep = 0
        idleState.slideStage = 4; idleState.decorGo = true; idleState.target = spot
        route = []; scriptT = 0; stuckT = 0; bestDist = .infinity; steerStall = 0
        script = .walk(target: spot, then: .none); activity = .walking
    }

    /// Stage 5 (turn and wait), 6 (settled on a square: the gate for the next hop).
    func runHopscotch(_ sim: SoftBody, _ skinner: Skinner, _ dt: Float) {
        guard let f = DecorField.shared.foot(idleState.decorUID) else { idleFinish(skinner); return }
        let line = HopscotchLine.shared, uid = f.uid, me = steerID
        let phT = idleState.phaseT
        gaitPose(sway: 0.04, bob: 0.0, rock: 0.2)
        switch idleState.slideStage {
        case 5:
            idleState.goalYaw = hopscotchFacing(f)
            let turning = turnSteps(goal: idleState.goalYaw, tol: 0.08)
            guard !turning, !feet.active, phT > 0.15 else { return }
            let start = hopscotchWorld(f, HopscotchCourt.queueSpot(slot: 0))
            if simd_distance(position, start) > 0.5 {
                if idleState.seat == 0 {
                    // already stepped up, the walk stopped short (a friend on the start): wait a moment, try again (bounded in hopscotchWalkDone)
                    if phT > (idleState.decorRetry > 0 ? 1.5 : 0.15) { hopscotchStepUp(start) }
                } else if line.startOpen(uid), hopscotchIsFront(uid) {
                    line.start(uid, me); idleState.seat = 0; idleState.decorRetry = 0
                    hopscotchStepUp(start)
                } else if phT > HopscotchTuning.patience { idleFinish(skinner) }
                else if phT > 1.2, Int(phT * 2) % 5 == 0, (phT * 2).truncatingRemainder(dividingBy: 1) < dt * 2 { jellyKick = max(jellyKick, 0.5) }          // (a little eager bounce while the line moves)
                return
            }
            idleState.slideStage = 6; idleState.slideStep = 0; idleState.phaseT = 0; idleState.k = 0
            face(.excited, hold: 1.4)
        case 6:
            let t = idleState.slideStep
            let celebrating = t >= HopscotchCourt.count
            let settle: Float = celebrating ? 0.10 : (t == 0 ? 0.25 : 0.12)          // (the landing's squash is seen before the next crouch)
            guard phT >= settle, !feet.active else { return }
            if !celebrating {
                let goal = hopscotchWorld(f, HopscotchCourt.squares[t])
                // (a friend who just stands on the square gets a few seconds to move on; a body only half over it is no reason to stop the game)
                let clear: Float = phT > 4 ? 0.9 : HopscotchTuning.landingClear
                let free = !steerPeers().contains { $0.id != me && simd_distance($0.pos, goal) < clear }
                // park-hopscotch-r1: the first hop waits for the court to clear of others (the ones on it are walking off: `decorExitCheck`); a short wait, then he goes anyway (a body in a social)
                let courtClear = t > 0 || phT > HopscotchTuning.clearWait || hopscotchOthersOn(f).isEmpty
                guard line.mayHop(uid, me, to: t), free, courtClear else {
                    if phT > (free ? HopscotchTuning.patience : HopscotchTuning.blockedPatience) { idleFinish(skinner) }
                    return
                }
            }
            hopscotchHop(sim, f)
        default: break
        }
    }

    /// r14 (park-hopwalk-r1): a patience cap on the way TO his slot / the start (stages 0 and 4, and stage 5 while he is still not there): when his distance to that goal has not shrunk by
    /// `approachProgress` within `HopscotchTuning.approachPatience` s (a body on the leg and he cannot go on: 66 s in the real app, the walk ends, stage 5 sends him off again, and a walk that
    /// ends far from the start uses no try), he gives the game up (`idleFinish` releases his slot, the others' order is untouched). The timer keeps running across those restarts, restarts on
    /// progress, and is off once he is at his slot (waiting in the queue is not a stand) and while he hops.
    struct HopApproach { var mark: Float; var t: Float }
    nonisolated(unsafe) static var hopApproach: [Int: HopApproach] = [:]
    nonisolated(unsafe) static var hopApproachGiveUps = 0
    private func hopscotchApproachCheck(_ f: DecorFoot, _ dt: Float, _ skinner: Skinner) {
        let stage = idleState.slideStage
        guard stage == 0 || stage == 4 || stage == 5 else { Self.hopApproach[steerID] = nil; return }
        let d = simd_distance(position, hopscotchWorld(f, HopscotchCourt.queueSpot(slot: idleState.seat)))
        guard d > 1.0 else { Self.hopApproach[steerID] = nil; return }          // (at his slot - the room moves a queue spot by up to 0.64: waiting there is not a stand)
        guard var a = Self.hopApproach[steerID] else { Self.hopApproach[steerID] = HopApproach(mark: d, t: 0); return }
        if d < a.mark - HopscotchTuning.approachProgress { a.mark = d; a.t = 0 } else { a.t += dt }
        if a.t >= HopscotchTuning.approachPatience {
            Self.hopApproach[steerID] = nil; Self.hopApproachGiveUps += 1
            idleFinish(skinner)
            return
        }
        Self.hopApproach[steerID] = a
    }

    private func hopscotchHop(_ sim: SoftBody, _ f: DecorFoot) {
        let t = idleState.slideStep
        let goal = hopscotchWorld(f, HopscotchCourt.squares[min(t, HopscotchCourt.count - 1)])
        idleState.slideStage = 1; idleState.decorBooped = false; idleState.phaseT = 0
        bagHop(sim, to: goal, ground: sim.floorY, apex: t >= HopscotchCourt.count ? 0.13 : 0.19, facing: hopscotchFacing(f))
    }

    /// The hops own the body (like the slide's steps): true = this step is handled.
    func hopscotchBodyTick(_ sim: SoftBody, _ skinner: Skinner, _ dt: Float) -> Bool {
        if idleState.kind == .decorHopscotch { HopscotchTuning.sinceMember = 0 }          // (a member is alive: the line's watchdog, `HopscotchLine.watchdog`)
        if idleState.kind == .decorHopscotch, let f = DecorField.shared.foot(idleState.decorUID) { hopscotchApproachCheck(f, dt, skinner) }          // (every step, also while he walks: `runHopscotch` is not ticked then)
        guard idleState.kind == .decorHopscotch, idleState.slideStage == 1, case .idle = script, let f = DecorField.shared.foot(idleState.decorUID) else { return false }
        let line = HopscotchLine.shared, t = idleState.slideStep
        activity = .playing
        mouthOpen = 0
        idleState.phaseT += dt
        let hopGoal: Float = -hopTipBack * attentionPitch * amplitude
        pitchBase += max(-1.2 * dt, min(1.2 * dt, hopGoal - pitchBase))
        gait.basePitch = pitchBase
        gait.tick(sim, held: false, reduce: amplitude < 0.7)
        if poseW <= 0 { let cen = sim.centroid(); px = cen.x; pz = cen.z }          // (his floor spot follows the hop: what the others steer round and the line measures)
        if gait.phase == .land, !idleState.decorBooped {
            idleState.decorBooped = true
            if t < HopscotchCourt.count { line.landed(f.uid, steerID, t) }
            jellyKick = max(jellyKick, t < HopscotchCourt.count ? 0.8 : 1.4)
            AudioHub.shared.play(.footstep, jelly: steerID, x: px, volume: 0.6)
            AudioHub.shared.play(.boop, jelly: steerID, x: px, volume: 0.28, rate: 0.9 + 0.06 * Float(min(t, 9)))          // (a rising little scale up the court)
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
            script = .idle; activity = .lookingAround
            idleState.phaseT = 0; idleState.decorBooped = false
            idleState.slideStep = t + 1
            if idleState.slideStep >= HopscotchCourt.count + 2 { hopscotchLeave(f) } else { idleState.slideStage = 6 }
        }
        return true
    }

    /// The two happy hops are done: he is out of the line (the next may come in) and walks off to a free spot beside the court.
    private func hopscotchLeave(_ f: DecorFoot) {
        HopscotchLine.shared.landed(f.uid, steerID, HopscotchLine.done)
        let want = hopscotchWorld(f, HopscotchCourt.exitSpot + SIMD2(0.5 * Float(idleState.seat & 1), 0))
        let spot = decorFreeSpot(near: want) ?? fixed(want)
        idleState.slideStage = 3; idleState.decorGo = true; idleState.target = spot
        route = []; scriptT = 0; stuckT = 0; bestDist = .infinity; steerStall = 0
        script = .walk(target: spot, then: .none); activity = .walking
        if !HopscotchTuning.guardOn { decorIgnore = nil }          // (park-hopscotch-r1: the court stays soft for him until `decorRelease`: it is a wall for the others while the line lasts)
    }
}
