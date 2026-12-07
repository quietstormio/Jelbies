//
//  GameCare+ShoeTuck.swift  (shoes-fit-r1, fix a)
//  The spin-move shoe tuck (2026-10-28 "legs stay legs"): while a flip / faceplant / corkscrew owns the body the shoes shrink into the top of the leg so the soles are not shown
//  upside down. Before this file the shrink was a pure function of the leg angle in the frame being drawn: the leg swings 13 degrees per 1/60 s in a flip, so the shoe went from 98 % to 2 %
//  in three frames (0.05 s) at 60 fps and in one to two frames at 30 fps (a pop), stayed at 2 % for the whole faceplant lying (1.4 s) and for the whole corkscrew air phase, where no sole is upside down.
//
//  Now: a per-Jelmiko tuck amount that moves in SIM seconds (the same length at any frame rate) and is eased (smoothstep) in and out. It starts when the leg STARTS to swing away from the floor
//  (a flip or faceplant, where the body pitches: the downward cosine of the leg under `arm` and falling), not when it is already sideways. The shoe is a thin shell hugging the foot, so it is hidden inside the foot
//  after shrinking by only a fifth: the curve keeps that visible part slow (see `shoeTuckPower`), and lets go once the leg is coming back up past
//  `hide`. A leg that hangs at 70 degrees for a second (the faceplant lying) or is kicked back and held (the corkscrew, no pitch) keeps its shoes: no sole is upside down there.
//  Switch: env SHOETUCK=today|eased|none, or `-ShoeTuck today|eased|none` (DevArgs builds). today = the old per-frame formula, none = the shoes stay on through the spin.
//

import Foundation
import simd

enum ShoeTuckMode: String { case today, eased, none }

extension GameCare {
    nonisolated(unsafe) static var shoeTuckMode: ShoeTuckMode = {
        if let s = ProcessInfo.processInfo.environment["SHOETUCK"], let m = ShoeTuckMode(rawValue: s) { return m }
        if DevArgs.enabled, let s = UserDefaults.standard.string(forKey: "ShoeTuck"), let m = ShoeTuckMode(rawValue: s) { return m }
        return .eased
    }()

    /// Seconds the ramp takes (in and out), the swing trigger (cosine and its fall rate) and the cosine under which the wish to tuck always holds.
    nonisolated(unsafe) static var shoeTuckSeconds: Float = 0.14
    nonisolated(unsafe) static var shoeTuckArm: Float = 0.98          // (the swing is noticed under this leg-down cosine, 11 degrees)
    nonisolated(unsafe) static var shoeTuckRate: Float = 0.5          // (... while the cosine falls faster than this per second)
    nonisolated(unsafe) static var shoeTuckHide: Float = 0.25         // (always tucked under this cosine, 75 degrees)
    nonisolated(unsafe) static var shoeTuckHideMoving: Float = 0.5    // (... and under this one, 60 degrees, while the leg is still swinging faster than `shoeTuckMoving` cosine per second: a leg that is still turning shows its sole to the side)
    nonisolated(unsafe) static var shoeTuckMoving: Float = 1
    /// What the shoe shrinks about: 0 = the top of the leg (the old poof: the shoe slides up INTO the body and is hidden by it after a 10 % shrink, so only the first two or three frames of any ramp are
    /// seen), 1 = the foot's own centre (the shoe visibly gets smaller on the foot over the whole ramp).
    nonisolated(unsafe) static var shoeTuckPivot: Float = 1
    /// shoes-look-r1: the tuck shrinks the shell about the DRAWN foot's centre and hip (the legs it reads), not about the boot-shaped shell input's own: the audit's shoe-shell burial in the spin moves is then
    /// back to the `drawn` numbers (faceplant / flip rows within 1 mm; about the boot-shaped foot they were up to 5 mm worse). env SHOETUCKPIVOT=boot gives the other.
    nonisolated(unsafe) static var shoeTuckPivotDrawn = ProcessInfo.processInfo.environment["SHOETUCKPIVOT"] != "boot"
    /// The shoe is a thin shell on the foot: it is hidden inside the foot once it has shrunk by about a fifth, so only the first part of a ramp is ever SEEN. The curve is ease-in-out raised to
    /// this power, which keeps the shrink slow while it is visible (about 0.08 s at the default) and lets the last, invisible part run fast, so the sole is gone before it turns upside down.
    nonisolated(unsafe) static var shoeTuckPower: Float = 2.9
    static let ShoeTuckDefaults: (seconds: Float, arm: Float, rate: Float, hide: Float, pivot: Float, power: Float, hideMoving: Float) = (0.14, 0.98, 0.5, 0.25, 1, 2.9, 0.5)          // (tests / captures restore these between variants)
    static let shoeTuckFloor: Float = 0.02          // (the smallest the shoe gets: as before, never exactly zero)

    final class ShoeTuckState {
        nonisolated deinit {}          // (not an isolated deinit: it aborts on the iOS 26.2 runtime, see RoomSwitchTeardownTests)
        var time: Float = -1
        var amount: [Float] = [0, 0]
        var down: [Float] = [1, 1]
        var scale: [Float] = [1, 1]
        var valid = false
    }
    nonisolated(unsafe) static let shoeTucks = NSMapTable<BlobBrain, ShoeTuckState>.weakToStrongObjects()

    /// The shoe scale per foot, in `[floor, 1]`, for the legs `w` (the DRAWN bean vertices) at sim time `time` (SoftBody.time).
    static func shoeTuckScale(_ w: [[SIMD3<Float>]], brain b: BlobBrain, time: Float) -> [Float] {
        var out = [Float](repeating: 1, count: w.count)
        let st: ShoeTuckState
        if let s = shoeTucks.object(forKey: b) { st = s } else { st = ShoeTuckState(); shoeTucks.setObject(st, forKey: b) }
        let spin = b.gait.isSpinMove
        let dt = time - st.time
        // The SAME sim time again (a second call in a frame, or a still picture drawn through RestStand with this brain while the live body is mid-move): READ-ONLY. A leg that points down shows
        // its shoe whole (> 0.97 as the ramp's own guard, > 0.9 as before), any other leg the scale the live frame stored; `st` is never written, so the live ramp carries on undisturbed.
        if st.valid && abs(dt) <= 1e-6 {
            for s in 0..<min(w.count, 2) where w[s].count == FootBean.vertexCount {
                let d = w[s][0] - w[s][FootBean.vertexCount - 1], l = simd_length(d)
                guard l > 1e-4 else { continue }
                out[s] = -d.y / l > 0.9 ? 1 : st.scale[s]
            }
            return out
        }
        let fresh = !st.valid || dt < 0 || dt > 0.3          // (first call, a clock that went backwards, a second sim, a long gap: no history, the angle alone decides)
        for s in 0..<min(w.count, 2) where w[s].count == FootBean.vertexCount {
            let d = w[s][0] - w[s][FootBean.vertexCount - 1], l = simd_length(d)
            guard l > 1e-4 else { continue }
            let down = -d.y / l
            if down > 0.97 {          // (a leg that points straight down has nothing to tuck: no ramp left over from a swing)
                st.amount[s] = 0; st.down[s] = down; st.scale[s] = 1
                continue
            }
            if !fresh {
                let rate = (down - st.down[s]) / dt
                let swinging = abs(b.gait.flipPitch) > 0.02 && down < shoeTuckArm && rate < -shoeTuckRate
                let hide = abs(rate) > shoeTuckMoving ? shoeTuckHideMoving : shoeTuckHide
                let want = spin && (swinging || down < hide)
                let step = dt / max(shoeTuckSeconds, 1e-3)
                st.amount[s] = min(1, max(0, st.amount[s] + (want ? step : -step)))
                st.down[s] = down
            } else {
                st.amount[s] = spin && down < shoeTuckHide ? 1 : 0          // (nothing to ease from: as the old formula, by the angle alone)
                st.down[s] = down
            }
            let k = st.amount[s]
            st.scale[s] = 1 - (1 - shoeTuckFloor) * powf(k * k * (3 - 2 * k), shoeTuckPower)
            out[s] = st.scale[s]
        }
        st.time = time; st.valid = true
        return out
    }

    /// Entry point of both footBeans paths: the old formula, the eased tuck, or nothing, by `shoeTuckMode`. Only while a spin move owns the body.
    static func poofShoes(_ w: inout [[SIMD3<Float>]], brain b: BlobBrain, time: Float, reading: [[SIMD3<Float>]]? = nil) {          // (`reading`: the legs the tuck looks at when `w` is not them: the shell's boot-shaped input, GameCare+Shoes bootFoot)
        guard BlobBrain.forceLegsFix else { return }
        switch shoeTuckMode {
        case .none: return
        case .today: poofShoesToday(&w, brain: b, reading: reading)
        case .eased:
            let sc = shoeTuckScale(reading ?? w, brain: b, time: time)
            for s in 0..<min(w.count, 2) where w[s].count == FootBean.vertexCount && sc[s] < 0.9999 {
                let pv = shoeTuckPivotDrawn ? (reading ?? w)[s] : w[s]
                let hip = pv[FootBean.vertexCount - 1]
                let centre = pv.reduce(SIMD3<Float>.zero, +) / Float(pv.count)
                let pivot = hip + (centre - hip) * min(max(shoeTuckPivot, 0), 1)
                for i in w[s].indices { w[s][i] = pivot + (w[s][i] - pivot) * sc[s] }
            }
        }
    }
}
