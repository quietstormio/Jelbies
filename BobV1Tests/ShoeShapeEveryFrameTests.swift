//
//  ShoeShapeEveryFrameTests.swift  (pre-install pass on the merged tree, TEST ONLY)
//  ShoeFootGuardTests.testNoFrameFallsBackToTheBallooneFoot counts frames whose shell was not built on the boot-shaped foot; it does not show the shape is right (the stored offset could be stale).
//  Here, on EVERY frame (and on a repeated draw with no tick in between) of the "held in the air (.touched)" and "idle sleep" runs and the room minute, for each foot whose shell is boot-adjusted
//  (brain.shoeBootApplied after footBeans), the shell of glitterShoes and sneakerMint is measured as ShoeFootBootTests.testShoesKeepTheirPlantedProportionsInTheAir does
//  (ShoeFootBootTests.rim on ShoeLookDumpTests.measure: depth below the rim, height of the upper) and compared with the planted stand's values, within that test's tolerance.
//  Every measured foot-frame is also written as a CSV row (run, rig, frame, rep, foot, look, activity, morph, clearance, tilt, tuck, depth, upper, planted, flags) to /tmp/m15-rows-<boot|drawn>.csv.
//  With SHOEFOOT=drawn (env TEST_RUNNER_SHOEFOOT=drawn) nothing is boot-adjusted, so the foot-frames are selected by morph > 0.001 instead and the assertions are not made (the numbers are the comparison).
//

import XCTest
import simd
import UIKit
@testable import BobV1

@MainActor
final class ShoeShapeEveryFrameTests: XCTestCase {
    static let looks: [WearLook] = [.glitterShoes, .sneakerMint]

    struct Planted { var depth: [[Float]] = [], upper: [[Float]] = [] }          // [look][side]
    static func planted() -> Planted {
        _ = OnePieceInvariantTests.configured
        let n = MotionRig(game: true, settle: 0.5)
        ShoeFootBootTests.keep.append(n)
        n.renderSamples = false; n.brain.shoesWorn = true; n.skinner.legBlendShoes = true
        n.run(0.3); n.render()
        var p = Planted()
        guard let w = n.dyn.withUnsafeBufferPointer({ GameCare.footBeans(brain: n.brain, sim: n.sim, skinner: n.skinner, drawn: $0.baseAddress) }) else { return p }
        for l in looks {
            let m = (0..<2).map { ShoeFootBootTests.rim(ShoeLookDumpTests.measure(l, w: w[$0], side: $0, floorY: n.sim.floorY).local) }
            p.depth.append(m.map(\.depth)); p.upper.append(m.map(\.upper))
        }
        return p
    }

    struct Stat {
        var footFrames = 0, measurements = 0, outOfTol = 0, upperOut = 0
        var worstDepth: Float = 0, worstDepthAt = "", worstUpper: Float = 0, worstUpperAt = ""
        var firstBad: String?
        var last = [(Float, Float)](repeating: (0, 0), count: 4)
        var repDiff: Float = 0
        var rows: [String] = []
    }
    nonisolated(unsafe) static var allRows: [String] = []

    /// What the body is doing, as FootLog's MoveKey names it, plus the idle kind.
    static func activity(_ b: BlobBrain) -> String {
        "script:\(b.scriptKindName)|idle:\(b.idleState.kind?.rawValue ?? "-")|act:\(b.activity)|gait:\(b.gait.phase)|sleeping:\(b.isSleeping)"
    }

    static func measureFrame(_ r: MotionRig, dyn: [Float], run: String, rig: Int = 0, frame: Int, repeats: Int = 2, planted p: Planted, into st: inout Stat) {
        guard r.brain.shoesWorn, r.skinner.beansActive else { return }
        let drawnMode = !BlobBrain.shoeFootBoot
        for rep in 0..<repeats {
            let morph = r.brain.beanMorphLast
            guard let w = dyn.withUnsafeBufferPointer({ GameCare.footBeans(brain: r.brain, sim: r.sim, skinner: r.skinner, drawn: $0.baseAddress) }) else { continue }
            for s in 0..<2 {
                let take = drawnMode ? morph[s] > 0.001 : r.brain.shoeBootApplied[s]
                guard take else { continue }
                // the drawn bean of this foot: clearance above the floor and the leg's tilt from straight down
                var lowest: Float = 1e9, sole = SIMD3<Float>.zero, hip = SIMD3<Float>.zero
                if r.skinner.beanFirst.count == 2 {
                    let f = r.skinner.beanFirst[s]
                    for i in 0..<FootBean.vertexCount { let o = 6 * (f + i); let y = dyn[o + 1]; lowest = min(lowest, y); if i == 0 { sole = SIMD3(dyn[o], dyn[o + 1], dyn[o + 2]) }; if i == FootBean.vertexCount - 1 { hip = SIMD3(dyn[o], dyn[o + 1], dyn[o + 2]) } }
                }
                let d = sole - hip, l = max(simd_length(d), 1e-6)
                let tilt = acosf(max(-1, min(1, -d.y / l))) * 180 / .pi
                let clear = (lowest - r.sim.floorY) * 100
                let tuckScale = GameCare.shoeTucks.object(forKey: r.brain)?.scale[s] ?? 1
                let tuck = r.brain.gait.isSpinMove ? "spin(scale \(tuckScale))" : (tuckScale < 0.999 ? "scale \(tuckScale)" : "no")
                st.footFrames += 1
                for (li, l) in looks.enumerated() {
                    let full = ShoeLookDumpTests.measure(l, w: w[s], side: s, floorY: r.sim.floorY)
                    let m = ShoeFootBootTests.rim(full.local)
                    let dd = abs(m.depth - p.depth[li][s]), du = abs(m.upper - p.upper[li][s])
                    st.measurements += 1
                    let at = "\(run) \(l.rawValue) frame \(frame) rep \(rep) foot \(s): depth \(m.depth) vs planted \(p.depth[li][s]), upper \(m.upper) vs planted \(p.upper[li][s])"
                    if dd > st.worstDepth { st.worstDepth = dd; st.worstDepthAt = at }
                    if du > st.worstUpper { st.worstUpper = du; st.worstUpperAt = at }
                    if rep == 0 { st.last[s * 2 + li] = (m.depth, m.upper) } else { st.repDiff = max(st.repDiff, abs(m.depth - st.last[s * 2 + li].0), abs(m.upper - st.last[s * 2 + li].1)) }
                    let dOut = dd > ShoeFootBootTests.bound(l, upper: false), uOut = du > ShoeFootBootTests.bound(l, upper: true)
                    if dOut || uOut { st.outOfTol += 1; if st.firstBad == nil { st.firstBad = at } }
                    if uOut { st.upperOut += 1 }
                    if rep == 0 {
                        st.rows.append("\(run),\(rig),\(frame),\(rep),\(s),\(l.rawValue),\(Self.activity(r.brain)),\(morph[s]),\(clear),\(tilt),\(tuck),\(m.depth),\(m.upper),\(p.depth[li][s]),\(p.upper[li][s]),\(dOut || uOut ? 1 : 0),\(uOut ? 1 : 0)")
                    }
                }
            }
        }
    }
    static func report(_ name: String, _ st: Stat) {
        print("SHOEEVERY \(name): foot-frames measured \(st.footFrames) (look measurements \(st.measurements)), beyond tolerance (depth or upper) \(st.outOfTol), beyond by UPPER alone \(st.upperOut); worst depth change \(st.worstDepth) cm at [\(st.worstDepthAt)]; worst upper change \(st.worstUpper) cm at [\(st.worstUpperAt)]; first bad [\(st.firstBad ?? "none")]; repeat-draw difference \(st.repDiff)")
    }

    func testShoeShapeIsRightOnEveryFrame() {
        _ = OnePieceInvariantTests.configured
        ToyTuning.settle = 0; defer { ToyTuning.settle = 5; DecorField.shared.clear() }
        GameCamera.configureRoom(count: 3, option: .A, wide: 2); _ = GameCamera.camera(aspect: 603.0 / 1311.0)
        defer { GameCamera.configureRoom(count: 1); _ = GameCamera.camera(aspect: 440.0 / 956.0) }
        let drawnMode = !BlobBrain.shoeFootBoot
        let pl = Self.planted()
        XCTAssertEqual(pl.depth.count, 2, "planted values exist")
        guard pl.depth.count == 2 else { return }
        print("SHOEEVERY mode \(drawnMode ? "drawn" : "boot"); planted: depth \(pl.depth) upper \(pl.upper)")
        var results: [(String, Stat)] = []

        // asleep
        let all = OnePieceInvariantTests.jobs() + ClothingProbeTests.extraJobs()
        if let job = all.first(where: { $0.name == "idle sleep" }) {
            var st = Stat()
            for fps in [60, 30] {
                var s = Stat()
                _ = ShoeFitMeasureTests.drive(job: job, char: 0, fps: fps) { r, steps, frame, t in Self.measureFrame(r, dyn: r.dyn, run: "asleep@\(fps)", frame: frame, planted: pl, into: &s) }
                Self.report("idle sleep @\(fps) fps", s)
                st.repDiff = max(st.repDiff, s.repDiff); st.footFrames += s.footFrames; st.measurements += s.measurements; st.outOfTol += s.outOfTol; st.upperOut += s.upperOut; st.rows += s.rows
                if s.worstDepth > st.worstDepth { st.worstDepth = s.worstDepth; st.worstDepthAt = s.worstDepthAt }
                if s.worstUpper > st.worstUpper { st.worstUpper = s.worstUpper; st.worstUpperAt = s.worstUpperAt }
                if st.firstBad == nil { st.firstBad = s.firstBad }
            }
            results.append(("asleep (idle sleep, 60+30 fps)", st))
        } else { XCTFail("no job idle sleep") }

        // held in the air by the player
        do {
            let sc = HoldWearTests.Scene(species: 0)
            var st = Stat()
            let sim = sc.r.rig.sim
            let hit = sim.centroid() + SIMD3(0, 0.1, 0.5)
            sim.beginGrab(hit: hit, radius: 0.4)
            var frame = 0
            for k in 0..<150 {
                let e = min(1, Float(k) / 70)
                sc.step(touched: true) {
                    sim.moveGrab(target: hit + SIMD3(0, 0.6 * e, 0), rot: HoldWearTests.rotZ(Float.pi / 2 * e))
                    sc.r.play.heldFrame(dt: 1.0 / 60, now: sc.r.clock, grabbing: true, liftHeight: 0.6 * e, sim: sim, brain: sc.r.rig.brain, skinner: sc.r.rig.skinner)
                }
                frame += 1; Self.measureFrame(sc.r.rig, dyn: sc.skin(), run: "held", frame: frame, planted: pl, into: &st)
            }
            sim.endGrab()
            for _ in 0..<200 {
                sc.step(touched: true) { sc.r.play.heldFrame(dt: 1.0 / 60, now: sc.r.clock, grabbing: false, liftHeight: 0, sim: sim, brain: sc.r.rig.brain, skinner: sc.r.rig.skinner) }
                frame += 1; Self.measureFrame(sc.r.rig, dyn: sc.skin(), run: "held", frame: frame, planted: pl, into: &st)
            }
            results.append(("held in the air (.touched)", st))
            Self.report("held in the air (.touched)", st)
        }

        // room minute, three Jelmiko in shoes
        do {
            let lab = SocialTests.Lab(n: 3, positions: SocialTests.starts, quiet: false, seed: 5)
            SocialTests.keep.append(lab)
            var st = Stat()
            for r in lab.rigs { r.brain.shoesWorn = true; r.skinner.legBlendShoes = true }
            for k in 0..<3600 {
                lab.tick(watching: false)
                for r in lab.rigs { r.skinner.jelly.tick(brain: r.brain, sim: r.sim, dt: r.sim.stepDt) }
                if k % 2 == 0 { for (ri, r) in lab.rigs.enumerated() { r.render(); Self.measureFrame(r, dyn: r.dyn, run: "room", rig: ri, frame: k, repeats: 1, planted: pl, into: &st) } }
            }
            results.append(("room minute, 3 Jelmiko", st))
            Self.report("room minute, 3 Jelmiko", st)
        }

        var wd: Float = 0, wu: Float = 0, wdAt = "", wuAt = ""
        var csv = ["run,rig,frame,rep,foot,look,activity,morph,clearance_cm,tilt_deg,tuck,depth,upper,planted_depth,planted_upper,red,red_upper"]
        for (n, st) in results {
            Self.report("RUN \(n)", st)
            csv += st.rows
            if st.worstDepth > wd { wd = st.worstDepth; wdAt = n + ": " + st.worstDepthAt }
            if st.worstUpper > wu { wu = st.worstUpper; wuAt = n + ": " + st.worstUpperAt }
        }
        try? csv.joined(separator: "\n").write(toFile: "/tmp/m15-rows-\(drawnMode ? "drawn" : "boot").csv", atomically: true, encoding: .utf8)
        print("SHOEEVERY WORST depth change \(wd) cm [\(wdAt)]; worst upper change \(wu) cm [\(wuAt)]; tolerance \(ShoeFootBootTests.tolerance) cm; CSV rows \(csv.count - 1)")
        for (n, st) in results {
            XCTAssertGreaterThan(st.footFrames, 100, "\(n): more than 100 foot-frames measured (else vacuous)")
            if drawnMode { continue }          // (drawn mode: numbers only)
            XCTAssertEqual(st.outOfTol, 0, "\(n): every boot-adjusted foot-frame within tolerance of the planted stand; first bad: \(st.firstBad ?? "none"); worst depth \(st.worstDepth) [\(st.worstDepthAt)]; worst upper \(st.worstUpper) [\(st.worstUpperAt)]")
        }
    }
}
