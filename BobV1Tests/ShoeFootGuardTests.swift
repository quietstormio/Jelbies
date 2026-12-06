//
//  ShoeFootGuardTests.swift  (shoes-look-r1, review pass)
//  1. A still picture drawn through RestStand with the LIVE brain must leave the live shoe alone (the boot-foot offset the rest fill wrote, the morph state, the shell).
//  2. A barefoot Jelmiko with a lifted live foot, a fitting look WITH shoes drawn through RestStand: the picture's shoe is planted-shaped.
//  3. Over EVERY frame of several runs: shoes worn, a foot morphed (beanMorphLast > 0.001 as the tick left it), and that foot's shell input NOT built on the boot-shaped foot = 0.
//

import XCTest
import simd
@testable import BobV1

@MainActor
final class ShoeFootGuardTests: XCTestCase {
    typealias SC = LegsDrawnAuditTests.Scenario

    static func shell(_ r: MotionRig, look: WearLook, dyn: [Float]) -> (verts: [[SIMD3<Float>]], beans: [[SIMD3<Float>]])? {
        guard let w = dyn.withUnsafeBufferPointer({ GameCare.footBeans(brain: r.brain, sim: r.sim, skinner: r.skinner, drawn: $0.baseAddress) }) else { return nil }
        var out: [[SIMD3<Float>]] = []
        for s in 0..<2 {
            let b = RoomMeshBuilder(); b.material = .plain
            ShoeModel.buildShell(look, bean: w[s], floorY: r.sim.floorY, body: SIMD3(0.35, 0.5, 0.9), time: 0.4, gpuPaint: true, side: s, into: b)
            out.append(b.mesh.vertices.map { SIMD3($0.pos.x, $0.pos.y, $0.pos.z) })
        }
        return (out, w)
    }
    static func bits(_ v: [[SIMD3<Float>]]) -> [UInt32] { v.flatMap { $0.flatMap { [$0.x.bitPattern, $0.y.bitPattern, $0.z.bitPattern] } } }
    struct Live: Equatable {
        var delta: [[UInt32]], active: [Bool], step: Int, morph: [UInt32], fitW: UInt32
        init(_ b: BlobBrain) { delta = b.shoeBootDelta.map { $0.flatMap { [$0.x.bitPattern, $0.y.bitPattern, $0.z.bitPattern] } }; active = b.shoeBootActive; step = b.shoeBootStep; morph = b.beanMorphLast.map(\.bitPattern); fitW = b.beanFitW.bitPattern }
    }
    /// The planted stand's depth below the rim (cm) for `look`, from a body that never moved.
    static func plantedDepth(_ look: WearLook) -> Float {
        _ = OnePieceInvariantTests.configured
        let n = MotionRig(game: true, settle: 0.5)
        ShoeFootBootTests.keep.append(n)
        n.renderSamples = false; n.brain.shoesWorn = true; n.skinner.legBlendShoes = true
        n.run(0.3); n.render()
        guard let s = shell(n, look: look, dyn: n.dyn) else { return 0 }
        return ShoeFootBootTests.rim(ShoeLookDumpTests.measure(look, w: s.beans[0], side: 0, floorY: n.sim.floorY).local).depth
    }

    // MARK: 1. the picture leaves the live shoe alone

    func pictureCase(name: String, job: OnePieceInvariantTests.Job, restore: Bool) {
        _ = OnePieceInvariantTests.configured
        ToyTuning.settle = 0; defer { ToyTuning.settle = 5; DecorField.shared.clear() }
        let saved = RestStand.restoresShoeBoot; RestStand.restoresShoeBoot = restore; defer { RestStand.restoresShoeBoot = saved }
        let look = WearLook.glitterShoes
        let planted = Self.plantedDepth(look)
        // pass 1: the frame with the highest foot
        var bestFrame = 0, bestLift: Float = -1
        _ = ShoeFitMeasureTests.drive(job: job, char: 0, fps: 60) { r, steps, frame, t in
            guard let d = ShoeFitMeasureTests.drawnBeans(r) else { return }
            for s in 0..<2 { let l = (d[s].map(\.y).min() ?? 0) - r.sim.floorY; if l > bestLift { bestLift = l; bestFrame = frame } }
        }
        var done = false
        _ = ShoeFitMeasureTests.drive(job: job, char: 0, fps: 60) { r, steps, frame, t in
            guard frame == bestFrame, !done else { return }
            done = true
            guard let live0 = Self.shell(r, look: look, dyn: r.dyn) else { return XCTFail("\(name): no beans") }
            XCTAssertTrue(r.brain.shoeBootActive[0] || r.brain.shoeBootActive[1], "\(name): the live foot is morphed (a boot offset is stored)")
            let fields0 = Live(r.brain)
            let c0 = r.sim.bodyPose(iterations: 3).centroid
            let restore = RestStand.enter(sim: r.sim, skinner: r.skinner, brain: r.brain, xz: SIMD2(c0.x, c0.z))
            var pic = [Float](repeating: 0, count: r.dyn.count)
            r.skinner.withRestArms { r.skinner.withNeutralFace { r.skinner.update(x: r.sim.x, index: MotionRig.renderMesh.index, into: &pic) } }
            let p = Self.shell(r, look: look, dyn: pic)
            restore()
            let fields1 = Live(r.brain)
            let live1 = Self.shell(r, look: look, dyn: r.dyn)
            let same = Self.bits(live0.verts) == Self.bits(live1?.verts ?? [])
            let depth = p.map { ShoeFootBootTests.rim(ShoeLookDumpTests.measure(look, w: $0.beans[0], side: 0, floorY: r.sim.floorY).local).depth } ?? -1
            print("SHOEGUARD PICTURE \(name) restore=\(restore): frame \(frame) lift \(bestLift * 100) cm, yaw \(r.poseYaw); live shell equal before/after: \(same); fields equal: \(fields0 == fields1); picture depth below rim \(depth) cm (planted \(planted))")
            XCTAssertEqual(fields0, fields1, "\(name): the brain's boot-foot / morph state is byte-equal before and after the picture")
            XCTAssertTrue(same, "\(name): the live shell is byte-equal before and after the picture")
            XCTAssertLessThan(abs(depth - planted), 1.3, "\(name): the picture's shoe has planted proportions (depth \(depth), planted \(planted))")
        }
        XCTAssertTrue(done, "\(name): the frame was reached")
    }

    func jobs() -> [(String, OnePieceInvariantTests.Job)] {
        var started = false, n = 0
        let yawedHop = OnePieceInvariantTests.Job(name: "yawed hop", sc: SC(name: "yawed hop", game: true, seconds: 5, setup: { r, _ in started = false; n = 0; r.brain.startTurn(to: 1.2, sim: r.sim); return true }, each: { r in
            n += 1
            if n == 110, !started { started = true; r.brain.idleForced = true; _ = r.brain.idleStart(.bounce, r.sim) }
        }), chars: [0])
        let all = OnePieceInvariantTests.jobs() + ClothingProbeTests.extraJobs()
        return [("mid-step (turn in place 180)", all.first { $0.name == "turn in place 180" }!), ("top of a hop, yawed 1.2 rad", yawedHop)]
    }

    func testThePictureLeavesTheLiveShoeAlone() { for (n, j) in jobs() { pictureCase(name: n, job: j, restore: true) } }
    /// Red without the RestStand change (the hook turns the restore off): the fields differ and the live shell changes.
    func testPictureCaseIsRedWithoutTheRestStandRestore() {
        for (n, j) in jobs() { XCTExpectFailure("expected: the leak, with the restore switched off") { pictureCase(name: n, job: j, restore: false) } }
    }

    // MARK: 2. try-on picture on a barefoot Jelmiko

    func barefootCase(plant: Bool) {
        _ = OnePieceInvariantTests.configured
        ToyTuning.settle = 0; defer { ToyTuning.settle = 5; DecorField.shared.clear() }
        let saved = RestStand.plantsRestFeet; RestStand.plantsRestFeet = plant; defer { RestStand.plantsRestFeet = saved }
        let look = WearLook.glitterShoes
        let planted = Self.plantedDepth(look)
        let all = OnePieceInvariantTests.jobs() + ClothingProbeTests.extraJobs()
        guard let job = all.first(where: { $0.name == "hop" }) else { return XCTFail("no hop") }
        var bestFrame = 0, bestLift: Float = -1
        _ = ShoeFitMeasureTests.drive(job: job, char: 0, fps: 60, shoes: false) { r, steps, frame, t in
            guard let d = ShoeFitMeasureTests.drawnBeans(r) else { return }
            for s in 0..<2 { let l = (d[s].map(\.y).min() ?? 0) - r.sim.floorY; if l > bestLift { bestLift = l; bestFrame = frame } }
        }
        var done = false
        _ = ShoeFitMeasureTests.drive(job: job, char: 0, fps: 60, shoes: false) { r, steps, frame, t in
            guard frame == bestFrame, !done else { return }
            done = true
            let f0 = Live(r.brain)
            let c0 = r.sim.bodyPose(iterations: 3).centroid
            let restore = RestStand.enter(sim: r.sim, skinner: r.skinner, brain: r.brain, xz: SIMD2(c0.x, c0.z))
            var pic = [Float](repeating: 0, count: r.dyn.count)
            r.skinner.withRestArms { r.skinner.withNeutralFace { r.skinner.update(x: r.sim.x, index: MotionRig.renderMesh.index, into: &pic) } }
            let p = Self.shell(r, look: look, dyn: pic)
            restore()
            let f1 = Live(r.brain)
            let depth = p.map { ShoeFootBootTests.rim(ShoeLookDumpTests.measure(look, w: $0.beans[0], side: 0, floorY: r.sim.floorY).local).depth } ?? -1
            print("SHOEGUARD BAREFOOT plant=\(plant): morph live \(r.brain.beanMorphLast), lift \(bestLift * 100) cm; picture depth \(depth) cm (planted \(planted)); live state equal \(f0 == f1)")
            XCTAssertEqual(f0, f1, "the live state is byte-equal before and after a picture")
            XCTAssertLessThan(abs(depth - planted), 1.3, "the try-on shoe of a barefoot Jelmiko with a lifted foot is planted-shaped (depth \(depth), planted \(planted))")
        }
        XCTAssertTrue(done)
    }
    func testBarefootTryOnPictureIsPlantedShaped() { barefootCase(plant: true) }
    func testBarefootTryOnPictureWithoutThePlantingIsPartBall() { XCTExpectFailure("expected: the old leak") { barefootCase(plant: false) } }

    // MARK: 3. no silent fall-back to the ballooned foot

    /// Counts frames with shoes worn, a foot morphed as the tick left it, and the shell input of that foot not built on the boot-shaped foot.
    struct Count { var frames = 0, morphed = 0, bad = 0 }
    static func check(_ r: MotionRig, dyn: [Float], into c: inout Count, repeats: Int = 2) {
        guard r.brain.shoesWorn, r.skinner.beansActive else { return }
        let morph = r.brain.beanMorphLast          // (as the tick left it: footBeans' own rigid fill below also writes it)
        for _ in 0..<repeats {          // (the second pass is a repeated draw with no tick in between)
            c.frames += 1
            _ = dyn.withUnsafeBufferPointer { GameCare.footBeans(brain: r.brain, sim: r.sim, skinner: r.skinner, drawn: $0.baseAddress) }
            for s in 0..<2 where morph[s] > 0.001 {
                c.morphed += 1
                if !r.brain.shoeBootApplied[s] {
                    c.bad += 1
                    if c.bad <= 4 || c.bad % 200 == 0 { print("SHOEGUARD BADFRAME foot \(s) morph \(morph[s]) stepCounter \(r.brain.stepCounter) bootStep \(r.brain.shoeBootStep) active \(r.brain.shoeBootActive) activity \(r.brain.activity) force \(r.brain.beanForceLast) hold \(r.brain.beanFitHold) beanG \(r.brain.beanG) blend \(r.skinner.beanBlend)") }
                }
            }
        }
    }

    func testNoFrameFallsBackToTheBallooneFoot() {
        _ = OnePieceInvariantTests.configured
        ToyTuning.settle = 0; defer { ToyTuning.settle = 5; DecorField.shared.clear() }
        GameCamera.configureRoom(count: 3, option: .A, wide: 2); _ = GameCamera.camera(aspect: 603.0 / 1311.0)
        defer { GameCamera.configureRoom(count: 1); _ = GameCamera.camera(aspect: 440.0 / 956.0) }
        let all = OnePieceInvariantTests.jobs() + ClothingProbeTests.extraJobs()
        var total = Count()
        for name in ["hop", "walk", "flip", "dance step kickOut", "idle lieDown", "idle sleep", "idle slump", "turn in place 180", "idle zoomies"] {
            guard let job = all.first(where: { $0.name == name }) else { XCTFail("no job \(name)"); continue }
            for fps in [60, 30] {          // (30 fps = two ticks per frame)
                var c = Count()
                _ = ShoeFitMeasureTests.drive(job: job, char: 0, fps: fps) { r, steps, frame, t in Self.check(r, dyn: r.dyn, into: &c) }
                print("SHOEGUARD FALLBACK \(name) @\(fps) fps: frames \(c.frames), morphed foot-frames \(c.morphed), shell input NOT boot-adjusted \(c.bad)")
                total.frames += c.frames; total.morphed += c.morphed; total.bad += c.bad
            }
        }
        // held in the air by the player (.touched): HoldWearTests' scene
        do {
            let sc = HoldWearTests.Scene(species: 0)
            var c = Count()
            let sim = sc.r.rig.sim
            let hit = sim.centroid() + SIMD3(0, 0.1, 0.5)
            sim.beginGrab(hit: hit, radius: 0.4)
            for k in 0..<150 {
                let e = min(1, Float(k) / 70)
                sc.step(touched: true) {
                    sim.moveGrab(target: hit + SIMD3(0, 0.6 * e, 0), rot: HoldWearTests.rotZ(Float.pi / 2 * e))
                    sc.r.play.heldFrame(dt: 1.0 / 60, now: sc.r.clock, grabbing: true, liftHeight: 0.6 * e, sim: sim, brain: sc.r.rig.brain, skinner: sc.r.rig.skinner)
                }
                Self.check(sc.r.rig, dyn: sc.skin(), into: &c)
            }
            sim.endGrab()
            for _ in 0..<200 { sc.step(touched: true) { sc.r.play.heldFrame(dt: 1.0 / 60, now: sc.r.clock, grabbing: false, liftHeight: 0, sim: sim, brain: sc.r.rig.brain, skinner: sc.r.rig.skinner) }; Self.check(sc.r.rig, dyn: sc.skin(), into: &c) }
            print("SHOEGUARD FALLBACK held in the air (.touched): frames \(c.frames), morphed foot-frames \(c.morphed), NOT boot-adjusted \(c.bad)")
            total.frames += c.frames; total.morphed += c.morphed; total.bad += c.bad
        }
        // one room minute, three Jelmiko in shoes, their own brains running
        do {
            let lab = SocialTests.Lab(n: 3, positions: SocialTests.starts, quiet: false, seed: 5)
            SocialTests.keep.append(lab)
            var c = Count()
            for r in lab.rigs { r.brain.shoesWorn = true; r.skinner.legBlendShoes = true }
            for k in 0..<3600 {
                lab.tick(watching: false)
                for r in lab.rigs { r.skinner.jelly.tick(brain: r.brain, sim: r.sim, dt: r.sim.stepDt) }
                if k % 2 == 0 { for r in lab.rigs { r.render(); Self.check(r, dyn: r.dyn, into: &c, repeats: 1) } }
            }
            print("SHOEGUARD FALLBACK room minute, 3 Jelmiko in shoes: frames \(c.frames), morphed foot-frames \(c.morphed), NOT boot-adjusted \(c.bad)")
            total.frames += c.frames; total.morphed += c.morphed; total.bad += c.bad
        }
        print("SHOEGUARD FALLBACK TOTAL: frames \(total.frames), morphed foot-frames \(total.morphed), NOT boot-adjusted \(total.bad)")
        XCTAssertEqual(total.bad, 0, "no frame builds a morphed foot's shoe on the ballooned foot")
        XCTAssertGreaterThan(total.morphed, 100, "the runs really contain morphed feet")
    }

    /// Diagnosis of ShoeEncloseTests.testTheShellEnclosesTheDrawnFootWalkingThenStanding (same scenario): per check frame the morph, the stored offset, and how far the shell input is from the drawn bean.
    func testEncloseScenarioDiagnosis() {
        let r = MotionRig(game: true)
        r.brain.shoesWorn = true
        r.brain.request(.goTo(r.root + SIMD2(1.2, 1.4)))
        var k = 0
        r.run(9, each: {
            k += 1
            r.skinner.jelly.tick(brain: r.brain, sim: r.sim, dt: r.sim.stepDt)
            guard k % 15 == 0 else { return }
            r.render()
            guard r.skinner.beansActive else { return }
            let morph = r.brain.beanMorphLast, act = r.brain.shoeBootActive
            guard let beans = GameCare.footBeans(brain: r.brain, sim: r.sim, skinner: r.skinner) else { return }
            var worst: Float = 0
            for s in 0..<2 { for i in stride(from: 0, to: FootBean.vertexCount, by: 7) { let o = 6 * Int(r.bean[s][i]); worst = max(worst, simd_distance(SIMD3(r.dyn[o], r.dyn[o + 1], r.dyn[o + 2]), beans[s][i])) } }
            print(String(format: "SHOEGUARD ENCLOSE k %d t %.2f morph %.3f/%.3f active %@ bootStep-stepCounter %d applied %@ worst |shell input - drawn| %.1f mm", k, r.t, morph[0], morph[1], "\(act)", r.brain.shoeBootStep - r.brain.stepCounter, "\(r.brain.shoeBootApplied)", worst * 1000))
        })
    }
}
