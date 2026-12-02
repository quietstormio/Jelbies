//
//  EarsDanceThreeTests.swift
//  The third Music Ears dance (ears-dance3-r1, turns ears-turn3-r2): a 32-count cycle. Three eight-count segments of little two-steps, each ending in one 120 degree turn in place (the brain's eased exact
//  pivot, feet together) on its last count, so he faces 120, 240 and then front again; then a full two-step facing front with the big arm moves and claps. The rotation holds the whole cycle. Checks like
//  EarsDanceTwoTests': plants on the beat and in unison at 100 / 120 / 150 BPM with 1-3 dancers, legs attached, no drift over the cycles, the three-way rotation, hard stops at counts all over the cycle.
//

import XCTest
import simd
@testable import BobV1

@MainActor
final class EarsDanceThreeTests: XCTestCase {
    typealias Room = EarsReactorTests.Room
    nonisolated(unsafe) static var keep: [AnyObject] = []

    private func feed(_ room: Room, bpm: Float, anchor: Double, seconds: Double, each: (() -> Void)? = nil) {
        var left = seconds
        while left > 0 {
            let step = min(0.5, left)
            room.run(step, each: each)
            room.handle(.musicBeat(EarBeat(bpm: bpm, anchor: anchor, strength: 3)))
            left -= step
        }
    }
    private func wide(_ room: Room) {
        for r in room.rigs { r.brain.wanderRect = (SIMD2(-2.8, -1), SIMD2(2.8, 4)); r.brain.wanderRectWide = r.brain.wanderRect }
    }
    /// A room whose session starts with dance `first` (0 two-step, 1 the eight-count, 2 this one): the earlier sessions of the rotation are burned.
    private func room(_ n: Int, first: Int) -> Room {
        let r = Room(count: n); Self.keep.append(r); wide(r)
        r.reactor.store = nil
        for _ in 0..<first { r.handle(.musicStarted(nil)); r.handle(.musicStopped); r.run(EarsDance.tail + 2) }
        return r
    }

    @MainActor private struct Legs {
        var w = FeetAttachTests.FootFrame(soleRise: -.infinity, centreHeight: -.infinity, radius: 0, overlap: -.infinity), frames = 0
        var wc = FeetAttachTests.FootFrame(soleRise: -.infinity, centreHeight: -.infinity, radius: 0, overlap: -.infinity), coreFrames = 0
        var drag: Float = 0
        mutating func add(_ r: MotionRig) {
            let b = r.brain
            if b.geom.valid, b.feetInit { for s in 0..<2 where !(b.feet.swinging && b.feet.side == s) { drag = max(drag, simd_distance(b.feet.pos[s], b.position + rotXZ(b.geom.off[s], b.yaw))) } }
            let f = FeetAttachTests.drawnFootFrame(r)
            if r.skinner.beansActive && r.skinner.beanBlend > 0.05 { FeetAttachTests.accumulate(&w, f); frames += 1 }
            else { FeetAttachTests.accumulate(&wc, f); coreFrames += 1 }
        }
        func check(_ name: String) {
            FeetAttachTests.check(name, w, frames: frames)
            FeetAttachTests.check(name + " (embedded foot)", wc, frames: coreFrames, core: true)
            XCTAssertGreaterThan(frames + coreFrames, 20, "\(name): a foot was measured")
            XCTAssertLessThanOrEqual(drag, 0.12, "\(name): a planted foot is left \(drag * 100) cm from its place under the body")
            XCTAssertLessThanOrEqual(radius, 0.40, "\(name): foot radius \(radius)")
        }
        var radius: Float { max(w.radius, wc.radius) }
    }

    private func watchPlants(_ room: Room, into plants: inout [[Double]], prev: inout [Bool]) {
        for (i, r) in room.rigs.enumerated() {
            let sw = r.brain.feet.swinging
            if prev[i], !sw { plants[i].append(room.now) }
            prev[i] = sw
        }
    }
    private func spinning(_ b: BlobBrain) -> Bool { if case .spin = b.script { return true } else { return false } }

    /// What one dancer's turns did: each spin (script `.spin`) is one entry: the heading change over it, the heading against the camera at its end, its start time and length, and the step (k) it was launched as.
    private struct TurnWatch {
        var inSpin = false, startYaw: Float = 0, startT = 0.0, lastYaw: Float = 0, turned: Float = 0, seenLaunch = -1, k = -1, sep: Float = 0
        var turns: [(k: Int, d: Float, cam: Float, t0: Double, secs: Double)] = []
        mutating func add(_ r: MotionRig, id: Int, reactor: EarsReactor, now: Double) {
            let b = r.brain
            let s: Bool = { if case .spin = b.script { return true } else { return false } }()
            if s {
                if !inSpin { inSpin = true; startYaw = b.yaw; lastYaw = b.yaw; turned = 0; startT = now; k = reactor.launched.last(where: { $0.id == id })?.k ?? -1 }
                turned += wrapAngle(b.yaw - lastYaw); lastYaw = b.yaw
                if b.geom.valid, b.feetInit { sep = max(sep, abs(rotXZ(b.feet.pos[1] - b.feet.pos[0], -b.yaw).x)) }
            } else if inSpin {
                inSpin = false
                turns.append((k, turned, wrapAngle(b.yaw - b.faceCameraYaw()), startT, now - startT))
            }
        }
        /// The runs of turns one segment (eight steps) apart.
        var runs: [[(k: Int, d: Float, cam: Float, t0: Double, secs: Double)]] {
            var out: [[(k: Int, d: Float, cam: Float, t0: Double, secs: Double)]] = []
            for t in turns {
                if var l = out.last, l.last!.k == t.k - EarsDanceThree.perSegment { l.append(t); out[out.count - 1] = l } else { out.append([t]) }
            }
            return out
        }
    }

    // MARK: the pure plan

    func testTheCycleIsLittleTwoStepsTurnLittleTwoStepsTurnLittleTwoStepsTurnThenAFullTwoStep() {
        let s = EarsDance.shift, ts = s * EarsDanceThree.turnedShift
        XCTAssertEqual(EarsDanceThree.cycle, 32)
        XCTAssertEqual((0..<32).filter { EarsDanceThree.isTurn($0) }, [7, 15, 23], "three turns, one at the end of each of the first three segments")
        for c in 0..<32 {
            let sp = EarsDanceThree.spec(count: c, off: .zero, yaw: EarsDanceThree.heading(segment: c / 8))
            if EarsDanceThree.isTurn(c) { XCTAssertNil(sp, "count \(c) is a turn: no foot step"); continue }
            let (st, _) = sp!
            XCTAssertLessThanOrEqual(abs(st.rootD.x), s + 1e-6, "no step wider than the two-step's"); XCTAssertLessThanOrEqual(st.peak, 0.09 + 1e-6, "no hop")
            if c / 8 < 3 { XCTAssertLessThanOrEqual(abs(st.rootD.x), ts + 1e-6, "count \(c): little steps while facing away") }
        }
        // a segment: right out, close, left out, close, right out, close, in to the mark (the turn follows on count 7)
        var tx: [Float] = [], apart: [Bool] = []
        for c in 0..<7 { let (st, a) = EarsDanceThree.spec(count: c, off: .zero, yaw: 0)!; tx.append(st.rootD.x); apart.append(a) }
        XCTAssertEqual(tx, [ts, ts, -ts, -ts, ts, ts, 0]); XCTAssertEqual(apart, [true, false, true, false, true, false, false])
        var off = SIMD2<Float>(0.03, -0.02)
        for c in 0..<7 { let (st, _) = EarsDanceThree.spec(count: c, off: off, yaw: 0)!; off += st.rootD }
        XCTAssertEqual(off.x, 0, accuracy: 1e-5); XCTAssertEqual(off.y, 0, accuracy: 1e-5, "the body is on its mark when the turn begins")
        // the last segment is the plain two-step facing front
        for c in 24..<32 { let (st, a) = EarsDanceThree.spec(count: c, off: .zero, yaw: 0)!; let t = EarsTwoStep.spec(phase: c % 4, off: .zero, yaw: 0); XCTAssertEqual(st.rootD, t.spec.rootD); XCTAssertEqual(a, t.apart) }
        // the heading the steps hold: toward the segment's own heading
        for seg in 0..<3 { let h = EarsDanceThree.heading(segment: seg); let (st, _) = EarsDanceThree.spec(count: seg * 8 + 1, off: .zero, yaw: h - 0.3)!; XCTAssertGreaterThan(st.dyaw, 0) }
        // the three turns: 120 degrees each from the heading it should be at, the third ends square to the camera whatever came before
        var yaw: Float = 0
        for c in [7, 15, 23] { let t = EarsDanceThree.turnAngle(count: c, yaw: yaw); XCTAssertEqual(t, 2 * .pi / 3, accuracy: 0.001); yaw = wrapAngle(yaw + t) }
        XCTAssertEqual(yaw, 0, accuracy: 0.001, "three 120 degree turns face the camera again")
        for y in [Float(0.05), -0.08, 2.0] { let t = EarsDanceThree.turnAngle(count: 7, yaw: y); XCTAssertEqual(wrapAngle(y + t), 2 * .pi / 3, accuracy: 0.001) }
        for y in [Float(0.05), 4.1 - 2 * Float.pi, 2.2] { let t = EarsDanceThree.turnAngle(count: 23, yaw: y); XCTAssertEqual(wrapAngle(y + t), 0, accuracy: 0.001, "yaw \(y)") }
        // arms: the arm of the side the body steps toward is up and the other one low; a close brings both in front; a turn has both up
        let r = EarsDanceThree.arms(count: 0), l = EarsDanceThree.arms(count: 2), c1 = EarsDanceThree.arms(count: 1), sp = EarsDanceThree.arms(count: 7)
        XCTAssertGreaterThan(r.el[1] - r.el[0], 0.5); XCTAssertGreaterThan(l.el[0] - l.el[1], 0.5)
        XCTAssertEqual(EarsDanceThree.arms(count: 4).el, r.el); XCTAssertEqual(EarsDanceThree.arms(count: 27).el, c1.el)
        XCTAssertEqual(c1.el[0], c1.el[1]); XCTAssertEqual(c1.sa[0], c1.sa[1]); XCTAssertGreaterThan(c1.sa[0], 0.9)
        XCTAssertEqual(sp.el[0], sp.el[1]); XCTAssertGreaterThanOrEqual(sp.el[0], 0.95); XCTAssertEqual(EarsDanceThree.arms(count: 15).el, sp.el)
        for a in [r, l, c1, sp] { for i in 0..<2 { XCTAssertLessThanOrEqual(a.el[i], 1.15 + 1e-6, "arms up beside the head, never over the face"); XCTAssertLessThanOrEqual(a.sa[i], 1.25) } }
    }

    func testTheRotationGoesRoundThreeDancesAcrossSessionsAndBlocks() {
        for first in 0..<3 {
            var expect: [Int] = [], d = first
            while expect.count < 400 { expect += [Int](repeating: d, count: d == 2 ? EarsDanceThree.cycle : 16); d = (d + 1) % 3 }
            for k in 100..<400 { XCTAssertEqual(EarsDanceTwo.dance(k: k, origin: 100, first: first, blockSteps: 16), expect[k - 100], "first=\(first) k=\(k)") }
            XCTAssertEqual(EarsDanceTwo.dance(k: 99, origin: 100, first: first, blockSteps: 16), first)
            // dance 3 is never handed over part-way: every one of its runs is exactly the whole cycle, and its offset counts 0 ... 31
            for bs in [8, 16] {
                var run = 0
                for k in 100..<500 {
                    let sl = EarsDanceTwo.slot(k: k, origin: 100, first: first, blockSteps: bs)
                    if sl.dance == 2 { XCTAssertEqual(sl.offset, run, "first=\(first) k=\(k)"); run += 1 } else { XCTAssertTrue(run == 0 || run == 32, "dance 3 ran \(run) steps"); run = 0 }
                }
            }
            XCTAssertEqual(EarsDanceTwo.blockSteps(every: 1) % EarsDanceThree.perSegment, 0); XCTAssertEqual(EarsDanceTwo.blockSteps(every: 2) % EarsDanceThree.perSegment, 0)
        }
        let suite = "ears-dance3-\(UUID().uuidString)"
        let ud = UserDefaults(suiteName: suite)!
        defer { ud.removePersistentDomain(forName: suite) }
        let r = EarsReactor(); r.store = ud
        var firsts: [Int] = []
        let rig = MotionRig(game: true); Self.keep.append(rig)
        let jl = [EarsReactor.Jelly(id: 0, brain: rig.brain, sim: rig.sim)]
        var now = 0.0
        for _ in 0..<7 {
            r.handle(.musicStarted(nil), jellies: jl, now: now); firsts.append(r.firstDance)
            r.handle(.musicStopped, jellies: jl, now: now)
            for _ in 0..<Int((EarsDance.tail + 2) * 60) { rig.tick(); now += 1.0 / 60; r.tick(jellies: jl, dt: 1.0 / 60, now: now) }
            XCTAssertFalse(r.isDancing)
        }
        XCTAssertEqual(firsts, [0, 1, 2, 0, 1, 2, 0], "two-step, dance 2, dance 3, then round again")
        XCTAssertEqual(ud.integer(forKey: EarsReactor.firstKey), 1)
    }

    // MARK: in the room

    /// Plants ON the beat and in unison, in place, over 70 beats from dance 3 (then dances 1, 2 and 3 again); each pivot is 120 degrees on its own step, the third ends square to the camera, no net drift.
    func testPlantsOnTheBeatInUnisonTheTurnsAreSquareAndNoDriftAfterSixtyFourBeats() {
        for (bpm, count) in [(Float(100), 2), (Float(150), 1), (Float(120), 2)] {
            let room = room(count, first: 2)
            let start = room.rigs.map { GameCare.floorPos($0.brain, $0.sim) }
            let anchor = room.now + 0.2
            room.handle(.musicStarted(EarBeat(bpm: bpm, anchor: anchor, strength: 3)))
            var plants = [[Double]](repeating: [], count: count), prev = [Bool](repeating: false, count: count)
            var turns = [TurnWatch](repeating: TurnWatch(), count: count)
            var drift: Float = 0
            let beat = 60.0 / Double(bpm)
            let beats = beat < EarsDance.fastBeat ? 200.0 : 140.0          // (two full cycles of dance 3 either way)
            feed(room, bpm: bpm, anchor: anchor, seconds: beat * beats) {
                self.watchPlants(room, into: &plants, prev: &prev)
                for (i, r) in room.rigs.enumerated() { drift = max(drift, simd_distance(GameCare.floorPos(r.brain, r.sim), start[i])); turns[i].add(r, id: i, reactor: room.reactor, now: room.now) }
            }
            let tag = "[\(bpm) BPM x\(count)]"
            let period = beat * (beat < EarsDance.fastBeat ? 2 : 1)
            XCTAssertEqual(room.reactor.firstDance, 2)
            XCTAssertEqual(Set(room.reactor.launched.map { $0.dance }), [0, 1, 2], "\(tag) all three dances were danced")
            for (i, p) in plants.enumerated() {
                XCTAssertGreaterThan(p.count, Int(beat * beats / period * 0.7) - 6, "\(tag) dancer \(i): \(p.count) plants")
                var worst = 0.0
                for t in p.dropFirst(2) { let e = (t - anchor) / beat; worst = max(worst, abs(e - e.rounded()) * beat) }
                XCTAssertLessThan(worst, 0.09, "\(tag) dancer \(i): every plant within 90 ms of the beat (worst \(Int(worst * 1000)) ms)")
            }
            if count > 1 { for i in 1..<count { for t in plants[0].dropFirst(2) { XCTAssertTrue(plants[i].contains { abs($0 - t) < 0.08 }, "\(tag) dancer \(i) plants with dancer 0 at \(t)") } } }
            XCTAssertLessThan(drift, 0.5, "\(tag) they dance where they stand")
            XCTAssertTrue(room.reactor.skips.isEmpty, "\(tag) skips \(room.reactor.skips)")
            XCTAssertEqual(room.reactor.freed, 0)
            XCTAssertFalse(room.reactor.log.contains { $0.hasPrefix("hop") || $0.hasPrefix("spin") })
            // unison: the same dance at the same k, and the switches are 16 beats apart on phrase boundaries, round 2, 0, 1, 2
            for k in Set(room.reactor.launched.map { $0.k }) { XCTAssertEqual(Set(room.reactor.launched.filter { $0.k == k }.map { $0.dance }).count, 1, "\(tag) step \(k): everyone dances the same dance") }
            let seq = Dictionary(grouping: room.reactor.launched, by: { $0.k }).mapValues { $0[0].dance }.sorted { $0.key < $1.key }
            var changes: [Int] = [], order: [Int] = [seq[0].value]
            for i in 1..<seq.count where seq[i].value != seq[i - 1].value { changes.append(seq[i].key); order.append(seq[i].value) }
            let block = EarsDanceTwo.blockSteps(every: beat < EarsDance.fastBeat ? 2 : 1)
            XCTAssertGreaterThanOrEqual(changes.count, 3, "\(tag) it switched: \(changes)")
            for (n, (a, b)) in zip(changes, changes.dropFirst()).enumerated() { XCTAssertEqual(b - a, order[n + 1] == 2 ? EarsDanceThree.cycle : block, "\(tag) a switch every 16 beats, dance 3 holds its whole cycle: \(changes) \(order)") }
            for c in changes { XCTAssertEqual((c - changes[0]) % EarsDanceThree.perSegment, 0, "\(tag) every switch is a whole eight-count phrase from the first full one: \(c)"); XCTAssertEqual(c % 4, 0, "\(tag) and on a two-step boundary: \(c)") }
            XCTAssertEqual(Array(order.prefix(2)), [0, 2], "the two-step lead-in, then dance 3 from the first full phrase")
            for (a, b) in zip(order.dropFirst(), order.dropFirst(2)) { XCTAssertEqual(b, (a + 1) % 3, "\(tag) rotation order \(order)") }
            // the turns: every cycle has three turns of 120 degrees, a segment apart, with little two-steps in between (at least four plants), heading 120, 240 degrees, then square to the camera
            for (i, tw) in turns.enumerated() {
                var runs = tw.runs
                if let l = runs.last, l.count < 3 { runs.removeLast() }          // (the music ended part-way round the last cycle: the face-front after the dance is checked below)
                XCTAssertGreaterThanOrEqual(runs.count, 2, "\(tag) dancer \(i) turned in \(runs.count) cycles")
                var worstCam: Float = 0
                for run in runs {
                    XCTAssertEqual(run.count, 3, "\(tag) dancer \(i): three turns per cycle (\(run.map { $0.k }))")
                    for (n, t) in run.enumerated() {
                        XCTAssertEqual(t.d * 180 / .pi, 120, accuracy: 3, "\(tag) dancer \(i) step \(t.k): a 120 degree turn (\(t.d * 180 / .pi))")
                        XCTAssertLessThan(t.secs, period, "\(tag) a turn fits inside its own step (\(t.secs) s)"); XCTAssertGreaterThan(t.secs, 0.15)
                        let want: Float = [120, -120, 0][min(n, 2)]
                        XCTAssertEqual(wrapAngle(t.cam - want * .pi / 180) * 180 / .pi, 0, accuracy: n == 2 ? 1 : 4, "\(tag) dancer \(i): heading after turn \(n + 1) (\(t.cam * 180 / .pi) deg)")
                    }
                    worstCam = max(worstCam, abs(run[2].cam))
                    for (a, b) in zip(run, run.dropFirst()) {
                        let between = plants[i].filter { $0 > a.t0 + a.secs && $0 < b.t0 }.count
                        XCTAssertGreaterThanOrEqual(between, 4, "\(tag) dancer \(i): little two-steps between the turns (\(between) plants)")
                        XCTAssertLessThan(a.t0 + a.secs, b.t0 - 0.02)
                    }
                }
                if let g = room.rigs[i].brain.geom.valid ? room.rigs[i].brain.geom : nil { XCTAssertLessThanOrEqual(tw.sep, abs(g.off[1].x - g.off[0].x) + 0.06, "\(tag) feet together in the turn") }
                let line = String(format: "EARSDANCETHREE turns %@ dancer %d: %d cycles, first cycle's turns %@ deg, heading after the third at most %.2f deg off the camera", tag, i, runs.count, runs.first.map { $0.map { String(format: "%.1f", $0.d * 180 / .pi) }.joined(separator: "/") } ?? "-", worstCam * 180 / .pi)
                MotionLog.write(line); print(line)
            }
            room.handle(.musicStopped)
            room.run(EarsDance.tail + 1.2)
            for r in room.rigs {
                XCTAssertTrue(r.brain.ears.isNeutral); XCTAssertNil(r.brain.danceDrive); XCTAssertFalse(r.brain.feet.swinging)
                XCTAssertEqual(r.brain.spinRate, 5.5); XCTAssertFalse(r.brain.spinExact); XCTAssertEqual(r.brain.armDirW, 0); XCTAssertFalse(spinning(r.brain))
                XCTAssertLessThan(abs(wrapAngle(r.brain.yaw - r.brain.faceCameraYaw())) * 180 / .pi, 2, "the dance ends facing the camera")
            }
            for (i, r) in room.rigs.enumerated() { XCTAssertLessThan(simd_distance(GameCare.floorPos(r.brain, r.sim), start[i]), 0.2, "\(tag) dancer \(i) ends near where he began") }
        }
    }

    /// The legs over the phrases of every dance order (each of the three first), across the switches and after the music: the FeetAttachTests numbers; the body shift at most the two-step's.
    /// The arms in the same run: stubby (the wave's thumb), body-led at the rest nub, rooted in the body, and clearly moving.
    func testTheLegsAndArmsStayAttachedThroughPhrasesSpinsAndSwitches() {
        for first in 0..<3 {
            let bpm: Float = 110
            let room = room(1, first: first)
            let r = room.rigs[0]
            let a = room.now + 0.1
            room.handle(.musicStarted(EarBeat(bpm: bpm, anchor: a, strength: 3)))
            var legs = Legs(), arms = ArmCapTests.Stat()
            var xs: [Float] = [], zs: [Float] = [], roll: Float = 0
            var elLo: [Float] = [1e9, 1e9], elHi: [Float] = [-1e9, -1e9], tipHi: Float = -1e9, tipLo: Float = 1e9, armFrames = 0
            var mark: SIMD2<Float>?
                        func watch() {
                legs.add(r)
                if r.brain.armG > 0.5 {
                    for si in 0..<2 {
                        let g = r.brain.armLastGeom[si]
                        arms.add(a: SIMD3<Double>(g.a), b: SIMD3<Double>(g.b), rawB: SIMD3<Double>(r.brain.armLastRawTip[si]), r1: Double(g.r1), r2: Double(g.r2), led: r.brain.armShortW >= 0.95)
                        if r.brain.armDirW > 0.5 { let el = (g.b.y - g.a.y); elLo[si] = min(elLo[si], el); elHi[si] = max(elHi[si], el); tipHi = max(tipHi, g.b.y); tipLo = min(tipLo, g.b.y) }
                    }
                    armFrames += 1
                }
                if room.now - a > 3 {
                    let c = r.sim.bodyPose(iterations: 3).centroid
                    if mark == nil { mark = SIMD2(c.x, c.z) }
                    let o = rotXZ(SIMD2(c.x, c.z) - mark!, -r.brain.yaw)
                    xs.append(o.x); zs.append(o.y)
                    roll = max(roll, abs(r.brain.roll))
                }
            }
            feed(room, bpm: bpm, anchor: a, seconds: 60.0 / Double(bpm) * 110, each: watch)          // 110 beats: every dance, a whole cycle of dance 3, the switches
            room.handle(.musicStopped)
            room.run(EarsDance.tail + 1.0, each: watch)
            let h = Float(BobForm.top)
            let swing = (xs.max() ?? 0) - (xs.min() ?? 0), fwd = (zs.max() ?? 0) - (zs.min() ?? 0)
            let line = String(format: "EARSDANCETHREE legs+arms (first=%d): %d bean + %d embedded frames, side shift %.3f u (%.0f%% of H), forward shift %.3f u, lean roll max %.3f, foot radius %.3f, planted foot at most %.1f cm from its place; arms: %d frames, exposed max %.4f (cap %.4f), body-led max %.4f (nub %.4f), root depth min %.3f u, arm elevation (tip - root) %.3f...%.3f / %.3f...%.3f, tip height %.3f...%.3f",
                              first, legs.frames, legs.coreFrames, swing, 100 * swing / h, fwd, roll, legs.radius, legs.drag * 100, armFrames, arms.capMax, ArmCap.maximum, arms.ledMax, ArmCap.restNub, arms.minDepth, elLo[0], elHi[0], elLo[1], elHi[1], tipLo, tipHi)
            MotionLog.write(line); print(line)
            legs.check("ears dance three (phrases + pivots + switches + end), first=\(first)")
            XCTAssertLessThan(swing / h, 0.45); XCTAssertLessThan(fwd / h, 0.45)
            XCTAssertGreaterThan(arms.frames, 100)
            XCTAssertLessThanOrEqual(arms.capMax, ArmCap.maximum * 1.02, "the arms stay stubby (no stretch)")
            XCTAssertLessThanOrEqual(arms.ledMax, ArmCap.restNub * 1.10, "body-led: at or below the rest nub")
            XCTAssertGreaterThanOrEqual(arms.minDepth, 0.015, "the arm base stays buried in the body (never detached)")
            if first == 2 { for si in 0..<2 { XCTAssertGreaterThan(elHi[si] - elLo[si], 0.04, "arm \(si) clearly moves (elevation range \(elHi[si] - elLo[si]))") } }
            let b = r.brain
            XCTAssertFalse(b.feet.swinging); XCTAssertFalse(b.feet.active)
            if b.geom.valid {
                let wStance = abs(b.geom.off[1].x - b.geom.off[0].x)
                let sep = rotXZ(b.feet.pos[1] - b.feet.pos[0], -b.yaw).x
                XCTAssertEqual(sep, wStance, accuracy: 0.06, "feet back at the rest stance (\(sep) vs \(wStance))")
            }
        }
    }

    /// A hard stop at every count of the phrase (counts 5-7: between the turns; he is turned the rest of the way round to face the camera) leaves the feet under him, the defaults back and the arms down.
    func testAHardStopAtAnyCountIncludingMidTurnRestoresEverything() {
        for stop in [0, 5, 6, 7, 8, 11, 14, 15, 16, 21, 22, 23, 24, 31] {
            let room = room(1, first: 2)
            let r = room.rigs[0], b = r.brain
            let a = room.now + 0.1
            room.handle(.musicStarted(EarBeat(bpm: 110, anchor: a, strength: 3)))
            // run until the dancer is at the count asked for in a dance-3 phrase
            var base: Int?
            var reached = false
            var awayMax: Float = 0
            for _ in 0..<(60 * 60) {
                awayMax = max(awayMax, abs(wrapAngle(b.yaw - b.faceCameraYaw())))
                feed(room, bpm: 110, anchor: a, seconds: 1.0 / 60)
                if let l = room.reactor.launched.last(where: { $0.dance == 2 }) {
                    if base == nil { base = room.reactor.launched.first(where: { $0.dance == 2 })?.k }
                    let c = (l.k - (base ?? l.k)) % EarsDanceThree.cycle
                    if c == stop, EarsDanceThree.isTurn(stop) ? self.spinning(b) : b.feet.swinging { reached = true }
                }
                if reached { break }
            }
            XCTAssertTrue(reached, "count \(stop) was reached")
            if (9..<24).contains(stop) && !EarsDanceThree.isTurn(stop) || stop == 15 || stop == 23 { XCTAssertGreaterThan(abs(wrapAngle(b.yaw - b.faceCameraYaw())) * 180 / .pi, 60, "count \(stop): stopped while facing away") }
            room.reactor.locks.meal = true
            room.run(3.5)
            XCTAssertFalse(room.reactor.isDancing)
            XCTAssertFalse(spinning(b), "count \(stop): the turn finished")
            XCTAssertLessThan(abs(wrapAngle(b.yaw - b.faceCameraYaw())) * 180 / .pi, 3, "count \(stop): facing the camera after the stop")
            XCTAssertEqual(b.spinRate, 5.5, "count \(stop)"); XCTAssertFalse(b.spinExact); XCTAssertEqual(b.gait.hopApex, 0.10); XCTAssertEqual(b.gait.hopDuration, 0.26)
            XCTAssertFalse(b.ears.dancing); XCTAssertTrue(b.ears.isNeutral); XCTAssertNil(b.danceDrive); XCTAssertEqual(b.armDirW, 0, "count \(stop): the arms are released")
            var legs = Legs()
            room.run(1.5) { legs.add(r) }
            legs.check("ears dance three hard stop \(stop)")
            if b.geom.valid {
                let wStance = abs(b.geom.off[1].x - b.geom.off[0].x)
                let sep = rotXZ(b.feet.pos[1] - b.feet.pos[0], -b.yaw).x
                XCTAssertEqual(sep, wStance, accuracy: 0.12, "hard stop \(stop): feet near the rest stance")
            }
        }
    }
}
