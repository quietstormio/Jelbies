//
//  EarsTwoStepTests.swift
//  The Music Ears dance (ears-twostep-r1): ONE move, a two-step side to side on the beat, where they stand: step right, together, step left, together; small steps, in unison.
//    - every dancer plants a foot ON the beat, all of them on the same beat, and nobody leaves the spot (no row, no walk, no hop, no spin)
//    - `ears.dancing` (the music-note bubble) means a foot plants within a couple of beats, in every way a dance can begin (with a beat, with none yet, mid-walk, mid-idle) and
//      the steps come back after a beat was lost
//    - the legs stay attached over a full dance: foot-to-body gap, foot under the body, no stretched foot (the FeetAttachTests numbers), also after the music and after a hard stop
//    - the body shift the eye sees, as a share of the body's height (printed in the log)
//    - the music's end: the step in the air lands, the feet are back at the rest stance, the pose is neutral
//

import XCTest
import simd
@testable import BobV1

@MainActor
final class EarsTwoStepTests: XCTestCase {
    typealias Room = EarsReactorTests.Room
    nonisolated(unsafe) static var keep: [AnyObject] = []

    /// The tracker's estimates every 0.5 s on one grid, like the app's music events.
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

    /// The FeetAttachTests frame metrics over a run, split as that suite splits them: the bean feet and the embedded feet.
    @MainActor private struct Legs {
        var w = FeetAttachTests.FootFrame(soleRise: -.infinity, centreHeight: -.infinity, radius: 0, overlap: -.infinity), frames = 0
        var wc = FeetAttachTests.FootFrame(soleRise: -.infinity, centreHeight: -.infinity, radius: 0, overlap: -.infinity), coreFrames = 0
        /// The planted foot's distance (u; 1 u = 1 m, the game's own scale) from its spot under the body: a foot left behind while the body moves on.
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
            XCTAssertLessThanOrEqual(drag, Legs.maxDrag, "\(name): a planted foot is left \(drag * 100) cm from its place under the body")
        }
        var radius: Float { max(w.radius, wc.radius) }
        static let maxDrag: Float = 0.12          // 12 cm
        var stretch: Float { wc.stretch }
    }

    /// Times (room clock) each foot came down, per dancer.
    private func watchPlants(_ room: Room, into plants: inout [[Double]], prev: inout [Bool]) {
        for (i, r) in room.rigs.enumerated() {
            let sw = r.brain.feet.swinging
            if prev[i], !sw { plants[i].append(room.now) }
            prev[i] = sw
        }
    }

    // MARK: on the beat, in unison, where they stand

    func testEveryDancerPlantsOnTheBeatTogetherAndStaysWhereHeStands() {
        for (bpm, count) in [(Float(100), 3), (Float(120), 2), (Float(150), 1)] {
            let room = Room(count: count); Self.keep.append(room); wide(room)
            let start = room.rigs.map { GameCare.floorPos($0.brain, $0.sim) }
            let anchor = room.now + 0.2
            room.handle(.musicStarted(EarBeat(bpm: bpm, anchor: anchor, strength: 3)))
            var plants = [[Double]](repeating: [], count: count), prev = [Bool](repeating: false, count: count)
            var drift: Float = 0
            feed(room, bpm: bpm, anchor: anchor, seconds: 14) {
                self.watchPlants(room, into: &plants, prev: &prev)
                for (i, r) in room.rigs.enumerated() { drift = max(drift, simd_distance(GameCare.floorPos(r.brain, r.sim), start[i])) }
            }
            let tag = "[\(bpm) BPM x\(count)]"
            let beat = 60.0 / Double(bpm)
            let period = beat * (beat < EarsDance.fastBeat ? 2 : 1)
            for (i, p) in plants.enumerated() {
                XCTAssertGreaterThan(p.count, Int(10 / period), "\(tag) dancer \(i) stepped on nearly every beat: \(p.count) plants; \(room.reactor.log)")
                // (the plant is the foot's landing: `swingFrac` of the step after it left; compare with the nearest beat of the tracker's grid)
                var worst = 0.0
                for t in p.dropFirst(2) { let e = (t - anchor) / beat; worst = max(worst, abs(e - e.rounded()) * beat) }
                XCTAssertLessThan(worst, 0.09, "\(tag) dancer \(i): every plant is on the beat (worst \(Int(worst * 1000)) ms)")
            }
            // in unison: each plant of dancer 0 has a plant of every other dancer within 80 ms
            for i in 1..<max(count, 1) where count > 1 {
                for t in plants[0].dropFirst(2) { XCTAssertTrue(plants[i].contains { abs($0 - t) < 0.08 }, "\(tag) dancer \(i) plants with dancer 0 at \(t)") }
            }
            XCTAssertLessThan(drift, 0.5, "\(tag) nobody walks anywhere: they dance where they stand")
            XCTAssertTrue(room.reactor.skips.isEmpty, "\(tag) no beat was too late for: \(room.reactor.skips)")
            XCTAssertEqual(room.reactor.freed, 0, "\(tag) nobody had to be freed: \(room.reactor.log)")
            XCTAssertFalse(room.reactor.log.contains { $0.hasPrefix("hop") || $0.hasPrefix("spin") || $0.contains("row") }, "no hops, spins or rows: \(room.reactor.log)")
            for r in room.rigs { XCTAssertTrue(r.brain.ears.dancing) }
            // the music's end: the dance tails off, the feet close, the pose is neutral
            room.handle(.musicStopped)
            room.run(EarsDance.tail + 1.2)
            XCTAssertFalse(room.reactor.isDancing)
            for r in room.rigs { XCTAssertTrue(r.brain.ears.isNeutral, "\(tag) pose neutral"); XCTAssertNil(r.brain.danceDrive); XCTAssertFalse(r.brain.feet.swinging) }
        }
    }

    // MARK: the bubble means steps

    /// `ears.dancing` is the music-note bubble: it must never show on a dancer whose feet are not about to plant. Every way a dance can begin.
    func testABubbleAlwaysMeansAFootPlantsWithinTwoBeats() {
        let bpm: Float = 110, period = 60.0 / Double(bpm)
        func firstPlant(_ room: Room, from t0: Double, seconds: Double, rig: Int = 0) -> Double? {
            var prev = false, got: Double?
            room.run(seconds) {
                let sw = room.rigs[rig].brain.feet.swinging
                if prev, !sw, got == nil { got = room.now - t0 }
                prev = sw
            }
            return got
        }
        // a) a beat at once
        do {
            let room = Room(count: 1); Self.keep.append(room); wide(room)
            let a = room.now + 0.1
            room.handle(.musicStarted(EarBeat(bpm: bpm, anchor: a, strength: 3)))
            let t0 = room.now
            let g = firstPlant(room, from: t0, seconds: 6)
            XCTAssertNotNil(g, "beat at once: a foot plants"); if let g { XCTAssertLessThan(g, 2.0 * period + 1.2, "beat at once: first plant after \(g) s") }
        }
        // b) no beat yet (musicStarted(nil)): the clock's slow idle tempo, so he still steps (a bubble never shows on a dancer standing still); the first beat then retimes the steps
        do {
            let room = Room(count: 1); Self.keep.append(room); wide(room)
            room.handle(.musicStarted(nil))
            let g0 = firstPlant(room, from: room.now, seconds: 6)
            XCTAssertNotNil(g0, "no beat yet: a foot plants on the idle tempo"); if let g0 { XCTAssertLessThan(g0, 4.0, "no beat: first plant after \(g0) s") }
            XCTAssertTrue(room.rigs[0].brain.ears.dancing)
            let a = room.now + 0.1
            room.handle(.musicBeat(EarBeat(bpm: bpm, anchor: a, strength: 3)))
            let g = firstPlant(room, from: room.now, seconds: 6)
            XCTAssertNotNil(g, "first beat after none: a foot plants"); if let g { XCTAssertLessThan(g, 2.0 * period + 1.2, "first plant \(g) s after the first beat") }
        }
        // c) the dancer was mid-walk when the music began
        do {
            let room = Room(count: 1); Self.keep.append(room); wide(room)
            room.rigs[0].brain.request(.goTo(room.rigs[0].root + SIMD2(0, 2.0)))
            room.run(0.6)
            let a = room.now + 0.1
            room.handle(.musicStarted(EarBeat(bpm: bpm, anchor: a, strength: 3)))
            var sr: Double?
            var prev = false
            feed(room, bpm: bpm, anchor: a, seconds: 10) {
                let sw = room.rigs[0].brain.feet.swinging
                if prev, !sw, case .stepInPlace = room.rigs[0].brain.script, sr == nil { sr = room.now }
                prev = sw
            }
            XCTAssertNotNil(sr, "mid-walk: a dance step plants; \(room.reactor.log)")
        }
        // d) the dancer was in an idle move
        do {
            let room = Room(count: 1); Self.keep.append(room); wide(room)
            let b = room.rigs[0].brain
            b.idleForced = true; _ = b.idleStart(.bounce, room.rigs[0].sim); b.idleForced = false
            room.run(0.5)
            let a = room.now + 0.1
            room.handle(.musicStarted(EarBeat(bpm: bpm, anchor: a, strength: 3)))
            var got = false, prev = false
            feed(room, bpm: bpm, anchor: a, seconds: 10) {
                let sw = room.rigs[0].brain.feet.swinging
                if prev, !sw { got = true }
                prev = sw
            }
            XCTAssertTrue(got, "mid-idle: a foot plants; \(room.reactor.log)")
        }
    }

    /// A beat lost mid-dance, or the tracker sending no more estimates after the first (the state the owner's phone showed: bubbles up, standing on the rug): the steps go on at the clock's
    /// tempo for as long as the music plays, and a new beat re-times them.
    func testNoMoreBeatEstimatesStillStepsForFortySeconds() {
        let bpm: Float = 120
        for lost in [false, true] {
            let room = Room(count: 2); Self.keep.append(room); wide(room)
            let a = room.now + 0.1
            room.handle(.musicStarted(EarBeat(bpm: bpm, anchor: a, strength: 3)))
            room.run(4)
            if lost { room.handle(.musicBeatLost) }
            var plants = 0, prev = false
            func count() { let sw = room.rigs[0].brain.feet.swinging; if prev, !sw { plants += 1 }; prev = sw }
            room.run(10, each: { })
            plants = 0
            room.run(30, each: count)
            XCTAssertGreaterThan(plants, 40, "lost=\(lost): 30 s on from the last estimate he is still stepping (\(plants) plants of ~60)")
            XCTAssertTrue(room.rigs[0].brain.ears.dancing)
            room.handle(.musicBeat(EarBeat(bpm: bpm, anchor: room.now + 0.05, strength: 3)))
            plants = 0
            room.run(5, each: count)
            XCTAssertGreaterThan(plants, 4, "the beat is back: the steps go on")
            XCTAssertEqual(room.reactor.freed, 0)
        }
    }

    // MARK: the legs

    /// The foot-to-body gap, the foot under the body and the stretch over a full dance, with the rig's real skinning (FeetAttachTests' frame metrics), and what the eye sees.
    func testTheLegsStayAttachedThroughAFullDanceAndAfterIt() {
        let bpm: Float = 110
        let room = Room(count: 1); Self.keep.append(room)
        let r = room.rigs[0]
        let a = room.now + 0.1
        room.handle(.musicStarted(EarBeat(bpm: bpm, anchor: a, strength: 3)))
        var legs = Legs()
        var xs: [Float] = [], roll: Float = 0
        var mark: SIMD2<Float>?
        func watch() {
            legs.add(r)
            if room.now - a > 3 {
                let c = r.sim.bodyPose(iterations: 3).centroid
                if mark == nil { mark = SIMD2(c.x, c.z) }
                xs.append(rotXZ(SIMD2(c.x, c.z) - mark!, -r.brain.yaw).x)
                roll = max(roll, abs(r.brain.roll))
            }
        }
        feed(room, bpm: bpm, anchor: a, seconds: 16, each: watch)
        room.handle(.musicStopped)
        room.run(EarsDance.tail + 1.0, each: watch)
        let h = Float(BobForm.top)
        let swing = (xs.max() ?? 0) - (xs.min() ?? 0)
        let line = String(format: "EARSTWOSTEP legs: %d bean + %d embedded frames, body shift %.3f u (%.0f%% of H=%.2f) peak to peak, lean roll max %.3f, sole rise %.3f / %.3f, foot radius %.3f, stretch %.2f, bean overlap %.3f, embedded overlap %.3f, planted foot at most %.1f cm from its place",
                          legs.frames, legs.coreFrames, swing, 100 * swing / h, h, roll, legs.w.soleRise, legs.wc.soleRise, legs.radius, legs.stretch, legs.w.overlap, legs.wc.overlap, legs.drag * 100)
        MotionLog.write(line); print(line)
        legs.check("ears two-step (full dance + end)")
        XCTAssertGreaterThan(swing / h, 0.10, "the body visibly shifts sideways each step: \(swing / h) of its height")
        XCTAssertLessThan(swing / h, 0.45, "a small shift (\(swing / h))")
        // after the music: both feet on the floor at the rest stance (the gap between them is the stance's own width), nothing swinging
        let b = r.brain
        XCTAssertFalse(b.feet.swinging); XCTAssertFalse(b.feet.active)
        if b.geom.valid {
            let wStance = abs(b.geom.off[1].x - b.geom.off[0].x)
            let sep = rotXZ(b.feet.pos[1] - b.feet.pos[0], -b.yaw).x
            XCTAssertEqual(sep, wStance, accuracy: 0.06, "the feet are back at the rest stance (\(sep) vs \(wStance))")
        }
    }

    /// A hard stop in the middle of the dance (a meal, the close-up, a bath, a reset): the feet are not left splayed.
    func testAHardStopLeavesTheFeetUnderHim() {
        for stop in 0..<4 {
            let room = Room(count: 1); Self.keep.append(room)
            let r = room.rigs[0], b = r.brain
            let a = room.now + 0.1
            room.handle(.musicStarted(EarBeat(bpm: 110, anchor: a, strength: 3)))
            feed(room, bpm: 110, anchor: a, seconds: 6 + Double(stop) * 0.27)          // (a different moment of the four beats each time)
            room.reactor.locks.meal = true
            room.run(2.0)
            XCTAssertFalse(room.reactor.isDancing)
            var legs = Legs()
            room.run(1.5) { legs.add(r) }
            legs.check("ears two-step hard stop \(stop)")
            if b.geom.valid {
                let wStance = abs(b.geom.off[1].x - b.geom.off[0].x)
                let sep = rotXZ(b.feet.pos[1] - b.feet.pos[0], -b.yaw).x
                XCTAssertEqual(sep, wStance, accuracy: 0.12, "hard stop \(stop): feet near the rest stance (\(sep) vs \(wStance))")
            }
        }
    }

    /// The pure step plan: a foot a beat, the body goes right then left, the feet end apart only after the step out.
    func testThePlanIsStepRightTogetherStepLeftTogether() {
        var side: [Int] = [], target: [Float] = [], apart: [Bool] = []
        for p in 0..<4 {
            let (s, a) = EarsTwoStep.spec(phase: p, off: .zero, yaw: 0)
            side.append(s.side); target.append(s.rootD.x); apart.append(a)
        }
        XCTAssertEqual(side, [1, 0, 0, 1], "right foot out, left closes, left foot out, right closes")
        XCTAssertEqual(target, [EarsDance.shift, EarsDance.shift, -EarsDance.shift, -EarsDance.shift])
        XCTAssertEqual(apart, [true, false, true, false])
        XCTAssertEqual(EarsTwoStep.phase(-1), 3); XCTAssertEqual(EarsTwoStep.phase(5), 1)
    }
}
