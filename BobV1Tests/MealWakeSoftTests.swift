//
//  MealWakeSoftTests.swift
//  feed-wake-slow-r1 (the owner 2026-12-12: "When they're sleep and I put out food they need to wake up slowly right now they shoot up quickly").
//  `BlobBrain.softMealWake` is ON by default again: a Feed / Drink tap to a sleeper wakes him the staged way (stir, roll up, yawn, stretch, look), one after another, THEN he walks to the tray.
//  What these pin, on the real care flow (`DiningJellyTests.Room` = GameCare + the stage's per-step order, no mocks):
//    1 a single sleeper called to a meal passes through the soft stages and eats (no tray error, no dropped meal, no stuck `callRunning`);
//    2 three asleep, the group meal: all three eat, one after another;
//    3 one asleep, two awake: all three eat and the awake two are not held back unreasonably;
//    4 a meal call to a Jelmiko who is NOT asleep is exactly what it was (flag on = flag off);
//    5 the morning wake and the voice wake are exactly what they were (same stage timings, flag on = flag off, and the tuning numbers themselves).
//  Every run prints its numbers (`MEALWAKE ...`, sim seconds from the tap): per sleeper the stir, the roll, the stretch, the first step, the first bite.
//

import XCTest
import simd
@testable import BobV1

@MainActor
final class MealWakeSoftTests: XCTestCase {
    nonisolated(unsafe) static var keep: [AnyObject] = []
    private var savedHour: Double?, savedSoft = true, savedPick = DiningSpot.pickOpen, savedSeed: UInt64?
    override func setUp() {
        savedHour = DayClock.shared.forcedHour; DayClock.shared.forcedHour = 12          // (the meal classes follow the real clock otherwise: night rest pulls awake diners to bed after ~20:20)
        savedSoft = BlobBrain.softMealWake; savedPick = DiningSpot.pickOpen; savedSeed = DiningGroup.varianceSeed
        DiningSpot.pickOpen = { $0.min { simd_distance($0, SIMD2(0.6, 1.6)) < simd_distance($1, SIMD2(0.6, 1.6)) } }          // (the home spot of the real app: one scenario per seed)
        DiningGroup.varianceSeed = 11
        RoomLayout.dynamicBoxes = []; GameCamera.configureRoom(count: 3, option: .A, wide: 2); _ = GameCamera.camera(aspect: 440 / 956); SleepOrder.reset()
    }
    override func tearDown() {
        DayClock.shared.forcedHour = savedHour; BlobBrain.softMealWake = savedSoft; DiningSpot.pickOpen = savedPick; DiningGroup.varianceSeed = savedSeed
        RoomLayout.dynamicBoxes = []; GameCamera.configureRoom(count: 1); _ = GameCamera.camera(aspect: 440.0 / 956.0); SleepOrder.reset()
    }
    private let dt: Float = 1.0 / 60
    private func f(_ v: Float?) -> String { v.map { String(format: "%.2f", $0) } ?? "nil" }
    private func say(_ line: String) { MotionLog.write(line); print(line) }

    // MARK: the room

    /// Seeded floor points for `n` Jelmiko: at least 1.7 apart, from the back wall to just short of the tray's home spot (some end up in front of the tray's line, some close to it), so each seed is its own layout.
    private static func spread(seed: UInt64, n: Int) -> [SIMD2<Float>] {
        var x = seed &* 6364136223846793005 &+ 1442695040888963407
        func rnd() -> Float { x = x &* 6364136223846793005 &+ 1442695040888963407; return Float((x >> 40) & 0xFFFF) / 65535 }
        var pts: [SIMD2<Float>] = [], tries = 0
        while pts.count < n, tries < 20000 {
            tries += 1
            let p = SIMD2<Float>(-2.1 + 4.2 * rnd(), -1.7 + 3.2 * rnd())
            if pts.allSatisfy({ simd_distance($0, p) >= (tries < 3000 ? 1.9 : 1.6) }) { pts.append(p) }
        }
        precondition(pts.count == n, "no layout for seed \(seed)")
        return pts
    }

    /// `n` Jelmiko at home on the real care flow, put down at seed-dependent spots; `asleep` lie down for the night (as the Bedtime button does) and have settled when this returns; the rest stand awake and still.
    private func room(n: Int, asleep: [Int], seed: UInt64, scatter: Bool = true) -> DiningJellyTests.Room {
        SleepOrder.reset()
        let r = DiningJellyTests.Room(count: n)
        Self.keep.append(r.care); Self.keep.append(contentsOf: r.actors)
        for (i, a) in r.actors.enumerated() { a.brain!.seed = seed &* 2_000_006 &+ UInt64(i) &* 2 &+ 1 }          // (odd and distinct per Jelmiko: the brain's setter ORs in 1)
        if n > 1 { Self.keep.append(SocialRoster.link(r.actors.map { $0.brain! })) }          // (the stage's own wiring: `socialOthers`, so the wake's slot lags see each other and the sleepers wake one after another)
        if scatter {
            for (i, p) in Self.spread(seed: seed, n: n).enumerated() {
                let a = r.actors[i], b = a.brain!
                b.abortScript(a.sim, a.skinner); b.restTimer = 1e6
                a.sim.teleport(toXZ: p)
                for _ in 0..<120 { a.sim.step() }
                b.currentPose(a.sim)
            }
        }
        for i in asleep {
            let b = r.actors[i].brain!
            b.sleepEnabled = true; b.watching = true
            b.idleNight = 1; b.idleDeepNight = 1
            b.idleState.cooldown = 0; b.restTimer = 0.5; b.socialBook.cooldown = 1e6
        }
        r.run(2)
        NightRestTuning.sendToBed(asleep.map { r.actors[$0].brain! })
        r.run(45) { asleep.allSatisfy { r.actors[$0].brain!.isNapping } }
        r.run(1)
        for a in r.actors { a.brain!.autonomy = false }
        for i in asleep { r.actors[i].brain!.idleNight = 0; r.actors[i].brain!.idleDeepNight = 0 }          // (as the lab tests do: nobody goes back to bed on his own while the meal runs)
        SleepOrder.reset()
        return r
    }

    struct Mark { var call: Float?, stir: Float?, roll: Float?, stretch: Float?, up: Float?, step: Float?, eat: Float? }
    struct Run {
        var marks: [Int: Mark] = [:]
        var tray: Float?, end: Float?, popReason = "", inBox = 0
        var notices: [String] = [], gaveUp = false, callRunning = false, left = 0
        var ate: [Int: Bool] = [:], gain: [Int: Float] = [:]
    }

    /// Taps Feed (`jelly` nil = nobody singled out: the group meal), runs the real flow until the tray is gone (or `maxT` s), and notes for each watched Jelmiko when (sim seconds from the tap) he stirred, rolled,
    /// stretched, stood up, took his first step and took his first bite.
    private func meal(_ r: DiningJellyTests.Room, jelly: Int?, watch: [Int], maxT: Float = 100) -> Run {
        let before = r.actors.indices.map { r.level($0) }
        for a in r.actors { r.sawEating[a.id] = false }
        var res = Run()
        for id in watch { res.marks[id] = Mark() }
        let t0 = r.t
        r.care.feed(jelly: jelly)
        while r.t - t0 < maxT {
            r.tick()
            let t = r.t - t0
            if res.tray == nil, r.care.dining.isPresent { res.tray = t; res.popReason = r.care.group.isActive ? r.care.group.popReason : "single" }
            res.inBox = max(res.inBox, r.care.group.inBoxTicks)
            if let n = r.care.notice, !res.notices.contains(n) { res.notices.append(n) }
            if r.care.group.gaveUp { res.gaveUp = true }
            for id in watch {
                let b = r.actors[id].brain!
                var m = res.marks[id]!
                if m.call == nil, b.mealWaking { m.call = t }
                if b.idleState.kind == .sleep {
                    if m.stir == nil, b.sleep.stage == 3, b.sleep.stirT >= 0, b.sleep.stirStarted { m.stir = t }
                    if m.roll == nil, b.sleep.stage == 4 { m.roll = t }
                    if m.stretch == nil, b.sleep.stage == 5 { m.stretch = t }
                } else if m.up == nil { m.up = t }
                if m.step == nil, b.activity == .walking { m.step = t }
                if m.eat == nil, b.activity == .eating || b.activity == .drinking { m.eat = t }
                res.marks[id] = m
            }
            if t > 1, !r.care.trayOut { res.end = t; break }
        }
        r.run(2)          // (the end of the sitting: callRunning and the last notice settle)
        res.callRunning = r.care.callRunning
        res.left = r.actors.filter { $0.brain!.mealWaking }.count
        for a in r.actors { res.ate[a.id] = r.sawEating[a.id]; res.gain[a.id] = r.level(a.id) - before[a.id] }
        return res
    }

    private func line(_ tag: String, seed: UInt64, _ res: Run, ids: [Int]) -> String {
        let per = ids.map { id -> String in
            let m = res.marks[id] ?? Mark()
            return "j\(id)[call \(f(m.call)) stir \(f(m.stir)) roll \(f(m.roll)) stretch \(f(m.stretch)) up \(f(m.up)) step \(f(m.step)) bite \(f(m.eat))]"
        }.joined(separator: " ")
        return "MEALWAKE \(tag) seed \(seed) tray \(f(res.tray)) by \(res.popReason) end \(f(res.end)) inBox \(res.inBox) \(per) notices \(res.notices) gaveUp \(res.gaveUp) callRunning \(res.callRunning)"
    }

    /// What a good meal looks like for everybody who asked for one: eats, the tray goes, no message, nothing left set.
    private func assertFed(_ res: Run, ids: [Int], _ what: String) {
        for id in ids {
            XCTAssertEqual(res.ate[id], true, "\(what): j\(id) ate")
            XCTAssertGreaterThan(res.gain[id] ?? 0, 0.2, "\(what): j\(id)'s hunger went up")
        }
        XCTAssertNotNil(res.end, "\(what): the meal ended before the cap")
        XCTAssertTrue(res.notices.isEmpty, "\(what): no tray message \(res.notices)")
        XCTAssertFalse(res.gaveUp, "\(what): the group did not give up")
        XCTAssertEqual(res.inBox, 0, "\(what): the tray never came out on a body / nobody walked through it")
        XCTAssertFalse(res.callRunning, "\(what): callRunning is not left set")
        XCTAssertEqual(res.left, 0, "\(what): nobody left in mealWaking")
    }

    /// The soft wake as it shows: a stir, then a roll up, then the stretch, in that order, and the first step only once he is up (not a snap: the whole thing is seconds, not a blink).
    private func assertSoft(_ m: Mark, _ what: String) {
        guard let call = m.call, let stir = m.stir, let roll = m.roll, let stretch = m.stretch, let up = m.up else { return XCTFail("\(what): the wake showed no call / stir / roll / stretch / stand: \(m)") }
        XCTAssertLessThan(stir, roll, "\(what): stir before roll"); XCTAssertLessThan(roll, stretch, "\(what): roll before stretch"); XCTAssertLessThan(stretch, up, "\(what): stretch before standing")
        XCTAssertGreaterThanOrEqual(m.step ?? 0, up - 0.02, "\(what): the walk starts when he is up, not before")
        XCTAssertGreaterThan(up - call, 3.0, "\(what): not a snap (up \(f(up - call)) s after his call)")
        XCTAssertLessThan(up - call, DiningGroup.wakeCap, "\(what): inside the wake's own bound (\(f(up - call)) s after his call)")
    }

    // MARK: 1 - one sleeper

    /// 1: a single sleeper called to a meal (Bob alone at home, and one of three singled out) passes through the soft stages and eats the food.
    func testSingleSleeperWakesSoftlyThenEats() {
        BlobBrain.softMealWake = true
        var ups: [Float] = [], steps: [Float] = [], wakes: [Float] = []
        for (n, who) in [(1, 0), (3, 1), (3, 0), (3, 2)] {
            for seed in UInt64(1)...5 {
                let r = room(n: n, asleep: [who], seed: seed)
                XCTAssertTrue(r.actors[who].brain!.isNapping, "n \(n) j\(who) seed \(seed): asleep before the tap")
                let res = meal(r, jelly: who, watch: [who])
                say(line("single n\(n)", seed: seed, res, ids: [who]))
                let what = "single n \(n) j\(who) seed \(seed)"
                assertFed(res, ids: [who], what)
                assertSoft(res.marks[who]!, what)
                ups.append(res.marks[who]?.up ?? -1); steps.append(res.marks[who]?.step ?? -1); wakes.append((res.marks[who]?.up ?? -1) - (res.marks[who]?.call ?? 0))
            }
        }
        say("MEALWAKE single summary (s from the tap): up min \(f(ups.min())) max \(f(ups.max())) | first step min \(f(steps.min())) max \(f(steps.max())) | his own call-to-up min \(f(wakes.min())) max \(f(wakes.max())) (n \(ups.count))")
    }

    /// The same taps with the switch OFF (today's snap), for the before numbers: nothing is asserted but that he still eats; the numbers are printed.
    func testSingleSleeperOldFlowNumbers() {
        BlobBrain.softMealWake = false
        for (n, who) in [(1, 0), (3, 1)] {
            for seed in UInt64(1)...4 {
                let r = room(n: n, asleep: [who], seed: seed)
                let res = meal(r, jelly: who, watch: [who])
                say(line("OLD single n\(n)", seed: seed, res, ids: [who]))
                XCTAssertEqual(res.ate[who], true, "old flow: he eats")
                XCTAssertNil(res.marks[who]?.stir, "old flow: no stir (he is hard-woken)")
            }
        }
    }

    // MARK: 2 - three asleep

    /// 2: the group meal with all three asleep (a new layout per seed): everybody eats, nobody hits a tray message, nobody is in the tray, each wake is the soft one, they start one after another (no later than the
    /// slot lags + the stir allow: 0 - 0.3 / 0.7 - 1.5 / 1.6 - 2.8 s), and the whole table is set within the gathering cap (the tray comes out "gathered", not at the cap).
    func testThreeSleepersAllEatOneAfterAnother() {
        BlobBrain.softMealWake = true
        var spread: [Float] = [], caps = 0, lastUp: [Float] = [], trays: [Float] = []
        for seed in UInt64(1)...10 {
            let r = room(n: 3, asleep: [0, 1, 2], seed: seed)
            let res = meal(r, jelly: nil, watch: [0, 1, 2])
            say(line("three", seed: seed, res, ids: [0, 1, 2]))
            let what = "three seed \(seed)"
            assertFed(res, ids: [0, 1, 2], what)
            for id in 0..<3 { assertSoft(res.marks[id]!, "\(what) j\(id)") }
            let rolls = (0..<3).compactMap { res.marks[$0]?.roll }, ups = (0..<3).compactMap { res.marks[$0]?.up }
            spread.append((rolls.max() ?? 0) - (rolls.min() ?? 0)); lastUp.append(ups.max() ?? 0)
            XCTAssertGreaterThan((rolls.max() ?? 0) - (rolls.min() ?? 0), 0.5, "\(what): the wakes are staggered \(rolls)")
            XCTAssertLessThan((rolls.max() ?? 0) - (rolls.min() ?? 0), 3.6, "\(what): and the stagger is the slot lags, not a serial wait \(rolls)")
            if res.popReason == "cap" { caps += 1 }
            trays.append(res.tray ?? -1)
            XCTAssertNotEqual(res.popReason, "cap", "\(what): the tray came out because they were all there, not because the cap ran out (\(f(res.tray)))")
            XCTAssertLessThan(res.tray ?? .infinity, DiningGroup.gatherCap + DiningGroup.sleeperGrace, "\(what): and inside the cap")
        }
        say("MEALWAKE three summary: roll-start spread min \(f(spread.min())) max \(f(spread.max())) | last one up min \(f(lastUp.min())) max \(f(lastUp.max())) | cap pops \(caps) of 10; latest tray \(f(trays.max()))")
    }

    /// The same, in landscape (the phone turned): the room is wider and shallower; everybody still eats, nobody in the tray.
    func testThreeSleepersLandscape() {
        BlobBrain.softMealWake = true
        for seed in UInt64(11)...13 {
            _ = GameCamera.camera(aspect: 956 / 440)
            let r = room(n: 3, asleep: [0, 1, 2], seed: seed)
            let res = meal(r, jelly: nil, watch: [0, 1, 2])
            say(line("three-landscape", seed: seed, res, ids: [0, 1, 2]))
            assertFed(res, ids: [0, 1, 2], "landscape seed \(seed)")
            for id in 0..<3 { assertSoft(res.marks[id]!, "landscape seed \(seed) j\(id)") }
        }
    }

    func testThreeSleepersOldFlowNumbers() {
        BlobBrain.softMealWake = false
        for seed in UInt64(1)...4 {
            let r = room(n: 3, asleep: [0, 1, 2], seed: seed)
            let res = meal(r, jelly: nil, watch: [0, 1, 2])
            say(line("OLD three", seed: seed, res, ids: [0, 1, 2]))
            XCTAssertEqual((0..<3).filter { res.ate[$0] == true }.count, 3, "old flow seed \(seed): all three eat")
        }
    }

    // MARK: 3 - one asleep, two awake

    /// 3: one asleep, two awake (a new layout per seed): all three eat TOGETHER: the tray comes out only once the sleeper is up and at his place (never "awake-first"), no awake diner bites before the sleeper is up, and
    /// all three first bites are within 3 s of each other.
    func testOneSleeperTwoAwakeAllEat() {
        BlobBrain.softMealWake = true
        var late: [Float] = [], reasons: [String: Int] = [:]
        for sleeper in [2, 0, 1] {
            for seed in UInt64(1)...4 {
                let base = meal(room(n: 3, asleep: [], seed: seed), jelly: nil, watch: [0, 1, 2])
                let r = room(n: 3, asleep: [sleeper], seed: seed)
                let awake = [0, 1, 2].filter { $0 != sleeper }
                let res = meal(r, jelly: nil, watch: [0, 1, 2])
                say(line("mixed sleeper\(sleeper)", seed: seed, res, ids: [0, 1, 2]))
                say(line("mixed-base(all awake)", seed: seed, base, ids: [0, 1, 2]))
                let what = "mixed sleeper \(sleeper) seed \(seed)"
                assertFed(res, ids: [0, 1, 2], what)
                assertSoft(res.marks[sleeper]!, what)
                reasons[res.popReason, default: 0] += 1
                let sUp = res.marks[sleeper]?.up ?? .infinity, sBite = res.marks[sleeper]?.eat ?? .infinity
                XCTAssertNotEqual(res.popReason, "awake-first", "\(what): everybody eats TOGETHER: no early tray for the awake ones")
                for a in awake {
                    let bite = res.marks[a]?.eat ?? .infinity, was = base.marks[a]?.eat ?? .infinity
                    late.append(bite - was)
                    XCTAssertGreaterThanOrEqual(bite, sUp, "\(what): awake j\(a) bites (\(f(bite))) only after the sleeper is up (\(f(sUp)))")
                    XCTAssertGreaterThanOrEqual(res.tray ?? .infinity, sUp - 0.02, "\(what): the tray is not out before the sleeper is up")
                    XCTAssertGreaterThanOrEqual(bite, res.tray ?? .infinity, "\(what): no awake bite before the tray is out")
                    XCTAssertLessThan(abs(bite - sBite), 1.5, "\(what): awake j\(a) (\(f(bite))) and the sleeper (\(f(sBite))) start eating together")
                    XCTAssertLessThan(bite, DiningGroup.gatherCap + DiningGroup.sleeperGrace + 3, "\(what): awake j\(a) is not held back for good (first bite \(f(bite)) s, tray by \(res.popReason))")
                }
            }
        }
        say("MEALWAKE mixed summary: awake first bite later than all-awake by min \(f(late.min())) max \(f(late.max())) (n \(late.count)); tray by \(reasons)")
    }

    func testOneSleeperTwoAwakeOldFlowNumbers() {
        BlobBrain.softMealWake = false
        for sleeper in [2, 0] {
            for seed in UInt64(1)...3 {
                let r = room(n: 3, asleep: [sleeper], seed: seed)
                let res = meal(r, jelly: nil, watch: [0, 1, 2])
                say(line("OLD mixed sleeper\(sleeper)", seed: seed, res, ids: [0, 1, 2]))
                XCTAssertEqual((0..<3).filter { res.ate[$0] == true }.count, 3, "old flow seed \(seed): all three eat")
            }
        }
    }

    // MARK: 4 - not asleep: unchanged

    /// 4: a meal call to a Jelmiko who is not asleep is what it always was: the same request path, no meal wake, and a whole meal (group and single) comes out identically with the switch on and off.
    func testMealCallWhileAwakeIsUnchanged() {
        let r = room(n: 1, asleep: [], seed: 3)
        let b = r.actors[0].brain!
        for on in [true, false] {
            BlobBrain.softMealWake = on
            XCTAssertFalse(b.isSleeping)
            b.pending = nil; b.interruptScript = false
            b.callToMeal(.goTo(SIMD2(0.5, 0.5)))
            XCTAssertFalse(b.sleep.mealWake, "on \(on): an awake Jelmiko is never marked meal-waking")
            XCTAssertNotNil(b.pending, "on \(on): the request waits for the next tick exactly as requestHard leaves it")
            XCTAssertTrue(b.interruptScript, "on \(on): and aborts what he was doing (requestHard)")
        }
        for seed in UInt64(1)...3 {
            var runs: [[String]] = []
            for on in [true, false] {
                BlobBrain.softMealWake = on
                let g = room(n: 3, asleep: [], seed: seed)
                let gr = meal(g, jelly: nil, watch: [0, 1, 2])
                let s = room(n: 3, asleep: [], seed: seed)
                let sr = meal(s, jelly: 1, watch: [1])
                assertFed(gr, ids: [0, 1, 2], "awake group on \(on) seed \(seed)")
                assertFed(sr, ids: [1], "awake single on \(on) seed \(seed)")
                runs.append([line("awake-group", seed: seed, gr, ids: [0, 1, 2]), line("awake-single", seed: seed, sr, ids: [1])])
            }
            say("MEALWAKE awake seed \(seed) on : \(runs[0][0])"); say("MEALWAKE awake seed \(seed) off: \(runs[1][0])")
            XCTAssertEqual(runs[0], runs[1], "seed \(seed): an all-awake meal is identical with the soft wake on and off")
        }
    }

    // MARK: 5 - the morning wake and the voice wake do not change

    /// A stage-by-stage record of one sleeper's wake, in brain-ticks from the trigger (stage changes, the stir, the roll length, the end).
    private struct Wake { var stirBegin: Float?, stirDur: Float?, rollBegin: Float?, rollDur: Float?, stretchBegin: Float?, lookBegin: Float?, end: Float? }

    private func sleepLab(seed: UInt64) -> SocialTests.Lab {
        let lab = SocialTests.Lab(n: 1, quiet: false, seed: seed)
        let b = lab.rigs[0].brain
        b.sleepEnabled = true; b.watching = true; b.idleNight = 1; b.idleDeepNight = 1
        b.idleState.cooldown = 0; b.restTimer = 0.5; b.socialBook.cooldown = 1e6
        for _ in 0..<120 { lab.tick(watching: false) }
        NightRestTuning.sendToBed([b])
        var t: Float = 0
        while t < 40, !b.isNapping { lab.tick(watching: false); t += dt }
        for _ in 0..<60 { lab.tick(watching: false) }
        b.autonomy = false
        SleepOrder.reset()
        return lab
    }

    private func follow(_ lab: SocialTests.Lab, maxT: Float = 30) -> Wake {
        let b = lab.rigs[0].brain
        var w = Wake(), t: Float = 0, last = -1
        while t < maxT {
            lab.tick(watching: false); t += dt
            if b.idleState.kind == .sleep {
                if w.stirBegin == nil, b.sleep.stirT >= 0, b.sleep.stirStarted { w.stirBegin = t; w.stirDur = b.sleep.stirDur }
                if b.sleep.stage == 4 { w.rollDur = b.sleep.rollDur }          // (the roll's length is drawn on its first tick: the last value read is the real one)
                if w.lookBegin == nil, b.sleep.lookT0 >= 0 { w.lookBegin = t }
                if b.sleep.stage != last {
                    last = b.sleep.stage
                    if last == 4 { w.rollBegin = t }
                    if last == 5 { w.stretchBegin = t }
                }
            } else { w.end = t; break }
        }
        return w
    }

    /// 5a: the MORNING wake (the clock turns to day under a sleeper who has slept his minimum): the stage timings are the same with the meal switch on and off (same seeds), and they are the tuning's own numbers
    /// (stir 0.8 - 1.2 s, the long soft roll-up `getUpSoft`, a lag of 0 - 0.3 s for the first sleeper).
    func testMorningWakeIsUnchanged() {
        var rows: [String] = []
        for seed in UInt64(1)...5 {
            var wakes: [Wake] = []
            for on in [true, false] {
                BlobBrain.softMealWake = on
                let lab = sleepLab(seed: seed)
                let b = lab.rigs[0].brain
                b.idleNight = 0; b.idleDeepNight = 0; b.sleep.minHold = 0          // the morning rule: day again, slept long enough
                wakes.append(follow(lab))
            }
            let w = wakes[0], o = wakes[1]
            rows.append("seed \(seed) on: stir \(f(w.stirBegin)) dur \(f(w.stirDur)) roll \(f(w.rollBegin)) dur \(f(w.rollDur)) stretch \(f(w.stretchBegin)) end \(f(w.end)) | off: stir \(f(o.stirBegin)) roll \(f(o.rollBegin)) end \(f(o.end))")
            XCTAssertEqual(w.stirBegin, o.stirBegin, "seed \(seed): the morning stir starts at the same time"); XCTAssertEqual(w.rollBegin, o.rollBegin, "seed \(seed): the roll too")
            XCTAssertEqual(w.rollDur, o.rollDur, "seed \(seed): the roll's length"); XCTAssertEqual(w.stretchBegin, o.stretchBegin, "seed \(seed): the stretch too"); XCTAssertEqual(w.end, o.end, "seed \(seed): and the end")
            if let d = w.stirDur { XCTAssertGreaterThanOrEqual(d, SleepTuning.stirTime.lowerBound - 1e-4); XCTAssertLessThanOrEqual(d, SleepTuning.stirTime.upperBound + 1e-4) } else { XCTFail("seed \(seed): the morning wake has a stir") }
            if let d = w.rollDur {
                let lo = (SleepTuning.getUpSoft.min() ?? 1.5) * 0.95 - 1e-3, hi = (SleepTuning.getUpSoft.max() ?? 2.3) * 1.1 + 1e-3
                XCTAssertGreaterThanOrEqual(d, lo, "seed \(seed): the morning roll is the long one (\(d))"); XCTAssertLessThanOrEqual(d, hi)
            } else { XCTFail("seed \(seed): the morning wake has a roll") }
            XCTAssertNotNil(w.stretchBegin, "seed \(seed): and a stretch"); XCTAssertNotNil(w.end, "seed \(seed): and an end")
        }
        for row in rows { say("MEALWAKE morning " + row) }
    }

    /// 5b: the VOICE wake (a plain request met by a sleeper, `slowWakeCall`): the same stage timings with the meal switch on and off.
    func testVoiceWakeIsUnchanged() {
        var rows: [String] = []
        for seed in UInt64(1)...5 {
            var wakes: [Wake] = []
            for on in [true, false] {
                BlobBrain.softMealWake = on
                let lab = sleepLab(seed: seed)
                let b = lab.rigs[0].brain
                b.requestNow(.goTo(SIMD2(0.5, 0.5)))          // (not a meal call: a voice / Come call reaches the sleeper this way)
                XCTAssertFalse(b.sleep.mealWake, "a plain call is not a meal wake")
                wakes.append(follow(lab))
            }
            let w = wakes[0], o = wakes[1]
            rows.append("seed \(seed) on: stir \(f(w.stirBegin)) roll \(f(w.rollBegin)) dur \(f(w.rollDur)) stretch \(f(w.stretchBegin)) end \(f(w.end)) | off: stir \(f(o.stirBegin)) roll \(f(o.rollBegin)) end \(f(o.end))")
            XCTAssertEqual(w.stirBegin, o.stirBegin, "seed \(seed): the voice wake's stir"); XCTAssertEqual(w.rollBegin, o.rollBegin, "seed \(seed): its roll")
            XCTAssertEqual(w.rollDur, o.rollDur); XCTAssertEqual(w.stretchBegin, o.stretchBegin); XCTAssertEqual(w.end, o.end, "seed \(seed): its end")
            XCTAssertNotNil(w.end, "seed \(seed): the voice wake finishes")
        }
        for row in rows { say("MEALWAKE voice " + row) }
    }

    // MARK: 6 - a regular get-up, then the stretch, then the first step

    /// A meal call and a tap on identical sleepers (same seed): the get-up is the regular short one (about a second, never the morning's 1.4 - 2.5 s), the yawn + stretch + look that follow are the morning's
    /// (about 3.3 s), and the first step comes only after the stretch has ended (never a pop-up straight into walking). The morning wake itself is `testMorningWakeIsUnchanged`.
    private func regular(seed: UInt64, how: String) -> (w: Wake, walk: Float?) {
        BlobBrain.softMealWake = true
        let lab = sleepLab(seed: seed)
        let b = lab.rigs[0].brain
        if how == "meal" { b.callToMeal(.goTo(SIMD2(1.6, 1.0))); XCTAssertTrue(b.sleep.mealWake) } else { b.sleepWake(groggy: true) }
        var w = Wake(), t: Float = 0, last = -1, walk: Float?
        while t < 30 {
            lab.tick(watching: false); t += dt
            if b.idleState.kind == .sleep {
                if w.stirBegin == nil, b.sleep.stirT >= 0, b.sleep.stirStarted { w.stirBegin = t; w.stirDur = b.sleep.stirDur }
                if b.sleep.stage == 4 { w.rollDur = b.sleep.rollDur }
                if w.lookBegin == nil, b.sleep.lookT0 >= 0 { w.lookBegin = t }
                if b.sleep.stage != last { last = b.sleep.stage; if last == 4 { w.rollBegin = t }; if last == 5 { w.stretchBegin = t } }
            } else if w.end == nil { w.end = t }
            if walk == nil, b.activity == .walking { walk = t }
            if w.end != nil, walk != nil || how == "tap", t > (w.end ?? 0) + 3 { break }
        }
        return (w, walk)
    }

    func testMealAndTapWakeAreARegularGetUpThenAStretchThenTheFirstStep() {
        var table: [String] = []
        for seed in UInt64(1)...5 {
            for how in ["meal", "tap"] {
                let (w, walk) = regular(seed: seed, how: how)
                guard let roll = w.rollDur, let sb = w.stretchBegin, let end = w.end, let rb = w.rollBegin else { XCTFail("seed \(seed) \(how): incomplete wake \(w)"); continue }
                XCTAssertGreaterThanOrEqual(roll, SleepTuning.getUpShort.lowerBound - 1e-3, "seed \(seed) \(how): the regular get-up"); XCTAssertLessThanOrEqual(roll, SleepTuning.getUpShort.upperBound + 1e-3, "seed \(seed) \(how): not the long morning get-up (\(roll))")
                XCTAssertEqual(sb - rb, roll, accuracy: 0.1, "seed \(seed) \(how): the roll lasts its get-up")
                XCTAssertGreaterThan(end - sb, 2.5, "seed \(seed) \(how): the yawn + stretch + look play out (\(end - sb) s) before he stands")
                if how == "meal" { XCTAssertGreaterThanOrEqual(walk ?? 0, end - dt - 1e-3, "seed \(seed): the first step only after the stretch has ended (step \(f(walk)) vs end \(f(end)))"); XCTAssertNotNil(walk) }
                table.append("seed \(seed) \(how): stir lag+dur to roll \(f(rb)), get-up \(f(roll)), stretch phase \(f(end - sb)), wake end \(f(end)), first step \(f(walk))")
            }
        }
        for row in table { say("MEALWAKE REGULAR " + row) }
    }

    /// A quick wake (a trip: `fast` without `slow`) keeps the short get-up and no stir.
    func testQuickWakeKeepsTheShortGetUp() {
        BlobBrain.softMealWake = true
        let lab = sleepLab(seed: 2)
        let b = lab.rigs[0].brain
        b.sleepWake(groggy: true, fast: true)
        let w = follow(lab)
        XCTAssertNil(w.stirBegin, "a trip wake has no stir")
        if let r = w.rollDur { XCTAssertLessThanOrEqual(r, SleepTuning.getUpShort.upperBound + 1e-3, "a trip wake keeps the short get-up (\(r))") } else { XCTFail("no roll") }
    }

    // MARK: 7 - the stretch sound: a meal wake only, once per sleeper

    private func countStretchSounds(_ body: () -> Void) -> Int {
        var n = 0
        let was = AudioHub.requestTap
        AudioHub.requestTap = { if $0 == SFX.wakeStretch.rawValue { n += 1 } }
        body()
        AudioHub.requestTap = was
        return n
    }

    func testMealWakePlaysTheStretchSoundOncePerSleeperAndATapWakeDoesNot() {
        BlobBrain.softMealWake = true
        let meal3 = countStretchSounds { let r = room(n: 3, asleep: [0, 1, 2], seed: 2); _ = meal(r, jelly: nil, watch: [0, 1, 2]) }
        XCTAssertEqual(meal3, 3, "three sleepers, one stretch sound each")
        let meal1 = countStretchSounds { let r = room(n: 3, asleep: [1], seed: 3); _ = meal(r, jelly: 1, watch: [1]) }
        XCTAssertEqual(meal1, 1, "one sleeper, one stretch sound")
        let tap = countStretchSounds { let lab = sleepLab(seed: 2); lab.rigs[0].brain.sleepWake(groggy: true); _ = follow(lab) }
        XCTAssertEqual(tap, 0, "a tap wake plays no stretch sound")
        let morning = countStretchSounds { let lab = sleepLab(seed: 2); let b = lab.rigs[0].brain; b.idleNight = 0; b.idleDeepNight = 0; b.sleep.minHold = 0; _ = follow(lab) }
        XCTAssertEqual(morning, 0, "the morning wake plays none")
        XCTAssertGreaterThan(SFX.wakeStretch.gain, 0); XCTAssertLessThan(SFX.wakeStretch.gain, 0.8, "quiet")
        XCTAssertNotNil(SoundCaptions.text(.wakeStretch, jelly: nil), "captioned")
    }
}
