//
//  EarsDanceTwoTests.swift
//  The second Music Ears dance (ears-dance2-r1): an eight-count phrase (two-step right-left, a step forward and back, a little bounce in place) from the same machinery and the same small
//  steps as the two-step. Checks like the two-step's: plants on the beat and in unison, 1 to 3 dancers at 100 / 120 / 150 BPM, legs attached over a full phrase and across the switch,
//  no drift after 64 beats; plus the alternation between sessions and the switch every 16 beats.
//

import XCTest
import simd
@testable import BobV1

@MainActor
final class EarsDanceTwoTests: XCTestCase {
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
    /// A room whose session starts with the eight-count dance (or the two-step).
    private func room(_ n: Int, first: Int) -> Room {
        let r = Room(count: n); Self.keep.append(r); wide(r)
        r.reactor.store = nil
        if first == 1 { r.handle(.musicStarted(nil)); r.handle(.musicStopped); r.run(EarsDance.tail + 2) }          // (burn the first session: the next one starts with dance 2)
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

    // MARK: the pure plan

    func testThePhraseIsTwoStepForwardBackBounce() {
        var side: [Int] = [], tx: [Float] = [], ty: [Float] = [], apart: [Bool] = []
        for c in 0..<8 {
            let (s, a) = EarsDanceTwo.spec(count: c, off: .zero, yaw: 0)
            side.append(s.side); tx.append(s.rootD.x); ty.append(s.rootD.y); apart.append(a)
            XCTAssertLessThanOrEqual(abs(s.rootD.x), EarsDance.shift + 1e-6); XCTAssertLessThanOrEqual(abs(s.rootD.y), EarsDance.shift + 1e-6)
            XCTAssertLessThanOrEqual(s.peak, 0.09 + 1e-6, "no hop: the foot lift is the two-step's")
        }
        XCTAssertEqual(side, [1, 0, 0, 1, 0, 1, 1, 0])
        let s = EarsDance.shift, f = EarsDanceTwo.forward
        XCTAssertEqual(tx, [s, s, -s, -s, 0, 0, 0, 0])
        XCTAssertEqual(ty, [0, 0, 0, 0, f, 0, 0, 0])
        XCTAssertEqual(apart, [true, false, true, false, true, false, false, false])
        // the phrase brings the body back to its mark: each count aims at an absolute mark, so the offset after count 7 is zero whatever it was before
        var off = SIMD2<Float>(0.03, -0.02)
        for c in 0..<8 { let (sp, _) = EarsDanceTwo.spec(count: c, off: off, yaw: 0); off += sp.rootD }
        XCTAssertEqual(off.x, 0, accuracy: 1e-5); XCTAssertEqual(off.y, 0, accuracy: 1e-5)
        XCTAssertEqual(EarsDanceTwo.count(-1, origin: 0), 7); XCTAssertEqual(EarsDanceTwo.count(11, origin: 4), 7)
    }

    func testTheSwitchEverySixteenBeatsAndTheAlternation() {
        // 16 steps a block on a normal song, 8 on a fast one (16 beats either way)
        XCTAssertEqual(EarsDanceTwo.blockSteps(every: 1), 16); XCTAssertEqual(EarsDanceTwo.blockSteps(every: 2), 8)
        for first in 0..<3 {          // (ears-dance3-r1: three dances go round)
            // (ears-turn3-r2: the two-steps run 16 steps, dance 3 its whole 32-step cycle; the rotation never hands over mid-cycle)
            var expect: [Int] = [], d = first
            while expect.count < 200 { expect += [Int](repeating: d, count: d == 2 ? EarsDanceThree.cycle : 16); d = (d + 1) % 3 }
            for k in 100..<300 {
                XCTAssertEqual(EarsDanceTwo.dance(k: k, origin: 100, first: first, blockSteps: 16), expect[k - 100], "k=\(k)")
                if expect[k - 100] == 2 { XCTAssertEqual(EarsDanceTwo.slot(k: k, origin: 100, first: first, blockSteps: 16).offset, expect[0...(k - 100)].reversed().prefix { $0 == 2 }.count - 1, "k=\(k)") }
            }
            XCTAssertEqual(EarsDanceTwo.dance(k: 97, origin: 100, first: first, blockSteps: 16), first, "before the origin: the first dance")
        }
        // the reactor: two-step first, then the new one next session, and so on (kept in a small UserDefaults key)
        let suite = "ears-dance2-\(UUID().uuidString)"
        let ud = UserDefaults(suiteName: suite)!
        defer { ud.removePersistentDomain(forName: suite) }
        let r = EarsReactor(); r.store = ud
        var firsts: [Int] = []
        let rig = MotionRig(game: true); Self.keep.append(rig)
        let jl = [EarsReactor.Jelly(id: 0, brain: rig.brain, sim: rig.sim)]
        var now = 0.0
        for _ in 0..<6 {
            r.handle(.musicStarted(nil), jellies: jl, now: now); firsts.append(r.firstDance)
            r.handle(.musicStopped, jellies: jl, now: now)
            for _ in 0..<Int((EarsDance.tail + 2) * 60) { rig.tick(); now += 1.0 / 60; r.tick(jellies: jl, dt: 1.0 / 60, now: now) }
            XCTAssertFalse(r.isDancing)
        }
        XCTAssertEqual(firsts, [0, 1, 2, 0, 1, 2], "two-step first, then dance 2, then dance 3, round again")
        XCTAssertEqual(ud.integer(forKey: EarsReactor.firstKey), 0)
    }

    // MARK: in the room

    /// Every dancer plants ON the beat, in unison, in place, over 64 beats of the eight-count dance, then the two-step block after it; no net drift.
    func testPlantsOnTheBeatInUnisonNoDriftAfterSixtyFourBeats() {
        for (bpm, count) in [(Float(100), 3), (Float(120), 2), (Float(150), 1), (Float(120), 3)] {
            let room = room(count, first: 1)
            let start = room.rigs.map { GameCare.floorPos($0.brain, $0.sim) }
            let anchor = room.now + 0.2
            room.handle(.musicStarted(EarBeat(bpm: bpm, anchor: anchor, strength: 3)))
            var plants = [[Double]](repeating: [], count: count), prev = [Bool](repeating: false, count: count)
            var drift: Float = 0
            let beat = 60.0 / Double(bpm)
            feed(room, bpm: bpm, anchor: anchor, seconds: beat * (beat < EarsDance.fastBeat ? 130 : 70)) {          // (a fast song steps every second beat, and dance 3 holds its 32-step cycle: more beats)
                self.watchPlants(room, into: &plants, prev: &prev)
                for (i, r) in room.rigs.enumerated() { drift = max(drift, simd_distance(GameCare.floorPos(r.brain, r.sim), start[i])) }
            }
            let tag = "[\(bpm) BPM x\(count)]"
            let period = beat * (beat < EarsDance.fastBeat ? 2 : 1)
            XCTAssertTrue(room.reactor.launched.contains { $0.dance == 1 } && room.reactor.launched.contains { $0.dance == 0 }, "\(tag) both dances were danced")
            for (i, p) in plants.enumerated() {
                XCTAssertGreaterThan(p.count, Int(beat * 60 / period) - 6, "\(tag) dancer \(i): \(p.count) plants")
                var worst = 0.0
                for t in p.dropFirst(2) { let e = (t - anchor) / beat; worst = max(worst, abs(e - e.rounded()) * beat) }
                XCTAssertLessThan(worst, 0.09, "\(tag) dancer \(i): every plant within 90 ms of the beat (worst \(Int(worst * 1000)) ms)")
            }
            if count > 1 { for i in 1..<count { for t in plants[0].dropFirst(2) { XCTAssertTrue(plants[i].contains { abs($0 - t) < 0.08 }, "\(tag) dancer \(i) plants with dancer 0 at \(t)") } } }
            XCTAssertLessThan(drift, 0.5, "\(tag) they dance where they stand")
            XCTAssertTrue(room.reactor.skips.isEmpty, "\(tag) skips \(room.reactor.skips)")
            XCTAssertEqual(room.reactor.freed, 0)
            XCTAssertFalse(room.reactor.log.contains { $0.hasPrefix("hop") || $0.hasPrefix("spin") })
            // unison across dancers: the same dance and step at the same k
            for k in Set(room.reactor.launched.map { $0.k }) {
                let ds = Set(room.reactor.launched.filter { $0.k == k }.map { $0.dance })
                XCTAssertEqual(ds.count, 1, "\(tag) step \(k): everyone dances the same dance")
            }
            // the switch is at a phrase boundary: dance changes only at (k - origin) % 8 == 0 (i.e. k a multiple of 4 and the run of a dance a multiple of 8 steps), never mid-phrase
            let seq = Dictionary(grouping: room.reactor.launched, by: { $0.k }).mapValues { $0[0].dance }.sorted { $0.key < $1.key }
            var changes: [Int] = []
            for i in 1..<seq.count where seq[i].value != seq[i - 1].value { changes.append(seq[i].key) }
            XCTAssertGreaterThanOrEqual(changes.count, 2, "\(tag) it switched: \(changes)")
            let block = EarsDanceTwo.blockSteps(every: beat < EarsDance.fastBeat ? 2 : 1)
            for (a, b) in zip(changes, changes.dropFirst()) { XCTAssertTrue(b - a == block || b - a == EarsDanceThree.cycle, "\(tag) a switch every 16 beats (\(block) steps), dance 3 holds its \(EarsDanceThree.cycle)-step cycle: \(changes)") }
            for c in changes { XCTAssertEqual(c % 4, 0, "\(tag) switch on a phrase boundary: \(c)") }
            room.handle(.musicStopped)
            room.run(EarsDance.tail + 1.2)
            for r in room.rigs { XCTAssertTrue(r.brain.ears.isNeutral); XCTAssertNil(r.brain.danceDrive); XCTAssertFalse(r.brain.feet.swinging) }
            // back at the stance where they started: no net drift
            for (i, r) in room.rigs.enumerated() { XCTAssertLessThan(simd_distance(GameCare.floorPos(r.brain, r.sim), start[i]), 0.2, "\(tag) dancer \(i) ends near where he began") }
        }
    }

    /// The legs over full phrases of the eight-count dance, across both switches and after the music: the FeetAttachTests numbers; the body shift at most the two-step's.
    func testTheLegsStayAttachedThroughPhrasesAndTheSwitch() {
        for first in 0..<2 {
            let bpm: Float = 110
            let room = room(1, first: first)
            let r = room.rigs[0]
            let a = room.now + 0.1
            room.handle(.musicStarted(EarBeat(bpm: bpm, anchor: a, strength: 3)))
            var legs = Legs()
            var xs: [Float] = [], zs: [Float] = [], roll: Float = 0
            var mark: SIMD2<Float>?
            func watch() {
                legs.add(r)
                if room.now - a > 3 {
                    let c = r.sim.bodyPose(iterations: 3).centroid
                    if mark == nil { mark = SIMD2(c.x, c.z) }
                    let o = rotXZ(SIMD2(c.x, c.z) - mark!, -r.brain.yaw)
                    xs.append(o.x); zs.append(o.y)
                    roll = max(roll, abs(r.brain.roll))
                }
            }
            feed(room, bpm: bpm, anchor: a, seconds: 60.0 / Double(bpm) * 40, each: watch)          // 40 beats: two switches
            room.handle(.musicStopped)
            room.run(EarsDance.tail + 1.0, each: watch)
            let h = Float(BobForm.top)
            let swing = (xs.max() ?? 0) - (xs.min() ?? 0), fwd = (zs.max() ?? 0) - (zs.min() ?? 0)
            let line = String(format: "EARSDANCETWO legs (first=%d): %d bean + %d embedded frames, side shift %.3f u (%.0f%% of H), forward shift %.3f u, lean roll max %.3f, sole rise %.3f / %.3f, foot radius %.3f, stretch %.2f, bean overlap %.3f, embedded overlap %.3f, planted foot at most %.1f cm from its place",
                              first, legs.frames, legs.coreFrames, swing, 100 * swing / h, fwd, roll, legs.w.soleRise, legs.wc.soleRise, legs.radius, legs.wc.stretch, legs.w.overlap, legs.wc.overlap, legs.drag * 100)
            MotionLog.write(line); print(line)
            legs.check("ears dance two (phrases + switch + end), first=\(first)")
            XCTAssertLessThan(swing / h, 0.45); XCTAssertLessThan(fwd / h, 0.45)
            let b = r.brain
            XCTAssertFalse(b.feet.swinging); XCTAssertFalse(b.feet.active)
            if b.geom.valid {
                let wStance = abs(b.geom.off[1].x - b.geom.off[0].x)
                let sep = rotXZ(b.feet.pos[1] - b.feet.pos[0], -b.yaw).x
                XCTAssertEqual(sep, wStance, accuracy: 0.06, "feet back at the rest stance (\(sep) vs \(wStance))")
            }
        }
    }

    /// A hard stop at every count of the eight-count phrase leaves the feet under him.
    func testAHardStopAtAnyCountLeavesTheFeetUnderHim() {
        for stop in 0..<8 {
            let room = room(1, first: 1)
            let r = room.rigs[0], b = r.brain
            let a = room.now + 0.1
            room.handle(.musicStarted(EarBeat(bpm: 110, anchor: a, strength: 3)))
            feed(room, bpm: 110, anchor: a, seconds: 5 + Double(stop) * 0.545)
            room.reactor.locks.meal = true
            room.run(2.0)
            XCTAssertFalse(room.reactor.isDancing)
            var legs = Legs()
            room.run(1.5) { legs.add(r) }
            legs.check("ears dance two hard stop \(stop)")
            if b.geom.valid {
                let wStance = abs(b.geom.off[1].x - b.geom.off[0].x)
                let sep = rotXZ(b.feet.pos[1] - b.feet.pos[0], -b.yaw).x
                XCTAssertEqual(sep, wStance, accuracy: 0.12, "hard stop \(stop): feet near the rest stance")
            }
        }
    }
}
