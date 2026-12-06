//
//  ShoeShapePicturesTests.swift  (pre-install pass on the merged tree, TEST ONLY)
//  Real renders (MelonRenderer + RoomRenderer, as ShoeFitCaptureTests) of the worst frames ShoeShapeEveryFrameTests found, the shoe built on the old DRAWN foot (left) and on the BOOT-shaped foot (right) from the
//  same frame, the same camera, close on the foot, two views (quarter and side). Reads /tmp/m15-rows-boot.csv (written by ShoeShapeEveryFrameTests in boot mode) to find the frames.
//

import XCTest
import Metal
import simd
import UIKit
@testable import BobV1

extension ShoeFitCaptureTests {
    struct M15Target { var run: String, rig: Int, frame: Int, foot: Int, look: WearLook, why: String }

    static func m15Targets() -> [String: M15Target] {
        guard let text = try? String(contentsOfFile: "/tmp/m15-rows-boot.csv", encoding: .utf8) else { return [:] }
        var best: [String: (Float, M15Target)] = [:]
        for line in text.split(separator: "\n").dropFirst() {
            let c = line.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
            guard c.count >= 17, let frame = Int(c[2]), let foot = Int(c[4]), let look = WearLook(rawValue: c[5]), let rig = Int(c[1]),
                  let depth = Float(c[11]), let upper = Float(c[12]), let pd = Float(c[13]), let pu = Float(c[14]) else { continue }
            let group = c[0].hasPrefix("asleep") ? "asleep" : c[0]
            let byUpper = group != "asleep"          // room, held: worst upper change; asleep: worst depth change
            let score = byUpper ? abs(upper - pu) : abs(depth - pd)
            if score > (best[group]?.0 ?? -1) { best[group] = (score, M15Target(run: c[0], rig: rig, frame: frame, foot: foot, look: look, why: byUpper ? "worst upper change \(score) cm" : "worst depth change \(score) cm")) }
        }
        return best.mapValues { $0.1 }
    }

    /// Four tiles of one frame: rows = quarter view, side view; columns = drawn foot, boot foot.
    func m15Pictures(_ r: MotionRig, dyn: [Float], t: M15Target, to path: String) throws {
        let pal = JellyRoster.palette(0) ?? PaletteKey.blue.palette
        let (w, h) = (400, 400)
        let (ren, target) = try renderer(r, w: w, h: h)
        var c = SIMD3<Float>.zero
        if r.skinner.beanFirst.count == 2 {
            let f = r.skinner.beanFirst[t.foot]
            for i in 0..<FootBean.vertexCount { let o = 6 * (f + i); c += SIMD3(dyn[o], dyn[o + 1], dyn[o + 2]) }
            c /= Float(FootBean.vertexCount)
        }
        let (_, fwd) = facing(r)
        let q = simd_normalize(SIMD3(fwd.x * 0.8 + fwd.z * 0.6, 0, fwd.z * 0.8 - fwd.x * 0.6))
        let side = simd_normalize(SIMD3(fwd.z, 0, -fwd.x))
        let views: [(String, CameraState)] = [("quarter", WearSweepR1Tests.lookCamera(target: c, dir: q, dist: 0.75, aspect: 1, lift: 0.3)), ("side", WearSweepR1Tests.lookCamera(target: c, dir: side, dist: 0.75, aspect: 1, lift: 0.1))]
        let saved = BlobBrain.shoeFootBoot; defer { BlobBrain.shoeFootBoot = saved }
        var rows: [(label: String, tiles: [(UIImage, String)])] = []
        for (vn, cam) in views {
            var tiles: [(UIImage, String)] = []
            for boot in [false, true] {
                BlobBrain.shoeFootBoot = boot
                if let im = Self.image(frame(r, look: t.look, palette: pal, flesh: pal.flesh, ren: ren, target: target, cam: cam, w: w, h: h), w: w, h: h) { tiles.append((im, boot ? "BOOT foot (new)" : "DRAWN foot (old)")) }
            }
            rows.append((label: "\(t.run) \(t.look.rawValue) frame \(t.frame) rig \(t.rig) foot \(t.foot) \(vn): \(t.why)", tiles: tiles))
        }
        Self.sheet(rows: rows, tile: 400, to: path)
        print("M15PIC wrote \(path) (\(t.run) frame \(t.frame) rig \(t.rig) foot \(t.foot) \(t.look.rawValue): \(t.why))")
    }

    func testM15WorstFramePictures() throws {
        let targets = Self.m15Targets()
        guard !targets.isEmpty else { throw XCTSkip("no /tmp/m15-rows-boot.csv") }
        let out = "/Users/dmarshall94/Desktop/BobV1/.claude/worktrees/packs-out/merged15m"
        _ = OnePieceInvariantTests.configured
        ToyTuning.settle = 0; defer { ToyTuning.settle = 5; DecorField.shared.clear() }
        GameCamera.configureRoom(count: 3, option: .A, wide: 2); _ = GameCamera.camera(aspect: 603.0 / 1311.0)
        defer { GameCamera.configureRoom(count: 1); _ = GameCamera.camera(aspect: 440.0 / 956.0) }
        let pl = ShoeShapeEveryFrameTests.planted()
        _ = pl
        // asleep
        if let t = targets["asleep"] {
            let all = OnePieceInvariantTests.jobs() + ClothingProbeTests.extraJobs()
            let fps = t.run.hasSuffix("@30") ? 30 : 60
            if let job = all.first(where: { $0.name == "idle sleep" }) {
                var done = false
                _ = ShoeFitMeasureTests.drive(job: job, char: 0, fps: fps) { r, steps, frame, _ in
                    guard frame == t.frame, !done else { return }
                    done = true
                    _ = r.dyn.withUnsafeBufferPointer { GameCare.footBeans(brain: r.brain, sim: r.sim, skinner: r.skinner, drawn: $0.baseAddress) }
                    do { try m15Pictures(r, dyn: r.dyn, t: t, to: "\(out)/check4_asleep_drawn_boot.png") } catch { XCTFail("\(error)") }
                }
                XCTAssertTrue(done, "asleep frame reached")
            }
        }
        // held
        if let t = targets["held"] {
            let sc = HoldWearTests.Scene(species: 0)
            let sim = sc.r.rig.sim
            let hit = sim.centroid() + SIMD3(0, 0.1, 0.5)
            sim.beginGrab(hit: hit, radius: 0.4)
            var frame = 0, done = false
            func at() { if frame == t.frame, !done { done = true; do { try m15Pictures(sc.r.rig, dyn: sc.skin(), t: t, to: "\(out)/check4_held_drawn_boot.png") } catch { XCTFail("\(error)") } } }
            for k in 0..<150 {
                let e = min(1, Float(k) / 70)
                sc.step(touched: true) {
                    sim.moveGrab(target: hit + SIMD3(0, 0.6 * e, 0), rot: HoldWearTests.rotZ(Float.pi / 2 * e))
                    sc.r.play.heldFrame(dt: 1.0 / 60, now: sc.r.clock, grabbing: true, liftHeight: 0.6 * e, sim: sim, brain: sc.r.rig.brain, skinner: sc.r.rig.skinner)
                }
                frame += 1; _ = sc.skin(); at()
            }
            sim.endGrab()
            for _ in 0..<200 {
                sc.step(touched: true) { sc.r.play.heldFrame(dt: 1.0 / 60, now: sc.r.clock, grabbing: false, liftHeight: 0, sim: sim, brain: sc.r.rig.brain, skinner: sc.r.rig.skinner) }
                frame += 1; _ = sc.skin(); at()
            }
            XCTAssertTrue(done, "held frame reached")
        }
        // room minute
        if let t = targets["room"] {
            let lab = SocialTests.Lab(n: 3, positions: SocialTests.starts, quiet: false, seed: 5)
            SocialTests.keep.append(lab)
            for r in lab.rigs { r.brain.shoesWorn = true; r.skinner.legBlendShoes = true }
            var done = false
            for k in 0..<3600 where !done {
                lab.tick(watching: false)
                for r in lab.rigs { r.skinner.jelly.tick(brain: r.brain, sim: r.sim, dt: r.sim.stepDt) }
                if k % 2 == 0 { for r in lab.rigs { r.render() } }
                if k == t.frame {
                    done = true
                    let r = lab.rigs[t.rig]
                    _ = r.dyn.withUnsafeBufferPointer { GameCare.footBeans(brain: r.brain, sim: r.sim, skinner: r.skinner, drawn: $0.baseAddress) }
                    do { try m15Pictures(r, dyn: r.dyn, t: t, to: "\(out)/check4_room1858_drawn_boot.png") } catch { XCTFail("\(error)") }
                }
            }
            XCTAssertTrue(done, "room frame reached")
        }
    }
}
