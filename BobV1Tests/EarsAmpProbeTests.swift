//
//  EarsAmpProbeTests.swift
//  ears-dance-r4: the amplitude of every Music Ears step move, measured on the real brain / feet / sim (one dancer, 120 BPM, the cycle's own step timing):
//  foot stride, foot lift, body bob (squash), sway (roll), body travel, steps per beat, and how many of the steps the legs barely use. Prints PROBE lines.
//  Includes a copy of the ears-dance-r2 routines so the three builds (r2, r3, r4) are measured the same way.
//

import XCTest
import simd
@testable import BobV1

@MainActor
final class EarsAmpProbeTests: XCTestCase {
    typealias Fn = (_ n: Int, _ every: Int, _ st: Float, _ off: SIMD2<Float>, _ yaw: Float) -> (spec: DanceStepSpec, accent: Bool)

    /// ears-dance-r2's EarsRoutine.spec (8df381cd), verbatim in behaviour.
    static func r2(_ which: Int) -> Fn {
        return { n, every, st, off, yaw in
            let per = 8 / every
            var p = DanceStepSpec()
            p.side = n % 2
            let k = n % max(per, 1)
            var accent = false
            switch which {
            case 0:
                let sched = ScheduledDanceStep(plant: 0, side: p.side, bar: 0, j: k, n: per, st: st, prompt: false)
                return (ShowDancePlan.spec(.stepTouch, step: sched, off: off.x, yaw: yaw, lively: false, final: false), false)
            case 1:
                let dir: Float = (k * 4 / max(per, 1)) % 2 == 0 ? 1 : -1
                p.rootD = SIMD2(-off.x * 0.5, dir * 0.09); p.inPlace = false
                p.peak = 0.08; p.sway = 0.07; p.bob = 0.06; p.rock = 0.3
            default:
                accent = k % max(per / 2, 1) == 0
                p.rootD = SIMD2(-off.x * 0.5, 0)
                p.peak = accent ? 0.06 : 0.07; p.sway = 0.05; p.bob = 0.10; p.rock = 0.3
            }
            let e = wrapAngle(0 - yaw)
            p.dyaw = max(-0.5, min(0.5, e * 0.35))
            if abs(p.rootD.x) > 0.004 || abs(p.rootD.y) > 0.004 || abs(p.dyaw) > 0.004 { p.inPlace = false }
            p.peak *= max(0.6, min(1, st / 0.45))
            return (p, accent)
        }
    }

    func measure(_ name: String, every: Int, steps: Int = 16, _ f: Fn) {
        let rig = MotionRig(game: true); Self.keep.append(rig)
        let b = rig.brain
        b.amplitude = 1
        b.danceDrive = DanceStepDrive()
        b.startStepping(seconds: 1e9, sim: rig.sim)
        rig.run(0.6)
        let T = 0.5 * Double(every), st = Float(min(T / 1.08, 0.75))
        let mark = b.position, H = MotionRig.H
        var strides: [Float] = [], lifts: [Float] = [], travel: Float = 0
        var sqMin: Float = 1, sqMax: Float = 1, rollMax: Float = 0, pitchMax: Float = 0, twistMax: Float = 0
        var weak = 0, t0 = Double(rig.t)
        for n in 0..<steps {
            let (spec, accent) = f(n, every, st, b.position - mark, wrapAngle(b.yaw - b.faceCameraYaw()))
            var guardN = 0
            while !b.danceLaunch(spec, st: st, accent: accent), guardN < 200 { rig.tick(); guardN += 1 }
            let side = spec.side
            let before = b.feet.pos[side]
            let lift = min(spec.peak * (accent ? 1.6 : 1), 0.13)
            lifts.append(lift); if lift < 0.05 { weak += 1 }
            let until = t0 + Double(n + 1) * T
            while Double(rig.t) < until {
                rig.tick()
                sqMin = min(sqMin, b.squash); sqMax = max(sqMax, b.squash); rollMax = max(rollMax, abs(b.roll)); pitchMax = max(pitchMax, abs(b.pitch)); twistMax = max(twistMax, abs(b.twist))
                travel = max(travel, simd_distance(b.position, mark))
            }
            strides.append(simd_distance(b.feet.pos[side], before))
        }
        let ms = strides.reduce(0, +) / Float(strides.count), mx = strides.max() ?? 0
        NSLog("PROBE|%@|every=%d|steps/beat=%.1f|stride mean %.1f%% max %.1f%% of H|lift mean %.1f%% max %.1f%% of H|squash %.3f..%.3f|roll max %.3f rad|pitch %.3f|twist %.3f|body travel %.1f%% of H|weak-leg steps %d/%d",
              name, every, 1.0 / Double(every), ms / H * 100, mx / H * 100, (lifts.reduce(0, +) / Float(lifts.count)) / H * 100, (lifts.max() ?? 0) / H * 100, sqMin, sqMax, rollMax, pitchMax, twistMax, travel / H * 100, weak, steps)
    }

    func testProbe() {
        for every in [1, 2] {
            for (i, nm) in ["r2 side step", "r2 forward-back", "r2 bounce"].enumerated() { measure(nm, every: every, Self.r2(i)) }
            for m in EarsMove.allCases {
                measure("\(Self.gen) \(m.title)", every: every) { n, every, st, off, yaw in
                    var c = EarsStepCtx(); c.st = st; c.off = off; c.yaw = yaw; c.n = n; c.every = every
                    return EarsMove.spec(m, k: (n * every) % m.beats, ctx: c)
                }
            }
        }
    }
    static var gen: String { "r4" }
    nonisolated(unsafe) static var keep: [AnyObject] = []
}
