//
//  BlobBrain+Volley.swift
//  How a Jelbie PLAYS volleyball. Every move is the body, never the arms (they stay stubby; small flaps for balance only), and every move is the soft
//  body doing it: the attractor (the rigid pose the soft body is pulled to, as in the hop and the flip) is driven with squash, stretch, lean and lift, the
//  feet follow it (tucked in the air, the beans drawn rigid), and a hit is an IMPULSE INTO THE SOFT SIM at the contact point: the ball's sphere is pressed
//  into the body (`SoftBody.setPress`, held and eased off for a moment, so a dent opens and the jelly springs back), a damped squash pulse runs on top, and
//  JellyJiggle's kick rings the render-side wobble. Nothing deforms the base body.
//
//    ground   the locked walk gait: one committed step at a time, strafing along the net (stride and rate from the Speed stat, as racing does)
//    bonk     crouch (squash) -> spring up (stretch) -> the ball meets the crown, which dents -> fall -> landing squash and a 5 Hz settle wobble
//    spike    the bonk's jump, then in the air he turns to the net and tips forward onto his round front (the lean, a tuck), smacks the ball down, and
//             rights himself before the landing
//    dig      a low dive: a short crouch, a skimming launch with the front leading (up to ~65 deg of lean), a slide on the belly, a body-led peel back up
//             with a little bounce and a wobble
//    cheer    two happy hops
//

import Foundation
import simd

/// The volley state of one brain.
struct VolleyDrive {
    enum Phase { case ground, crouch, air, land, diveCrouch, dive, slide, peel, cheer }
    var active = false
    var side: Float = 1
    var restYaw: Float = VolleyTuning.restYaw
    /// The heading this jump turns to in the air (the sim sends it when the ball is not in front at the rest heading: he faces what he hits); nil = the rest heading.
    var faceYaw: Float?
    var wantX: Float = 0
    var wantZ: Float = 0
    var block = false
    var stride: Float = 0.3, rate: Float = 3.6
    var phase: Phase = .ground
    var t: Float = 0
    var from = SIMD2<Float>.zero, to = SIMD2<Float>.zero
    var apex: Float = 0.5, airT: Float = 0.8
    var yaw0: Float = 0
    var spikeT: Float = -1
    var diveDir: Float = 1
    var tuck: Float = 0
    var cheerLeft = 0
    var press: (c: SIMD3<Float>, r: Float, t: Float)?
    var pressOn = false
    var recoil: Float = 0, recoilV: Float = 0
    var pitchNow: Float = 0
    var arm: (el: Float, sa: Float, out: Float) = (0.3, 0.1, 0.05)
    var armA: Float = 0
    var finished = false          // set when a jump / dive has ended (the glue tells the sim and clears it)
    var lastAir = false
    var steps = 0
    /// The camera azimuth (rad, + = the camera swings toward +x, the sign of `GameCamera.beachAzimuth`) the rest heading is turned for. Default = today's 13 degree side view, which gives exactly the
    /// old rest heading (`VolleyTuning.restYaw`); another azimuth turns every player's rest heading by 0.6 x the difference (e.g. -35 degrees: heading turned about 0.5 rad toward -x).
    nonisolated(unsafe) static var viewAzimuth: Float = 13 * .pi / 180
    static let defaultAzimuth: Float = 13 * .pi / 180
    // ready stance / walking / hand-overs (motion-r1)
    var twistSide: Float = 0
    var vis: Float = 0                 // the heading he is drawn at (a smooth chase of the ball); `yaw` + `twist` = `vis` while he stands
    var visInit = false
    var standT: Float = 0              // the bounce clock
    var standSq: Float = 1             // the crouch he stands in (eased)
    var standBlend: Float = 1          // 0 -> 1 after a move: the stance weight (no pop from the landing pose)
    var leanP: Float = 0, leanR: Float = 0
    var plant: Float = 0               // the dip of the last step planting
    var wasStepping = false, turning = false, bw: Float = 1
    /// The serve ball rests on this body's head (set by the glue every step): the ready stance holds still, so the ball sits on the hat / crown and does not ride the bounce.
    var holding = false
    var travel = SIMD2<Float>.zero     // the direction of the step he is taking (the lean follows it)
    var focusOn = false
    var lastPhase: Phase = .ground
    var k0: Float = 0, sq0: Float = 1  // the attractor he had when a move began (the crouch blends from it)
    var hit = false                    // the ball met this body during this move
    // dig (motion-r1)
    var diveD = SIMD2<Float>(1, 0), diveL: Float = 1, diveTc: Float = 0.16, diveYaw: Float = 0, diveRate: Float = 0, dvPitch: Float = 0, dvPeak: Float = 0, diveGap: Float = 0, digHit = false, digHitRate: Float = 0
    var sad: Float = -1
    // cheer (motion-r1)
    var cheerKind = 0, cheerWait: Float = 0
    var p0: Float = 0, r0: Float = 0, pSlide0: Float = 1.12, shakeT: Float = -1
    /// Where his partner's body is (the glue sets it every step; nil in a drill): steps, jumps and dives never end closer to it than `VolleyTuning.brainGap`.
    var mate: SIMD2<Float>?
    /// The sim says he is the one who is to take the ball (the glue sets it every step): his steps may close on his partner down to `VolleyTuning.takerGap`.
    var taking = false
    /// Measuring aid: this ground step was bent or cut by the partner's body (`clearOfMate`).
    var deflected = false
    /// Measuring aid (`-VolleyHitLog`, simulator only): the spike's trigger clock, its pitch rate, the line held until the spike ends.
    var trigClock: Float = 0, pitchRate: Float = 0, pitchPeak: Float = 0, spikeHit = false, hitRate: Float = 0
    var logLine = ""
    /// The ball's predicted meeting with this body (the sim's prediction, handed over every step by the glue; counted down here). Nothing reads it yet but the log.
    var plan: VolleyContactPlan?
    /// The spike pose's own state (see `spikePose`): the snap window length, the pitch the snap started from, the spike clock at the hit (-1: not hit yet), the crown's offset to the ball, the rest crown point.
    var etaS: Float = -1
    var snapW: Float = 0, pitchAtSnap: Float = 0, hitAt: Float = -1, snapped = false
    var dOff = SIMD3<Float>.zero
    var crownL: SIMD3<Float>?
    /// The forehead (the striking part of the spike): its rest position from the body's centre, and the outward direction there (both in the body's own frame).
    var foreheadL: SIMD3<Float>?, foreheadN = SIMD3<Float>(0, 0.5, 0.86)
    // body-to-ball strike (motion-r2): own countdown to the contact, the offset that puts the striking part on the ball, the rest points of the parts, the move's class (log)
    var sEta: Float = 0, sOn = false, sOff = SIMD3<Float>.zero
    var parts: [(p: SIMD3<Float>, n: SIMD3<Float>)]?
    var strikePart = 1, strikePitch: Float = 0, strikeToss = false, strikeCrownY: Float = 0
    /// (air-r2) the serve ball is his to strike (set by the glue every step), and the outward normal of the striking part at the contact (world), for the swing through the ball.
    var sDirect = false
    var serving = false, strikeN = SIMD3<Float>(0, 1, 0)
    var sW: Float = 0, cvV = SIMD3<Float>.zero
    var cvLast = SIMD3<Float>.zero, cvPeak: Float = 0, vTow: Float = 0, hitSpd: Float = 0
}

extension BlobBrain {
    static let volleyPressTime: Float = 0.17
    static let volleyKHop: Float = 900

    var volleyAirborne: Bool { volley.active && volley.phase != .ground && volley.phase != .land }
    var volleyBusy: Bool { volley.active && volley.phase != .ground }

    // MARK: begin / end

    func volleyBegin(sim: SoftBody, skinner: Skinner, x: Float, z: Float, side: Float) {
        abortScript(sim, skinner)
        pending = nil; interruptScript = false
        autonomy = false; idleBlocked = false
        runW = 0; zoomW = 0; hurry = false
        sim.endPress()
        volley = VolleyDrive()
        volley.active = true; volley.side = side; volley.restYaw = side * VolleyTuning.restYaw; volley.wantX = x; volley.wantZ = z
        currentPose(sim)
        yaw = volley.restYaw
        nextSwing = 0
        script = .none; activity = .playing
    }

    func volleyEnd(sim: SoftBody, skinner: Skinner) {
        guard volley.active else { return }
        sim.endPress(); sim.targets = []
        sim.attractor.strength = 0
        volley = VolleyDrive()
        gait.basePitch = 0
        armDirW = 0; armDirOut = 0
        restTimer = 1.0
        currentPose(sim)
    }

    // MARK: commands

    func volleyWant(x: Float, z: Float = 0, speed: Float) {
        volley.wantX = ownSide(x); volley.wantZ = ownZ(z)
        volley.stride = VolleyTuning.stride(speed: speed)
        volley.rate = VolleyTuning.rate(speed: speed)
    }

    /// The jump of a bonk, a serve or a spike: crouch, spring, fall. `dx` is how far he travels along the sand while he is up.
    func volleyJump(sim: SoftBody, dx: Float, dz: Float = 0, apex: Float, cheer: Bool = false, block: Bool = false) {
        guard volley.active, volley.phase == .ground || volley.phase == .land else { return }
        releaseFeetForAir(sim)
        volley.phase = .crouch; volley.t = 0
        volley.from = SIMD2(px, pz); volley.to = volley.from + SIMD2(dx, dz); volley.to.x = ownSide(volley.to.x); volley.to.y = ownZ(volley.to.y); volley.block = block
        volley.to = clearOfMate(volley.to, from: volley.from)
        volley.apex = apex; volley.airT = VolleyTuning.airTime(apex: apex)
        volley.yaw0 = yaw; volley.spikeT = -1; volley.pitchNow = 0
        AudioHub.shared.play(.jump, jelly: steerID, x: px, volume: cheer ? 0.5 : 0.8)
    }

    /// Tap again in the air: turn to the net and tip forward onto the front.
    func volleySpike() {
        guard volley.active, volley.phase == .air || volley.phase == .crouch, volley.spikeT < 0 else { return }
        volley.spikeT = 0
        volley.pitchPeak = 0; volley.pitchRate = 0; volley.spikeHit = false
        volley.etaS = -1; volley.snapW = 0; volley.pitchAtSnap = 0; volley.hitAt = -1; volley.snapped = false; volley.dOff = .zero
        jellyKick = max(jellyKick, 0.6)
    }

    /// The dig: a low dive toward `dir` (+1 / -1 along x).
    func volleyDive(sim: SoftBody, dir: Float) {
        guard volley.active, volley.phase == .ground || volley.phase == .land else { return }
        releaseFeetForAir(sim)
        volley.phase = .diveCrouch; volley.t = 0
        volley.from = SIMD2(px, pz)
        // near the net he dives away from it (the body never reaches the net plane)
        let netDir: Float = volley.side > 0 ? 1 : -1
        let room = (volley.side > 0 ? -VolleyTuning.netMargin - px : px - VolleyTuning.netMargin)
        volley.diveDir = (dir == netDir && room < 0.5) ? -dir : dir
        volley.yaw0 = yaw; volley.spikeT = -1; volley.faceYaw = nil
        AudioHub.shared.play(.jump, jelly: steerID, x: px, volume: 0.6, rate: 1.1)
    }

    /// A won point: a short celebration, a different one for each teammate (the one nearer the net hops with his arms up; the other spins), offset in time, then they turn toward each other.
    func volleyCheer(sim: SoftBody) {
        guard volley.active else { return }
        volley.cheerKind = volleyCheerKind
        volley.cheerLeft = 1
        volley.cheerWait = volley.cheerKind == 0 ? 0 : 0.30
        face(.joyArc, hold: 1.8)
        if volley.phase == .ground, volley.cheerWait <= 0 { volleyCheerStart(sim) }
    }
    private var volleyCheerKind: Int {
        if let m = volley.mate {
            let net: Float = volley.side > 0 ? 1 : -1
            let mine = px * net, theirs = m.x * net
            if abs(mine - theirs) > 0.05 { return mine > theirs ? 0 : 1 }
        }
        return steerID % 2
    }
    private func volleyCheerStart(_ sim: SoftBody) {
        volley.cheerLeft = 0
        releaseFeetForAir(sim)
        volley.phase = .cheer; volley.t = 0
        volley.from = SIMD2(px, pz); volley.to = volley.from
        volley.yaw0 = volley.visInit ? volley.vis : yaw
        volley.spikeT = -1; volley.pitchNow = 0; volley.block = false; volley.faceYaw = nil; volley.hit = false
        AudioHub.shared.play(.jump, jelly: steerID, x: px, volume: 0.5)
    }
    /// A lost point: a small deflate (a sag, a look down, back to ready). Call once when the point is lost; wherever the body stands it plays at the next ready moment.
    func volleySad() {
        guard volley.active else { return }
        volley.sad = 0
        face(.worried, hold: 1.4)
    }


    /// The dig, at the moment the dive starts (the contact plan has had its first steps by now): the real direction to the ball's predicted point (x and z), the distance = the gap minus
    /// about 0.45 (the reach of the front of the body), clamped 0.4...1.25, and when the ball arrives. A ball that is missed (no contact predicted) still gets the full stretch toward its closest pass.
    private func volleyAimDive() {
        let from = volley.from
        var d = SIMD2<Float>(volley.diveDir, 0), gap: Float = 1.45, tc: Float = 0.16
        if let pl = volley.plan, pl.kind == .dive {
            let v = SIMD2(pl.point.x - from.x, pl.point.z - from.y)
            let g = simd_length(v)
            if g > 0.05 { d = v / g; gap = g }
            tc = pl.eta
        }
        let L = min(VolleyTuning.diveReach, max(0.4, gap - 0.45))
        volley.diveD = d; volley.diveL = L; volley.diveGap = gap
        // (the sim's eta is when the ball enters its generous dig zone; a body that is already travelling toward it touches in about half the time)
        volley.diveTc = min(0.26, max(0.07, 0.5 * tc))
        volley.hit = false; volley.hitRate = 0
        volley.diveYaw = atan2f(d.x, d.y)
        volley.to = clearOfMate(volley.from + d * L, from: volley.from)
        volley.to.x = ownSide(volley.to.x); volley.to.y = ownZ(volley.to.y)
        volley.dvPitch = -0.10; volley.dvPeak = 0; volley.digHit = false; volley.shakeT = -1
        #if targetEnvironment(simulator)
        if Self.spikeLogOn { Self.aidFile(String(format: "DIGLOG start wallclock %.3f from(%.2f,%.2f) dir(%.2f,%.2f) gap %.2f L %.2f tc %.3f predicted %d", Date().timeIntervalSince1970, from.x, from.y, d.x, d.y, gap, L, volley.diveTc, (volley.plan?.predicted ?? false) ? 1 : 0) + "\n") }
        #endif
    }
    private func volleyDiveRate(_ pitch: Float, _ dt: Float) {
        volley.pitchRate = (pitch - volley.dvPitch) / max(dt, 1e-4); volley.dvPitch = pitch; volley.pitchNow = pitch
        volley.dvPeak = max(volley.dvPeak, abs(volley.pitchRate))
    }
    private func volleyDigEnd() {
        #if targetEnvironment(simulator)
        if Self.spikeLogOn { Self.aidFile(String(format: "DIGLOG end wallclock %.3f hit %d hitRate/peak %.2f peakRate %.2f", Date().timeIntervalSince1970, volley.hit ? 1 : 0, volley.hitRate / max(volley.dvPeak, 1e-4), volley.dvPeak) + "\n") }
        #endif
    }

    private func releaseFeetForAir(_ sim: SoftBody) {
        sim.targets = []; beanHold = 0; feetInit = false; feet.reset(); stepLive = false
        poseW = 0; poseOn = false
        gait.wander = false
        let p = sim.centroid(); px = p.x; pz = p.z
    }

    /// The ball met the body: the impulse into the soft sim. `point` = the ball's centre (x, y), `normal` points from the body to the ball.
    func volleyImpact(sim: SoftBody, kind: VolleyHit, quality: VolleyQuality = .good, ball: SIMD2<Float>, normal: SIMD2<Float>, speed: Float) {
        guard volley.active else { return }
        volley.hit = true
        if volley.sOn { volley.sEta = min(volley.sEta, 0) }
        volley.plan = nil
        if volley.spikeT >= 0, volley.hitAt < 0 { volley.hitAt = volley.spikeT }
        let z = sim.centroid().z
        volley.press = (SIMD3(ball.x, ball.y, z), VolleyTuning.ballR * 0.97, Self.volleyPressTime)
        let hard: Float = kind == .spike ? 1.0 : kind == .block ? 0.95 : kind == .serve ? 0.8 : kind == .dig ? 0.7 : 0.6
        let perfect: Float = quality == .perfect ? 1.25 : quality == .good ? 1 : 0.8          // a Perfect hit squishes bigger, a weak one less
        volley.recoilV += hard * perfect * (kind == .spike ? 3.2 : 2.4)
        jellyKick = max(jellyKick, (kind == .spike || kind == .block ? 2.6 : kind == .dig ? 2.0 : 1.6) * (quality == .perfect ? 1.2 : 1))
        let big = kind == .spike || kind == .block
        AudioHub.shared.play(big ? .squish : .boop, jelly: steerID, x: px, volume: big ? 0.9 : 0.75, rate: kind == .dig ? 0.85 : 1)
        if quality == .perfect { AudioHub.shared.play(.sparkle, jelly: steerID, x: px, volume: 0.5) }
        face(big || quality == .perfect ? .joyArc : .excited, hold: 0.55)
    }

    // MARK: the tick (called from BlobBrain.tick before anything else owns the body)

    func volleyTick(_ sim: SoftBody, _ skinner: Skinner, _ dt: Float) {
        activity = .playing
        mouthOpen = 0
        volley.finished = false
        if var pl = volley.plan { pl.eta -= dt; volley.plan = pl }
        if volley.cheerWait > 0 { volley.cheerWait -= dt }
        // the damped squash pulse of a hit (5.5 Hz) and the held dent
        let w = 2 * Float.pi * 5.5
        volley.recoilV += (-w * w * volley.recoil - 2 * 0.22 * w * volley.recoilV) * dt
        volley.recoil += volley.recoilV * dt
        if abs(volley.recoil) < 1e-4, abs(volley.recoilV) < 1e-3 { volley.recoil = 0; volley.recoilV = 0 }
        if var pr = volley.press, pr.t > 0 {
            pr.t -= dt
            let k = max(pr.t, 0) / Self.volleyPressTime
            sim.setPress(center: pr.c, radius: pr.r * (0.80 + 0.20 * k), slot: 0)
            volley.press = pr; volley.pressOn = true
        } else if volley.pressOn {
            sim.endPress(); volley.pressOn = false; volley.press = nil
        }
        switch volley.phase {
        case .ground: volleyGround(sim, skinner, dt)
        default: volleyAirTick(sim, skinner, dt)
        }
    }

    /// The heading he stands at when no ball is his to watch: 3/4 toward the camera and the net. Follows `VolleyDrive.viewAzimuth` (default = the old 0.95 rad exactly).
    /// Integration (volley-all-r1): with the diagonal camera (azimuth -35 degrees) the old factor 0.6 left the player's own team (side +1) standing 61 degrees away from the eye direction (faces toward the
    /// right edge, near profile) while the rivals stood 48 degrees off: so the own team now turns by 0.95 x the azimuth difference (44 degrees off the eye) and the rivals keep 0.6. The side view has a zero difference: unchanged.
    /// 2026-12-18 (volley-facing): at the phone camera (-66 degrees) the own team's 0.95 turned it 75 degrees toward the eye, facing off the court; the own team now turns only `homeTurnOwn` x the azimuth
    /// difference (the net stays in front, the face still shows), the rivals keep 0.6. Simulator-only study: `-VolleyHomeTurnOwn <f>` / `-VolleyHomeTurnRival <f>`.
    static var homeTurnOwn: Float {
        #if targetEnvironment(simulator)
        if VolleyDev.object(forKey: "VolleyHomeTurnOwn") != nil { return Float(VolleyDev.double(forKey: "VolleyHomeTurnOwn")) }
        #endif
        return 0.65
    }
    static var homeTurnRival: Float {
        #if targetEnvironment(simulator)
        if VolleyDev.object(forKey: "VolleyHomeTurnRival") != nil { return Float(VolleyDev.double(forKey: "VolleyHomeTurnRival")) }
        #endif
        return 0.6
    }
    /// 2026-12-18 (volley-backs): the player's own team (side +1) stands with its BACK to the diagonal camera, facing the net squarely (yaw pi/2 = the court's +x), turned `ownBackTurn` toward the eye so it does not look stiff.
    /// It blends in with the camera's swing away from the side view (full at 57 degrees or more, so the phone and iPad cameras get all of it); the side view (zero difference) keeps today's heading exactly. Simulator study: `-VolleyOwnBackTurn <degrees>`.
    static var ownBackTurn: Float {
        #if targetEnvironment(simulator)
        if VolleyDev.object(forKey: "VolleyOwnBackTurn") != nil { return Float(VolleyDev.double(forKey: "VolleyOwnBackTurn")) * .pi / 180 }
        #endif
        return 12 * .pi / 180
    }
    private var volleyHome: Float {
        let diff = VolleyDrive.viewAzimuth - VolleyDrive.defaultAzimuth
        if volley.side > 0 {
            let t = max(0, min(1, -diff / 1.0))
            if t <= 0 { return VolleyTuning.restYaw + Self.homeTurnOwn * diff }          // (the side view: today's heading exactly)
            return VolleyTuning.restYaw + ((.pi / 2 - Self.ownBackTurn) - VolleyTuning.restYaw) * t
        }
        return volley.side * VolleyTuning.restYaw + Self.homeTurnRival * diff
    }
    /// The glue sends the ball's bearing as `restYaw` while the ball is his to play (the sim's `faceGoal`); anything else it sends is the old fixed rest heading.
    private var volleyWatching: Bool { abs(wrapAngle(volley.restYaw - volley.side * VolleyTuning.restYaw)) > 1e-3 }
    private var volleyHeading: Float { volleyWatching ? volley.restYaw : volleyHome }
    /// 0...1 around the clock: where in its cycle this body's bounce is (every brain differs, so two teammates never bounce in step).
    private var volleyBouncePhase: (rate: Float, off: Float) {
        let g = Float(steerID) * 0.618034, h = Float(steerID) * 0.381966
        return (1.85 + 0.3 * (h - floorf(h)), g - floorf(g))
    }

    private func volleyGround(_ sim: SoftBody, _ skinner: Skinner, _ dt: Float) {
        if volley.cheerLeft > 0, volley.cheerWait <= 0 { volleyCheerStart(sim); return }
        roll = 0; pitch = 0; squash = 1; lift = 0; twist = 0
        armWalkWant = 0
        pivotSide = nil; pivotNominal = false; nubTarget = 0
        feetDrive = true
        advanceGait(dt)
        let watching = volleyWatching
        let goal = volleyHeading
        let a = amplitude
        let rm = A11ySettings.shared.reduceMotion
        let dp = -attentionPitch * amplitude * (watching ? 0.45 : 1) - pitchBase          // (looking at the ball he tips back less toward the camera)
        pitchBase += max(-1.2 * dt, min(1.2 * dt, dp))
        poseOn = true; ensureFeet(sim)
        // the drawn heading chases the ball (or the rest heading) smoothly; the feet only step round when it gets further than a twist can carry
        if !volley.visInit { volley.vis = yaw; volley.visInit = true }
        let dv = wrapAngle(goal - volley.vis)
        volley.vis = wrapAngle(volley.vis + max(-5 * dt, min(5 * dt, dv * min(1, dt * 9))))
        if !feet.active {
            let dv = SIMD2(volley.wantX - px, volley.wantZ - pz)
            let dl = simd_length(dv)
            let off = abs(wrapAngle(goal - yaw))
            if off > 0.30 { volley.turning = true } else if off < 0.08 { volley.turning = false }
            if dl > 0.06 {
                let want = min(volley.stride, max(0.14, dl * 1.1))
                let (dir, L) = clearOfMate(from: SIMD2(px, pz), dir: dv / dl, length: want, ground: true)
                volley.deflected = simd_length(dir * L - dv / dl * want) > 0.03          // (measuring aid: the mate's body bent or cut this step)
                if L > 0.04 { volleyStep(dir: dir, L: L, rate: volley.rate, limit: volley.taking && !VolleyTuning.old && VolleyTuning.takerStop ? dl : .infinity) }
            } else if volley.turning {
                _ = turnSteps(goal: goal, tol: 0.08)
            }
        }
        let standing = !feet.active
        gaitPose(sway: standing ? 0.6 * waddleRoll : waddleRoll, bob: standing ? 0.03 : 0.12, rock: standing ? 0.5 : 1)
        // the ready stance: a light crouch with a small springy bounce on the balls of the feet (still under Reduce Motion: no bounce), leaning into where he is going / where the ball is
        if wasPlanting(standing) { volley.plant = rm || volley.holding ? 0 : 0.045 }
        volley.plant *= expf(-dt / 0.12)
        volley.standT += dt
        volley.bw += ((standing && !rm && !volley.holding ? 1 : 0) - volley.bw) * min(1, dt * 8)
        volley.standBlend = min(1, volley.standBlend + dt / 0.25)
        let (rate, off) = volleyBouncePhase
        let bounce = 0.022 * volley.bw * sinf(2 * .pi * (rate * volley.standT + off)) * (watching ? 1 : 0.55)
        let stand: Float = standing && !volley.holding ? (watching ? 0.94 : 0.965) : 0.975          // (holding the serve ball he keeps the walking height: a crouch that begins when the walk ends would lower the head under the ball)
        volley.standSq += (stand - volley.standSq) * min(1, dt * 8)
        squash *= 1 - (1 - (volley.standSq + bounce - volley.plant)) * volley.standBlend
        var lp: Float = 0, lr: Float = 0
        if feet.active {
            let f = SIMD2(sinf(yaw), cosf(yaw)), xl = SIMD2(cosf(yaw), -sinf(yaw))
            lp = 0.20 * simd_dot(volley.travel, f); lr = -0.22 * simd_dot(volley.travel, xl)          // (pitch + = forward, roll + tips the top toward his left)
        } else if watching { lp = 0.05 }
        let leanRate: Float = volley.holding ? 4 : 9          // (holding the serve ball the lean of the walk is let go slowly: the head comes up no faster than the hat can follow it)
        volley.leanP += (lp - volley.leanP) * min(1, dt * leanRate); volley.leanR += (lr - volley.leanR) * min(1, dt * leanRate)
        pitch += volley.leanP * a; roll += volley.leanR * a
        if volley.sad >= 0 {          // a lost point: a sag and a look down, then back to ready
            volley.sad += dt
            let sg = ease(volley.sad / 0.3) * (1 - ease((volley.sad - 0.8) / 0.5))
            squash *= 1 - 0.07 * sg * volley.standBlend; pitch += 0.13 * sg
            if volley.sad > 1.4 { volley.sad = -1 }
        }
        var twDiff = wrapAngle(volley.vis - yaw)
        if !VolleyTuning.old {          // (facing away from where he should look, the sign of the difference flips at 180 degrees and the drawn heading popped by ~80 degrees in one frame: keep the side he was on)
            if volley.twistSide > 0, twDiff < -2.4 { twDiff += 2 * .pi } else if volley.twistSide < 0, twDiff > 2.4 { twDiff -= 2 * .pi }
            if abs(twDiff) > 0.05 { volley.twistSide = twDiff > 0 ? 1 : -1 }
        }
        twist = max(-0.6, min(0.6, twDiff))
        if watching != volley.focusOn { volley.focusOn = watching; if watching { face(.focused, hold: 2.5) } }
        armWalkWant = feet.active ? 1 : 0.5
        squash *= 1 - volley.recoil * 0.9
        lift -= volley.recoil * 0.02
        drivePose(sim, dt)
        if Self.twPivotOn, twist != 0, let ps = pivotSide, feetInit, geom.valid {          // (the drawn heading's twist turns the body about the FEET: while a step runs the walk pivots the body on the stance foot, so each step start / foot change would shift the whole body sideways by about twist x 0.2 m in one frame (the centre darted 0.25-0.45 m while the root moved 3 cm). Keep the pivot where it was without the twist: the body still turns, about the same point the standing body turns about.)
            let q1 = sim.attractor.rotation, q0 = yawQuat(-twist) * q1
            let sy = sim.attractor.squash, sxz = 1 / sy.squareRoot()
            let d = geom.contact[ps] - geom.mid, v = SIMD3<Float>(d.x * sxz, d.y * sy, d.z * sxz)
            let c = simd_float3x3(q1) * v - simd_float3x3(q0) * v
            sim.attractor.anchor.x += c.x; sim.attractor.anchor.z += c.z
        }
        driveLimbs(sim, skinner, dt)
    }
    /// Simulator-only bisect switch (default on = the shipped play): -VolleyTwistPivot 0 (no cancel of the twist's pivot shift).
    static func swOn(_ k: String) -> Bool { VolleyDev.object(forKey: k) == nil ? true : VolleyDev.bool(forKey: k) }
    nonisolated(unsafe) static let twPivotOn = swOn("VolleyTwistPivot")
    private func wasPlanting(_ standing: Bool) -> Bool { defer { volley.wasStepping = !standing }; return standing && volley.wasStepping }

    /// One step of the locked gait along the net line (the strafing step: the root goes `dir` on the sand, the heading follows the ball).
    private func volleyStep(dir: SIMD2<Float>, L: Float, rate: Float, limit: Float = .infinity) {
        let root = SIMD2(px, pz)
        let u = dir
        let foot = nextSwing, stance = 1 - foot
        let s = simd_dot(feet.pos[stance] - (root + rotXZ(geom.off[stance], yaw)), u)
        let r = 0.5 * L
        var a = min(max(s + r, 0.3 * L), 1.5 * L)
        if limit < a { a = max(limit, 0.04) }          // (the taker's last steps: a step never carries the root past the spot he is walking to)
        let m = turnRate * min(max(amplitude, 0.5), 1) * (1 / rate)
        let err = wrapAngle(volleyHeading - yaw)
        volley.steps += 1
        volley.travel = u
        startStep(rootD: u * a, dyaw: max(-m, min(m, err)), reach: u * r, peak: stepLift * amplitude, rate: rate, outScale: 0.6)
    }

    // MARK: jump, spike, dive, landing: the attractor

    private func yawQ(_ y: Float, pitch p: Float, roll r: Float = 0) -> simd_quatf {
        var q = simd_quatf(angle: y, axis: SIMD3<Float>(0, 1, 0))
        if p != 0 { q = q * simd_quatf(angle: p, axis: SIMD3<Float>(1, 0, 0)) }
        if r != 0 { q = q * simd_quatf(angle: r, axis: SIMD3<Float>(0, 0, 1)) }
        return q
    }
    /// The partner's body is a wall: a step that would end closer to it than `brainGap` (or than he is now, when that is nearer already) slides round it instead,
    /// so two teammates never walk into each other. Returns the direction and length of the step to take (length 0: stay).
    private func clearOfMate(from p: SIMD2<Float>, dir: SIMD2<Float>, length L: Float, ground: Bool = false) -> (SIMD2<Float>, Float) {
        guard volley.mate != nil else { return (dir, L) }
        let to = clearOfMate(p + dir * L, from: p, gap: ground && volley.taking && !VolleyTuning.old ? min(VolleyTuning.brainGap, VolleyTuning.takerGap) : VolleyTuning.brainGap)
        let d = to - p, l = simd_length(d)
        return l < 1e-4 ? (dir, 0) : (d / l, l)
    }
    private func clearOfMate(_ q: SIMD2<Float>, from p: SIMD2<Float>, gap: Float = VolleyTuning.brainGap) -> SIMD2<Float> {
        guard let m = volley.mate else { return q }
        return VolleyTuning.clearOfMate(q, from: p, mate: m, lane: -volley.side, gap: gap)
    }
    /// Keeps a body's centre on its own side of the net with a margin (the body is ~1.1 wide).
    private func ownSide(_ x: Float) -> Float { volley.side > 0 ? min(x, -VolleyTuning.netMargin) : max(x, VolleyTuning.netMargin) }
    private func ownZ(_ z: Float) -> Float { min(max(z, -VolleyTuning.zLimit), VolleyTuning.zLimit) }
    private func ease(_ x: Float) -> Float { let k = min(1, max(0, x)); return k * k * (3 - 2 * k) }

    private func place(_ sim: SoftBody, xz: SIMD2<Float>, yaw y: Float, pitch p: Float, squash sy: Float, lift l: Float, strength k: Float, roll r: Float = 0) {
        let q = yawQ(y, pitch: p, roll: r)
        sim.attractor.rotation = q
        sim.attractor.squash = sy
        // (a leaning body's lowest point must clear the sand; the two anchor rules are blended over the first 0.06 rad of lean, so the body does not jump when a lean passes the old 0.02 switch)
        let aRest = sim.restCentroid.y * sy + sim.floorY
        let wl = ease(max(abs(p), abs(r)) / 0.06)
        let ay = wl <= 0 ? aRest : aRest + (sim.groundedAnchorY(rotation: q, squash: sy) - aRest) * wl
        sim.attractor.anchor = SIMD3(xz.x, ay + l, xz.y)
        sim.attractor.strength = k
        px = xz.x; pz = xz.y; yaw = y
    }

    private func tuckFeet(_ sim: SoftBody, tuck: Float, ramp: Float) {
        let simTuck = min(tuck, 0.03)
        let q = sim.attractor.rotation, sy = sim.attractor.squash, sxz = 1 / sy.squareRoot()
        let R = simd_float3x3(q), c0 = sim.restCentroid
        var list: [ParticleTarget] = []
        for a in sim.appendages where a.kind == .foot {
            for p in a.particles {
                let o = sim.restPosition(p) - c0
                let wv = sim.attractor.anchor + R * SIMD3<Float>(o.x * sxz, o.y * sy, o.z * sxz) + SIMD3<Float>(0, simTuck, 0)
                list.append(ParticleTarget(index: p, pos: wv, stiffness: 60000 * ramp))
            }
        }
        sim.targets = list
    }

    private func armTarget() -> (el: Float, sa: Float, out: Float, tau: Float, w: Float) {
        let v = volley
        switch v.phase {
        case .crouch, .diveCrouch: return (-0.30, -1.15, 0.04, 0.05, 1)                    // wound back
        case .air:
            if v.spikeT >= 0 { return v.snapped ? (0.55, 0.25, 0.08, 0.05, 1) : (1.1, 0.85, 0.06, 0.04, 1) }          // thrown up and back for the wind-up, tucked in along the lean once he snaps
            if v.block { return (1.1, 0.85, 0.06, 0.04, 1) }                                   // thrown up and held: the wall
            return v.t < 0.12 ? (1.1, 0.85, 0.06, 0.035, 1) : (0.7, 0.5, 0.05, 0.06, 1)      // thrown up at take-off, then a balancing flap
        case .dive, .slide: return (0.9, 0.35, 0.10, 0.05, 1)
        case .cheer: return (0.85, 0.0, 0.17, 0.05, 1)                                       // the win arms, up
        case .land, .peel: return (0.3, 0.1, 0.06, 0.08, v.t < 0.2 ? 1 : 0)
        default: return (0.3, 0.1, 0.05, 0.08, 0)
        }
    }

    private func volleyAirTick(_ sim: SoftBody, _ skinner: Skinner, _ dt: Float) {
        volley.t += dt
        let t = volley.t
        let k = Self.volleyKHop
        let amp: Float = amplitude < 0.7 ? 0.6 : 1
        var tuckNow: Float = 0
        var footRamp: Float = 1
        let side = volley.side
        let facingNet = side * Float.pi / 2
        if volley.phase != volley.lastPhase {          // a move begins: remember the pose he stands in, so the first frames blend out of it (no pop from the walk / ready stance)
            if volley.phase == .crouch || volley.phase == .diveCrouch || volley.phase == .cheer {
                volley.k0 = sim.attractor.strength; volley.sq0 = sim.attractor.squash
                volley.p0 = volley.leanP * amplitude; volley.r0 = volley.leanR * amplitude
                if volley.visInit { volley.yaw0 = volley.vis }          // (the heading he is DRAWN at, twist included)
            }
            if volley.phase == .crouch || volley.phase == .diveCrouch { volley.hit = false }
            volley.lastPhase = volley.phase
        }
        do {          // (the centroid's speed: the strike's measuring aid)
            let cN = sim.centroid()
            if volley.cvLast != .zero { volley.cvV = (cN - volley.cvLast) / max(dt, 1e-4); volley.cvPeak = max(volley.cvPeak, simd_length(volley.cvV)) }
            volley.cvLast = cN
        }
        let restY = volleyHeading
        switch volley.phase {
        case .crouch:
            let u = ease(t / VolleyTuning.crouch)
            let sy = volley.sq0 + ((1 - 0.21 * amp) - volley.sq0) * u
            place(sim, xz: volley.from, yaw: volley.yaw0, pitch: volley.p0 * (1 - u), squash: sy, lift: 0, strength: volley.k0 + (k - volley.k0) * min(1, t / 0.06), roll: volley.r0 * (1 - u))
            if t >= VolleyTuning.crouch { volley.phase = .air; volley.t = 0; jellyKick = max(jellyKick, 0.5) }
        case .air:
            let T = volley.airT * (amplitude < 0.7 ? 1.2 : 1)
            let u = min(1, t / T)
            let h = volley.apex * amp * 4 * u * (1 - u)
            let vy = 4 * volley.apex * amp * (1 - 2 * u) / T, vy0 = 4 * volley.apex * amp / T
            let stretch = 1 + 0.13 * amp * min(1, abs(vy) / max(vy0, 1e-3))
            var sy = (1 - 0.21 * amp) + (stretch - (1 - 0.21 * amp)) * ease(t / 0.09)
            var pitchGoal: Float = 0
            var yawNow = volley.yaw0
            var spikeOff = SIMD2<Float>.zero, spikeLift: Float = 0
            if volley.spikeT >= 0 {
                volley.spikeT += dt
                let arc: (Float) -> (SIMD2<Float>, Float) = { [self] uu in
                    var xz0 = volley.from + (volley.to - volley.from) * ease(uu); xz0.x = ownSide(xz0.x); xz0.y = ownZ(xz0.y)
                    return (xz0, volley.apex * amp * 4 * uu * (1 - uu))
                }
                let sp = spikePose(sim, dt: dt, t: t, T: T, u: u, sy: sy, arc: arc, facingNet: facingNet)
                pitchGoal = sp.pitch
                yawNow = volley.yaw0 + wrapAngle(facingNet - volley.yaw0) * ease(volley.spikeT / 0.16)
                sy += sp.dsy
                spikeOff = sp.dxz; spikeLift = sp.dlift
                tuckNow = 0.02
            } else if volley.block {
                // the wall: square to the net, reaching tall (a wobble, never a held plank); the face / crown meets the ball
                yawNow = volley.yaw0 + wrapAngle(facingNet - volley.yaw0) * ease(t / 0.16)
                sy = (1 - 0.21 * amp) + (1.24 - (1 - 0.21 * amp)) * ease(t / 0.12) + 0.03 * sinf(2 * .pi * 6 * max(0, t - 0.12)) * expf(-max(0, t - 0.12) / 0.25)
                let so = strikeStep(sim, dt: dt, side: side, pose: { [self] tt in
                    let (xzc, hc) = jumpArc(tt, t0: t, T: T, amp: amp)
                    return (xzc, hc, facingNet, sy)
                })
                pitchGoal = so.pitch; spikeOff = so.dxz; spikeLift = so.dlift
            } else {
                yawNow = volley.yaw0 + wrapAngle((volley.faceYaw ?? restY) - volley.yaw0) * ease(t / 0.4)
                let so = strikeStep(sim, dt: dt, side: side, pose: { [self] tt in
                    let (xzc, hc) = jumpArc(tt, t0: t, T: T, amp: amp)
                    return (xzc, hc, yawNow, sy)
                })
                pitchGoal = so.pitch; spikeOff = so.dxz; spikeLift = so.dlift
                sy += so.dsy
                if so.yaw != nil { yawNow = volley.yaw0 + wrapAngle(so.yaw! - volley.yaw0) * ease(t / 0.3) }
            }
            let pitchBefore = volley.pitchNow
            if volley.spikeT >= 0 || (volley.sDirect && volley.sOn) { volley.pitchNow = pitchGoal } else { volley.pitchNow += (pitchGoal - volley.pitchNow) * min(1, dt * 24) }
            if volley.spikeT >= 0 { volley.pitchRate = (volley.pitchNow - pitchBefore) / max(dt, 1e-4); volley.pitchPeak = max(volley.pitchPeak, abs(volley.pitchRate)) }
            var xz = volley.from + (volley.to - volley.from) * ease(u)
            if spikeOff != .zero { xz += spikeOff; xz = clearOfMate(xz, from: volley.from) }
            xz.x = ownSide(xz.x); xz.y = ownZ(xz.y)
            place(sim, xz: xz, yaw: yawNow, pitch: volley.pitchNow, squash: sy * (1 - volley.recoil * 0.5), lift: h + spikeLift, strength: volley.spikeT >= 0 ? k : k * (1 + 0.25 * volley.sW))
            tuckNow = max(tuckNow, 0.05 * amp * sinf(.pi * u))
            if t >= T {
                volley.phase = .land; volley.t = 0; volley.yaw0 = yawNow
                jellyKick = max(jellyKick, 2.0)
                AudioHub.shared.play(.footstep, jelly: steerID, x: px, volume: 0.8)
            }
        case .land:
            let sq = 0.24 * amp
            let sy = 1 - sq * expf(-t / 0.085) * cosf(2 * .pi * 5 * t) - 0.03 * volley.recoil
            let yawNow = volley.yaw0 + wrapAngle(restY - volley.yaw0) * ease(t / 0.30)
            volley.pitchNow += (0 - volley.pitchNow) * min(1, dt * 14)
            let kk = k * (1 - ease((t - 0.3) / 0.22))
            if volley.shakeT >= 0 { volley.shakeT += dt }          // (the shake of getting up carries on into the landing)
            let shake = volley.shakeT < 0 ? 0 : 0.08 * amp * expf(-volley.shakeT / 0.22) * sinf(2 * .pi * 4.5 * volley.shakeT)
            place(sim, xz: volley.to, yaw: yawNow, pitch: volley.pitchNow, squash: sy, lift: 0, strength: kk, roll: shake)
            footRamp = 0.5
            if t >= 0.52 { volleyFinishMove(sim) }
        case .diveCrouch:
            let u = ease(t / 0.10)
            let sy = volley.sq0 + ((1 - 0.16 * amp) - volley.sq0) * u
            place(sim, xz: volley.from, yaw: volley.yaw0, pitch: volley.p0 * (1 - u) - 0.10 * u, squash: sy, lift: 0, strength: volley.k0 + (k - volley.k0) * min(1, t / 0.05), roll: volley.r0 * (1 - u))
            if t >= 0.10 { volley.phase = .dive; volley.t = 0; jellyKick = max(jellyKick, 1.0); volleyAimDive() }
        case .dive:
            let T: Float = 0.32
            let u = min(1, t / T)
            // along the real direction to the ball; the speed is greatest at the planned contact (`diveTc`), the front of the body leads, and the belly is already past 0.8 rad when the ball arrives
            let tp = max(0.05, volley.diveTc - 0.04), wd: Float = 0.10
            let f = (erff((t - tp) / wd) + erff(tp / wd)) / (erff((T - tp) / wd) + erff(tp / wd))
            var xz = volley.from + (volley.to - volley.from) * min(1, max(0, f))
            xz.x = ownSide(xz.x); xz.y = ownZ(xz.y)          // (never into the net)
            let tpP = max(volley.diveTc, 0.12)
            func pitchAt(_ t2: Float) -> Float { t2 < tpP ? -0.10 + 0.90 * powf(max(t2, 0) / tpP, 1.6) : 0.80 + 0.32 * (1 - expf(-(t2 - tpP) / 0.10)) }
            let pitch: Float = pitchAt(t)
            let yawNow = volley.yaw0 + wrapAngle(volley.diveYaw - volley.yaw0) * ease(u / 0.5)
            var h = 0.20 * 4 * u * (1 - u)
            if volley.plan?.kind == .dive {          // the belly / chin goes onto the ball: an offset on the dive path, peaking at the hit
                let so = strikeStep(sim, dt: dt, side: side, forced: (1, pitchAt(t + max(volley.sEta, 0))), pose: { [self] tt in
                    let t2 = min(T, t + tt), u2 = t2 / T
                    let f2 = (erff((t2 - tp) / wd) + erff(tp / wd)) / (erff((T - tp) / wd) + erff(tp / wd))
                    var x2 = volley.from + (volley.to - volley.from) * min(1, max(0, f2)); x2.x = ownSide(x2.x); x2.y = ownZ(x2.y)
                    return (x2, 0.20 * 4 * u2 * (1 - u2), volley.yaw0 + wrapAngle(volley.diveYaw - volley.yaw0) * ease(u2 / 0.5), 1.03)
                })
                xz += so.dxz; xz = clearOfMate(xz, from: volley.from); xz.x = ownSide(xz.x); xz.y = ownZ(xz.y)
                h += so.dlift
            }
            let sq0 = 1 - 0.16 * amp
            let sy: Float = t < tpP ? sq0 + (1.03 - sq0) * ease(t / 0.07) : 1.03 - 0.13 * ease((t - tpP) / max(T - tpP, 0.05))          // (reaching long until the contact, squashing on the slide after it)
            volleyDiveRate(pitch, dt)
            place(sim, xz: xz, yaw: yawNow, pitch: pitch, squash: sy, lift: h, strength: k * 1.1)
            footRamp = Self.volleyFlipGrip
            if t >= T { volley.phase = .slide; volley.t = 0; volley.from = xz; volley.to = clearOfMate(xz + volley.diveD * 0.28, from: xz); volley.yaw0 = yawNow; volley.pSlide0 = pitch; jellyKick = max(jellyKick, 2.4); AudioHub.shared.play(.squish, jelly: steerID, x: px, volume: 0.7) }
        case .slide:
            let T: Float = 0.26
            let u = min(1, t / T)
            var xz = volley.from + (volley.to - volley.from) * (1 - (1 - u) * (1 - u))
            xz.x = ownSide(xz.x); xz.y = ownZ(xz.y)
            let wob = 1 + 0.03 * expf(-t / 0.15) * cosf(2 * .pi * 6 * t)
            let pitch = (1.12 - (1.12 - volley.pSlide0) * expf(-t / 0.07)) * wob
            volleyDiveRate(pitch, dt)
            // (not a board: a squash wave runs along the slide, the pitch eases off and he rolls onto one shoulder)
            let roll = (volley.diveD.y >= 0 ? 1 : -1) * 0.22 * amp * sinf(.pi * min(1, t / T))
            let wave = 0.045 * amp * sinf(2 * .pi * 3.2 * t) * expf(-t / 0.35)
            place(sim, xz: xz, yaw: volley.yaw0, pitch: pitch - 0.10 * ease(u), squash: 0.90 - 0.03 * expf(-t / 0.12) * cosf(2 * .pi * 6 * t) + wave, lift: 0, strength: k * 0.9, roll: roll)
            footRamp = Self.volleyFlipGrip
            if t >= T {
                volley.phase = .peel; volley.t = 0; volley.from = xz; volley.pSlide0 = pitch
                if !volley.hit { face(.dazed, hold: 1.0) }          // an honest stretch that just missed
            }
        case .peel:
            let T: Float = 0.38
            let u = min(1, t / T)
            let e = ease(u)
            // getting up: a push (the belly off the sand, the squash held), a pop with a stretch and a hop, then a little shake
            let pu = ease(u / 0.4), qu = ease((u - 0.4) / 0.6)
            let pitch = u < 0.4 ? volley.pSlide0 + (0.5 - volley.pSlide0) * pu : 0.5 * (1 - qu)
            let sy: Float = u < 0.4 ? 0.90 - 0.02 * pu : 0.88 + 0.12 * qu + 0.08 * sinf(.pi * min(1, (u - 0.4) / 0.5))
            let yawNow = volley.yaw0 + wrapAngle(restY - volley.yaw0) * e
            let hop = 0.12 * sinf(.pi * min(1, max(0, (u - 0.35) / 0.65)))
            volleyDiveRate(pitch, dt)
            if u >= 0.4, volley.shakeT < 0 { volley.shakeT = 0 }
            if volley.shakeT >= 0 { volley.shakeT += dt }
            let shake = volley.shakeT < 0 ? 0 : 0.08 * amp * expf(-volley.shakeT / 0.22) * sinf(2 * .pi * 4.5 * volley.shakeT)
            place(sim, xz: volley.from, yaw: yawNow, pitch: pitch, squash: sy, lift: hop, strength: k * 1.1, roll: shake)
            footRamp = Self.volleyFlipGrip + (1 - Self.volleyFlipGrip) * e * 0.5
            if t >= T { volley.phase = .land; volley.t = 0; volley.to = volley.from; volley.yaw0 = yawNow; jellyKick = max(jellyKick, 2.2); volleyDigEnd() }
        case .cheer:
            let kind = volley.cheerKind
            let apex: Float = kind == 0 ? 0.36 : 0.28
            let cr: Float = 0.14, T = VolleyTuning.airTime(apex: apex) * (amplitude < 0.7 ? 1.2 : 1)
            let toMate: Float = volley.mate.map { atan2f($0.x - px, $0.y - pz) } ?? volley.yaw0
            let turn = wrapAngle(toMate - volley.yaw0)
            let spin = turn + (side > 0 ? 1 : -1) * 2 * Float.pi          // (the spinner turns once round and ends facing his partner)
            var sy: Float = 1, h: Float = 0, yawNow = volley.yaw0, kk = k, rollNow: Float = 0, pitchC: Float = 0
            if t < cr {
                let u = ease(t / cr)
                sy = volley.sq0 + (0.80 - volley.sq0) * u
                kk = volley.k0 + (k - volley.k0) * min(1, t / 0.06)
            } else if t < cr + T {
                let u = (t - cr) / T
                h = apex * 4 * u * (1 - u) * amp
                sy = 0.80 + (1.12 - 0.80) * ease((t - cr) / 0.09)
                if u > 0.5 { sy = 1.12 + (1.0 - 1.12) * ease((u - 0.5) / 0.5) }
                yawNow = kind == 0 ? volley.yaw0 + turn * ease(u * 1.2) * 0.5 : volley.yaw0 + spin * ease(u)
                pitchC = kind == 0 ? -0.10 * sinf(.pi * u) : 0
                tuckNow = 0.05 * amp * sinf(.pi * u)
            } else {
                let tl = t - cr - T
                if tl < 0.02 { jellyKick = max(jellyKick, 1.8); if volley.shakeT < 0 { volley.shakeT = 0; AudioHub.shared.play(.footstep, jelly: steerID, x: px, volume: 0.7) } }
                let sq = (kind == 0 ? 0.28 : 0.22) * amp
                sy = 1 - sq * expf(-tl / 0.09) * cosf(2 * .pi * 5 * tl)
                let tu = ease(tl / 0.45)
                yawNow = kind == 0 ? volley.yaw0 + turn * (0.5 + 0.5 * tu) : volley.yaw0 + spin
                rollNow = 0.05 * amp * sinf(2 * .pi * 2.5 * tl) * ease(tl / 0.2)          // a happy sway
                kk = k * (1 - ease((tl - 0.35) / 0.25))
                footRamp = 0.5
                if tl >= 0.62 { volley.shakeT = -1; volleyFinishMove(sim) }
            }
            place(sim, xz: volley.from, yaw: yawNow, pitch: pitchC, squash: sy * (1 - volley.recoil * 0.5), lift: h, strength: kk, roll: rollNow)
        case .ground:
            break
        }
        volley.tuck += (tuckNow - volley.tuck) * min(1, dt * 20)
        tuckFeet(sim, tuck: volley.tuck, ramp: footRamp)
        // arms: small balance flaps only (the stub length never changes; only the direction turns)
        let tg = armTarget()
        let kk = 1 - expf(-dt / max(tg.tau, 1e-3))
        volley.arm.el += (tg.el - volley.arm.el) * kk; volley.arm.sa += (tg.sa - volley.arm.sa) * kk; volley.arm.out += (tg.out - volley.arm.out) * kk
        volley.armA += max(-dt / 0.10, min(dt / 0.10, tg.w - volley.armA))
        armWalkWant = 1
        armDirW = smooth01(volley.armA)
        armDirEl = [volley.arm.el, volley.arm.el]; armDirSa = [volley.arm.sa, volley.arm.sa]; armDirOut = volley.arm.out
        // 2026-10-31 (one piece): the built-in pads followed the squashed / tipped volley body up to 0.23 u away (a stretched lump 27%) whenever the tuck was ~0: the pieces are out for every airborne or
        // tipped phase (jump, spike, block, dive, slide, peel, cheer), forced (the flip's foot rules) while he is tipped over
        let tipped = volley.phase == .dive || volley.phase == .slide || volley.phase == .peel
        driveBeansRigid(sim, skinner, dt, tuck: volley.tuck, force: tipped && Self.onePieceVolley, hold: volley.phase != .ground && Self.onePieceVolley)
        // 2026-11-07 (arms stay on): 3968f667 dropped the arms' drive from this tick. The capsules are drawn in WORLD space from the body pose of THIS tick, so with no driveArms every
        // airborne phase left them where they were at take-off while the body jumped / dived away under them (the same bug the race hop had, fixed 2026-11-06). Driven every tick, after the beans.
        driveArms(sim, skinner, dt)
    }

    static let volleyFlipGrip: Float = 0.15

    // MARK: BODY TO BALL (motion-r2). One helper for every kind: from the moment the sim's contact plan exists, the drawn body is steered so the striking part (crown / forehead / belly) is on the
    // ball's surface at the plan's eta: an offset on the attractor target in x, y and z, eased in over the last 0.22 s, held to the hit, eased out after. The sim's decision never reads it.
    static let strikeEtaBias: Float = 0, strikeLead: Float = 0.15
    // (air-r2) the swing through the ball: the striking part is carried along its own outward normal, pulled back before the contact and pushed on through it, fastest AT the contact, and (jump hits)
    // the head's pitch swings through the contact too. `-VolleyAirOld 1` = the game before (one binary, off / on on the same seeds). Every number is a launch switch (simulator / Debug only).
    static func knob(_ k: String, _ d: Float) -> Float { VolleyDev.object(forKey: k) == nil ? d : Float(VolleyDev.double(forKey: k)) }
    static let airOld = VolleyDev.bool(forKey: "VolleyAirOld")
    static let swingA = knob("VolleySwingA", 0.12), swingH = knob("VolleySwingH", 0.14)
    static let swingBlockA = knob("VolleySwingBlockA", 0.12), swingDiveA = knob("VolleySwingDiveA", 0)
    static let pitchC = knob("VolleyPitchC", 0.30), pitchCServe = knob("VolleyPitchCServe", 0)
    static let serveFore = knob("VolleyServeFore", 1), servePitch = knob("VolleyServePitch", -0.40)
    static let etaBias = knob("VolleyEtaBias", 0.0)
    static let jumpFore = knob("VolleyJumpFore", 1), jumpForePitch = knob("VolleyJumpForePitch", -0.42)
    /// 0 at the contact, -1 before and +1 after, with its steepest slope AT the contact (a swing, not an ease to rest).
    private func swingG(_ x: Float) -> Float { let c = max(-1, min(1, x)); return 1.5 * c - 0.5 * c * c * c }

    private func jumpArc(_ eta: Float, t0: Float, T: Float, amp: Float) -> (SIMD2<Float>, Float) {
        let uu = min(1, max(0, (t0 + eta) / T))
        var xz0 = volley.from + (volley.to - volley.from) * ease(uu); xz0.x = ownSide(xz0.x); xz0.y = ownZ(xz0.y)
        return (xz0, volley.apex * amp * 4 * uu * (1 - uu))
    }

    /// The rest-mesh points of the three striking parts and the outward normal of each (body frame, +z the face): 0 crown, 1 forehead, 2 belly.
    private func strikeParts(_ sim: SoftBody) -> [(p: SIMD3<Float>, n: SIMD3<Float>)] {
        if let p = volley.parts { return p }
        var top = -Float.infinity
        var os: [SIMD3<Float>] = []
        for i in 0..<sim.n { let o = sim.restPosition(i) - sim.restCentroid; os.append(o); top = max(top, o.y) }
        func mean(_ f: (SIMD3<Float>) -> Bool, front: Bool) -> SIMD3<Float> {
            let sel = os.filter(f)
            guard !sel.isEmpty else { return .zero }
            var s = sel
            if front { let mz = sel.map { $0.z }.max() ?? 0; s = sel.filter { $0.z > mz - 0.04 } }
            return s.reduce(SIMD3<Float>.zero, +) / Float(s.count)
        }
        let crown = mean({ $0.y > top - 0.03 }, front: false)
        let fore = mean({ $0.y > 0.35 * top && $0.y < 0.75 * top }, front: true)
        let belly = mean({ $0.y > -0.3 * top && $0.y < 0.1 * top }, front: true)
        let r: [(p: SIMD3<Float>, n: SIMD3<Float>)] = [(crown, SIMD3(0, 1, 0)), (fore, simd_normalize(SIMD3<Float>(0, 0.5, 0.85))), (belly, simd_normalize(SIMD3<Float>(0, 0.05, 1)))]
        volley.parts = r
        return r
    }

    /// Where a striking part of the body is for a given pose (the anchor grounded the way `place` grounds it).
    private func partWorld(_ sim: SoftBody, _ part: Int, xz: SIMD2<Float>, yaw y: Float, pitch p: Float, sy: Float, lift l: Float) -> SIMD3<Float> {
        let c = strikeParts(sim)[part].p
        let q = yawQ(y, pitch: p), sxz = 1 / sy.squareRoot()
        let aRest = sim.restCentroid.y * sy + sim.floorY
        let wl = ease(abs(p) / 0.06)
        let ay = wl <= 0 ? aRest : aRest + (sim.groundedAnchorY(rotation: q, squash: sy) - aRest) * wl
        return SIMD3(xz.x, ay + l, xz.y) + simd_float3x3(q) * SIMD3(c.x * sxz, c.y * sy, c.z * sxz)
    }

    /// One tick of the strike for a plan-bearing move that is not a spike. `pose(eta)` = where the root will be, its lift, heading and squash `eta` seconds from now (without the strike offset).
    /// `forced` fixes the part and the pitch at the hit (the dive). Returns the pitch to hold (a bell around the contact), the offset of the body, a stretch, and a heading to turn to (or nil).
    private func strikeStep(_ sim: SoftBody, dt: Float, side: Float, forced: (part: Int, pitch: Float)? = nil, pose: (Float) -> (xz: SIMD2<Float>, lift: Float, yaw: Float, sy: Float)) -> (pitch: Float, dxz: SIMD2<Float>, dlift: Float, dsy: Float, yaw: Float?) {
        if let pl = volley.plan {
            let want = forced != nil ? 0.35 * pl.eta : max(0, pl.eta - Self.strikeEtaBias - (Self.airOld ? 0 : Self.etaBias))          // (a dive that is already travelling touches in half the sim's eta: measured)
            if !volley.sOn { volley.sOn = true; volley.sEta = want; volley.sOff = .zero; volley.strikePart = -1 }
            else if volley.sEta > 0 {
                volley.sEta -= dt
                volley.sEta += max(-0.6 * dt, min(0.6 * dt, (want - volley.sEta) * 0.3))
                volley.sEta = max(volley.sEta, 0)
            }
        } else if volley.sOn { volley.sEta -= dt }
        guard volley.sOn else { volley.sW = 0; return (0, .zero, 0, 0, nil) }
        let th = -volley.sEta
        let xin = min(1, max(0, (th + 0.22) / 0.22))
        let wOut = th > 0.05 ? 1 - ease((th - 0.05) / 0.25) : 1
        let w = xin * xin * wOut          // (rising like a square: the body is at its fastest as it reaches the ball)
        let wz = ease((th + 0.32) / 0.32) * wOut          // (depth is corrected earlier: the sim counts a ball up to 0.78 off in depth as a hit)
        let wP = ease((th + 0.25) / 0.25) * (th > 0.08 ? 1 - ease((th - 0.08) / 0.30) : 1)
        volley.sW = w
        var yawTo: Float?
        if let pl = volley.plan, th < 0.02 {
            let pe = pose(max(volley.sEta, 0))
            if volley.strikePart < 0 || volley.sEta > 0.12 {
                if let f = forced { volley.strikePart = f.part; volley.strikePitch = f.pitch; volley.strikeToss = false }
                else {
                    let cy = partWorld(sim, 0, xz: pe.xz, yaw: pe.yaw, pitch: -0.10, sy: pe.sy, lift: pe.lift).y
                    let rel = cy - pl.point.y
                    let toss = !volley.block && hypot(pl.ballVel.x, pl.ballVel.z) < 0.5 && pl.point.y > 1.2
                    volley.strikeToss = toss
                    if toss, volley.serving, !Self.airOld, Self.serveFore > 0 { volley.strikePart = 1; volley.strikePitch = Self.servePitch }          // (the serve: the forehead comes UP through the tossed ball, the head tipped back under it)
                    else if toss { volley.strikePart = rel < 0.4 ? 0 : 1; volley.strikePitch = 0.32 }
                    else if volley.block { volley.strikePart = rel < 0.32 ? 0 : 1; volley.strikePitch = 0.10 }
                    else if !Self.airOld, Self.jumpFore > 0 { volley.strikePart = rel < 0.75 ? 1 : 2; volley.strikePitch = volley.strikePart == 2 ? -0.34 : (rel < 0.32 ? Self.jumpForePitch : -0.26) }          // (a jumping hit: the forehead, the head tipped back under a ball that is over it)
                    else { volley.strikePart = rel < 0.32 ? 0 : (rel < 0.75 ? 1 : 2); volley.strikePitch = [-0.10, -0.26, -0.34][volley.strikePart] }
                }
            }
            let part = volley.strikePart
            let ph = forced?.pitch ?? volley.strikePitch
            let q = yawQ(pe.yaw, pitch: ph)
            let pw = partWorld(sim, part, xz: pe.xz, yaw: pe.yaw, pitch: ph, sy: pe.sy, lift: pe.lift)
            let n = q.act(strikeParts(sim)[part].n)
            volley.strikeN = n
            let target = pl.point - n * (VolleyTuning.ballR * 0.97)
            var d = (target - pw) * (1 + Self.strikeLead)
            d.x = max(-0.5, min(0.5, d.x)); d.y = max(-0.2, min(0.45, d.y)); d.z = max(-0.5, min(0.5, d.z))
            volley.sOff += (d - volley.sOff) * min(1, dt * 18)
        }
        if forced == nil {
            if volley.strikeToss { yawTo = side * Float.pi / 2 }
            else if volley.strikePart == 0, !volley.block, let m = volley.mate { yawTo = atan2f(m.x - px, m.y - pz) }
        }
        var ph = forced == nil ? volley.strikePitch * wP : 0
        let sq = 0.05 * wP * (volley.strikePart == 0 ? 1 : 0.5)
        var dxz = SIMD2<Float>(volley.sOff.x * w, volley.sOff.z * wz), dl = volley.sOff.y * w
        if !Self.airOld, volley.strikePart >= 0 {
            // the swing: along the part's normal, -A before the contact, +A after, steepest at the contact; faded in from 0.30 s before and out from 0.14 s after
            let amp: Float = amplitude < 0.7 ? 0.6 : 1
            let A = (forced != nil ? Self.swingDiveA : volley.block ? Self.swingBlockA : Self.swingA) * amp
            let env = ease((th + 0.30) / 0.08) * (th > 0.14 ? 1 - ease((th - 0.14) / 0.25) : 1)
            let g = swingG(th / Self.swingH) * A * env
            let n = volley.strikeN
            dxz += SIMD2(n.x, n.z) * g; dl += n.y * g
            if forced == nil, !volley.block {          // the head's pitch swings through the contact as well (the serve: a longer cock back and a snap forward)
                let C = (volley.strikeToss ? Self.pitchCServe : Self.pitchC) * amp
                ph += C * swingG(th / (Self.swingH + 0.03)) * env
                volley.sDirect = true
            }
        }
        return (ph, dxz, dl, sq, yawTo)
    }

    /// Measured over 96 simulator spikes (2026-12-18): the sim's contact came a median 0.05 s before the plan's nominal-body prediction (the leaning head's reach zone is nearer the ball than the upright body's).
    static let spikeEtaBias: Float = 0.03

    // MARK: SPIKE POSE (2026-12-18). A thin layer: it reads only `volley.plan` (where / when the ball meets this body) and the spike clock; the sim's rules never see it.
    //   rise -> wind-up (a small lean BACK, a little stretch, the arms thrown up and back, the head turned to the ball) -> the SNAP forward through upright, timed so the middle of the snap
    //   (peak pitch rate) is the predicted contact -> follow-through in a forward lean with the squash of the hit -> righted before the landing. During the snap the crown is carried onto the ball
    //   by a small bounded offset (x toward the net, lift, z) so the head, not empty air, takes it. Swap this block (and `crownWorld`) to change the move; nothing else depends on it.

    /// The pose of one tick of a spike: the pitch (set directly, no filter), the squash it adds, and the offset of the body from its jump arc.
    private func spikePose(_ sim: SoftBody, dt: Float, t: Float, T: Float, u: Float, sy: Float, arc: (Float) -> (SIMD2<Float>, Float), facingNet: Float) -> (pitch: Float, dsy: Float, dxz: SIMD2<Float>, dlift: Float) {
        let s = volley.spikeT
        let big: Float = amplitude < 0.7 ? 0.7 : 1          // (Reduce Motion: the same move, smaller)
        let cock: Float = -0.25 * big, follow: Float = 0.70 * big
        let hit = volley.hitAt >= 0
        // seconds until the contact (negative after it); with no plan (never predicted) a swing at 0.25 s
        // (the head is carried up toward the ball, so the contact comes that much sooner than the plan's nominal body says: the schedule counts down to the earlier instant)
        // the countdown to the contact: its own clock, eased toward each new plan (the plan is re-predicted every step and may jump; the pose must not), and the head being carried up
        // toward the ball brings the contact sooner than the plan's nominal body says
        let vy = max(0.8, -(volley.plan?.ballVel.y ?? 0))
        let want = max(0, (volley.plan?.eta ?? max(0.25 - s, 0)) - (VolleySim.zoneOld ? 0.05 : Self.spikeEtaBias) - min(VolleySim.zoneOld ? 0.12 : 0.5 * (volley.plan?.eta ?? 0), max(0, volley.dOff.y) / vy))
        if volley.etaS < 0 { volley.etaS = want } else {
            volley.etaS -= dt
            volley.etaS += max(-0.6 * dt, min(0.6 * dt, (want - volley.etaS) * 0.3))
            volley.etaS = max(volley.etaS, 0)
        }
        let eta: Float = hit ? -(s - volley.hitAt) : volley.etaS
        if volley.snapW == 0 { volley.snapW = min(0.20, max(0.07, max(eta, 0) / 0.66)) }
        let W = volley.snapW
        let us = min(1, max(0, (-eta + 0.66 * W) / W))          // 0...1 through the snap; the contact is at 0.66 (inside the fastest third)
        let pre = cock * ease(s / 0.10)
        if us <= 0 { volley.pitchAtSnap = pre }
        volley.snapped = us > 0.02
        var pitch = volley.pitchAtSnap + (follow - volley.pitchAtSnap) * ease(us)
        let uC = hit ? u : u + max(eta, 0) / T
        let outStart = max(0.72, min(uC + 0.10, 0.92))
        pitch *= 1 - ease((u - outStart) / (0.99 - outStart))          // righted again before the landing
        // the crown goes where the ball will be
        if !hit, let pl = volley.plan {
            let (xzc, hc) = arc(min(1, (t + max(eta, 0)) / T))
            let pc = volley.pitchAtSnap + (follow - volley.pitchAtSnap) * ease(0.66)
            // the forehead takes the ball (its outward direction is where the ball's centre is from it); the old rule's body keeps the crown
            let fh = VolleySim.zoneOld ? nil : foreheadWorld(sim, xz: xzc, yaw: facingNet, pitch: pc, sy: sy, lift: hc)
            let crown = fh?.pos ?? crownWorld(sim, xz: xzc, yaw: facingNet, pitch: pc, sy: sy, lift: hc)
            let want = fh != nil ? SIMD3(pl.point.x, pl.point.y, pl.point.z) - fh!.n * (VolleyTuning.ballR * 0.97) : SIMD3(pl.point.x, pl.point.y - VolleyTuning.ballR * 0.97, pl.point.z)
            var d = want - crown
            d.x = max(-0.5, min(0.5, d.x)); d.y = max(-0.15, min(0.45, d.y)); d.z = max(-0.35, min(0.35, d.z))
            volley.dOff += (d - volley.dOff) * min(1, dt * 18)
        }
        let theta = -eta
        let wIn = ease((theta + 0.20) / 0.20)
        let wOut = theta > 0.06 ? 1 - ease((theta - 0.06) / 0.25) : 1
        let w = wIn * wOut * big
        let stretch = 0.06 * ease(s / 0.10) * (1 - ease(us))
        let squashAfter = 0.07 * ease(us) * (1 - ease((u - outStart) / (0.99 - outStart)))
        return (pitch, stretch - (hit || us > 0.66 ? squashAfter : 0), SIMD2(volley.dOff.x * w, volley.dOff.z * w), volley.dOff.y * w)
    }

    /// World position and outward direction of the striking part (the forehead: the front of the head, where a forward snap moves it straight at the ball) for the pose now.
    private func foreheadWorld(_ sim: SoftBody, xz: SIMD2<Float>, yaw y: Float, pitch p: Float, sy: Float, lift l: Float) -> (pos: SIMD3<Float>, n: SIMD3<Float>) {
        if volley.foreheadL == nil {
            var mn = SIMD3<Float>(repeating: .infinity), mx = SIMD3<Float>(repeating: -.infinity)
            for i in 0..<sim.n { let o = sim.restPosition(i) - sim.restCentroid; mn = simd_min(mn, o); mx = simd_max(mx, o) }
            var sum = SIMD3<Float>.zero, k: Float = 0
            for i in 0..<sim.n {
                let o = sim.restPosition(i) - sim.restCentroid
                let n = SIMD3(o.x / max(mx.x, 0.1), o.y / max(mx.y, 0.1), o.z / max(mx.z, 0.1))
                if abs(n.x) < 0.3, n.y > 0.5, n.y < 0.72, n.z > 0.55 { sum += o; k += 1 }
            }
            volley.foreheadL = k > 0 ? sum / k : (volley.crownL ?? .zero) + SIMD3(0, -0.12, 0.22)
        }
        let c = volley.foreheadL ?? .zero
        let q = yawQ(y, pitch: p), sxz = 1 / sy.squareRoot()
        let ay = abs(p) > 0.02 ? sim.groundedAnchorY(rotation: q, squash: sy) : sim.restCentroid.y * sy + sim.floorY
        let m = simd_float3x3(q)
        return (SIMD3(xz.x, ay + l, xz.y) + m * SIMD3(c.x * sxz, c.y * sy, c.z * sxz), simd_normalize(m * volley.foreheadN))
    }

    /// The top of the head in the world for a given pose (anchor from the jump arc, grounded the way `place` grounds it): the rest mesh's highest point carried through the attractor's transform.
    private func crownWorld(_ sim: SoftBody, xz: SIMD2<Float>, yaw y: Float, pitch p: Float, sy: Float, lift l: Float) -> SIMD3<Float> {
        if volley.crownL == nil {
            var top = -Float.infinity
            for i in 0..<sim.n { top = max(top, (sim.restPosition(i) - sim.restCentroid).y) }
            var sum = SIMD3<Float>.zero, k: Float = 0
            for i in 0..<sim.n { let o = sim.restPosition(i) - sim.restCentroid; if o.y > top - 0.03 { sum += o; k += 1 } }
            volley.crownL = sum / max(k, 1)
        }
        let c = volley.crownL ?? .zero
        let q = yawQ(y, pitch: p), sxz = 1 / sy.squareRoot()
        let ay = abs(p) > 0.02 ? sim.groundedAnchorY(rotation: q, squash: sy) : sim.restCentroid.y * sy + sim.floorY
        return SIMD3(xz.x, ay + l, xz.y) + simd_float3x3(q) * SIMD3(c.x * sxz, c.y * sy, c.z * sxz)
    }

    /// The move is over: the soft body goes back to the walking pose (the next hop / cheer may start at once).
    private func volleyFinishMove(_ sim: SoftBody) {
        sim.targets = []
        sim.attractor.strength = 0
        #if targetEnvironment(simulator)
        if Self.spikeLogOn, volley.phase != .cheer { print(String(format: "MOVEEND class %@ hit %d", volley.dvPeak > 0 && volley.diveD != .zero && volley.lastPhase == .land && volley.shakeT >= 0 ? "dive" : (volley.block ? "block" : (volley.spikeT >= 0 ? "spike" : "jump")), volley.hit ? 1 : 0)) }
        if Self.spikeLogOn, volley.spikeT >= 0 {
            if volley.spikeHit { print("HITLOG-SPIKEEND \(volley.logLine) peakRate \(String(format: "%.2f", volley.pitchPeak)) hitRate/peak \(String(format: "%.2f", volley.hitRate / max(volley.pitchPeak, 1e-4)))") }
            else { print("HITLOG-SPIKEMISS trig->end no hit, peakRate \(String(format: "%.2f", volley.pitchPeak))") }
        }
        #endif
        volley.pitchNow = 0; volley.tuck = 0; volley.spikeT = -1; volley.block = false; volley.faceYaw = nil
        volley.pitchPeak = 0; volley.pitchRate = 0; volley.spikeHit = false
        volley.sOn = false; volley.sEta = 0; volley.sOff = .zero; volley.sW = 0; volley.strikePart = -1; volley.cvPeak = 0; volley.cvLast = .zero; volley.strikeToss = false; volley.sDirect = false
        volley.etaS = -1; volley.snapW = 0; volley.pitchAtSnap = 0; volley.hitAt = -1; volley.snapped = false; volley.dOff = .zero
        armDirW = 0; armDirOut = 0; volley.armA = 0
        currentPose(sim)
        // the heading hands over smoothly: what he is drawn at carries on (a twist that unwinds), the root yaw the sim sees goes to the ball / rest heading as before
        let drawn = yaw, rest = volleyHeading
        if abs(wrapAngle(drawn - rest)) <= 0.7 { yaw = rest } else { yaw = drawn }
        volley.vis = drawn; volley.visInit = true; volley.turning = false
        volley.standBlend = 0; volley.shakeT = -1; volley.lastPhase = .ground; volley.digHit = false
        volley.phase = .ground; volley.t = 0
        if volley.cheerLeft > 0, volley.cheerWait <= 0 { volleyCheerStart(sim); return }
        volley.finished = true
    }
}


#if targetEnvironment(simulator)
extension BlobBrain {
    nonisolated(unsafe) static let spikeLogOn = VolleyDev.bool(forKey: "VolleyHitLog")
    /// Appends a line to the file named by `-VolleyAidLog <path>` (the simulator's stdout is not captured by `simctl launch`), else nothing.
    static func aidFile(_ line: String) {
        guard let path = VolleyDev.string(forKey: "VolleyAidLog") else { return }
        if !FileManager.default.fileExists(atPath: path) { FileManager.default.createFile(atPath: path, contents: nil) }
        if let h = FileHandle(forWritingAtPath: path) { h.seekToEndOfFile(); h.write(Data(line.utf8)); try? h.close() }
    }

    /// Measuring aid: the body's own frame at a spike hit. Where the ball (pre-snap position `pre`, post-snap `post`) is on the body: the gap to the nearest particle and which part of
    /// the body that particle is (crown / forehead / belly / back / side / other), judged in the attractor's frame.
    func spikeLogHit(sim: SoftBody, pre: SIMD3<Float>, post: SIMD3<Float>, extra: String) {
        guard Self.spikeLogOn else { return }
        let R = VolleyTuning.ballR
        func nearest(_ b: SIMD3<Float>) -> (Int, Float) {
            var bi = 0, bd = Float.infinity
            for p in 0..<sim.n { let d = simd_length(SIMD3(sim.x[3 * p], sim.x[3 * p + 1], sim.x[3 * p + 2]) - b); if d < bd { bd = d; bi = p } }
            return (bi, bd - R)
        }
        let (ip, gapPre) = nearest(pre), (_, gapPost) = nearest(post)
        let c = sim.centroid()
        let q = sim.attractor.rotation
        let pw = SIMD3(sim.x[3 * ip], sim.x[3 * ip + 1], sim.x[3 * ip + 2])
        let l = q.inverse.act(pw - c)
        var mn = SIMD3<Float>(repeating: .infinity), mx = SIMD3<Float>(repeating: -.infinity)
        for p in 0..<sim.n { let o = sim.restPosition(p) - sim.restCentroid; mn = simd_min(mn, o); mx = simd_max(mx, o) }
        let n = SIMD3(l.x / max(mx.x, 0.1), l.y / max(mx.y, 0.1), l.z / max(mx.z, 0.1))
        let part: String
        if abs(n.x) > 0.75 { part = "side" }
        else if n.y > 0.8 { part = "crown" }
        else if n.y > 0.35 && n.z > 0.3 { part = "forehead" }
        else if n.z > 0.3 { part = "belly" }
        else if n.z < -0.3 { part = "back" }
        else if n.y > 0.35 { part = "crown" }
        else { part = "side" }
        let net = volley.side
        let f = SIMD2(sinf(yaw), cosf(yaw))
        let faces = f.x * net
        let toBall = simd_normalize(pre - c)
        let closeNear = simd_dot(SIMD3(sim.v[3 * ip], sim.v[3 * ip + 1], sim.v[3 * ip + 2]), simd_normalize(pre - pw))          // (the striking particle's own speed toward the ball, m/s)
        let line = String(format: "pitch %.2f rate %.2f part %@ local(%.2f,%.2f,%.2f) gapPre %.3f gapPost %.3f jump %.3f facesNet %.2f dz %.3f vTow %.2f vPeak %.2f close %.2f sth %.3f vy %.2f %@", volley.pitchNow, volley.pitchRate, part, n.x, n.y, n.z, gapPre, gapPost, simd_length(post - pre), faces, abs(pre.z - c.z), simd_dot(volley.cvV, toBall), volley.cvPeak, closeNear, -volley.sEta, sim.v[3 * ip + 1], extra)
        if !volley.spikeHit { volley.logLine = line; volley.hitRate = abs(volley.pitchRate) }
        volley.spikeHit = volley.spikeT >= 0
        print("HITLOG \(line)")
        BlobBrain.aidFile("HITLOG \(line)\n")
    }
}
#endif
