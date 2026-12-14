//
//  ToyCrowdTests.swift (toyfix-r1)
//  A crowded room (nine toys incl. the block stack, the drum, the spinning top) with three Jelmiko, played for a long time over several seeds. Counted every frame:
//    body <-> block stack     a body's circle (0.40) inside the standing stack's footprint or a tumbled / lying block (the drawn boxes)
//    block <-> another toy    a tumbled block's drawn footprint (corners + centre) inside another toy's footprint, or inside a ball
//  TOYCROWD_SECONDS (default 300), TOYCROWD_SEEDS (csv, default 3,5,9), TOYCROWD_OUT (a file for the numbers).
//

import XCTest
import simd
@testable import BobV1

@MainActor
final class ToyCrowdTests: XCTestCase {
    override func setUp() { DecorField.shared.clear(); DecorField.shared.toys = ToyBook(); ToyTuning.settle = 0; GameCamera.configureRoom(count: 3, option: .A, wide: 2); _ = GameCamera.camera(aspect: 440.0 / 956.0) }
    override func tearDown() { DecorField.shared.clear(); DecorField.shared.bodies = []; ToyTuning.settle = 5; GameCamera.configureRoom(count: 1); _ = GameCamera.camera(aspect: 440.0 / 956.0) }

    static let crowd: [DecorKind] = [.blocks, .drum, .spintop, .soccerball, .beachball, .bouncymat, .ball, .yarnball, .plushbear]

    struct Count { var frames = 0, bodyInStack = 0, blockOnToy = 0, tumbles = 0; var minBodyGap: Float = .infinity, minBlockToy: Float = .infinity; var tag = "", tag2 = "" }

    func run(seed: UInt64, seconds: Float) -> Count {
        let n = 3
        let starts: [SIMD2<Float>] = [SIMD2(-1.8, 1.4), SIMD2(-0.2, 1.8), SIMD2(1.4, 1.2)]
        let lab = SocialTests.Lab(n: n, positions: starts, quiet: false, seed: seed)
        ToySweepAuditTests.keep.append(contentsOf: lab.rigs)
        for r in lab.rigs { r.brain.anticsEnabled = true; r.brain.sleepEnabled = true; r.brain.idleMood = .happy }
        var placed: [PlacedDecor] = []
        for k in Self.crowd { if let at = DecorPlacement.findSpot(k, among: placed) { placed.append(PlacedDecor(uid: placed.count + 1, kind: k, x: at.x, z: at.y)) } }
        let f = DecorField.shared
        f.set(placed); f.toys = ToyBook()
        var rng = seed &* 6364136223846793005 &+ 1442695040888963407
        func rnd() -> Float { rng = rng &* 6364136223846793005 &+ 1442695040888963407; return Float(rng >> 40) / Float(1 << 24) }
        var c = Count()
        let kickers: [DecorKind] = [.blocks, .blocks, .ball, .yarnball, .beachball, .drum, .spintop]
        var prevTumbling = false
        for fr in 0..<Int(seconds * 60) {
            f.bodies = lab.rigs.map { (id: $0.brain.steerID, pos: $0.brain.position) }
            lab.tick(watching: false); f.tick(dt: 1.0 / 60)
            if fr % 150 == 60, let i = (0..<n).first(where: { _ in rnd() < 0.5 }) {
                let k = kickers[Int(rnd() * Float(kickers.count)) % kickers.count]
                let b = lab.rigs[i].brain
                if let ik = k.activeInteraction, b.idleState.kind == nil, b.scriptIsNone, b.social == nil, !b.isSleeping { _ = b.decorStart(ik, lab.rigs[i].sim, only: k) }
            }
            guard let foot = f.feet.first(where: { $0.kind == .blocks }), let a = f.anim[foot.uid] else { continue }
            c.frames += 1
            if a.tumbling && !prevTumbling { c.tumbles += 1 }
            prevTumbling = a.tumbling
            let bodies = lab.rigs.map { $0.brain.position }
            var bodyBad = false
            if a.tumbling {
                let boxes = ToySweepAuditTests.blockBoxes(foot, a)
                for bp in bodies { for o in boxes { let g = ToySweepAuditTests.gap(bp, o, r: ToySweepAuditTests.bodyR); if g < c.minBodyGap { c.minBodyGap = g; c.tag = "t\(fr / 60)" }; if g < -0.01 { bodyBad = true } } }
                var onToy = false
                for o in boxes {
                    var pts: [SIMD2<Float>] = [SIMD2(o.c.x, o.c.z)]
                    for sx in [-1, 1] as [Float] { for sz in [-1, 1] as [Float] { let v = o.c + o.ax[0] * (sx * o.h.x) + o.ax[2] * (sz * o.h.z); pts.append(SIMD2(v.x, v.z)) } }
                    for p in pts {
                        for other in f.feet where other.uid != foot.uid {
                            if other.kind == .bouncymat { continue }
                            let d: Float = other.kind.rolls ? simd_distance(p, f.position(other)) - other.kind.rollRadius : other.distance(p)
                            if d < c.minBlockToy { c.minBlockToy = d; c.tag2 = "\(other.kind.rawValue) t\(fr / 60)" }
                            if d < -0.04 { onToy = true }          // (4 cm: a ball rolling onto a lying block for a frame is not a block landed in a toy)
                        }
                    }
                }
                if onToy { c.blockOnToy += 1 }
            } else {
                for bp in bodies { let g = foot.distance(bp) - ToySweepAuditTests.bodyR; if g < c.minBodyGap { c.minBodyGap = g; c.tag = "t\(fr / 60) standing" }; if g < -0.01 { bodyBad = true } }
            }
            if bodyBad { c.bodyInStack += 1 }
        }
        f.clear(); f.toys = ToyBook(); f.bodies = []
        return c
    }

    func testCrowdedRoomBlocks() throws {
        let env = ProcessInfo.processInfo.environment
        let secs = Float(env["TOYCROWD_SECONDS"] ?? "") ?? 300
        let seeds = (env["TOYCROWD_SEEDS"] ?? "3,5,9").split(separator: ",").compactMap { UInt64($0) }
        var lines: [String] = []
        var bodyTotal = 0, toyTotal = 0
        for s in seeds {
            let c = run(seed: s, seconds: secs)
            lines.append("seed \(s): frames \(c.frames) tumbles \(c.tumbles) | body-in-stack frames \(c.bodyInStack) (min gap \(c.minBodyGap) @ \(c.tag)) | block-on-toy frames \(c.blockOnToy) (min \(c.minBlockToy) vs \(c.tag2))")
            bodyTotal += c.bodyInStack; toyTotal += c.blockOnToy
        }
        lines.append("TOTAL body-in-stack \(bodyTotal) block-on-toy \(toyTotal)")
        let text = lines.joined(separator: "\n")
        try? text.write(toFile: env["TOYCROWD_OUT"] ?? "/tmp/toycrowd_out.txt", atomically: true, encoding: .utf8)
        print(text)
        XCTAssertEqual(bodyTotal, 0, "a body stands inside the block stack / a lying block")
        XCTAssertEqual(toyTotal, 0, "a lying block sits inside another toy")
    }
}
