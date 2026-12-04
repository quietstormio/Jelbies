//
//  BlobBrain+SigMoves.swift
//  Wave 1 of the species signature moves (owner 2026-12-02, "add signature moves for each"), one IdleKind each, refused for every other species (`SigMoves.owner`, `sigAllowed`):
//    pearlyWings    Pearl     stands tall, both wings lift high like an open fan and flutter slowly, a sparkle burst rises (no hop: nothing like Taro's Flutter hop)
//    rainbowGlow    Opal      a rainbow band sweeps up through the body twice (FxSweep.h mode 1) with a happy bounce-turn on the spot
//    puddingJiggle  Moomoo    a big wobbly squash-stretch jiggle of the whole body, like a shaken pudding, a happy face
//    goldenGleam    Goldie    chest puffed, chin up, hands out, a bright gleam sweeps across the body (mode 2) and a sparkle "ting"
//    moonlitSway    Stargazer looks up, reaches up and sways slowly standing while little stars twinkle round the head
//    candySwirl     Sugar Cloud one slow soft turn on the spot, a pastel swirl painted round the body (mode 3) and a helix of tiny sparkles
//  Each: turn to the camera first (Roar's phase 0), then 2.4...3.2 s, feet planted the whole time (squash / pitch / twist / roll about the feet; Sugar Cloud steps its turn round like the
//  walk's turn), arms direction-only (ArmCap's lengths stay), no face contact. Sounds are the existing SFX (.sparkle, .squish). The body effect rides `sigFX.body` to the body shaders; the sparkles
//  are drawn by Needs/SigSparkleView.swift from `sigFX.style` / `sigFX.age`.
//

import Foundation
import simd

/// What a signature move shows beyond the body: `body` (FxSweep.h value: mode * 10 + progress, 0 = off), the sparkle `style` (SigSparkleView) and its `age` in seconds (negative = not up).
struct SigFXState: Equatable {
    var body: Float = 0
    var style = 0
    var age: Float = -1
    /// Sugar Cloud's turn: the heading turned so far (unwrapped, rad) and the heading last tick.
    var turned: Float = 0, lastYaw: Float = 0
    /// Matcha's Antenna shake: each antenna's extra lean (outward, forward) in rad (Skinner.antennaDrive).
    var antennaA = SIMD2<Float>.zero, antennaB = SIMD2<Float>.zero
    /// Fizzy's bounce bubbles run on the bounce's own clock: the wall-clock second the move began.
    var start: Double = 0
}

enum SigMoves {
    /// The species that can play each move (JellyRoster ids: Pearl 5, Opal 12, Moomoo 13, Goldie 10, Stargazer 18, Sugar Cloud 19).
    static let owner: [IdleKind: Int] = [.pearlyWings: JellyRoster.pearlID, .rainbowGlow: JellyRoster.opalID, .puddingJiggle: JellyRoster.mooID,
                                         .goldenGleam: JellyRoster.goldID, .moonlitSway: JellyRoster.midnightID, .candySwirl: JellyRoster.cottonCandyID,
                                         .antennaShake: 2, .alienHover: 2,
                                         .cosySnuggle: JellyRoster.cocoaID, .rosyBlush: JellyRoster.blushID, .sunsetGlow: JellyRoster.sunsetID, .tideSway: JellyRoster.oceanID,
                                         .lagoonGlow: JellyRoster.lagoonID, .ribbonSwirl: JellyRoster.marbleID, .mirrorShine: JellyRoster.silverID, .rubyGlow: JellyRoster.rubyID,
                                         .zestyBounce: JellyRoster.lemonLimeID, .cloverLuck: JellyRoster.emeraldID, .sapphireGlow: JellyRoster.sapphireID, .daydreamFloat: JellyRoster.amethystID,
                                         .pennyShine: JellyRoster.bronzeID, .berryBloom: JellyRoster.berryID,
                                         .blueFlash: 0]          // (2 = Matcha, the green Jelmiko: wave 1's seventh, the owner's extra ask)
    /// Seconds of the move after the turn to the camera.
    static func length(_ k: IdleKind) -> Float {
        switch k {
        case .pearlyWings: return 2.8
        case .rainbowGlow: return 2.8
        case .puddingJiggle: return 2.6
        case .goldenGleam: return 3.0
        case .moonlitSway: return 3.2
        case .antennaShake: return 2.7
        case .zestyBounce: return 2.6
        case .blueFlash: return 3.2
        case .alienHover: return 3.2
        case .cosySnuggle, .daydreamFloat, .lagoonGlow, .ribbonSwirl: return 3.2
        case .sapphireGlow: return 3.2
        default: return 2.9          // candySwirl, the rest of wave 2
        }
    }
    /// Capture / test tuning knobs (never set in the app).
    nonisolated(unsafe) static var tune: [String: Float] = [:]
    static func k(_ name: String, _ d: Float) -> Float { tune[name] ?? d }
    static func kinds(of species: Int) -> [IdleKind] { owner.filter { $0.value == species }.map(\.key) }
    /// Sparkle styles (SigSparkleView).
    static let stylePearl = 1, styleGleam = 2, styleStars = 3, styleSwirl = 4, styleHover = 19
    /// Matcha's Hover: how far up the body is (0...1) at `t` seconds: eases up 1.05...1.50 s, holds, eases down 2.45...2.95 s. The overlay reads the same curve for its floor light.
    static func hoverBase(_ t: Float) -> Float {
        let up = min(1, max(0, (t - 1.05) / 0.45)), dn = min(1, max(0, (t - 2.45) / 0.50))
        return up * up * (3 - 2 * up) * (1 - dn * dn * (3 - 2 * dn))
    }
    /// How high the body floats (the drawn body / feet rise, world units: 0.09, the run's own bound; the soft body's centroid follows to about 5 cm, the owner's 4-6 cm).
    static let hoverHeight: Float = 0.09
}

extension BlobBrain {
    /// The species-guard: only the move's own species may play it.
    func sigAllowed(_ k: IdleKind) -> Bool {
        guard let o = SigMoves.owner[k], species >= 0 else { return false }          // (a brain never told its species is nobody's: Blue is species 0, the roster's fallback)
        return JellyRoster.species(species) == o
    }

    func sigBegin(_ kind: IdleKind, _ sim: SoftBody) -> Bool {
        guard sigAllowed(kind) else { return false }
        if kind == .zestyBounce { return zestyBegin(sim) }
        idleBegin(kind)
        SigBubbleHub.started()
        script = .idle; activity = .playing
        idleState.steps = 0; idleState.hop = 0
        idleState.goalYaw = faceCameraYaw()
        idleState.phase = 0
        sigFX = SigFXState()
        return true
    }

    private func sigOnce(_ bit: Int, _ t: Float, at t0: Float) -> Bool {
        guard t >= t0, idleState.steps & (1 << bit) == 0 else { return false }
        idleState.steps |= 1 << bit
        return true
    }

    /// 0...1 progress of a band that runs from `a` to `b` seconds (0 outside it).
    private func sigBand(_ t: Float, _ a: Float, _ b: Float) -> Float { t > a && t < b ? (t - a) / (b - a) : 0 }

    func runSig(_ sim: SoftBody, _ skinner: Skinner, _ dt: Float) {
        guard let kind = idleState.kind else { return }
        let a = amplitude
        if idleState.phase == 0 {
            let turning = turnSteps(goal: idleState.goalYaw, tol: 0.1)
            gaitPose(sway: 0.04, bob: 0, rock: 0.2)
            if turning || feet.active { idleState.phaseT = 0; return }
            if kind == .alienHover, SigMoves.hoverGroupMembers.contains(ObjectIdentifier(self)) {          // (the unison Hover: wait here, facing the camera, until every Matcha is ready; at most 4 s)
                let me = ObjectIdentifier(self)
                SigMoves.hoverGroupReady.insert(me)
                if SigMoves.hoverGroupReady.count >= SigMoves.hoverGroupMembers.count, me == SigMoves.hoverGroupLeader || SigMoves.hoverGroupLeader == nil || !SigMoves.hoverGroupMembers.contains(SigMoves.hoverGroupLeader!) {
                    SigMoves.hoverGroupBeat -= dt          // (a beat of stillness, in a circle, before they rise: counted by the leader alone)
                    if SigMoves.hoverGroupBeat <= 0 { SigMoves.hoverGroupGo = true }
                }
                sigFX.turned += dt
                if !SigMoves.hoverGroupGo && sigFX.turned < 4 { idleState.phaseT = 0; return }
                SigMoves.hoverGroupMembers.remove(me)
                if SigMoves.hoverGroupMembers.isEmpty { SigMoves.hoverGroupGo = false; SigMoves.hoverGroupReady = [] }
                sigFX.turned = 0
            }
            idleState.phase = 1; idleState.phaseT = 0
            idleState.baseYaw = yaw; sigFX.lastYaw = yaw; sigFX.turned = 0
        }
        gaitPose(sway: 0.04, bob: 0, rock: 0.2)
        let t = idleState.phaseT, T = SigMoves.length(kind)
        runAir = 0
        let env = smooth01(t / 0.45) * (1 - smooth01((t - (T - 0.5)) / 0.45))
        sigFX.age = t
        switch kind {
        case .pearlyWings: runPearl(t, env, a)
        case .rainbowGlow: runOpal(t, env, a)
        case .puddingJiggle: runMoo(t, env, a)
        case .goldenGleam: runGoldie(t, env, a)
        case .moonlitSway: runStargazer(t, env, a)
        case .antennaShake: runAntennas(t, env, a)
        case .alienHover: runHover(t, env, a)
        case .candySwirl: runSugar(sim, t, env, a, T)
        default: runWave2(kind, t, env, a)
        }
        let turnDone = kind != .candySwirl || sigFX.turned > 2 * .pi - 0.35 || t > T + 2
        if t > T + 0.15 && !feet.active && turnDone {
            sig = SignatureDrive(); sigFX = SigFXState(); armDirW = 0; armDirOut = 0; mouthOpen = 0
            idleFinish(skinner)
        }
    }

    // MARK: Pearl: the wings fan open and flutter slowly, sparkles rise

    private func runPearl(_ t: Float, _ env: Float, _ a: Float) {
        sigFX.style = SigMoves.stylePearl
        sigFX.body = 40 + min(1, max(0, (t - 0.1) / (SigMoves.length(.pearlyWings) - 0.3)))          // (FxSweep.h mode 4: the pearl sheen drifting over the body)
        squash *= 1 + 0.04 * env * a                       // (stands tall)
        pitch -= 0.07 * env * a                            // (chin up)
        roll += 0.018 * env * sinf(2 * .pi * 0.7 * t) * a
        sig.active = true; sig.env = env
        // (the wings swing in the frontal plane, so they show from the front: both lifted high like an open fan, then a slow graceful flutter between 22 and 72 degrees, ~1.3 a second;
        //  FeatureSet clamps it to what the worn items allow, and adds its own 0.4 x flap of spread)
        sig.wingFlap = env * (47 + 25 * sinf(2 * .pi * 1.3 * t)) * a
        if sigOnce(0, t, at: 0) { face(.happy, hold: 3.0); blushBump(hold: 2.4, peak: 0.5) }
        if sigOnce(1, t, at: 0.5) { AudioHub.shared.play(.sparkle, jelly: steerID, x: px, volume: 0.7, rate: 1.1) }
        if sigOnce(2, t, at: 1.5) { AudioHub.shared.play(.sparkle, jelly: steerID, x: px, volume: 0.6, rate: 1.3); jellyKick = max(jellyKick, 0.8) }
    }

    // MARK: Opal: a rainbow band up through the body, a happy bounce-turn

    private func runOpal(_ t: Float, _ env: Float, _ a: Float) {
        let pass1 = sigBand(t, 0.35, 1.45), pass2 = sigBand(t, 1.4, 2.5)
        let p = max(pass1, pass2)
        sigFX.body = p > 0 ? 10 + p : 0
        let bounce = sinf(2 * .pi * 2.1 * t)
        squash *= 1 + 0.07 * env * bounce * a
        twist = 0.5 * env * sinf(2 * .pi * 0.85 * t) * a            // (the little turn: a swing to one side, then the other, the feet stay)
        roll += 0.05 * env * sinf(2 * .pi * 2.1 * t + 1.2) * a
        if sigOnce(0, t, at: 0) { face(.excited, hold: 3.0); blushBump(hold: 2.4, peak: 0.45) }
        if sigOnce(1, t, at: 0.35) { AudioHub.shared.play(.sparkle, jelly: steerID, x: px, volume: 0.7, rate: 0.95) }
        if sigOnce(2, t, at: 1.4) { AudioHub.shared.play(.sparkle, jelly: steerID, x: px, volume: 0.7, rate: 1.2) }
    }

    // MARK: Moomoo: a shaken pudding

    private func runMoo(_ t: Float, _ env: Float, _ a: Float) {
        let e = expf(-max(t - 0.3, 0) / SigMoves.k("mooDecay", 1.8)) * smooth01(t / 0.2)
        let w = 2 * Float.pi * SigMoves.k("mooHz", 2.0)
        squash *= 1 + SigMoves.k("mooAmp", 0.3) * e * sinf(w * t) * a                    // (a tall-flat-tall wobble: the pudding's squash-stretch)
        twist = 0.13 * e * sinf(2 * .pi * 2.6 * t) * a
        roll += SigMoves.k("mooRoll", 0.12) * e * sinf(w * t + 1.3) * a
        pitch += 0.03 * e * sinf(w * t + 0.4) * a
        for (i, tk) in [Float(0.15), 0.65, 1.2].enumerated() where sigOnce(1 + i, t, at: tk) { jellyKick = max(jellyKick, 2.6 - 0.4 * Float(i)) }
        if sigOnce(0, t, at: 0) { face(.joyArc, hold: 3.0); blushBump(hold: 2.4, peak: 0.55); AudioHub.shared.play(.squish, jelly: steerID, x: px, volume: 0.7) }
        if sigOnce(4, t, at: 1.0) { AudioHub.shared.play(.squish, jelly: steerID, x: px, volume: 0.5, rate: 1.2) }
    }

    // MARK: Goldie: proud pose, a gleam sweeps across, a sparkle ting

    private func runGoldie(_ t: Float, _ env: Float, _ a: Float) {
        sigFX.style = SigMoves.styleGleam
        let p = sigBand(t, 0.7, 1.9)
        sigFX.body = p > 0 ? 20 + p : 0
        squash *= 1 + 0.05 * env * a                       // (chest puffed)
        pitch -= 0.11 * env * a                            // (chin up)
        let pose = env
        armDirW = pose * 0.85; armDirOut = 0.1
        for s in 0..<2 { armDirEl[s] = 0.32; armDirSa[s] = s == 0 ? 0.95 : -0.95 }          // (hands out to the sides, proud)
        armWalkWant = (t > 0.1 && t < 3.2) ? 1 : 0
        roll += 0.012 * env * sinf(2 * .pi * 1.0 * t) * a
        if sigOnce(0, t, at: 0) { face(.happy, hold: 3.2); blushBump(hold: 2.4, peak: 0.4) }
        if sigOnce(1, t, at: 0.7) { AudioHub.shared.play(.sparkle, jelly: steerID, x: px, volume: 0.6, rate: 0.9) }
        if sigOnce(2, t, at: 1.9) { AudioHub.shared.play(.sparkle, jelly: steerID, x: px, volume: 0.9, rate: 1.5); jellyKick = max(jellyKick, 1.4) }          // (the "ting")
    }

    // MARK: Stargazer: looks up, reaches up, a slow dreamy sway, stars twinkle

    private func runStargazer(_ t: Float, _ env: Float, _ a: Float) {
        sigFX.style = SigMoves.styleStars
        pitch -= 0.13 * smooth01(t / 0.6) * (1 - smooth01((t - 2.8) / 0.4)) * a          // (looks up first)
        let sway = smooth01((t - 0.5) / 0.6) * (1 - smooth01((t - 2.8) / 0.4))
        roll += 0.16 * sway * sinf(2 * .pi * 0.62 * (t - 0.5)) * a
        twist = 0.05 * sway * sinf(2 * .pi * 0.62 * (t - 0.5) + .pi / 2) * a
        squash *= 1 + 0.015 * env * sinf(2 * .pi * 1.24 * t) * a
        armDirW = smooth01((t - 0.3) / 0.6) * (1 - smooth01((t - 2.8) / 0.4)) * 0.8; armDirOut = 0.06
        for s in 0..<2 { armDirEl[s] = 1.15 + 0.06 * sinf(2 * .pi * 0.62 * t + (s == 0 ? 0 : .pi)); armDirSa[s] = s == 0 ? 0.55 : -0.55 }          // (reaching up to the sky)
        armWalkWant = (t > 0.1 && t < 3.4) ? 1 : 0
        if sigOnce(0, t, at: 0) { face(.starry, hold: 3.4) }
        if sigOnce(1, t, at: 0.6) { AudioHub.shared.play(.sparkle, jelly: steerID, x: px, volume: 0.5, rate: 1.4) }
        if sigOnce(2, t, at: 1.7) { AudioHub.shared.play(.sparkle, jelly: steerID, x: px, volume: 0.4, rate: 1.6) }
    }

    // MARK: Matcha: both antennas shake, fast and springy

    /// A gentle tilt and wind-up (0 ... 0.5 s: both stalks lean out and a touch back), a smooth ~4.6 Hz wiggle that eases in and out (0.4 ... 1.6 s, the two only slightly out of step), then two soft
    /// overshoot bobs that settle (1.6 s ...). Smooth by construction: sine terms under smoothstep envelopes, nothing steps from tick to tick.
    private func runAntennas(_ t: Float, _ env: Float, _ a: Float) {
        func lean(_ k: Int) -> SIMD2<Float> {
            let ph = Float(k) * 0.45
            let wind = smooth01(t / 0.5) * (1 - smooth01((t - 1.6) / 0.9))
            let tilt = SIMD2<Float>(0.14 * wind, -0.08 * wind)
            let wig = smooth01((t - 0.4) / 0.35) * (1 - smooth01((t - 1.3) / 0.35))
            let settle = t > 1.5 ? smooth01((t - 1.5) / 0.1) * expf(-(t - 1.5) / 0.5) : 0
            let w1 = 2 * Float.pi * 4.6, w2 = 2 * Float.pi * 2.4
            var d = tilt
            d.x += wig * 0.26 * sinf(w1 * t + ph) + settle * 0.20 * sinf(w2 * (t - 1.5) + ph)
            d.y += wig * 0.14 * sinf(w1 * t + ph + 1.4) + settle * 0.11 * sinf(w2 * (t - 1.5) + ph + 1.4)
            return d * a
        }
        sigFX.antennaA = lean(0); sigFX.antennaB = lean(1)
        let shim = smooth01((t - 0.4) / 0.4) * (1 - smooth01((t - 1.6) / 0.5))
        roll += 0.014 * shim * sinf(2 * .pi * 2.3 * t) * a                              // (a tiny happy shimmy, slow enough not to shake the stalks' own springs)
        if sigOnce(0, t, at: 0) { face(.happy, hold: 2.8); blushBump(hold: 2.2, peak: 0.4) }
        if sigOnce(1, t, at: 0.45) { AudioHub.shared.play(.wobble, jelly: steerID, x: px, volume: 0.7, rate: 1.1) }
        if sigOnce(2, t, at: 1.55) { AudioHub.shared.play(.boop, jelly: steerID, x: px, volume: 0.5, rate: 1.3) }
    }

    // MARK: Matcha: Hover (the alien one)

    /// 0 ... 0.95 s the antenna tips light up pale green and blink twice (beep-boop, two soft chirps, a ring of radio waves off each tip each time); 1.05 ... 1.5 s a small crouch and the whole body
    /// floats up `hoverHeight` (the planted feet ride up with it, one piece: `runAir`, as the run's flight and the hiccup); a slow bob in the air with a pale-green light cone on the floor; 2.45 ... 2.95 s
    /// it settles back, a small squash on touch-down. Idle only: the walk never runs this.
    private func runHover(_ t: Float, _ env: Float, _ a: Float) {
        sigFX.style = SigMoves.styleHover
        sigFX.body = 190 + min(0.999, max(0, (t - 0.05) / 3.0))                       // (FxSweep.h mode 19: the tips' glow and a faint mint wash while floating)
        let base = SigMoves.hoverBase(t)
        let bob = smooth01((t - 1.4) / 0.3) * (1 - smooth01((t - 2.4) / 0.3)) * sinf(2 * .pi * 0.9 * (t - 1.4))
        let h = (SigMoves.hoverHeight * base + 0.008 * bob) * a
        lift += h; runAir = h
        let crouch = smooth01((t - 0.80) / 0.2) * (1 - smooth01((t - 1.05) / 0.15))          // (a tiny gather before lift-off)
        let rise = sinf(.pi * min(1, max(0, (t - 1.05) / 0.5)))                         // (stretches a touch on the way up)
        let land = t > 2.95 ? expf(-(t - 2.95) / 0.13) * smooth01((t - 2.95) / 0.03) : 0
        squash *= 1 - 0.05 * crouch * a + 0.03 * rise * a - 0.07 * land * a
        roll += 0.02 * base * sinf(2 * .pi * 0.45 * t) * a
        // the stalks flick out a little with each blink
        func beep(_ t0: Float) -> Float { let u = (t - t0) / 0.42; return u > 0 && u < 1 ? sinf(.pi * u) : 0 }
        let flick = max(beep(0.2), beep(0.62))
        let aa = SIMD2<Float>(0.10 * flick, -0.03 * flick) * a
        sigFX.antennaA = aa; sigFX.antennaB = aa
        let arms = smooth01((t - 1.0) / 0.4) * (1 - smooth01((t - 2.5) / 0.4))
        armDirW = arms * 0.55; armDirOut = 0.08
        for s in 0..<2 { armDirEl[s] = 0.30; armDirSa[s] = s == 0 ? 0.9 : -0.9 }          // (arms drift out to the sides as it floats)
        armWalkWant = (t > 0.1 && t < 3.2) ? 1 : 0
        if sigOnce(0, t, at: 0) { face(.excited, hold: 1.2); blushBump(hold: 2.0, peak: 0.3) }
        if sigOnce(3, t, at: 1.2) { face(.happy, hold: 2.0) }
        if sigOnce(1, t, at: 0.30) { AudioHub.shared.play(.sparkle, jelly: steerID, x: px, volume: 0.6, rate: 1.6) }          // (beep)
        if sigOnce(2, t, at: 0.72) { AudioHub.shared.play(.sparkle, jelly: steerID, x: px, volume: 0.6, rate: 1.2) }          // (boop)
        if sigOnce(4, t, at: 1.15) { AudioHub.shared.play(.sparkle, jelly: steerID, x: px, volume: 0.4, rate: 0.9) }
        if sigOnce(5, t, at: 2.95) { AudioHub.shared.play(.boop, jelly: steerID, x: px, volume: 0.4, rate: 0.9); jellyKick = max(jellyKick, 0.6) }
    }

    // MARK: Sugar Cloud: one slow soft turn, a pastel swirl and a helix of sparkles

    private func runSugar(_ sim: SoftBody, _ t: Float, _ env: Float, _ a: Float, _ T: Float) {
        sigFX.style = SigMoves.styleSwirl
        let u = smooth01((t - 0.2) / (T - 0.7))
        sigFX.body = 30 + min(1, max(0, (t - 0.1) / (T - 0.3)))
        sigFX.turned += wrapAngle(yaw - sigFX.lastYaw); sigFX.lastYaw = yaw
        let want = 2 * Float.pi * (t > T ? 1 : u)
        if t > 0.2, sigFX.turned < want - 0.2 { _ = turnSteps(goal: yaw + min(0.9, want - sigFX.turned), tol: 0.1) }          // (always the same way round, a little ahead of where he is)
        squash *= 1 + 0.025 * env * sinf(2 * .pi * 1.1 * t) * a
        armDirW = env * 0.55; armDirOut = 0.08
        for s in 0..<2 { armDirEl[s] = 0.5; armDirSa[s] = s == 0 ? 0.9 : -0.9 }
        armWalkWant = (t > 0.1 && t < T + 0.2) ? 1 : 0
        if sigOnce(0, t, at: 0) { face(.happy, hold: T); blushBump(hold: 2.4, peak: 0.5) }
        if sigOnce(1, t, at: 0.3) { AudioHub.shared.play(.sparkle, jelly: steerID, x: px, volume: 0.6, rate: 1.0) }
        if sigOnce(2, t, at: 1.5) { AudioHub.shared.play(.sparkle, jelly: steerID, x: px, volume: 0.5, rate: 1.25) }
    }
}
