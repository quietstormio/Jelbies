//
//  BlobBrain+Roar.swift
//  The bears' signature move (IdleKind.roar, Teddy and Panda ONLY): a small crouch, a rear up with a little lean toward the camera, both stubby arms raised like little claws, a wide-open
//  "rawr" mouth over squeezed ^^ eyes, a quick small shake at the peak, then a settle. Cute, never scary: ~2.3 s, feet planted the whole time (no lift, no air: squash / pitch / twist about
//  the feet only), arms direction-only (ArmCap's lengths stay), no face contact. While it is up a thought bubble with a cute bear picture floats over his head (Needs/RoarBubbleView.swift,
//  driven by `roarBubbleAge`); the sound is SFX.emoteRoar (built from the chirp voices of Teddy and Panda).
//

import Foundation
import simd

enum RoarTuning {
    /// Species that can ever roar (JellyRoster.teddyID, pandaID). Everything else is refused by `idleStart(.roar)`, the scheduler and the Tricks tab.
    static let species: Set<Int> = [JellyRoster.teddyID, JellyRoster.pandaID, JellyRoster.tigerID]
    static func canRoar(species s: Int) -> Bool { species.contains(JellyRoster.species(s)) }
    /// Timeline (seconds after the turn to the camera): crouch, rear, peak (the roar), settle, done.
    static let crouch: Float = 0.38, rear: Float = 0.78, peakEnd: Float = 1.7, settleEnd: Float = 2.25
    /// The bubble: up from this time, gone at `bubbleEnd` (it pops in as he rears up and goes as the settle starts).
    static let bubbleStart: Float = 0.5, bubbleEnd: Float = 1.95
    static let mouth: Float = 0.85
}

extension BlobBrain {
    /// A bear: Teddy / Panda wear the ears feature (JellyRoster.feature), no other species does.
    var canRoar: Bool { feature == .ears || JellyRoster.species(species) == JellyRoster.tigerID }          // (Tiger has no feature: its species says so)

    /// Seconds into the roar bubble's life (negative = not up). Read by RoarBubbleView.
    var roarBubbleAge: Float {
        guard idleState.kind == .roar, idleState.phase == 1 else { return -1 }
        let a = idleState.phaseT - RoarTuning.bubbleStart
        return a < RoarTuning.bubbleEnd - RoarTuning.bubbleStart ? a : -1
    }

    /// From `idleStart`: false for everyone but a bear. The turn to the camera first (phase 0).
    func roarBegin(_ sim: SoftBody) -> Bool {
        guard canRoar else { return false }
        idleBegin(.roar)
        RoarBubbleHub.roarStarted()
        script = .idle; activity = .playing
        idleState.steps = 0; idleState.hop = 0
        idleState.goalYaw = faceCameraYaw()
        idleState.phase = 0
        return true
    }

    private func roarOnce(_ bit: Int, _ t: Float, at t0: Float) -> Bool {
        guard t >= t0, idleState.steps & (1 << bit) == 0 else { return false }
        idleState.steps |= 1 << bit
        return true
    }

    func runRoar(_ sim: SoftBody, _ skinner: Skinner, _ dt: Float) {
        let a = amplitude
        if idleState.phase == 0 {
            let turning = turnSteps(goal: idleState.goalYaw, tol: 0.1)
            gaitPose(sway: 0.04, bob: 0, rock: 0.2)
            if turning || feet.active { idleState.phaseT = 0; return }
            idleState.phase = 1; idleState.phaseT = 0
        }
        gaitPose(sway: 0.04, bob: 0, rock: 0.2)
        let t = idleState.phaseT
        armWalkWant = (t > RoarTuning.crouch * 0.6 && t < RoarTuning.settleEnd + 0.1) ? 1 : 0          // (the arm layer only draws the stubby arms while something asks for them; the direction below does the claws)
        runAir = 0
        sigClipTick(.roar, t)
        let T = RoarTuning.self
        // crouch (0 ... crouch), then the rear (crouch ... rear), the peak, the settle
        let down = smooth01(t / T.crouch) * (1 - smooth01((t - T.crouch) / 0.25))
        let up = smooth01((t - T.crouch) / (T.rear - T.crouch)) * (1 - smooth01((t - T.peakEnd) / (T.settleEnd - T.peakEnd)))
        let peak = smooth01((t - T.rear) / 0.15) * (1 - smooth01((t - T.peakEnd) / 0.3))
        squash *= 1 - 0.07 * down * a + 0.05 * up * a
        pitch += (0.05 * down - 0.05 * up + 0.14 * peak) * a          // (a little forward on the crouch, head up on the rear, the lean toward the camera at the roar)
        // the shake: a small decaying twist and roll at the peak
        if t > T.rear, t < T.peakEnd + 0.2 {
            let s = t - T.rear
            let e = expf(-s / 0.7)
            twist = 0.09 * e * sinf(2 * .pi * 9 * s) * a
            roll += 0.03 * e * sinf(2 * .pi * 6.5 * s + 1) * a
            squash *= 1 + 0.015 * e * sinf(2 * .pi * 12 * s) * a
        }
        // the claws: both arms up and out, a small paw-swipe wobble at the peak (direction only: the lengths stay capped)
        armDirW = up
        armDirOut = 0.03
        for s in 0..<2 {
            let sw = 0.12 * peak * sinf(2 * .pi * 5 * t + (s == 0 ? 0 : .pi))
            armDirEl[s] = 0.62 + sw
            armDirSa[s] = s == 0 ? 0.85 : -0.85
        }
        // the face: squeezed ^^ eyes and a wide open mouth only while he roars
        if roarOnce(0, t, at: 0) { face(.focused, hold: T.rear + 0.1) }
        if roarOnce(1, t, at: T.rear) {
            face(.joyArc, hold: T.peakEnd - T.rear + 0.25)
            if sigClip(.roar) == nil { AudioHub.shared.play(.emoteRoar, jelly: steerID, x: px, volume: 1) }          // (Teddy, Panda and Tiger play their own roar clip from `sigClipTick` below instead)
            jellyKick = max(jellyKick, 1.6)
            blushBump(hold: 2.0, peak: 0.5)
        }
        mouthOpen = T.mouth * peak * (0.92 + 0.08 * sinf(2 * .pi * 9 * t))
        if t > T.settleEnd + 0.2 && !feet.active {
            mouthOpen = 0; armDirW = 0; armDirOut = 0; skinner.setEyeOpenness(1)
            idleFinish(skinner)
        }
    }
}
