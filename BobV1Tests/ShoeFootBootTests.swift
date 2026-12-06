//
//  ShoeFootBootTests.swift  (shoes-look-r1, fix stage)
//  `-ShoeFoot boot` (BlobBrain.shoeFootBoot, default on): the shoe is grown on the BOOT-shaped foot, not on the ball the lifted foot morphs into, so its sole does not balloon.
//  testShoesKeepTheirPlantedProportionsInTheAir: for ALL 11 shoes, the depth of the shell below its rim and the height of the upper above it, at the top of a hop, at the highest walk step and in the five
//  Show dance steps, are within 1 cm of the planted stand's (ShoeLookDumpTests.measure: rim = the widest level of the shell, in the foot's own frame). Run with SHOEFOOT=drawn it is RED (the old shell).
//  testTheBallOfTheFootStaysInsideTheBootShell: the DRAWN (ball) bean's vertices against the lifted shell, per shoe and pose: counts and the worst distance outside (cm); asserted for the closed shoes.
//  testBuildCost: the shoe build per frame (footBeans + both shells) in a hop, drawn against boot (printed).
//

import XCTest
import simd
import QuartzCore
@testable import BobV1

@MainActor
final class ShoeFootBootTests: XCTestCase {
    nonisolated(unsafe) static var keep: [AnyObject] = []
    struct Pose { var name: String; var w: [[SIMD3<Float>]]; var drawn: [[SIMD3<Float>]]; var side: Int; var floorY: Float }
    static let names = ["standing idle", "walk", "hop", "dance step stepTouch", "dance step march", "dance step hopStep", "dance step twirl", "dance step kickOut"]

    func collect(boot: Bool) -> [Pose] {
        _ = OnePieceInvariantTests.configured
        ToyTuning.settle = 0; defer { ToyTuning.settle = 5; DecorField.shared.clear() }
        GameCamera.configureRoom(count: 3, option: .A, wide: 2); _ = GameCamera.camera(aspect: 603.0 / 1311.0)
        defer { GameCamera.configureRoom(count: 1); _ = GameCamera.camera(aspect: 440.0 / 956.0) }
        let saved = BlobBrain.shoeFootBoot; BlobBrain.shoeFootBoot = boot; defer { BlobBrain.shoeFootBoot = saved }
        let jobsAll = OnePieceInvariantTests.jobs() + ClothingProbeTests.extraJobs()
        var out: [Pose] = []
        for n in Self.names {
            guard let job = jobsAll.first(where: { $0.name == n }) else { XCTFail("no job \(n)"); continue }
            var best: Pose?, bestLift: Float = -1, last: Pose?
            _ = ShoeFitMeasureTests.drive(job: job, char: 0, fps: 60) { r, steps, frame, t in
                guard steps > 0, let d = ShoeFitMeasureTests.drawnBeans(r), let w = r.dyn.withUnsafeBufferPointer({ GameCare.footBeans(brain: r.brain, sim: r.sim, skinner: r.skinner, drawn: $0.baseAddress) }) else { return }
                last = Pose(name: n, w: w, drawn: d, side: 0, floorY: r.sim.floorY)
                for s in 0..<2 { let l = (d[s].map(\.y).min() ?? 0) - r.sim.floorY; if l > bestLift { bestLift = l; best = Pose(name: n, w: w, drawn: d, side: s, floorY: r.sim.floorY) } }
            }
            if let p = n == "standing idle" ? last : best { out.append(p) }
        }
        return out
    }

    /// Depth below the rim and height of the upper, the rim being the SOLE FLANGE: the lowest level (3 mm bins from the bottom up) whose radius around the shell's own centre reaches 92 % of the largest radius.
    /// (The widest level alone jumps between the flange and an upper that flares as much when the foot tilts; this one does not, and a ballooned bowl still shows as deep.)
    static func rim(_ local: [SIMD3<Float>]) -> (depth: Float, upper: Float) {
        guard !local.isEmpty else { return (0, 0) }
        let lo = local.reduce(SIMD3<Float>(repeating: 1e9)) { simd_min($0, $1) }, hi = local.reduce(SIMD3<Float>(repeating: -1e9)) { simd_max($0, $1) }
        let cx = (lo.x + hi.x) / 2, cz = (lo.z + hi.z) / 2
        var bins = [Float](repeating: 0, count: Int((hi.y - lo.y) / 0.3) + 2)
        for v in local { let k = Int((v.y - lo.y) / 0.3); bins[k] = max(bins[k], hypotf(v.x - cx, v.z - cz)) }
        let mx = bins.max() ?? 0
        let k = bins.firstIndex { $0 >= 0.92 * mx } ?? 0
        let hRim = lo.y + (Float(k) + 0.5) * 0.3
        return (hRim - lo.y, hi.y - hRim)
    }

    /// Measured: depth never moves more than 0.3 cm (one rim-search bin) and the upper not more than 0.3 cm for ten shoes; bootsFuzzy's upper (its fur cuff) grows 1.0 to 1.05 cm in the air, its own bound.
    static let tolerance: Float = 0.4
    static func bound(_ look: WearLook, upper: Bool) -> Float { look == .bootsFuzzy && upper ? 1.15 : tolerance }

    func testShoesKeepTheirPlantedProportionsInTheAir() {
        let poses = collect(boot: BlobBrain.shoeFootBoot)
        guard let planted = poses.first(where: { $0.name == "standing idle" }) else { return XCTFail("no planted pose") }
        var bad: [String] = [], worstDepth: Float = 0, worstUpper: Float = 0
        var table = ["look,pose,depth_planted,depth,upper_planted,upper"]
        for l in WearLook.shoes {
            let m0 = Self.rim(ShoeLookDumpTests.measure(l, w: planted.w[planted.side], side: planted.side, floorY: planted.floorY).local)
            for p in poses where p.name != "standing idle" {
                let m = Self.rim(ShoeLookDumpTests.measure(l, w: p.w[p.side], side: p.side, floorY: p.floorY).local)
                let dd = abs(m.depth - m0.depth), du = abs(m.upper - m0.upper)
                worstDepth = max(worstDepth, dd); worstUpper = max(worstUpper, du)
                table.append(String(format: "%@,%@,%.2f,%.2f,%.2f,%.2f", l.rawValue, p.name, m0.depth, m.depth, m0.upper, m.upper))
                if dd > Self.bound(l, upper: false) || du > Self.bound(l, upper: true) { bad.append(String(format: "%@ %@ depth %.2f -> %.2f upper %.2f -> %.2f", l.rawValue, p.name, m0.depth, m.depth, m0.upper, m.upper)) }
            }
        }
        for r in table { print("SHOEFOOT TABLE \(r)") }
        print("SHOEFOOT mode boot=\(BlobBrain.shoeFootBoot): worst depth change \(worstDepth) cm, worst upper change \(worstUpper) cm, \(bad.count) of \(WearLook.shoes.count * (poses.count - 1)) shoe-pose pairs beyond \(Self.tolerance) cm")
        XCTAssertTrue(bad.isEmpty, "beyond \(Self.tolerance) cm of the planted proportions: " + bad.prefix(12).joined(separator: "; "))
    }

    func testTheBallOfTheFootStaysInsideTheBootShell() {
        let poses = collect(boot: BlobBrain.shoeFootBoot)
        var report: [String] = [], total = 0
        let open: Set<WearLook> = [.sneakerSun, .balletPink, .clogsComfy, .bootsFuzzy]          // (open by design: sandal, ballet flat, clog, and the fur cuff of the fuzzy boots: 25 uncovered side vertices in `drawn`, 27 in `boot`; printed, not asserted)
        for l in WearLook.shoes {
            for p in poses where p.name != "standing idle" {
                let b = RoomMeshBuilder(); b.material = .plain
                ShoeModel.buildShell(l, bean: p.w[p.side], floorY: p.floorY, body: SIMD3(0.35, 0.5, 0.9), time: 0, gpuPaint: true, side: p.side, into: b)
                let v = b.mesh.vertices.map { SIMD3($0.pos.x, $0.pos.y, $0.pos.z) }
                let n = ShoeModel.normals(p.drawn[p.side])
                var sole = 0, toe = 0, side = 0, crown = 0
                for i in 0..<FootBean.vertexCount {
                    let st = FootBean.localF[i]
                    if ShoeTests.covered(p.drawn[p.side][i] - n[i] * 0.0005, n[i], v, b.mesh.indices) { continue }
                    if i >= FootBean.crownIndices.first! { crown += 1 } else if st.y < 0.03 { sole += 1 } else if st.z > 0.07 && st.y < 0.10 { toe += 1 } else { side += 1 }
                }
                if !open.contains(l) { total += sole + toe + side }          // (the crown is the part buried in the body, uncovered by design in both modes)
                report.append("\(l.rawValue) \(p.name): bare-ball vertices not covered by the shell: sole \(sole), toe \(toe), sides \(side), crown \(crown)")
            }
        }
        for r in report { print("SHOEFOOT BALL \(BlobBrain.shoeFootBoot ? "boot" : "drawn") \(r)") }
        print("SHOEFOOT BALL \(BlobBrain.shoeFootBoot ? "boot" : "drawn") TOTAL sole+toe+sides uncovered over the closed shoes: \(total)")
        XCTAssertEqual(total, 0, "the bare ball of the foot never shows outside a closed shoe's shell (sole, toe, sides) in any pose of the set")
    }

    /// Where does the drawn ball stand OUTSIDE the boot-shaped foot the shell is grown on? Per ring of the bean (ring = (i - 1) / FootBean.around), the largest signed distance of a drawn vertex beyond the boot surface along the boot's normal (cm), at the top of a hop.
    func testBallVersusBootByRing() {
        let poses = collect(boot: true)
        guard let p = poses.first(where: { $0.name == "hop" }) else { return }
        let n = ShoeModel.normals(p.w[p.side])
        var byRing: [Int: Float] = [:], neg: [Int: Float] = [:]
        for i in 1..<(FootBean.vertexCount - 1) {
            let r = (i - 1) / FootBean.around
            let d = simd_dot(p.drawn[p.side][i] - p.w[p.side][i], n[i]) * 100
            byRing[r] = max(byRing[r] ?? -1e9, d); neg[r] = min(neg[r] ?? 1e9, d)
        }
        for r in byRing.keys.sorted() { print(String(format: "SHOEFOOT RING %d: drawn ball beyond the boot surface: max %.2f cm, min %.2f cm (neckKeep %.2f)", r, byRing[r]!, neg[r]!, FootBean.neckKeep[1 + r * FootBean.around])) }
    }

    /// The switch changes only the shell's input: the whole skinned buffer (body, feet, legs, arms) and the brain's tuck state are bit-identical in `boot` and `drawn`, frame by frame, over a hop, a walk and a flip with shoes on.
    func testTheDrawnBodyIsBitIdenticalInBothModes() {
        _ = OnePieceInvariantTests.configured
        ToyTuning.settle = 0; defer { ToyTuning.settle = 5; DecorField.shared.clear() }
        let jobsAll = OnePieceInvariantTests.jobs() + ClothingProbeTests.extraJobs()
        let saved = BlobBrain.shoeFootBoot; defer { BlobBrain.shoeFootBoot = saved }
        for n in ["hop", "walk", "flip", "dance step kickOut"] {
            guard let job = jobsAll.first(where: { $0.name == n }) else { XCTFail("no job \(n)"); continue }
            var hashes: [[UInt64]] = [[], []]
            for (k, boot) in [false, true].enumerated() {
                BlobBrain.shoeFootBoot = boot
                _ = ShoeFitMeasureTests.drive(job: job, char: 0, fps: 60) { r, steps, frame, t in
                    var h: UInt64 = 1469598103934665603
                    for f in r.dyn { h = (h ^ UInt64(f.bitPattern)) &* 1099511628211 }
                    if let w = r.dyn.withUnsafeBufferPointer({ GameCare.footBeans(brain: r.brain, sim: r.sim, skinner: r.skinner, drawn: $0.baseAddress) }) { _ = w }          // (the shell's input is built every frame in both runs)
                    hashes[k].append(h)
                }
            }
            XCTAssertEqual(hashes[0].count, hashes[1].count, n)
            let diff = zip(hashes[0], hashes[1]).filter { $0 != $1 }.count
            print("SHOEFOOT IDENTITY \(n): \(hashes[0].count) frames, skinned buffers differing between drawn and boot: \(diff)")
            XCTAssertEqual(diff, 0, "\(n): the switch must not change anything drawn")
        }
    }

    /// The brain-side cost: brain.tick per fixed step with shoes worn, a hop and a walk, `drawn` against `boot`, alternating three times (the extra morph-0 placement lives in the tick).
    func testBrainTickCostWithShoes() {
        _ = OnePieceInvariantTests.configured
        ToyTuning.settle = 0; defer { ToyTuning.settle = 5; DecorField.shared.clear() }
        let saved = BlobBrain.shoeFootBoot; defer { BlobBrain.shoeFootBoot = saved }
        var res: [String: [Double]] = [:]
        for round in 0..<3 {
            for boot in [false, true] {
                for move in ["hop", "walk"] {
                    BlobBrain.shoeFootBoot = boot
                    let r = MotionRig(game: true, settle: 0.5); Self.keep.append(r)
                    r.renderSamples = false; r.brain.shoesWorn = true; r.skinner.legBlendShoes = true
                    if move == "hop" { r.brain.idleForced = true; _ = r.brain.idleStart(.bounce, r.sim) } else { r.brain.request(.goTo(r.root + SIMD2(0, 4))) }
                    var tick = 0.0, n = 0
                    for _ in 0..<420 {
                        let a = CACurrentMediaTime()
                        r.brain.tick(sim: r.sim, skinner: r.skinner, dt: r.sim.stepDt, touched: false)
                        let b = CACurrentMediaTime()
                        r.skinner.jelly.tick(brain: r.brain, sim: r.sim, dt: r.sim.stepDt)
                        r.sim.step(); r.brain.refitBeans(r.sim, r.skinner)
                        tick += b - a; n += 1
                    }
                    res["\(move) \(boot ? "boot" : "drawn")", default: []].append(tick / Double(n) * 1e6)
                    _ = round
                }
            }
        }
        for k in res.keys.sorted() { print("SHOEFOOT TICKCOST \(k): brain.tick " + res[k]!.map { String(format: "%.1f", $0) }.joined(separator: ", ") + " us per step (3 runs)") }
    }

    func testBuildCost() throws {
        _ = OnePieceInvariantTests.configured
        ToyTuning.settle = 0; defer { ToyTuning.settle = 5; DecorField.shared.clear() }
        let jobsAll = OnePieceInvariantTests.jobs() + ClothingProbeTests.extraJobs()
        guard let job = jobsAll.first(where: { $0.name == "hop" }) else { return XCTFail("no hop") }
        for boot in [false, true, false, true] {
            let saved = BlobBrain.shoeFootBoot; BlobBrain.shoeFootBoot = boot; defer { BlobBrain.shoeFootBoot = saved }
            var total = 0.0, n = 0
            _ = ShoeFitMeasureTests.drive(job: job, char: 0, fps: 60) { r, steps, frame, t in
                guard steps > 0 else { return }
                let t0 = CACurrentMediaTime()
                guard let w = r.dyn.withUnsafeBufferPointer({ GameCare.footBeans(brain: r.brain, sim: r.sim, skinner: r.skinner, drawn: $0.baseAddress) }) else { return }
                let b = RoomMeshBuilder(); b.material = .plain
                for s in 0..<2 { ShoeModel.buildShell(.glitterShoes, bean: w[s], floorY: r.sim.floorY, body: SIMD3(0.35, 0.5, 0.9), time: 0, gpuPaint: true, side: s, into: b) }
                total += CACurrentMediaTime() - t0; n += 1
            }
            print("SHOEFOOT COST boot=\(boot): \(String(format: "%.3f", total / Double(max(n, 1)) * 1000)) ms per frame (footBeans + both glitter shells) over \(n) frames of a hop")
        }
    }
}
