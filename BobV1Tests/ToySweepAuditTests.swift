//
//  ToySweepAuditTests.swift (toy-sweep-r1)
//  "The tumbling blocks passed INTO each other, then the stack re-formed inside his body." Every floor toy, 1...3 Jelmiko at home, played many seeded times
//  (each toy is started for the idle bodies every few seconds, plus whatever they pick on their own), every frame:
//    body <-> DRAWN piece   the body's circle (radius 0.40) never overlaps what is drawn: a tumbling / resting / re-stacked block (the exact drawn pose, boxes),
//                           a rolling ball, a toy's footprint (the walk-on mat and rug are skipped)
//    piece <-> piece        two tumbling blocks never overlap (oriented boxes, SAT); a ball never sinks into a block / the stack
//    the stack coming back  never with a body inside (covered by the first line, the stack is drawn from then on)
//    the play action        every use of a toy does something (a hit / a roll / a tumble / a spin / a bounce), and the drum is struck several times per go
//  Prints the per-toy table (also written to TOYSWEEP_OUT, default /tmp/toysweep_out.txt). TOYSWEEP_SECONDS (default 60), TOYSWEEP_KINDS (csv).
//

import XCTest
import simd
@testable import BobV1

@MainActor
final class ToySweepAuditTests: XCTestCase {
    nonisolated(unsafe) static var keep: [AnyObject] = []
    override func setUp() { DecorField.shared.clear(); DecorField.shared.toys = ToyBook(); ToyTuning.settle = 0; GameCamera.configureRoom(count: 3, option: .A, wide: 2); _ = GameCamera.camera(aspect: 440.0 / 956.0) }
    override func tearDown() { DecorField.shared.clear(); DecorField.shared.bodies = []; ToyTuning.settle = 5; GameCamera.configureRoom(count: 1); _ = GameCamera.camera(aspect: 440.0 / 956.0) }

    static let bodyR: Float = 0.40
    static var kinds: [DecorKind] { ToyAuditTests.shopToys.filter { $0 != .minigoal && !$0.isRetired } }

    // MARK: shapes

    /// Each block's bounds, measured once from the art (the audit's own numbers, not the sim's).
    static let partBounds: [(SIMD3<Float>, SIMD3<Float>)] = (DecorMeshes.loaded[.blocks]?.parts ?? []).map { part in
        var lo = SIMD3<Float>(repeating: .infinity), hi = SIMD3<Float>(repeating: -.infinity)
        for v in part.positions { lo = simd_min(lo, v); hi = simd_max(hi, v) }
        return (lo, hi)
    }

    struct OBB { var c: SIMD3<Float>; var ax: [SIMD3<Float>]; var h: SIMD3<Float> }

    /// The drawn boxes of the tumbling blocks (the exact pose the renderer uses, then the piece's quarter turn).
    static func blockBoxes(_ f: DecorFoot, _ a: DecorAnim) -> [OBB] {
        guard let art = DecorMeshes.loaded[.blocks], a.tumbleT >= 0, !a.blocks.isEmpty else { return [] }
        var out: [OBB] = []
        let sn = a.blocksWorld ? 0 : sinf(f.yaw), cs = a.blocksWorld ? 1 : cosf(f.yaw)          // (tumbling blocks are in the world's frame)
        func turn(_ v: SIMD3<Float>) -> SIMD3<Float> { SIMD3(v.x * cs + v.z * sn, v.y, -v.x * sn + v.z * cs) }
        for (i, part) in art.parts.enumerated() where i < a.blocks.count {
            let (lo, hi) = Self.partBounds[i]
            let d = DecorField.blockDrawn(a, i, pivot: part.pivot)
            let off = (lo + hi) * 0.5 - part.pivot
            let c = SIMD3(f.centre.x, 0, f.centre.y) + turn(d.c + d.q.act(off * d.s))
            out.append(OBB(c: c, ax: [SIMD3<Float>(1, 0, 0), SIMD3(0, 1, 0), SIMD3(0, 0, 1)].map { turn(d.q.act($0)) }, h: (hi - lo) * 0.5 * d.s))
        }
        return out
    }

    /// Separation of two oriented boxes (> 0 apart, < 0 overlapping by that much along the best axis).
    static func separation(_ a: OBB, _ b: OBB) -> Float {
        var axes = a.ax + b.ax
        for i in 0..<3 { for j in 0..<3 { let x = simd_cross(a.ax[i], b.ax[j]); if simd_length(x) > 1e-4 { axes.append(simd_normalize(x)) } } }
        var best = -Float.infinity
        let d = b.c - a.c
        for n in axes {
            let ra = (0..<3).reduce(Float(0)) { $0 + abs(simd_dot(a.ax[$1], n)) * a.h[$1] }
            let rb = (0..<3).reduce(Float(0)) { $0 + abs(simd_dot(b.ax[$1], n)) * b.h[$1] }
            best = max(best, abs(simd_dot(d, n)) - ra - rb)
        }
        return best
    }

    /// Gap from a floor point (a body's circle of radius `r`, as tall as a Jelmiko) to a box's drawn shadow on the floor (negative = overlapping).
    static func gap(_ p: SIMD2<Float>, _ o: OBB, r: Float) -> Float {
        // the body column is a cylinder: box vs cylinder = the 2D distance to the box's shadow (the box is always below a Jelmiko's top)
        var pts: [SIMD2<Float>] = []
        for sx in [-1, 1] as [Float] { for sy in [-1, 1] as [Float] { for sz in [-1, 1] as [Float] {
            let v = o.c + o.ax[0] * (sx * o.h.x) + o.ax[1] * (sy * o.h.y) + o.ax[2] * (sz * o.h.z)
            pts.append(SIMD2(v.x, v.z))
        } } }
        let hull = convexHull(pts)
        return distanceToHull(p, hull) - r
    }
    static func convexHull(_ pts: [SIMD2<Float>]) -> [SIMD2<Float>] {
        let s = pts.sorted { $0.x < $1.x || ($0.x == $1.x && $0.y < $1.y) }
        func cross(_ o: SIMD2<Float>, _ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Float { (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x) }
        var lower: [SIMD2<Float>] = [], upper: [SIMD2<Float>] = []
        for p in s { while lower.count >= 2, cross(lower[lower.count - 2], lower[lower.count - 1], p) <= 0 { lower.removeLast() }; lower.append(p) }
        for p in s.reversed() { while upper.count >= 2, cross(upper[upper.count - 2], upper[upper.count - 1], p) <= 0 { upper.removeLast() }; upper.append(p) }
        lower.removeLast(); upper.removeLast()
        return lower + upper
    }
    static func distanceToHull(_ p: SIMD2<Float>, _ h: [SIMD2<Float>]) -> Float {
        guard h.count >= 3 else { return h.first.map { simd_distance(p, $0) } ?? .infinity }
        var inside = true, best = Float.infinity
        for i in 0..<h.count {
            let a = h[i], b = h[(i + 1) % h.count], e = b - a
            if e.x * (p.y - a.y) - e.y * (p.x - a.x) < 0 { inside = false }
            let t = min(max(simd_dot(p - a, e) / max(simd_dot(e, e), 1e-9), 0), 1)
            best = min(best, simd_distance(p, a + e * t))
        }
        return inside ? -best : best
    }

    // MARK: the run

    struct Report {
        var uses = 0, bodyOverlapFrames = 0, pieceOverlapFrames = 0, frames = 0, hits = 0, usesWithoutAction = 0, tumbles = 0, restacks = 0, restackInBody = 0, moved = 0, thumpsMax = 0
        var minBodyGap: Float = .infinity, minPieceGap: Float = .infinity, worst = "", minBodyTag = "", minPieceTag = ""
    }

    func run(kind: DecorKind, seed: UInt64, seconds: Float, jelmiko n: Int) -> Report {
        let starts: [SIMD2<Float>] = [SIMD2(-1.8, 1.4), SIMD2(-0.2, 1.8), SIMD2(1.4, 1.2)]
        let lab = SocialTests.Lab(n: n, positions: Array(starts.prefix(n)), quiet: false, seed: seed)
        Self.keep.append(contentsOf: lab.rigs)
        for r in lab.rigs { r.brain.anticsEnabled = true; r.brain.sleepEnabled = true; r.brain.idleMood = .happy }
        var placed: [PlacedDecor] = []
        if let at = DecorPlacement.findSpot(kind, among: placed) { placed.append(PlacedDecor(uid: 1, kind: kind, x: at.x, z: at.y)) }
        DecorField.shared.set(placed); DecorField.shared.toys = ToyBook()
        var rep = Report()
        let f = DecorField.shared
        var rng = seed &* 6364136223846793005 &+ 1442695040888963407
        func rnd() -> Float { rng = rng &* 6364136223846793005 &+ 1442695040888963407; return Float(rng >> 40) / Float(1 << 24) }
        var curUID = [Int](repeating: -1, count: n), hitsThisUse = [Int](repeating: 0, count: n), startKick = [Float](repeating: 0, count: n)
        var prevKickT: Float = 99, prevTumble = false, prevPos = SIMD2<Float>.zero, prevSpin: Float = 0, startPos = SIMD2<Float>.zero
        var actThisUse = [Bool](repeating: false, count: n)
        let frames = Int(seconds * 60)
        for fr in 0..<frames {
            f.bodies = lab.rigs.map { (id: $0.brain.steerID, pos: $0.brain.position) }
            lab.tick(watching: false); f.tick(dt: 1.0 / 60)
            let t = Float(fr) / 60
            guard let foot = f.feet.first(where: { $0.kind == kind }), let a = f.anim[foot.uid] else { continue }
            // forced starts: every ~2 s an idle body is asked to go and play with it
            if fr % 120 == 60, let i = (0..<n).first(where: { _ in rnd() < 0.5 }), let ik = kind.activeInteraction {
                let b = lab.rigs[i].brain
                if b.idleState.kind == nil, b.scriptIsNone, b.social == nil, !b.isSleeping { _ = b.decorStart(ik, lab.rigs[i].sim, only: kind) }
            }
            // the play observables
            if a.kickT < prevKickT - 1e-6, prevKickT < 90 || a.kick > 0 { rep.hits += 1; for i in 0..<n where curUID[i] == foot.uid { hitsThisUse[i] += 1; actThisUse[i] = true } }
            prevKickT = a.kickT
            if a.tumbling && !prevTumble { rep.tumbles += 1; for i in 0..<n where curUID[i] == foot.uid { actThisUse[i] = true } }
            if !a.tumbling && prevTumble { rep.restacks += 1 }
            prevTumble = a.tumbling
            let pos = f.position(foot)
            if simd_distance(pos, prevPos) > 0.01 { for i in 0..<n where curUID[i] == foot.uid { actThisUse[i] = true } }
            prevPos = pos
            if a.spin > prevSpin + 1 { for i in 0..<n where curUID[i] == foot.uid { actThisUse[i] = true } }
            prevSpin = a.spin
            for (i, r) in lab.rigs.enumerated() {
                let b = r.brain
                let uid = (b.idleState.kind.map { BlobBrain.decorKinds.contains($0) } ?? false) ? b.idleState.decorUID : -1
                if uid == foot.uid, curUID[i] < 0 { rep.uses += 1; hitsThisUse[i] = 0; actThisUse[i] = false }
                if uid < 0, curUID[i] >= 0 { if !actThisUse[i] { rep.usesWithoutAction += 1 }; rep.thumpsMax = max(rep.thumpsMax, hitsThisUse[i]) }
                curUID[i] = uid
            }
            // geometry
            rep.frames += 1
            let bodies = lab.rigs.map { $0.brain.position }
            var boxes = Self.blockBoxes(foot, a)
            var worstB = Float.infinity
            if kind == .blocks, !boxes.isEmpty {
                for bp in bodies { for o in boxes { worstB = min(worstB, Self.gap(bp, o, r: Self.bodyR)) } }
                for i in 0..<boxes.count { for j in (i + 1)..<boxes.count {
                    let s = Self.separation(boxes[i], boxes[j]); if s < rep.minPieceGap { rep.minPieceGap = s; rep.minPieceTag = String(format: "t%.1f tumbleT %.2f blocks %d/%d restackT %.2f", t, a.tumbleT, i, j, a.restackT) }
                    if s < -0.01 { rep.pieceOverlapFrames += 1; if rep.worst.isEmpty { rep.worst = String(format: "t%.1f blocks %d/%d overlap %.2f", t, i, j, -s) } }
                } }
            } else if kind.rolls {
                for bp in bodies { worstB = min(worstB, simd_distance(bp, pos) - kind.rollRadius - Self.bodyR) }
            } else if foot.spec.height > 0.2 {
                for bp in bodies { worstB = min(worstB, foot.distance(bp) - Self.bodyR) }
            }
            boxes.removeAll()
            if worstB < rep.minBodyGap { rep.minBodyGap = worstB; rep.minBodyTag = String(format: "kicker %d kickAge %.2f vel %.2f,%.2f t%.1f tumbleT %.2f restackT %.2f pos %.2f,%.2f bodies %@ kinds %@", a.kicker, a.kickAge, a.vel.x, a.vel.y, t, a.tumbleT, a.restackT, pos.x, pos.y, bodies.map { String(format: "(%.2f,%.2f)", $0.x, $0.y) }.joined(), lab.rigs.map { "\($0.brain.idleState.kind.map { "\($0)" } ?? "-")" }.joined(separator: ",")) }
            if worstB < -0.01 {
                rep.bodyOverlapFrames += 1
                if rep.worst.isEmpty || !rep.worst.contains("body") { rep.worst += String(format: " | t%.1f body gap %.2f tumbleT %.1f", t, worstB, a.tumbleT) }
            }
            if rep.restacks > 0, !a.tumbling, worstB < -0.01 { rep.restackInBody += 1 }
        }
        f.clear(); f.toys = ToyBook(); f.bodies = []
        return rep
    }

    func testToySweepAudit() throws {
        let env = ProcessInfo.processInfo.environment
        let secs = Float(env["TOYSWEEP_SECONDS"] ?? "") ?? 60
        let only = (env["TOYSWEEP_KINDS"] ?? "").split(separator: ",").map(String.init)
        var lines = ["toy sweep audit, \(secs) s x seeds {3,5,9} x jelmiko {1,2,3}: kinds \(Self.kinds.map(\.rawValue))"]
        var failures: [String] = []
        for kind in Self.kinds where only.isEmpty || only.contains(kind.rawValue) {
            var tot = Report()
            for seed in [3, 5, 9] as [UInt64] { for n in [1, 2, 3] {
                let r = run(kind: kind, seed: seed, seconds: secs, jelmiko: n)
                tot.uses += r.uses; tot.hits += r.hits; tot.usesWithoutAction += r.usesWithoutAction; tot.tumbles += r.tumbles; tot.restacks += r.restacks
                tot.bodyOverlapFrames += r.bodyOverlapFrames; tot.pieceOverlapFrames += r.pieceOverlapFrames; tot.restackInBody += r.restackInBody; tot.frames += r.frames
                tot.thumpsMax = max(tot.thumpsMax, r.thumpsMax)
                if r.minBodyGap < tot.minBodyGap { tot.minBodyGap = r.minBodyGap; tot.minBodyTag = "s\(seed)n\(n) " + r.minBodyTag }
                if r.minPieceGap < tot.minPieceGap { tot.minPieceGap = r.minPieceGap; tot.minPieceTag = "s\(seed)n\(n) " + r.minPieceTag }
                if tot.worst.isEmpty { tot.worst = r.worst }
            } }
            let line = String(format: "%@: uses %d, play actions: hits %d tumbles %d, uses with NO action %d, max hits in one go %d | body-overlap frames %d (min gap %.2f) | piece-overlap frames %d (min sep %.2f) | restacks %d, restack with body inside %d %@",
                              kind.rawValue, tot.uses, tot.hits, tot.tumbles, tot.usesWithoutAction, tot.thumpsMax, tot.bodyOverlapFrames, tot.minBodyGap, tot.pieceOverlapFrames, tot.minPieceGap, tot.restacks, tot.restackInBody, "| minBody@ " + tot.minBodyTag + " | minPiece@ " + tot.minPieceTag)
            lines.append(line)
            if tot.bodyOverlapFrames > 0, kind != .soccerball { failures.append("\(kind.rawValue) body overlap frames \(tot.bodyOverlapFrames)") }
            if tot.pieceOverlapFrames > 0 { failures.append("\(kind.rawValue) piece overlap frames \(tot.pieceOverlapFrames)") }
            if tot.restackInBody > 0 { failures.append("\(kind.rawValue) restack with body inside") }
            // (the soccer ball keeps its own dribble / bump rules (SoccerTuning): its body overlaps are in the table but not asserted here; the mat's bounce is not a kick / boop: no hit to count per go)
            // (a go cut short by sleep / a social moment may end before the kick: a few percent)
            if tot.uses > 0, kind != .bouncymat, Float(tot.usesWithoutAction) > 0.1 * Float(tot.uses) { failures.append("\(kind.rawValue) \(tot.usesWithoutAction) of \(tot.uses) uses did nothing") }
        }
        let text = lines.joined(separator: "\n")
        try? text.write(toFile: env["TOYSWEEP_OUT"] ?? "/tmp/toysweep_out.txt", atomically: true, encoding: .utf8)
        print(text)
        XCTAssertTrue(failures.isEmpty, failures.joined(separator: "; "))
    }
}

/// "They just stared at the drums": a Jelmiko sent to the drum goes up to it, faces it and PLAYS it (several thumps in time), then leaves.
@MainActor
final class DrumPlayTests: XCTestCase {
    override func setUp() { DecorField.shared.clear(); DecorField.shared.toys = ToyBook(); ToyTuning.settle = 0; GameCamera.configureRoom(count: 3, option: .A, wide: 2); _ = GameCamera.camera(aspect: 440.0 / 956.0) }
    override func tearDown() { DecorField.shared.clear(); DecorField.shared.bodies = []; ToyTuning.settle = 5; GameCamera.configureRoom(count: 1); _ = GameCamera.camera(aspect: 440.0 / 956.0) }

    func testAJelmikoPlaysTheDrum() {
        for seed in [3, 5, 9] as [UInt64] {
            let lab = SocialTests.Lab(n: 1, positions: [SIMD2(-1.8, 1.4)], quiet: false, seed: seed)
            ToySweepAuditTests.keep.append(contentsOf: lab.rigs)
            let b = lab.rigs[0].brain
            b.anticsEnabled = false; b.idleMood = .happy
            guard let at = DecorPlacement.findSpot(.drum, among: []) else { return XCTFail("no spot") }
            DecorField.shared.set([PlacedDecor(uid: 1, kind: .drum, x: at.x, z: at.y)]); DecorField.shared.toys = ToyBook()
            for _ in 0..<30 { lab.tick(watching: false); DecorField.shared.tick(dt: 1.0 / 60) }
            var started = false
            for _ in 0..<600 where !started {          // (he may be mid-gesture for a moment: ask again until he sets off)
                DecorField.shared.bodies = [(id: b.steerID, pos: b.position)]
                lab.tick(watching: false); DecorField.shared.tick(dt: 1.0 / 60)
                started = b.idleState.kind == nil && b.scriptIsNone && b.decorStart(.decorBoop, lab.rigs[0].sim, only: .drum)
            }
            XCTAssertTrue(started, "seed \(seed): he sets off for the drum")
            var thumps = 0, prevT: Float = 99, arrivedAt: Float = -1, left: Float = -1, faced: Float = 9
            for fr in 0..<(40 * 60) {
                DecorField.shared.bodies = [(id: b.steerID, pos: b.position)]
                lab.tick(watching: false); DecorField.shared.tick(dt: 1.0 / 60)
                let a = DecorField.shared.anim[1]!
                if a.kickT < prevT - 1e-6, a.kick > 0 { thumps += 1 }
                prevT = a.kickT
                let t = Float(fr) / 60
                if b.idleState.kind == .decorBoop, b.idleState.phase == 1 {
                    if arrivedAt < 0 { arrivedAt = t }
                    let d = at - b.position; var dy = atan2f(d.x, d.y) - b.idleState.goalYaw
                    while dy > .pi { dy -= 2 * .pi }; while dy < -.pi { dy += 2 * .pi }
                    faced = min(faced, abs(dy))
                }
                if arrivedAt >= 0, left < 0, b.idleState.kind != .decorBoop { left = t; break }
            }
            XCTAssertGreaterThan(arrivedAt, 0, "seed \(seed): he arrives and starts to play")
            XCTAssertGreaterThanOrEqual(thumps, 4, "seed \(seed): he drums, not stares (\(thumps) thumps)")
            XCTAssertGreaterThan(left, 0, "seed \(seed): and leaves when he is done")
            XCTAssertLessThan(faced, 0.3, "seed \(seed): facing the drum")
            DecorField.shared.clear()
        }
    }
}

/// The owner's two screenshots, deterministically: the tumbling blocks never pass into each other, and the stack never comes back while a Jelmiko stands there.
@MainActor
final class BlockTumbleTests: XCTestCase {
    override func setUp() { DecorField.shared.clear(); DecorField.shared.toys = ToyBook(); ToyTuning.settle = 0; GameCamera.configureRoom(count: 3, option: .A, wide: 2); _ = GameCamera.camera(aspect: 440.0 / 956.0) }
    override func tearDown() { DecorField.shared.clear(); DecorField.shared.bodies = []; ToyTuning.settle = 5; GameCamera.configureRoom(count: 1); _ = GameCamera.camera(aspect: 440.0 / 956.0) }

    private func place(turns: Int, at: SIMD2<Float> = SIMD2(0.4, 0.8)) -> DecorFoot {
        var p = PlacedDecor(uid: 1, kind: .blocks, x: at.x, z: at.y); p.turns = turns
        DecorField.shared.set([p])
        return DecorField.shared.foot(1)!
    }

    func testTheBlocksNeverPassIntoEachOtherInAnyDirectionOrTurn() {
        var worst = Float.infinity
        for turns in 0..<4 { for k in 0..<4 {
            let foot = place(turns: turns)
            let f = DecorField.shared
            let ang = Float(k) * .pi / 2 + 0.4
            f.tumble(1, direction: SIMD2(sinf(ang), cosf(ang)))
            for _ in 0..<(25 * 60) {
                f.tick(dt: 1.0 / 60)
                guard let a = f.anim[1], a.tumbling else { break }
                let boxes = ToySweepAuditTests.blockBoxes(foot, a)
                for i in 0..<boxes.count { for j in (i + 1)..<boxes.count { worst = min(worst, ToySweepAuditTests.separation(boxes[i], boxes[j])) } }
            }
            f.clear()
        } }
        XCTAssertGreaterThanOrEqual(worst, -0.01, "the blocks never overlap (worst separation \(worst))")
    }

    func testTheStackDoesNotComeBackWhileAJelmikoStandsThereAndThenDoes() {
        let foot = place(turns: 1)
        let f = DecorField.shared
        f.tumble(1, direction: SIMD2(1, 0))
        let near = foot.centre + SIMD2(0.9, 0)          // (he stands by the stack's spot the whole time)
        var sawLying = false, minGap = Float.infinity
        for fr in 0..<(60 * 60) {
            f.bodies = [(id: 1, pos: near)]
            f.tick(dt: 1.0 / 60)
            guard let a = f.anim[1] else { break }
            if a.tumbling { sawLying = true }
            let boxes = ToySweepAuditTests.blockBoxes(foot, a)
            for o in boxes { minGap = min(minGap, ToySweepAuditTests.gap(near, o, r: ToySweepAuditTests.bodyR)) }
            if fr > 30 * 60 { XCTAssertTrue(a.tumbling, "t=\(fr / 60): the stack is not rebuilt with him standing at its spot") }
        }
        XCTAssertTrue(sawLying)
        XCTAssertGreaterThanOrEqual(minGap, -0.01, "no block is ever drawn inside him (\(minGap))")
        f.bodies = []
        for _ in 0..<(5 * 60) { f.tick(dt: 1.0 / 60) }
        XCTAssertFalse(f.anim[1]!.tumbling, "he walked off: the stack is back, whole")
        XCTAssertTrue(f.anim[1]!.blocks.isEmpty)
    }

    func testSomeoneStepsInWhileTheStackIsGrowingAndItShrinksAwayAgain() {
        let foot = place(turns: 0)
        let f = DecorField.shared
        f.tumble(1, direction: SIMD2(0, 1))
        for _ in 0..<(25 * 60) { f.tick(dt: 1.0 / 60); if f.anim[1]!.restackT > 0.6 { break } }
        XCTAssertGreaterThan(f.anim[1]!.restackT, 0.6, "it began to grow")
        f.bodies = [(id: 1, pos: foot.centre + SIMD2(0.3, 0))]          // (a Jelmiko runs onto the spot)
        f.tick(dt: 1.0 / 60)
        XCTAssertTrue(f.anim[1]!.restackBack, "it gives way")
        for _ in 0..<(2 * 60) { f.tick(dt: 1.0 / 60) }
        XCTAssertTrue(f.anim[1]!.tumbling, "still lying: not rebuilt on him")
        XCTAssertLessThan(f.anim[1]!.restackT, 0, "waiting for a clear spot")
    }
}
