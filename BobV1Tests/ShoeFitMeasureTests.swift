//
//  ShoeFitMeasureTests.swift  (shoes-fit-r1)
//  Measuring only; inert unless SHOEFIT_DIR is set (TEST_RUNNER_SHOEFIT_DIR=<dir> on xcodebuild).
//  Same frame order as ClothingProbeTests.run (the stage's own: pacedDt, SmoothDraw.maxSteps, refitBeans only after a step, skin every frame).
//
//  testSpinGateDump: per frame of a spin move (flip, faceplant, corkscrew) at 120 / 60 / 30 fps: the gate (isSpinMove), the gait phase, the leg-down cosine of each foot (the poofShoes input),
//  the tuck factor poofShoes gives (k) and the scale of the shoe's input foot against the drawn foot.
//  Env: SHOEFIT_ONLY="flip,faceplant,idle corkscrew"  SHOEFIT_PACINGS="120,60,30"  SHOEFIT_CHARS="0"
//

import XCTest
import simd
@testable import BobV1

@MainActor
final class ShoeFitMeasureTests: XCTestCase {
    nonisolated(unsafe) static var keep: [AnyObject] = []
    static func env(_ k: String) -> String? { ProcessInfo.processInfo.environment[k].flatMap { $0.isEmpty ? nil : $0 } }

    /// Stage-order frame loop. `body(rig, steps, frame, tSim)` runs after the frame's skin pass.
    static func drive(job: OnePieceInvariantTests.Job, char: Int, fps: Int, shoes: Bool = true, body: (MotionRig, Int, Int, Float) -> Void) -> Bool {
        _ = OnePieceInvariantTests.configured
        DecorField.shared.clear(); DecorField.shared.toys = ToyBook()
        let sc = job.sc
        let r = MotionRig(game: sc.game, settle: 0.5)
        keep.append(r); defer { keep.removeAll(); DecorField.shared.clear() }
        r.renderSamples = false
        let feature = OnePieceInvariantTests.characters[char].1
        r.brain.feature = feature
        r.brain.species = OnePieceInvariantTests.speciesIDs[char]
        r.skinner.configureTail(MotionRig.renderMesh); r.skinner.tailOn = feature == .spines; r.brain.skinnerRef = r.skinner
        r.brain.shoesWorn = shoes
        r.skinner.legBlendShoes = shoes
        r.brain.seed = 6
        guard sc.setup(r, 1) else { return false }
        let stepDt = r.sim.stepDt
        var acc: Float = 0, t: Float = 0, frame = 0
        while t < sc.seconds && frame < Int(sc.seconds * 130) + 600 {
            let dt = MelonController.pacedDt(1.0 / Double(fps), fps: fps)
            acc += dt
            var steps = 0
            let maxSteps = SmoothDraw.maxSteps(base: 2, dt: dt, fps: fps, stepDt: stepDt, cpuMs: 0)
            while acc >= stepDt - 1e-6 && steps < maxSteps {
                r.brain.tick(sim: r.sim, skinner: r.skinner, dt: stepDt, touched: false)
                r.skinner.jelly.tick(brain: r.brain, sim: r.sim, dt: stepDt)
                sc.each?(r)
                r.sim.step(); r.t += stepDt; t += stepDt
                acc -= stepDt; steps += 1
            }
            if steps == maxSteps { acc = min(acc, stepDt) }
            if steps > 0 { r.brain.refitBeans(r.sim, r.skinner) }
            r.skinner.tickBlink(dt: dt)
            r.render()
            frame += 1
            body(r, steps, frame, t)
        }
        return true
    }

    static func drawnBeans(_ r: MotionRig) -> [[SIMD3<Float>]]? {
        guard r.skinner.beansActive, r.skinner.beanFirst.count == 2 else { return nil }
        return (0..<2).map { s in let f = r.skinner.beanFirst[s]; return (0..<FootBean.vertexCount).map { i in let o = 6 * (f + i); return SIMD3(r.dyn[o], r.dyn[o + 1], r.dyn[o + 2]) } }
    }

    func testSpinGateDump() throws {
        guard let dir = Self.env("SHOEFIT_DIR") else { throw XCTSkip("SHOEFIT_DIR not set") }
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        _ = OnePieceInvariantTests.configured
        ToyTuning.settle = 0; defer { ToyTuning.settle = 5; DecorField.shared.clear() }
        GameCamera.configureRoom(count: 3, option: .A, wide: 2); _ = GameCamera.camera(aspect: 603.0 / 1311.0)
        defer { GameCamera.configureRoom(count: 1); _ = GameCamera.camera(aspect: 440.0 / 956.0) }
        let only = (Self.env("SHOEFIT_ONLY") ?? "flip,faceplant,idle corkscrew").split(separator: ",").map(String.init)
        let paces = (Self.env("SHOEFIT_PACINGS") ?? "120,60,30").split(separator: ",").compactMap { Int($0) }
        let chars = (Self.env("SHOEFIT_CHARS") ?? "0").split(separator: ",").compactMap { Int($0) }
        let jobs = OnePieceInvariantTests.jobs().filter { j in only.contains(j.name) }
        XCTAssertFalse(jobs.isEmpty)
        for job in jobs { for c in chars { for fps in paces {
            var lines = ["frame,steps,t,spin,phase,flipPitch,flipClock,downL,downR,kL,kR,scaleL,scaleR,footJumpL_cm,footJumpR_cm"]
            var prevC: [SIMD3<Float>] = []
            _ = Self.drive(job: job, char: c, fps: fps) { r, steps, frame, t in
                guard let w = Self.drawnBeans(r) else { return }
                var down: [Float] = [], k: [Float] = [], sc: [Float] = []
                for s in 0..<2 {
                    let d = w[s][0] - w[s][FootBean.vertexCount - 1], l = max(simd_length(d), 1e-6)
                    let dn = -d.y / l; down.append(dn); k.append(smooth01((dn - 0.35) / 0.5))
                    sc.append(1)
                }
                // run the real function on a copy to see the scale it applies (sole-to-hip length ratio)
                var copy = w
                GameCare.poofShoes(&copy, brain: r.brain, time: r.sim.time)
                for s in 0..<2 { let a = simd_length(copy[s][0] - copy[s][FootBean.vertexCount - 1]), b = max(simd_length(w[s][0] - w[s][FootBean.vertexCount - 1]), 1e-6); sc[s] = a / b }
                let cen = w.map { $0.reduce(.zero, +) / Float($0.count) }
                var jump: [Float] = [0, 0]
                if prevC.count == 2 { for s in 0..<2 { jump[s] = simd_distance(cen[s], prevC[s]) * 100 } }
                prevC = cen
                lines.append(String(format: "%d,%d,%.4f,%d,%@,%.3f,%.3f,%.3f,%.3f,%.3f,%.3f,%.3f,%.3f,%.2f,%.2f", frame, steps, t, r.brain.gait.isSpinMove ? 1 : 0, "\(r.brain.gait.phase)", r.brain.gait.flipPitch, r.brain.gait.flipClock,
                                    down[0], down[1], k[0], k[1], sc[0], sc[1], jump[0], jump[1]))
            }
            let name = "spin_\(job.name.replacingOccurrences(of: " ", with: "_"))_c\(c)_\(fps).csv"
            try lines.joined(separator: "\n").write(toFile: dir + "/" + name, atomically: true, encoding: .utf8)
            print("SHOEFIT wrote \(name) rows \(lines.count - 1)")
        } } }
    }
}
