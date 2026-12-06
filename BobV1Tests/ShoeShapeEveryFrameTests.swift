//
//  ShoeShapeEveryFrameTests.swift  (pre-install pass on the merged tree, TEST ONLY)
//  ShoeFootGuardTests.testNoFrameFallsBackToTheBallooneFoot counts frames whose shell was not built on the boot-shaped foot; it does not show the shape is right (the stored offset could be stale).
//  Here, on EVERY frame (and on a repeated draw with no tick in between) of the "held in the air (.touched)" and "idle sleep" runs and the room minute, for each foot whose shell is boot-adjusted
//  (brain.shoeBootApplied after footBeans), the shell of glitterShoes and sneakerMint is measured as ShoeFootBootTests.testShoesKeepTheirPlantedProportionsInTheAir does
//  (ShoeFootBootTests.rim on ShoeLookDumpTests.measure: depth below the rim, height of the upper) and compared with the planted stand's values, within that test's tolerance.
//

import XCTest
import simd
import UIKit
@testable import BobV1

@MainActor
final class ShoeShapeEveryFrameTests: XCTestCase {
    static let looks: [WearLook] = [.glitterShoes, .sneakerMint]

    struct Planted { var depth: [[Float]] = [], upper: [[Float]] = [], local: [[[SIMD3<Float>]]] = [] }          // [look][side]
    static func planted() -> Planted {
        _ = OnePieceInvariantTests.configured
        let n = MotionRig(game: true, settle: 0.5)
        ShoeFootBootTests.keep.append(n)
        n.renderSamples = false; n.brain.shoesWorn = true; n.skinner.legBlendShoes = true
        n.run(0.3); n.render()
        var p = Planted()
        guard let w = n.dyn.withUnsafeBufferPointer({ GameCare.footBeans(brain: n.brain, sim: n.sim, skinner: n.skinner, drawn: $0.baseAddress) }) else { return p }
        for l in looks {
            p.local.append((0..<2).map { ShoeLookDumpTests.measure(l, w: w[$0], side: $0, floorY: n.sim.floorY).local })
            let m = p.local.last!.map { ShoeFootBootTests.rim($0) }
            p.depth.append(m.map(\.depth)); p.upper.append(m.map(\.upper))
        }
        return p
    }

    struct Stat {
        var footFrames = 0, measurements = 0, outOfTol = 0
        var worstDepth: Float = 0, worstDepthAt = "", worstUpper: Float = 0, worstUpperAt = ""
        var firstBad: String?
        var worstLocal: [SIMD3<Float>] = [], worstPlanted: [SIMD3<Float>] = []
        // diagnosis: the same measurement on the RIGID boot foot (fillBeansRigid, tuck 0) of the same frame, i.e. the shape the offset is meant to give
        var last = [(Float, Float)](repeating: (0, 0), count: 4)
        var repDiff: Float = 0, series: [String] = []
        var rigidOut = 0, wOutRigidIn = 0, wInRigidOut = 0, rigidVsWDepth: Float = 0, rigidVsWUpper: Float = 0
    }
    static func measureFrame(_ r: MotionRig, dyn: [Float], frame: Int, repeats: Int = 2, planted p: Planted, into st: inout Stat) {
        guard r.brain.shoesWorn, r.skinner.beansActive else { return }
        for rep in 0..<repeats {
            guard let w = dyn.withUnsafeBufferPointer({ GameCare.footBeans(brain: r.brain, sim: r.sim, skinner: r.skinner, drawn: $0.baseAddress) }) else { continue }
            for s in 0..<2 where r.brain.shoeBootApplied[s] {
                st.footFrames += 1          // one per (frame, repeated draw, foot); each is measured for both looks
                for (li, l) in looks.enumerated() {
                    let full = ShoeLookDumpTests.measure(l, w: w[s], side: s, floorY: r.sim.floorY)
                    let m = ShoeFootBootTests.rim(full.local)
                    let dd = abs(m.depth - p.depth[li][s]), du = abs(m.upper - p.upper[li][s])
                    st.measurements += 1
                    let at = "\(l.rawValue) frame \(frame) rep \(rep) foot \(s): depth \(m.depth) vs planted \(p.depth[li][s]), upper \(m.upper) vs planted \(p.upper[li][s])"
                    if dd > st.worstDepth { st.worstDepth = dd; st.worstDepthAt = at; st.worstLocal = full.local; st.worstPlanted = p.local[li][s] }
                    if du > st.worstUpper { st.worstUpper = du; st.worstUpperAt = at }
                    if rep == 0 { st.last[s * 2 + li] = (m.depth, m.upper) } else { st.repDiff = max(st.repDiff, abs(m.depth - st.last[s * 2 + li].0), abs(m.upper - st.last[s * 2 + li].1)) }
                    if rep == 0, frame % 15 == 0, li == 0 { st.series.append("f\(frame) foot\(s) morph \(r.brain.beanMorphLast[s]) bootStep-stepCounter \(r.brain.shoeBootStep - r.brain.stepCounter) depth \(m.depth) upper \(m.upper)") }
                    let wOut = dd > ShoeFootBootTests.bound(l, upper: false) || du > ShoeFootBootTests.bound(l, upper: true)
                    if wOut {
                        st.outOfTol += 1
                        if st.firstBad == nil { st.firstBad = at }
                    }
                    var rg: [[SIMD3<Float>]] = [[SIMD3<Float>](repeating: .zero, count: FootBean.vertexCount), [SIMD3<Float>](repeating: .zero, count: FootBean.vertexCount)]
                    r.brain.fillBeansRigid(r.sim, into: &rg, tuck: 0, recordBoot: false)
                    let rm = ShoeFootBootTests.rim(ShoeLookDumpTests.measure(l, w: rg[s], side: s, floorY: r.sim.floorY).local)
                    let rOut = abs(rm.depth - p.depth[li][s]) > ShoeFootBootTests.bound(l, upper: false) || abs(rm.upper - p.upper[li][s]) > ShoeFootBootTests.bound(l, upper: true)
                    if rOut { st.rigidOut += 1 }
                    if wOut && !rOut { st.wOutRigidIn += 1 }
                    if !wOut && rOut { st.wInRigidOut += 1 }
                    st.rigidVsWDepth = max(st.rigidVsWDepth, abs(rm.depth - m.depth)); st.rigidVsWUpper = max(st.rigidVsWUpper, abs(rm.upper - m.upper))
                }
            }
        }
    }
    static func report(_ name: String, _ st: Stat) {
        print("SHOEEVERY \(name): foot-frames measured \(st.footFrames) (look measurements \(st.measurements)), beyond tolerance \(st.outOfTol); worst depth change \(st.worstDepth) cm at [\(st.worstDepthAt)]; worst upper change \(st.worstUpper) cm at [\(st.worstUpperAt)]; first bad [\(st.firstBad ?? "none")]")
        print("SHOEEVERY REPDIFF \(name): largest change between the first and the repeated draw of the same frame: \(st.repDiff) cm")
        for l in st.series.prefix(60) { print("SHOEEVERY SERIES \(name) \(l)") }
        print("SHOEEVERY DIAG \(name): rigid boot foot (no offset, no drawn) beyond tolerance \(st.rigidOut) look-measurements; shell beyond tolerance while rigid is within \(st.wOutRigidIn); shell within while rigid beyond \(st.wInRigidOut); largest shell-vs-rigid difference: depth \(st.rigidVsWDepth) cm, upper \(st.rigidVsWUpper) cm")
    }
    /// Side view (toe right, up up) of the worst-depth frame's shell (red) over the planted stand's (grey), 8 px per cm.
    static func plot(_ st: Stat, to path: String) {
        let W = 400, H = 500, k: CGFloat = 8; _ = W
        let img = UIGraphicsImageRenderer(size: CGSize(width: W, height: H), format: { let f = UIGraphicsImageRendererFormat(); f.scale = 1; return f }()).image { c in
            UIColor.white.setFill(); c.fill(CGRect(x: 0, y: 0, width: W, height: H))
            func dots(_ v: [SIMD3<Float>], _ col: UIColor) { col.setFill(); for p in v { c.fill(CGRect(x: 200 + CGFloat(p.x) * k, y: 420 - CGFloat(p.y) * k, width: 2, height: 2)) } }
            dots(st.worstPlanted, .gray); dots(st.worstLocal, .red)
        }
        try? img.pngData()?.write(to: URL(fileURLWithPath: path))
    }

    func testShoeShapeIsRightOnEveryFrame() {
        _ = OnePieceInvariantTests.configured
        ToyTuning.settle = 0; defer { ToyTuning.settle = 5; DecorField.shared.clear() }
        GameCamera.configureRoom(count: 3, option: .A, wide: 2); _ = GameCamera.camera(aspect: 603.0 / 1311.0)
        defer { GameCamera.configureRoom(count: 1); _ = GameCamera.camera(aspect: 440.0 / 956.0) }
        let pl = Self.planted()
        XCTAssertEqual(pl.depth.count, 2, "planted values exist")
        guard pl.depth.count == 2 else { return }
        print("SHOEEVERY planted: depth \(pl.depth) upper \(pl.upper)")
        var results: [(String, Stat)] = []

        // asleep
        let all = OnePieceInvariantTests.jobs() + ClothingProbeTests.extraJobs()
        if let job = all.first(where: { $0.name == "idle sleep" }) {
            var st = Stat()
            for fps in [60, 30] {
                var s = Stat()
                _ = ShoeFitMeasureTests.drive(job: job, char: 0, fps: fps) { r, steps, frame, t in Self.measureFrame(r, dyn: r.dyn, frame: frame, planted: pl, into: &s) }
                Self.report("idle sleep @\(fps) fps", s)
                st.repDiff = max(st.repDiff, s.repDiff); st.footFrames += s.footFrames; st.measurements += s.measurements; st.outOfTol += s.outOfTol
                if s.worstDepth > st.worstDepth { st.worstDepth = s.worstDepth; st.worstDepthAt = "@\(fps) " + s.worstDepthAt; st.worstLocal = s.worstLocal; st.worstPlanted = s.worstPlanted }
                if s.worstUpper > st.worstUpper { st.worstUpper = s.worstUpper; st.worstUpperAt = "@\(fps) " + s.worstUpperAt }
                if st.firstBad == nil, let b = s.firstBad { st.firstBad = "@\(fps) " + b }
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
                frame += 1; Self.measureFrame(sc.r.rig, dyn: sc.skin(), frame: frame, planted: pl, into: &st)
            }
            sim.endGrab()
            for _ in 0..<200 {
                sc.step(touched: true) { sc.r.play.heldFrame(dt: 1.0 / 60, now: sc.r.clock, grabbing: false, liftHeight: 0, sim: sim, brain: sc.r.rig.brain, skinner: sc.r.rig.skinner) }
                frame += 1; Self.measureFrame(sc.r.rig, dyn: sc.skin(), frame: frame, planted: pl, into: &st)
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
                if k % 2 == 0 { for r in lab.rigs { r.render(); Self.measureFrame(r, dyn: r.dyn, frame: k, repeats: 1, planted: pl, into: &st) } }
            }
            results.append(("room minute, 3 Jelmiko", st))
            Self.report("room minute, 3 Jelmiko", st)
        }

        if let w = results.first(where: { $0.0.hasPrefix("asleep") })?.1 { Self.plot(w, to: "/tmp/m15-worst-asleep.png") }
        var wd: Float = 0, wu: Float = 0, wdAt = "", wuAt = ""
        for (n, st) in results {
            Self.report("RUN \(n)", st)
            if st.worstDepth > wd { wd = st.worstDepth; wdAt = n + ": " + st.worstDepthAt }
            if st.worstUpper > wu { wu = st.worstUpper; wuAt = n + ": " + st.worstUpperAt }
        }
        print("SHOEEVERY WORST depth change \(wd) cm [\(wdAt)]; worst upper change \(wu) cm [\(wuAt)]; tolerance \(ShoeFootBootTests.tolerance) cm")
        for (n, st) in results {
            XCTAssertGreaterThan(st.footFrames, 100, "\(n): more than 100 boot-adjusted foot-frames measured (else vacuous)")
            XCTAssertEqual(st.outOfTol, 0, "\(n): every boot-adjusted foot-frame within tolerance of the planted stand; first bad: \(st.firstBad ?? "none"); worst depth \(st.worstDepth) [\(st.worstDepthAt)]; worst upper \(st.worstUpper) [\(st.worstUpperAt)]")
        }
    }
}
