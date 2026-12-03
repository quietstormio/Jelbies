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
}

enum SigMoves {
    /// The species that can play each move (JellyRoster ids: Pearl 5, Opal 12, Moomoo 13, Goldie 10, Stargazer 18, Sugar Cloud 19).
    static let owner: [IdleKind: Int] = [.pearlyWings: JellyRoster.pearlID, .rainbowGlow: JellyRoster.opalID, .puddingJiggle: JellyRoster.mooID,
                                         .goldenGleam: JellyRoster.goldID, .moonlitSway: JellyRoster.midnightID, .candySwirl: JellyRoster.cottonCandyID,
                                         .antennaShake: 2]          // (2 = Matcha, the green Jelmiko: wave 1's seventh, the owner's extra ask)
    /// Seconds of the move after the turn to the camera.
    static func length(_ k: IdleKind) -> Float {
        switch k {
        case .pearlyWings: return 2.8
        case .rainbowGlow: return 2.8
        case .puddingJiggle: return 2.6
        case .goldenGleam: return 3.0
        case .moonlitSway: return 3.2
        case .antennaShake: return 2.3
        default: return 3.0          // candySwirl
        }
    }
    /// Capture / test tuning knobs (never set in the app).
    nonisolated(unsafe) static var tune: [String: Float] = [:]
    static func k(_ name: String, _ d: Float) -> Float { tune[name] ?? d }
    static func kinds(of species: Int) -> [IdleKind] { owner.filter { $0.value == species }.map(\.key) }
    /// Sparkle styles (SigSparkleView).
    static let stylePearl = 1, styleGleam = 2, styleStars = 3, styleSwirl = 4
}

extension BlobBrain {
    /// The species-guard: only the move's own species may play it.
    func sigAllowed(_ k: IdleKind) -> Bool {
        guard let o = SigMoves.owner[k] else { return false }
        return JellyRoster.species(species) == o
    }

    func sigBegin(_ kind: IdleKind, _ sim: SoftBody) -> Bool {
        guard sigAllowed(kind) else { return false }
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
        default: runSugar(sim, t, env, a, T)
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

    /// A small tilt and wind-up (0 ... 0.4 s: both stalks lean out and back), a quick shiver (0.4 ... 1.3 s: ~8 Hz, the two out of step), then the tips wobble and settle with an overshoot (1.3 s ...).
    private func runAntennas(_ t: Float, _ env: Float, _ a: Float) {
        func lean(_ k: Int) -> SIMD2<Float> {
            let ph = Float(k) * 1.9
            let wind = smooth01(t / 0.4) * (1 - smooth01((t - 1.3) / 0.9))
            let tilt = SIMD2<Float>(0.30 * wind, -0.22 * wind)                          // (leaning out and a little back, winding up)
            let shiver = smooth01((t - 0.35) / 0.12) * (1 - smooth01((t - 1.3) / 0.12))
            let settle = t > 1.3 ? expf(-(t - 1.3) / 0.38) : 0                          // (the overshoot wobble: slower, decaying)
            let w1 = 2 * Float.pi * 8.5, w2 = 2 * Float.pi * 5.2
            var d = tilt
            d.x += shiver * 0.62 * sinf(w1 * t + ph) + settle * 0.5 * sinf(w2 * (t - 1.3) + ph)
            d.y += shiver * 0.34 * sinf(w1 * t + ph + 1.57) + settle * 0.28 * sinf(w2 * (t - 1.3) + ph + 1.57)
            return d * a
        }
        sigFX.antennaA = lean(0); sigFX.antennaB = lean(1)
        let shim = smooth01((t - 0.35) / 0.15) * (1 - smooth01((t - 1.5) / 0.5))
        roll += 0.03 * shim * sinf(2 * .pi * 6.0 * t) * a                              // (a tiny happy shimmy)
        squash *= 1 + 0.012 * shim * sinf(2 * .pi * 12 * t) * a
        if sigOnce(0, t, at: 0) { face(.happy, hold: 2.6); blushBump(hold: 2.2, peak: 0.45) }
        if sigOnce(1, t, at: 0.4) { AudioHub.shared.play(.wobble, jelly: steerID, x: px, volume: 0.9, rate: 1.25) }
        if sigOnce(2, t, at: 1.3) { AudioHub.shared.play(.boop, jelly: steerID, x: px, volume: 0.6, rate: 1.4); jellyKick = max(jellyKick, 0.8) }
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
