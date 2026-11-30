//
//  EarsDanceTests.swift
//  The Music Ears cycle (ears-dance-r2, ears-dance-r3): they sway where they stand, walk to the row after 5-8 s, do a named dance on the beat (real foot steps:
//  never sliding, never crossing, the bodies >= 1.2 apart), sway in the row, do the session's other dance, and stop when the music does. A new music session
//  draws a different dance (the shuffle bag), every dance is a fixed 32-beat sequence of >= 3 moves, the dancers stay in step.
//

import XCTest
import simd
@testable import BobV1

@MainActor
final class EarsDanceTests: XCTestCase {
    typealias Room = EarsReactorTests.Room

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

    func testTheySwayWhereTheyStandThenWalkToTheRowAfterTheWait() {
        let room = Room(count: 3); Self.keep.append(room)
        room.reactor.defaults = freshDefaults()
        room.reactor.rowWaitRange = 6...6
        let start = room.rigs.map { GameCare.floorPos($0.brain, $0.sim) }
        let anchor = room.now + 0.2
        room.handle(.musicStarted(EarBeat(bpm: 100, anchor: anchor, strength: 3)))
        var rollMax: Float = 0, drift: Float = 0
        feed(room, bpm: 100, anchor: anchor, seconds: 5.5) {
            for (i, r) in room.rigs.enumerated() {
                rollMax = max(rollMax, abs(r.brain.ears.roll))
                drift = max(drift, simd_distance(GameCare.floorPos(r.brain, r.sim), start[i]))
                XCTAssertTrue(r.brain.held, "a dancer is held")
            }
        }
        XCTAssertEqual(room.reactor.cycle.stage, .inPlace)
        XCTAssertTrue(room.reactor.rows.values.allSatisfy { $0.spot == nil }, "no row yet")
        XCTAssertGreaterThan(rollMax, 0.06, "they sway on the spot")
        XCTAssertLessThan(drift, 0.2, "nobody walks before the wait is over")
        feed(room, bpm: 100, anchor: anchor, seconds: 1.5)
        XCTAssertNotEqual(room.reactor.cycle.stage, .inPlace, "the walk to the row begins after the wait: \(room.reactor.log)")
        XCTAssertTrue(room.reactor.rows.values.contains { $0.spot != nil })
    }

    private func freshDefaults() -> UserDefaults {
        let name = "earsdance-test-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }

    /// The whole cycle for every dance (as the session's first dance, its partner the next) on a tempo that is stepped on every beat (100) and on one stepped every second beat
    /// (150), with one, two and three dancers: dances alternate, every plant is on the beat, the feet never slide or cross, the bodies stay >= 1.2 apart, nothing but the dance
    /// moves them, the dancers plant together, and the music's end puts them back to normal life.
    func testEveryDanceLandsOnTheBeatAndKeepsTheFeetAndBodiesClean() {
        for id in 0..<EarsChoreo.all.count {
            runCycle(bpm: 100, count: 2, session: [id, (id + 1) % EarsChoreo.all.count])
            runCycle(bpm: 150, count: 2, session: [id, (id + 3) % EarsChoreo.all.count])
        }
    }
    func testOneAndThreeDancersKeepTheRowClean() {
        for id in 0..<EarsChoreo.all.count {
            runCycle(bpm: 100, count: 3, session: [id, (id + 2) % EarsChoreo.all.count])
            runCycle(bpm: 120, count: 1, session: [id, (id + 4) % EarsChoreo.all.count])
        }
    }

    private func runCycle(bpm: Float, count: Int, session: [Int], file: StaticString = #filePath, line: UInt = #line) {
        let tag = "[\(EarsChoreo.named(session[0]).name)+\(EarsChoreo.named(session[1]).name) @ \(bpm) BPM x\(count)]"
        let room = Room(count: count); Self.keep.append(room)
        if count == 3 {          // (the headless rig's floor is narrower than the room's: widen it so a row of three can be walked to; the rest of the rig is the game's)
            for r in room.rigs { r.brain.wanderRect = (SIMD2(-2.8, -1), SIMD2(2.8, 4)); r.brain.wanderRectWide = r.brain.wanderRect; r.brain.resolve = { p, _ in p } }
        }
        room.reactor.defaults = freshDefaults()
        room.reactor.pinnedSession = session
        room.reactor.rowWaitRange = 5...5
        let anchor = room.now + 0.2, period = 60.0 / Double(bpm)
        room.handle(.musicStarted(EarBeat(bpm: bpm, anchor: anchor, strength: 3)))
        var danced: [Int] = []
        var plants: [Double] = [], minBody = Float.infinity, minFeet = Float.infinity, slide: Float = 0, heldAlways = true
        var perDancer: [[Double]] = Array(repeating: [], count: count)
        var prevPos: [[SIMD2<Float>]] = room.rigs.map { $0.brain.feet.pos }
        var prevSwing: [(Bool, Int)] = room.rigs.map { _ in (false, 0) }
        var prevStage = EarsReactor.Cycle.Stage.inPlace
        var maxOff: Float = 0
        var prevPhase = [GaitDriver.Phase](repeating: .idle, count: count), prevSpin = [Bool](repeating: false, count: count)
        var landedAt = [Double](repeating: -1, count: count), prevDriveOn = [Bool](repeating: false, count: count)
        var footGap: Float = 0, firstRoutineEvents = 0, firstRoutineLastHop = [6, 6], firstRoutineEvery = 1
        feed(room, bpm: bpm, anchor: anchor, seconds: 100) {
            let c = room.reactor.cycle
            if c.stage == .routine, prevStage != .routine { danced.append(c.dance.id) }
            if c.stage == .routine { firstRoutineLastHop = c.lastHop; firstRoutineEvery = c.every }
            if prevStage == .routine, c.stage != .routine, c.routines == 1 { firstRoutineEvents = room.reactor.events[0] ?? 0 }
            prevStage = c.stage
            let ps = room.rigs.map { GameCare.floorPos($0.brain, $0.sim) }
            if room.reactor.rows.values.allSatisfy({ $0.spot != nil }), c.stage != .inPlace, c.stage != .toRow {
                for i in 0..<ps.count { for j in (i + 1)..<ps.count { minBody = min(minBody, simd_distance(ps[i], ps[j])) } }
            }
            for (i, r) in room.rigs.enumerated() {
                let b = r.brain
                heldAlways = heldAlways && b.held
                var event = false
                if c.stage == .routine {
                    // (an air move: a landing; a turn: its start; both on the beat. A foot step's plant is counted below)
                    if prevPhase[i] != .land, b.gait.phase == .land, case .hopPlay = b.script { event = true; landedAt[i] = room.now }
                    let spinning: Bool = { if case .spin = b.script { return true } else { return false } }()
                    if spinning, !prevSpin[i] { event = true }
                    prevSpin[i] = spinning
                    if landedAt[i] > 0, room.now >= landedAt[i] + 0.06, room.now < landedAt[i] + 0.08 { r.render(); footGap = max(footGap, r.renderedFootGap(0), r.renderedFootGap(1)); landedAt[i] = -1 }
                }
                prevPhase[i] = b.gait.phase
                if event { perDancer[i].append(room.now); if i == 0 { plants.append(room.now) } }
                if c.stage == .routine, b.danceDrive != nil, b.feetInit {
                    // feet: never crossed (seen from the body), a planted foot never moves
                    let d = rotXZ(b.feet.pos[1] - b.feet.pos[0], -b.yaw).x
                    minFeet = min(minFeet, d)
                    for f in 0..<2 where prevDriveOn[i] && !(prevSwing[i].0 && prevSwing[i].1 == f) && !(b.feet.swinging && b.feet.side == f) {          // (not the first tick after the stepping restarts after a hop: the feet are set under the body then)
                        slide = max(slide, simd_distance(b.feet.pos[f], prevPos[i][f]))
                    }
                    if prevSwing[i].0, !b.feet.swinging { perDancer[i].append(room.now); if i == 0 { plants.append(room.now) } }
                    maxOff = max(maxOff, simd_distance(ps[i], room.reactor.rows[i]?.spot ?? ps[i]))
                }
                prevPos[i] = b.feet.pos; prevSwing[i] = (b.feet.swinging, b.feet.side); prevDriveOn[i] = b.danceDrive != nil && b.feetInit
            }
        }
        XCTAssertGreaterThanOrEqual(danced.count, 2, "\(tag): two dances in 100 s: \(room.reactor.log)", file: file, line: line)
        if danced.count >= 2 {
            XCTAssertEqual(danced[0], session[0], "\(tag) the session's dance first", file: file, line: line)
            XCTAssertEqual(danced[1], session[1], "\(tag) then its partner", file: file, line: line)
            XCTAssertNotEqual(danced[0], danced[1], file: file, line: line)
        }
        XCTAssertTrue(heldAlways, "\(tag) held covers the whole dance", file: file, line: line)
        XCTAssertGreaterThanOrEqual(minBody, 1.2, "\(tag) bodies stay apart", file: file, line: line)
        XCTAssertGreaterThan(minFeet, 0.15, "\(tag) the feet never cross", file: file, line: line)
        XCTAssertLessThan(slide, 0.002, "\(tag) a planted foot never slides", file: file, line: line)
        XCTAssertLessThan(maxOff, 0.85, "\(tag) nobody walks out of the row", file: file, line: line)
        XCTAssertTrue(room.reactor.skips.isEmpty, "\(tag) no beat was too late for: \(room.reactor.skips)", file: file, line: line)
        XCTAssertLessThan(footGap, 0.03, "\(tag) the soles are on the floor at the landing", file: file, line: line)
        // no beat skipped: the first dance's events (foot plants, landings, spin starts) are exactly the ones its phrases have
        if danced.count >= 1 {
            let ch = EarsChoreo.named(danced[0])
            var expect = 0
            for (pi, m) in ch.moves.enumerated() {
                switch m.family {
                case .ground: expect += 8 / firstRoutineEvery
                case .turn: expect += 2
                case .air:
                    let nextFam: EarsMove.Family = pi + 1 < ch.moves.count ? ch.moves[pi + 1].family : .air
                    let maxK = nextFam == .air ? 7 : firstRoutineLastHop[nextFam == .ground ? 0 : 1]
                    expect += maxK / firstRoutineEvery + 1
                }
            }
            // (every beat of the dance has its event; the stepping's own restart may add one: never fewer)
            XCTAssertGreaterThanOrEqual(firstRoutineEvents, expect, "\(tag) no beat of the first dance skipped (events \(firstRoutineEvents) of \(expect))", file: file, line: line)
            XCTAssertLessThanOrEqual(firstRoutineEvents, expect + 2, "\(tag) no extra events (\(firstRoutineEvents) of \(expect))", file: file, line: line)
        }
        // the plants land on the beat grid (the clock's lock follows the grid: within 60 ms; one plant is a foot)
        XCTAssertGreaterThan(plants.count, 30, "\(tag) steps were taken", file: file, line: line)
        var late = 0, errs: [Double] = []
        for t in plants {
            let k = ((t - anchor) / period).rounded()
            let e = t - (anchor + k * period)
            errs.append(abs(e) * 1000)
            if abs(e) > 0.06 { late += 1 }
        }
        errs.sort()
        NSLog("BEATSTATS %@ plants=%d median=%.0f ms p95=%.0f ms max=%.0f ms", tag, errs.count, errs.isEmpty ? 0 : errs[errs.count / 2], errs.isEmpty ? 0 : errs[Int(Double(errs.count) * 0.95) - 1], errs.last ?? 0)
        XCTAssertLessThanOrEqual(Double(late) / Double(max(plants.count, 1)), 0.05, "\(tag) \(late) of \(plants.count) plants off the beat", file: file, line: line)
        // the dancers plant together: the k-th plant of every dancer within 50 ms of the first dancer's
        if count > 1 {
            var apart = 0, total = 0
            for d in 1..<count {
                for k in 0..<min(perDancer[0].count, perDancer[d].count) { total += 1; if abs(perDancer[d][k] - perDancer[0][k]) > 0.05 { apart += 1 } }
            }
            XCTAssertLessThanOrEqual(Double(apart) / Double(max(total, 1)), 0.03, "\(tag) \(apart) of \(total) plants not together", file: file, line: line)
        }
        // the music stops: everything back to normal life
        room.handle(.musicStopped)
        room.run(EarsDance.tail + 3)
        XCTAssertFalse(room.reactor.isDancing, file: file, line: line)
        for r in room.rigs {
            XCTAssertNil(r.brain.danceDrive, file: file, line: line); XCTAssertFalse(r.brain.ears.dancing, file: file, line: line); XCTAssertTrue(r.brain.ears.isNeutral, file: file, line: line)
            if case .stepInPlace = r.brain.script { XCTFail("still stepping") }
        }
    }

    // MARK: the dances (pure)

    /// Every dance: 32 beats, 3 or more different moves of 4 or 8 beats, the last one faces the front; at either step rate the body returns to its mark and the front.
    func testEachDancesStepSequenceIsFixedAndNetsZero() {
        XCTAssertEqual(EarsChoreo.all.count, 6)
        XCTAssertEqual(Set(EarsChoreo.all.map(\.name)).count, 6, "six named dances")
        XCTAssertEqual(Set(EarsChoreo.all.map(\.moves)).count, 6, "six different sequences")
        XCTAssertEqual(Set(EarsChoreo.all.flatMap(\.moves)), Set(EarsMove.allCases), "every move is in a dance")
        for ch in EarsChoreo.all {
            XCTAssertEqual(ch.beats, 32, ch.name)
            XCTAssertGreaterThanOrEqual(Set(ch.moves).count, 3, "\(ch.name): >= 3 distinct moves")
            for m in ch.moves { XCTAssertEqual(m.beats, 8, "\(ch.name) \(m.title): 8-count phrases") }
            XCTAssertEqual(ch.moves.count, 4, "\(ch.name): four 8-count phrases")
            for every in [1, 2] {
                var off = SIMD2<Float>.zero, yaw: Float = 0, maxOff: Float = 0
                var seq: [String] = []
                for n in 0..<(32 / every) {
                    let (m, k) = ch.at(beat: n * every)
                    seq.append(m.title)
                    guard m.family == .ground else { off = .zero; yaw = 0; continue }          // (air and turn moves are on the spot: they bring the body back to its mark)
                    let ctx = EarsStepCtx(st: 0.5, off: off, yaw: yaw, n: n, every: every)
                    let (sp, _) = EarsMove.spec(m, k: k, ctx: ctx)
                    XCTAssertEqual(sp.side, n % 2, "\(ch.name) the feet alternate")
                    if k >= every, k + every < 8 { XCTAssertGreaterThanOrEqual(simd_length(sp.rootD), EarsMove.shift - 0.01, "\(ch.name) \(m.title) beat \(k): the body is commanded 0.58 u a step (0.34 u seen)") }
                    off += sp.rootD; yaw = wrapAngle(yaw + max(-ShowDancePlan.maxStepTurn, min(ShowDancePlan.maxStepTurn, sp.dyaw)))
                    maxOff = max(maxOff, simd_length(off))
                }
                XCTAssertLessThan(maxOff, 0.62, "\(ch.name) @every \(every): the swing stays in the row's slack")
                XCTAssertLessThan(abs(yaw), 0.3, "\(ch.name) @every \(every): facing the front")
                var again: [String] = []
                for n in 0..<(32 / every) { again.append(ch.at(beat: n * every).move.title) }
                XCTAssertEqual(seq, again)
            }
        }
    }

    /// The air hop: 0.30 u, a hop's air time within the beat, a short crouch before it; and the rests that keep the landing clear of the next phrase.
    func testTheHopFitsTheBeat() {
        for bpm: Double in [75, 100, 120, 140] {
            let beat = 60 / bpm
            for every in 1...2 where !(every == 1 && beat < 0.42) {
                let period = beat * Double(every)
                let lead = EarsAir.lead(period: period)
                XCTAssertLessThan(lead + 0.09, period + 0.0001, "bpm \(bpm): the hop leaves room for the previous step to end")
                XCTAssertGreaterThanOrEqual(EarsAir.air(period: period), 0.28)
                let st = min(period / 1.08, 0.75)
                let lh = EarsAir.lastHop(beatSec: beat, nextLead: 0.8 * st)
                XCTAssertGreaterThanOrEqual(lh, 3, "bpm \(bpm) every \(every): most of the phrase hops")
                XCTAssertLessThanOrEqual(Double(lh) * beat + EarsAir.landBusy + 0.05, 8 * beat - 0.8 * st + 0.0001, "the landing is over before the next phrase's first step")
            }
        }
        XCTAssertGreaterThanOrEqual(EarsAir.apex, 0.30)
    }

    // MARK: sessions

    /// The shuffle bag: every dance before any twice, the first of a new bag never the last, the pair never the same, and it survives a relaunch.
    func testTheBagNeverRepeatsAndSurvivesALaunch() {
        let d = freshDefaults()
        var g = SystemRandomNumberGenerator()
        var firsts: [Int] = [], seen: [Int] = []
        for s in 0..<60 {
            var bag = EarsDanceBag.load(d)          // (a new launch each time)
            let before = bag.last
            let (a, b) = bag.session(using: &g)
            bag.save(d)
            XCTAssertNotEqual(a, b)
            if let l = before.first { XCTAssertNotEqual(a, l, "session \(s): a different dance from the last") }
            if !before.isEmpty { XCTAssertFalse(before.contains(a), "session \(s): not the last pair either") }
            firsts.append(a); seen += [a, b]
        }
        XCTAssertEqual(Set(seen).count, 6, "all six come up")
        // every dance once before any twice: each window of six draws (in order) holds six different ones from a bag boundary: check counts stay level
        var counts = [Int](repeating: 0, count: 6)
        for x in seen { counts[x] += 1 }
        XCTAssertLessThanOrEqual((counts.max() ?? 0) - (counts.min() ?? 0), 2, "the bag keeps them level: \(counts)")
        XCTAssertEqual(EarsDanceBag.load(d).last.count, 2)
    }

    /// Two music sessions in a row (the music stops, the dance ends, the music starts again) pick different dances; a restart inside the 2.5 s tail is the same session.
    func testEachNewMusicSessionPicksADifferentDance() {
        let room = Room(count: 2); Self.keep.append(room)
        room.reactor.defaults = freshDefaults()
        var picks: [[Int]] = []
        for s in 0..<9 {
            room.handle(.musicStarted(EarBeat(bpm: 100, anchor: room.now, strength: 3)))
            XCTAssertTrue(room.reactor.isDancing)
            XCTAssertEqual(room.reactor.sessions.count, s + 1, "one pick per session")
            picks.append(room.reactor.cycle.session)
            room.run(2)
            if s == 3 {          // a blip of silence inside the tail: the same session
                room.handle(.musicStopped); room.run(1); room.handle(.musicStarted(EarBeat(bpm: 100, anchor: room.now, strength: 3)))
                XCTAssertEqual(room.reactor.sessions.count, s + 1, "the tail's restart is the same session")
            }
            room.handle(.musicStopped); room.run(EarsDance.tail + 1)
            XCTAssertFalse(room.reactor.isDancing)
        }
        for s in 1..<picks.count { XCTAssertNotEqual(picks[s][0], picks[s - 1][0], "session \(s) differs from \(s - 1): \(picks)") }
        for p in picks { XCTAssertNotEqual(p[0], p[1]) }
        XCTAssertGreaterThanOrEqual(Set(picks.map { $0[0] }).count, 4, "variety: \(picks)")
    }

    func testClapsAndWhistlesDoNotPullADancerAway() {
        let room = Room(count: 2); Self.keep.append(room)
        room.reactor.defaults = freshDefaults()
        room.handle(.musicStarted(EarBeat(bpm: 100, anchor: room.now, strength: 3)))
        room.run(1)
        room.handle(.heard(.clap)); room.handle(.doubleClap); room.handle(.heard(.whistle)); room.handle(.bang(level: 0.6))
        room.run(4)
        XCTAssertTrue(room.came.isEmpty, "nobody comes while dancing: \(room.came)")
        XCTAssertEqual(room.everyone, 0)
        for i in 0..<2 { XCTAssertNil(room.reactor.anim(of: i)) }
    }

    nonisolated(unsafe) static var keep: [AnyObject] = []
}
