//
//  ShoeLookDumpTests.swift  (shoes-look-r1, MEASURE ONLY; inert unless SHOELOOK_DIR is set)
//  The shoe shell in the FOOT'S OWN FRAME (origin = the bean's sole vertex, up = sole -> hip, i.e. the leg's down is -up, forward = toe) at a planted stand, the highest foot of a walk / hop / dance step.
//  rim = the level (3 mm bins along up) where the shell is widest around the bean's axis; upper = shell above it, depth = shell below it. Writes shoelook_table.csv, shoelook_all_looks.csv and, for glitterShoes,
//  one vertex file per pose (f u r in cm).
//

import XCTest
import simd
@testable import BobV1

@MainActor
final class ShoeLookDumpTests: XCTestCase {
    struct Pick { var lift: Float = -1; var w: [[SIMD3<Float>]] = []; var rigid: [[SIMD3<Float>]] = []; var morph: [Float] = [0, 0]; var side = 0; var floorY: Float = 0; var frame = 0 }

    static func frame(_ w: [SIMD3<Float>]) -> (o: SIMD3<Float>, f: SIMD3<Float>, u: SIMD3<Float>, r: SIMD3<Float>) {
        let sole = w[0], hip = w[FootBean.vertexCount - 1], toe = w[ClothingProbeTests.toeI]
        let u = simd_normalize(hip - sole)
        var f = (toe - sole) - u * simd_dot(toe - sole, u)
        f = simd_length(f) > 1e-6 ? simd_normalize(f) : SIMD3(0, 0, 1)
        return (sole, f, u, simd_cross(u, f))
    }
    struct M { var upper: Float, depth: Float, rimR: Float, beanLowRel: Float, beanH: Float, flat: Int, shellMinAboveFloor: Float, beanMinAboveFloor: Float, hMin: Float, hMax: Float, local: [SIMD3<Float>] }
    static func measure(_ look: WearLook, w: [SIMD3<Float>], side: Int, floorY: Float) -> M {
        let b = RoomMeshBuilder(); b.material = .plain
        ShoeModel.buildShell(look, bean: w, floorY: floorY, body: SIMD3(0.35, 0.5, 0.9), time: 0.4, gpuPaint: true, side: side, into: b)
        let F = frame(w)
        func loc(_ p: SIMD3<Float>) -> SIMD3<Float> { let d = p - F.o; return SIMD3(simd_dot(d, F.f), simd_dot(d, F.u), simd_dot(d, F.r)) * 100 }
        let sh = b.mesh.vertices.map { loc(SIMD3($0.pos.x, $0.pos.y, $0.pos.z)) }
        let bean = w.map(loc)
        let c = bean.reduce(SIMD3<Float>.zero, +) / Float(bean.count)
        var rimBin = 0, rimR: Float = 0
        for v in sh { let rr = hypotf(v.x - c.x, v.z - c.z); if rr > rimR { rimR = rr; rimBin = Int((v.y / 0.3).rounded(.down)) } }
        let hRim = (Float(rimBin) + 0.5) * 0.3
        let hMin = sh.map(\.y).min() ?? 0, hMax = sh.map(\.y).max() ?? 0
        let bMin = bean.map(\.y).min() ?? 0, bMax = bean.map(\.y).max() ?? 0
        let flat = bean.filter { $0.y < bMin + 0.3 }.count
        let shellMinW = (b.mesh.vertices.map { $0.pos.y }.min() ?? 0) - floorY
        let beanMinW = (w.map(\.y).min() ?? 0) - floorY
        return M(upper: hMax - hRim, depth: hRim - hMin, rimR: rimR, beanLowRel: bMin - hRim, beanH: bMax - bMin, flat: flat, shellMinAboveFloor: shellMinW * 100, beanMinAboveFloor: beanMinW * 100, hMin: hMin, hMax: hMax, local: sh)
    }

    func testDump() throws {
        guard let dir = ShoeFitMeasureTests.env("SHOELOOK_DIR") else { throw XCTSkip("SHOELOOK_DIR not set") }
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        _ = OnePieceInvariantTests.configured
        ToyTuning.settle = 0; defer { ToyTuning.settle = 5; DecorField.shared.clear() }
        GameCamera.configureRoom(count: 3, option: .A, wide: 2); _ = GameCamera.camera(aspect: 603.0 / 1311.0)
        defer { GameCamera.configureRoom(count: 1); _ = GameCamera.camera(aspect: 440.0 / 956.0) }
        let jobsAll = OnePieceInvariantTests.jobs() + ClothingProbeTests.extraJobs()
        let names = ["standing idle", "walk", "hop", "idle bounce", "dance step stepTouch", "dance step march", "dance step hopStep", "dance step twirl", "dance step kickOut"]
        var picks: [String: Pick] = [:]
        for n in names {
            guard let job = jobsAll.first(where: { $0.name == n }) else { print("SHOELOOK no job \(n)"); continue }
            var best = Pick(), last = Pick()
            _ = ShoeFitMeasureTests.drive(job: job, char: 0, fps: 60) { r, steps, frame, t in
                guard steps > 0, let w = r.dyn.withUnsafeBufferPointer({ GameCare.footBeans(brain: r.brain, sim: r.sim, skinner: r.skinner, drawn: $0.baseAddress) }) else { return }
                var rigid: [[SIMD3<Float>]] = [[SIMD3<Float>](repeating: .zero, count: FootBean.vertexCount), [SIMD3<Float>](repeating: .zero, count: FootBean.vertexCount)]
                r.brain.fillBeansRigid(r.sim, into: &rigid, tuck: 0)
                let mo = r.brain.beanMorphLast
                last = Pick(lift: 0, w: w, rigid: rigid, morph: mo, side: 0, floorY: r.sim.floorY, frame: frame)
                for s in 0..<2 { let l = (w[s].map(\.y).min() ?? 0) - r.sim.floorY; if l > best.lift { best = Pick(lift: l, w: w, rigid: rigid, morph: mo, side: s, floorY: r.sim.floorY, frame: frame) } }
            }
            picks[n] = n == "standing idle" ? last : best
            print("SHOELOOK pick \(n): frame \(picks[n]!.frame) lift \(picks[n]!.lift * 100) cm foot \(picks[n]!.side)")
        }
        var rows = ["pose,frame,foot,lift_cm,upper_above_rim,depth_below_rim,rim_radius,bean_lowest_rel_rim,bean_height,bean_flat_verts_3mm,shell_lowest_above_floor,bean_lowest_above_floor"]
        for n in names { guard let p = picks[n] else { continue }
            for s in [p.side] {
                let m = Self.measure(.glitterShoes, w: p.w[s], side: s, floorY: p.floorY)
                rows.append(String(format: "%@,%d,%d,%.2f,%.2f,%.2f,%.2f,%.2f,%.2f,%d,%.2f,%.2f", n, p.frame, s, p.lift * 100, m.upper, m.depth, m.rimR, m.beanLowRel, m.beanH, m.flat, m.shellMinAboveFloor, m.beanMinAboveFloor))
                try (m.local.map { String(format: "%.3f,%.3f,%.3f", $0.x, $0.y, $0.z) }.joined(separator: "\n")).write(toFile: "\(dir)/glitter_\(n.replacingOccurrences(of: " ", with: "_"))_foot\(s).csv", atomically: true, encoding: .utf8)
            } }
        try rows.joined(separator: "\n").write(toFile: dir + "/shoelook_table.csv", atomically: true, encoding: .utf8)
        // every shoe, planted vs the top of a hop
        var all = ["look,pose,upper,depth_below_rim,rim_radius,bean_lowest_rel_rim,shell_lowest_above_floor"]
        for l in WearLook.shoes { for n in ["standing idle", "hop", "walk"] { guard let p = picks[n] else { continue }
            let m = Self.measure(l, w: p.w[p.side], side: p.side, floorY: p.floorY)
            all.append(String(format: "%@,%@,%.2f,%.2f,%.2f,%.2f,%.2f", l.rawValue, n, m.upper, m.depth, m.rimR, m.beanLowRel, m.shellMinAboveFloor)) } }
        try all.joined(separator: "\n").write(toFile: dir + "/shoelook_all_looks.csv", atomically: true, encoding: .utf8)
        // the shell grown on the RIGID boot-shaped foot (what fillBeansRigid gives at the same pose) instead of the drawn, ball-morphed one
        var alt = ["pose,morph,drawn_vs_rigid_max_cm,upper_on_rigid,depth_on_rigid,rim_radius_rigid,drawn_bean_lowest_rel_shell_lowest,drawn_bean_verts_outside_rigid_shell_cm"]
        for n in names { guard let p = picks[n], !p.rigid.isEmpty else { continue }
            let s = p.side
            let m = Self.measure(.glitterShoes, w: p.rigid[s], side: s, floorY: p.floorY)
            var dmax: Float = 0; for i in 0..<FootBean.vertexCount { dmax = max(dmax, simd_distance(p.w[s][i], p.rigid[s][i])) }
            // lowest point of the DRAWN bean in the rigid foot's frame against the rigid shell's lowest point
            let F = Self.frame(p.rigid[s])
            let beanLow = (p.w[s].map { simd_dot($0 - F.o, F.u) * 100 }.min() ?? 0)
            alt.append(String(format: "%@,%.2f,%.2f,%.2f,%.2f,%.2f,%.2f", n, p.morph[s], dmax * 100, m.upper, m.depth, m.rimR, beanLow - m.hMin))
        }
        for r in alt { print("SHOELOOK ALT \(r)") }
        for r in rows { print("SHOELOOK ROW \(r)") }
        for r in all { print("SHOELOOK ALL \(r)") }
    }
}
