//
//  EarsAmpProbeTests.swift
//  ears-dance-r5: how much the whole BODY moves on each beat in every Music Ears move, measured on the sim (the body's centre, from `sim.bodyPose`), not from a step's spec:
//  the peak rise (u and % of the body's height H) and the root's displacement from one beat to the next. One dancer, the cycle's own timing. Also the existing Hop trick,
//  Jumping jacks and bounce hops and the Super spring's launch for reference. Prints PROBE lines.
//

import XCTest
import simd
@testable import BobV1

@MainActor
final class EarsAmpProbeTests: XCTestCase {
    private func feed(_ room: EarsReactorTests.Room, bpm: Float, anchor: Double, seconds: Double, each: (() -> Void)? = nil) {
        var left = seconds
        while left > 0 {
            let step = min(0.5, left)
            room.run(step, each: each)
            room.handle(.musicBeat(EarBeat(bpm: bpm, anchor: anchor, strength: 3)))
            left -= step
        }
    }

    func measure(_ m: EarsMove, bpm: Float) {
        let room = EarsReactorTests.Room(count: 1); Self.keep.append(room)
        let rig = room.rigs[0], b = rig.brain, H = MotionRig.H
        room.reactor.defaults = UserDefaults(suiteName: "probe-\(UUID().uuidString)")!
        room.reactor.pinnedSession = [0, 1]
        room.reactor.overrideDance = EarsChoreo(id: 90, name: m.title, moves: [m, m, m, m])
        room.reactor.rowWaitRange = 5...5
        let base = rig.sim.bodyPose(iterations: 6).centroid.y
        let anchor = room.now + 0.2, period = 60.0 / Double(bpm)
        room.handle(.musicStarted(EarBeat(bpm: bpm, anchor: anchor, strength: 3)))
        var rises: [Float] = [], shifts: [Float] = [], rollMax: Float = 0
        var winMax = -Float.infinity, winStart: SIMD2<Float>?, lastWin = -1
        var minGap = Float.infinity
        feed(room, bpm: bpm, anchor: anchor, seconds: 60) {
            guard room.reactor.cycle.stage == .routine, room.reactor.cycle.routines == 1 else { return }
            let w = Int(floor((room.now - anchor) / period))
            let pose = rig.sim.bodyPose(iterations: 3)
            let xz = GameCare.floorPos(b, rig.sim)
            if w != lastWin {
                if lastWin >= 0, winMax > -Float.infinity, let s0 = winStart { rises.append(winMax - base); shifts.append(simd_distance(xz, s0)) }
                lastWin = w; winMax = pose.centroid.y; winStart = xz
            }
            winMax = max(winMax, pose.centroid.y)
            rollMax = max(rollMax, abs(b.roll))
        }
        let steps = rises.count
        guard steps > 4 else { NSLog("PROBE|%@|bpm %.0f|no routine (%d windows)", m.title, bpm, steps); return }
        let r = Array(rises.dropFirst(2).dropLast(2)), sh = Array(shifts.dropFirst(2).dropLast(2))
        func pct(_ v: Float) -> Float { v / H * 100 }
        NSLog("PROBE|r5 %@|bpm %.0f|beats %d|rise mean %.1f%% max %.1f%% min %.1f%% of H|body shift per beat mean %.1f%% min %.1f%% max %.1f%% of H|roll max %.3f",
              m.title, bpm, steps, pct(r.reduce(0, +) / Float(r.count)), pct(r.max() ?? 0), pct(r.min() ?? 0), pct(sh.reduce(0, +) / Float(sh.count)), pct(sh.min() ?? 0), pct(sh.max() ?? 0), rollMax)
        _ = minGap
    }

    /// The reference hops: the hop machinery at the apexes of the existing tricks (hop 0.10, bounce 0.12, jacks 0.14, super spring 0.24, corkscrew 0.32), one hop a second.
    func measureHop(_ name: String, apex: Float) {
        let rig = MotionRig(game: true); Self.keep.append(rig)
        let b = rig.brain, H = MotionRig.H
        b.amplitude = 1
        rig.run(0.5)
        let base = rig.sim.bodyPose(iterations: 6).centroid.y
        var peak: Float = 0
        for _ in 0..<3 {
            b.earsHop(rig.sim, apex: apex, air: 0.26 * sqrtf(apex / 0.10))
            for _ in 0..<90 { rig.tick(); peak = max(peak, rig.sim.bodyPose(iterations: 3).centroid.y - base) }
        }
        NSLog("PROBE|ref %@|apex %.2f u|centre rise %.2f u = %.1f%% of H", name, apex, peak, peak / H * 100)
    }

    func testProbe() {
        for (n, a) in [("hop trick (0.10)", Float(0.10)), ("bounce idle (0.12)", 0.12), ("jumping jacks (0.14)", 0.14), ("super spring (0.24)", 0.24), ("r5 dance hop", EarsAir.apex), ("r5 ta-da hop", EarsAir.taDaApex)] { measureHop(n, apex: a) }
        for bpm: Float in [100, 150] { for m in EarsMove.allCases { measure(m, bpm: bpm) } }
    }
    nonisolated(unsafe) static var keep: [AnyObject] = []
}
