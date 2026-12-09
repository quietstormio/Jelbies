//
//  SignatureAutoTests.swift
//  Signature moves on their own during play (owner 2026-12-02: "ensure they do their special moves sometimes during gameplay. Park and home and stuff"): BlobBrain+SigMoves2.swift's scheduler
//  (`sigAutoCount` / `sigAutoMaybeStart`). At home and in the park an idle, awake, not-grumpy Jelmiko does its OWN move now and then (2026-12-09: first one after 75-150 s, then every 6-9 idle minutes, happier 4.5-6.75; at any hour while awake; at most one anywhere per 90 s);
//  never while something else is going on (held, asleep, racing, walking, a command, a friend doing theirs; asleep at any hour); never two at the same moment.
//

import XCTest
import simd
import QuartzCore
@testable import BobV1

@MainActor
final class SignatureAutoTests: XCTestCase {
    override func setUp() { super.setUp(); EmoteFeetTests.reset(); simNow = 0; SigMoves.old = false; SigMoves.resetCarry(); SigMoves.lastHouseholdStart = -1e9; SigMoves.clock = { [unowned self] in self.simNow } }
    override func tearDown() { SigMoves.old = false; SigMoves.resetCarry(); SigMoves.clock = { CACurrentMediaTime() }; SigMoves.lastHouseholdStart = -1e9; EmoteFeetTests.reset(); super.tearDown() }
    private var simNow: Double = 0

    private func rig(_ species: Int, home: Bool = true, park: Bool = false, mood: IdleMood = .happy) -> MotionRig {
        let r = WaveInterruptTests.rig(JellyRoster.feature(species))
        r.brain.species = species; r.brain.autonomy = true
        r.brain.homeRoom = home; r.brain.outingPlay = park
        r.brain.idleMood = mood; r.brain.idleNight = 0; r.brain.idleDeepNight = 0
        r.brain.anticsEnabled = false          // (the rate test runs on the urge clock alone; the cooldown has its own test)
        return r
    }
    /// Species whose own scheduler move is a new SigMoves kind (the Roar family and Pip have theirs too: below).
    static var ownersSpecies: [Int] { Array(Set(SigMoves.owner.values)).sorted() }

    /// A simulated hour of idle time per species (one-second steps of the urge clock; each start is cut short): a few starts, never a flood.
    func testHomeIdleHourSeesEachSpeciesMoveAtAReasonableRate() {
        for sp in Self.ownersSpecies + [JellyRoster.teddyID, JellyRoster.pandaID, JellyRoster.tigerID, 1] {          // (1 = Pip: his own tail wag)
            let r = rig(sp); SigMoves.lastHouseholdStart = -1e9
            var starts: [IdleKind] = [], last: Float = -1000, gaps: [Float] = []
            for t in 0..<3600 {
                simNow = Double(t)
                r.brain.sigAutoCount(1)
                if r.brain.sigAutoMaybeStart(r.sim), let k = r.brain.idleState.kind {
                    starts.append(k); let now = Float(t); if last >= 0 { gaps.append(now - last) }; last = now
                    r.brain.idleFinish(r.skinner)
                }
            }
            XCTAssertGreaterThanOrEqual(starts.count, 7, "species \(sp): at least ~7 of its own moves in an idle hour (got \(starts.count))")
            XCTAssertLessThanOrEqual(starts.count, 15, "species \(sp): rare (got \(starts.count))")
            XCTAssertGreaterThanOrEqual(gaps.min() ?? 999, 269, "species \(sp): never twice within 4.5 minutes (happy 360 x 0.75) (min gap \(gaps.min() ?? 0) s)")
            for k0 in starts { let k = (sp == JellyRoster.lemonLimeID && k0 == .bounce) ? IdleKind.zestyBounce : k0          // (Fizzy's zesty bounce runs as the happy bounce)
                XCTAssertTrue(SigMoves.autoKinds(species: sp, canRoar: r.brain.canRoar).contains(k) || SigMoves.owner[k] == sp, "species \(sp) started someone else's \(k)") }
        }
    }

    func testHappyIsABitMoreOftenAndGrumpyNever() {
        func count(_ mood: IdleMood) -> Int {
            let r = rig(JellyRoster.cocoaID, mood: mood); var n = 0; SigMoves.lastHouseholdStart = -1e9
            for s in 0..<7200 { simNow = Double(s); r.brain.sigAutoCount(1); if r.brain.sigAutoMaybeStart(r.sim) { n += 1; r.brain.idleFinish(r.skinner) } }
            return n
        }
        let happy = count(.happy), okay = count(.okay), grumpy = count(.grumpy)
        print("[auto] two idle hours: happy \(happy), okay \(okay), grumpy \(grumpy)")
        XCTAssertGreaterThan(happy, okay); XCTAssertGreaterThanOrEqual(okay, 6, "an okay Jelmiko still does it every 6-9 minutes"); XCTAssertEqual(grumpy, 0, "a grumpy Jelmiko never does it")
    }

    /// The cooldown: a move that just ran cannot start again at once (the kind cools for a minute with antics on).
    func testCooldownKeepsTheSameMoveFromRepeating() {
        let r = rig(JellyRoster.cocoaID); r.brain.anticsEnabled = true
        r.brain.sigUrge = 0
        XCTAssertTrue(r.brain.sigAutoMaybeStart(r.sim)); r.brain.idleFinish(r.skinner)
        simNow = 100          // (past the household's 90 s: it is the kind's own cooldown that refuses)
        r.brain.sigUrge = 0
        XCTAssertFalse(r.brain.sigAutoMaybeStart(r.sim), "the same move is cooling")
    }

    /// Nothing fires while anything else is going on.
    func testNothingFiresDuringBlockedActivities() {
        let blockers: [(String, (MotionRig) -> Void)] = [
            ("held (reserved: a meal, a game)", { $0.brain.reserved = true }), ("asleep (sleepLocked)", { $0.brain.sleepLocked = true }), ("napping", { $0.brain.napping = true }), ("sleeping", { _ = $0.brain.idleStart(.sleep, $0.sim) }),
            ("racing", { $0.brain.race.active = true }), ("ordered to bed", { $0.brain.commandedGoodnight = true }), ("a housemate settling down at night", { r in let f = self.rig(JellyRoster.berryID); _ = f.brain.idleStart(.sleep, f.sim); r.brain.idleNight = 1; r.brain.socialOthers = { [f.brain] }; self.keep.append(f) }), ("a command", { $0.brain.commanded = true }), ("a finger on him (cuddle / close-up)", { $0.brain.sigTouchedNow = true }), ("a cafe chat", { $0.brain.chat.hold = 1 }),
            ("a preview stage", { $0.brain.idleBlocked = true }), ("a demo run", { $0.brain.runMoveDemo = .sway }), ("grumpy", { $0.brain.idleMood = .grumpy }),
            ("not home, not in the park (a trip, the tray out, the bath)", { $0.brain.homeRoom = false; $0.brain.outingPlay = false }),
            ("mid-walk", { $0.brain.request(.goTo(SIMD2(1.4, 0.4))); for _ in 0..<5 { $0.tick() } }),
            ("a friend doing theirs", { r in let f = self.rig(JellyRoster.berryID); f.brain.idleForced = true; _ = f.brain.idleStart(.berryBloom, f.sim); r.brain.socialOthers = { [f.brain] }; self.keep.append(f) }),
        ]
        for (name, block) in blockers {
            let r = rig(JellyRoster.cocoaID)
            block(r)
            r.brain.sigUrge = 0
            let kindBefore = r.brain.idleState.kind
            XCTAssertFalse(r.brain.sigAutoMaybeStart(r.sim), "must not fire: \(name)")
            XCTAssertEqual(r.brain.idleState.kind, kindBefore, "\(name): nothing started")
            // and the clock does not run down while it is blocked (nothing is owed the moment the block lifts)
            r.brain.sigUrge = 100; r.brain.sigAutoCount(10)
            let waits = !(name.contains("friend") || name.contains("mid-walk") || name.contains("command"))          // (those only hold the START back: the clock runs while he does other things)
            if waits { XCTAssertGreaterThanOrEqual(r.brain.sigUrge, 99.9, "the urge clock waits while blocked: \(name)") }
        }
    }
    private var keep: [MotionRig] = []

    /// The park: visitors AND the player's Jelmiko of a species do theirs there (outingPlay), and two never at the same moment.
    func testParkVisitorsDoTheirMovesButNeverTwoAtOnce() {
        let a = rig(JellyRoster.berryID, home: false, park: true), b = rig(JellyRoster.rubyID, home: false, park: true), c = rig(JellyRoster.tigerID, home: false, park: true)
        for r in [a, b, c] { r.brain.sleepLocked = true }          // (the park's brains are sleep-locked: bedtime does not apply on an outing)
        let all = [a, b, c]
        for r in all { r.brain.socialOthers = { all.map(\.brain) } }
        var started: [Int: Int] = [:], overlap = 0, starts: [Double] = []
        for t in 0..<3600 {
            simNow = Double(t)
            for (i, r) in all.enumerated() {
                r.brain.sigAutoCount(1)
                if r.brain.sigAutoMaybeStart(r.sim) { started[i, default: 0] += 1; starts.append(Double(t)) }
            }
            let up = all.filter { $0.brain.idleState.kind.map { SigMoves.allSig.contains($0) } == true }.count
            if up > 1 { overlap += 1 }
            if t % 3 == 2 { for r in all where r.brain.idleState.kind != nil { r.brain.idleFinish(r.skinner) } }          // (each move lasts about 3 s)
        }
        print("[auto] park hour: \(started), overlaps \(overlap)")
        for i in 0..<3 { XCTAssertGreaterThanOrEqual(started[i] ?? 0, 3, "park Jelmiko \(i) does its move now and then") }
        XCTAssertEqual(overlap, 0, "two Jelmiko never do theirs at the same moment")
        XCTAssertGreaterThanOrEqual(zip(starts, starts.dropFirst()).map { $1 - $0 }.min() ?? 999, 90, "household cap: one signature move per 90 s across home and park")
    }

    /// The scheduler's hook is wired: a due urge starts through the ordinary idle scheduler (idleMaybeStart), not only through the test's direct call.
    func testTheIdleSchedulerStartsADueMove() {
        let r = rig(JellyRoster.berryID); r.brain.sigUrge = 0
        var started = false
        for _ in 0..<600 { r.tick(); if r.brain.idleState.kind == .berryBloom { started = true; break } }
        XCTAssertTrue(started, "pickAutonomous -> idleMaybeStart -> sigAutoMaybeStart")
    }

    // MARK: 2026-12-09 "a little more": first wait 75-150 s, gap 6-9 min, any hour while awake, the countdown carried across a rebuilt room, one switch for the old behaviour

    /// (a) Three Jelmiko at home for three hours: each one's own gap is never under 270 s (360 x 0.75), the household never has two starts within 90 s, and it is not a flood.
    func testThreeHoursOfThreeJelmikoNeverSpam() {
        let all = [rig(JellyRoster.cocoaID), rig(JellyRoster.berryID), rig(JellyRoster.rubyID)]
        for r in all { r.brain.socialOthers = { all.map(\.brain) } }
        var starts: [[Double]] = [[], [], []], household: [Double] = []
        for t in 0..<(3 * 3600) {
            simNow = Double(t)
            for (i, r) in all.enumerated() {
                r.brain.sigAutoCount(1)
                if r.brain.sigAutoMaybeStart(r.sim) { starts[i].append(Double(t)); household.append(Double(t)) }
            }
            if t % 3 == 2 { for r in all where r.brain.idleState.kind != nil { r.brain.idleFinish(r.skinner) } }
        }
        let gaps = starts.flatMap { zip($0, $0.dropFirst()).map { $1 - $0 } }
        print("[auto] 3 hours x 3 Jelmiko: starts \(starts.map(\.count)), min own gap \(gaps.min() ?? 0) s, min household gap \(zip(household, household.dropFirst()).map { $1 - $0 }.min() ?? 0) s")
        XCTAssertGreaterThanOrEqual(gaps.min() ?? 999, 270, "a Jelmiko's own gap is never under 360 x 0.75")
        XCTAssertGreaterThanOrEqual(zip(household, household.dropFirst()).map { $1 - $0 }.min() ?? 999, 90, "household cap")
        for s in starts { XCTAssertGreaterThanOrEqual(s.count, 15); XCTAssertLessThanOrEqual(s.count, 36) }
    }

    /// (b) At 21:00 and 01:00 an awake Jelmiko does its move (every species); an asleep / napping / sleep-locked one never does.
    func testAwakeDoesItAtNightAsleepNever() {
        let species = Self.ownersSpecies + [JellyRoster.teddyID, JellyRoster.pandaID, JellyRoster.tigerID, 1]
        for hour in [21.0, 1.0] {
            let nv = SignatureAutoVisitTableTests.night(hour: hour)
            for sp in species {
                let r = rig(sp); r.brain.idleNight = nv.night; r.brain.idleDeepNight = nv.deep
                r.brain.sigUrge = 0; SigMoves.lastHouseholdStart = -1e9
                XCTAssertTrue(r.brain.sigAutoMaybeStart(r.sim), "hour \(hour), species \(sp): an awake one does its move")
            }
            let asleep: [(String, (MotionRig) -> Void)] = [("sleeping", { _ = $0.brain.idleStart(.sleep, $0.sim) }), ("napping", { $0.brain.napping = true }), ("sleep-locked", { $0.brain.sleepLocked = true })]
            for (name, f) in asleep {
                let r = rig(JellyRoster.cocoaID); r.brain.idleNight = nv.night; r.brain.idleDeepNight = nv.deep
                f(r); r.brain.sigUrge = 0
                XCTAssertFalse(r.brain.sigAutoMaybeStart(r.sim), "hour \(hour): \(name) never does it")
                r.brain.sigUrge = 100; r.brain.sigAutoCount(10)
                XCTAssertGreaterThanOrEqual(r.brain.sigUrge, 99.9, "hour \(hour): the clock waits while \(name)")
            }
        }
    }

    /// First wait 75-150 s (+ the small stagger), and a Jelmiko that has done one waits the new 6-9 minutes (happy x 0.75).
    func testFirstWaitAndGapNumbers() {
        for mood in [IdleMood.okay, .happy] {
            var firsts: [Float] = [], gaps: [Float] = []
            for v in 0..<100 {
                let r = rig(JellyRoster.cocoaID, mood: mood); r.brain.seed = UInt64(v + 1) &* 0x9E3779B97F4A7C15
                r.brain.sigAutoCount(0); firsts.append(r.brain.sigUrge)
                r.brain.sigUrge = 0; SigMoves.lastHouseholdStart = -1e9
                XCTAssertTrue(r.brain.sigAutoMaybeStart(r.sim)); gaps.append(r.brain.sigUrge)
            }
            XCTAssertGreaterThanOrEqual(firsts.min()!, 75); XCTAssertLessThanOrEqual(firsts.max()!, 150 + 28 + 0.01)
            let f: Float = mood == .happy ? 0.75 : 1
            XCTAssertGreaterThanOrEqual(gaps.min()!, 360 * f - 0.01); XCTAssertLessThanOrEqual(gaps.max()!, 540 * f + 0.01)
        }
    }

    /// (c) A room rebuilt mid-countdown (a new brain for the same roster id) continues it, and never fires within 20 s of the rebuild; another id and a fresh app start with the first wait.
    func testARebuiltBrainContinuesTheCountdown() {
        let a = rig(JellyRoster.cocoaID); a.brain.sigAdopt(7)
        a.brain.sigAutoCount(1)
        a.brain.sigUrge = 150; a.brain.sigAutoCount(30)
        let left = a.brain.sigUrge
        XCTAssertEqual(left, 120, accuracy: 0.01)
        let b = rig(JellyRoster.cocoaID); b.brain.sigAdopt(7)          // (the rebuilt room: a new brain, the same roster id)
        XCTAssertEqual(b.brain.sigUrge, 120, accuracy: 0.01, "the wait continues where it was")
        let c = rig(JellyRoster.cocoaID); c.brain.sigAdopt(8); c.brain.sigAutoCount(1)
        XCTAssertGreaterThanOrEqual(c.brain.sigUrge, 74, "another Jelmiko: its own first wait"); XCTAssertLessThanOrEqual(c.brain.sigUrge, 180)
        // nearly due when the room was left: never within 20 s of the rebuild
        let d = rig(JellyRoster.berryID); d.brain.sigAdopt(9); d.brain.sigUrge = 2
        let e = rig(JellyRoster.berryID); e.brain.sigAdopt(9)
        XCTAssertGreaterThanOrEqual(e.brain.sigUrge, 20)
        var fired = false
        for s in 0..<19 { simNow = Double(s); e.brain.sigAutoCount(1); if e.brain.sigAutoMaybeStart(e.sim) { fired = true } }
        XCTAssertFalse(fired, "no move in the first 19 s after the rebuild")
        // an app launch starts fresh
        SigMoves.resetCarry()
        let f = rig(JellyRoster.cocoaID); f.brain.sigAdopt(7); f.brain.sigAutoCount(1)
        XCTAssertGreaterThanOrEqual(f.brain.sigUrge, 74)
        // a "not started" brain is never stored
        let g = rig(JellyRoster.cocoaID); g.brain.sigAdopt(11)
        XCTAssertNil(SigMoves.carry[11])
    }

    /// (d) `-SigAutoOld 1` (SigMoves.old): the old numbers and the night gate are back, and nothing is carried.
    func testTheOldSwitchBringsBackTheOldNumbersAndGates() {
        SigMoves.old = true
        XCTAssertEqual(SigMoves.autoGap, 480...720); XCTAssertEqual(SigMoves.autoFirst, 240...420)
        let r = rig(JellyRoster.cocoaID); r.brain.sigAdopt(5); r.brain.sigAutoCount(1)
        XCTAssertGreaterThanOrEqual(r.brain.sigUrge, 239); XCTAssertNil(SigMoves.carry[5], "the old behaviour carries nothing")
        for (n, d) in [(Float(1), Float(0)), (0, 1)] {
            let o = rig(JellyRoster.cocoaID); o.brain.idleNight = n; o.brain.idleDeepNight = d; o.brain.sigUrge = 0
            XCTAssertFalse(o.brain.sigAutoMaybeStart(o.sim), "old: never in the evening or at night")
            o.brain.sigUrge = 100; o.brain.sigAutoCount(10); XCTAssertGreaterThanOrEqual(o.brain.sigUrge, 99.9)
        }
    }

    // MARK: Matcha's Hover is rare, and the trio does it together

    /// Three simulated idle hours, Matcha alone: its own move fires every 6-9 minutes, about one in four is the Hover, never two within 25 minutes.
    func testMatchaHoverIsRareAndSpacedOut() {
        var totals: [Int] = [], minGapAll = Double.infinity, antennas = 0
        for seed in 0..<6 {
            let r = rig(2); SigMoves.lastHouseholdStart = -1e9
            for _ in 0..<seed { _ = r.brain.rand() }
            var hovers: [Double] = []
            for t in 0..<(3 * 3600) {
                simNow = Double(t)
                r.brain.sigAutoCount(1)
                if r.brain.sigAutoMaybeStart(r.sim), let k = r.brain.idleState.kind {
                    if k == .alienHover { hovers.append(Double(t)) } else { antennas += 1 }
                    r.brain.idleFinish(r.skinner)
                }
            }
            totals.append(hovers.count); minGapAll = min(minGapAll, zip(hovers, hovers.dropFirst()).map { $1 - $0 }.min() ?? .infinity)
        }
        print("[auto] Matcha Hovers in 3 idle hours over 6 seeds: \(totals), antenna shakes \(antennas), min Hover gap \(minGapAll) s")
        for n in totals { XCTAssertLessThanOrEqual(n, 7, "25-minute gap: at most 7 in 3 hours"); }
        XCTAssertGreaterThanOrEqual(totals.reduce(0, +), 6, "it does happen"); XCTAssertGreaterThan(antennas, totals.reduce(0, +), "the Antenna shake stays the usual one")
        XCTAssertGreaterThanOrEqual(minGapAll, 25 * 60, "never two Hovers within 25 minutes")
    }

    /// Two or three Matcha at home: when a Hover fires and all are free, about half the time they first walk into a small circle (facing the middle, spaced out), pause a beat and all hover on the same tick;
    /// never in the park, never with one busy, and a gather that cannot finish cancels quietly.
    private func matchaGroup(_ n: Int, park: Bool = false) -> [MotionRig] {
        let all = (0..<n).map { _ in rig(2, home: !park, park: park) }
        for (i, r) in all.enumerated() { r.brain.socialOthers = { all.map(\.brain) }; r.brain.simRef = r.sim; r.brain.px = Float(i) * 2.4 - 2.4; r.brain.pz = Float(i % 2) * 0.5 }
        return all
    }
    /// Force the group branch: nothing recent, the Hover and the group both rolled in the Matcha's favour (tries until the dice agree, each try a fresh household).
    private func startGroupHover(_ g: [MotionRig]) -> Bool {
        for k in 0..<400 {
            simNow = 500_000 + Double(k) * 3000; SigMoves.lastHouseholdStart = -1e9; SigMoves.gather = nil
            for r in g { r.brain.hoverLast = -1e9; r.brain.sigUrge = 0; if r.brain.idleState.kind != nil { r.brain.idleFinish(r.skinner) } }
            if g[0].brain.sigAutoMaybeStart(g[0].sim), SigMoves.gather != nil { return true }
            for r in g where r.brain.idleState.kind != nil { r.brain.idleFinish(r.skinner) }
        }
        return false
    }

    func testTheMatchaGroupGathersInACircleThenHoversInUnison() {
        for n in [2, 3] {
            let g = matchaGroup(n)
            XCTAssertTrue(startGroupHover(g), "\(n) Matcha: a group Hover begins (the gather)")
            XCTAssertTrue(g.allSatisfy { $0.brain.idleState.kind == nil }, "nobody hovers before the circle")
            var f = 0, riseFrame: [Int: Int] = [:], startFrame: [Int: Int] = [:], minSep = Float.infinity, minSepBeforeHover = Float.infinity
            var circleFormed = false, facing: [Float] = []
            while f < 60 * 14 {
                for r in g { r.tick() }; f += 1
                let ps = g.map(\.brain.position)
                for a in 0..<n { for b in (a + 1)..<n { minSep = min(minSep, simd_distance(ps[a], ps[b])) } }
                for (i, r) in g.enumerated() {
                    if r.brain.idleState.kind == .alienHover, startFrame[i] == nil { startFrame[i] = f }
                    if r.brain.runAir > 0.005, riseFrame[i] == nil { riseFrame[i] = f }
                }
                if !circleFormed, startFrame.count == n {
                    circleFormed = true
                    let c = ps.reduce(SIMD2<Float>.zero, +) / Float(n)
                    let radii = ps.map { simd_distance($0, c) }
                    XCTAssertEqual(radii.min()!, SigMoves.gatherRadius, accuracy: 0.25, "\(n) Matcha: on the circle (radii \(radii))")
                    XCTAssertEqual(radii.max()! - radii.min()!, 0, accuracy: 0.25, "evenly on one circle")
                    for a in 0..<n { for b in (a + 1)..<n { minSepBeforeHover = min(minSepBeforeHover, simd_distance(ps[a], ps[b])) } }
                    for (i, r) in g.enumerated() { var d = r.brain.idleState.goalYaw - atan2f(c.x - ps[i].x, c.y - ps[i].y); d = atan2f(sinf(d), cosf(d)); facing.append(abs(d)) }
                }
                if riseFrame.count == n && g.allSatisfy({ $0.brain.idleState.kind == nil }) { break }
                if f > 60 * 14 { break }
            }
            print("[auto] \(n) Matcha gather: start frames \(startFrame.sorted { $0.key < $1.key }.map(\.value)), rise frames \(riseFrame.sorted { $0.key < $1.key }.map(\.value)), min separation \(minSepBeforeHover) (whole run \(minSep)), facing error \(facing)")
            XCTAssertEqual(startFrame.count, n, "\(n) Matcha: all start the Hover"); XCTAssertEqual(riseFrame.count, n, "\(n) Matcha: all rise")
            XCTAssertLessThanOrEqual((startFrame.values.max() ?? 0) - (startFrame.values.min() ?? 0), 1, "the starts are on the same tick")
            XCTAssertLessThanOrEqual((riseFrame.values.max() ?? 0) - (riseFrame.values.min() ?? 0), 3, "they rise together")
            XCTAssertGreaterThan(minSepBeforeHover, 0.9, "in the circle nobody touches or overlaps (\(minSepBeforeHover) m)")
            XCTAssertLessThan(facing.max() ?? 9, 0.1, "each is set to face the middle")
            XCTAssertTrue(g.allSatisfy { $0.brain.idleState.kind == nil }, "all landed and are free to wander")
            XCTAssertTrue(g.allSatisfy { $0.brain.hoverLast == simNow }, "the 25-minute Hover gap is stamped on ALL \(n) Matcha"); XCTAssertEqual(SigMoves.lastHouseholdStart, simNow, "the group counts as one start for the 90 s household cap")
            XCTAssertTrue(g.allSatisfy { $0.brain.sigUrge >= 269.9 && !$0.brain.hoverHold }, "every Matcha waits a full gap for its next urge and is released")
        }
    }

    func testTheMatchaGroupNeverFormsWithABlockedOneOrInTheParkAndCancelsQuietly() {
        for block in 0..<3 {
            let b = matchaGroup(3, park: block == 2); SigMoves.gather = nil
            if block == 0 { b[2].brain.sleepLocked = true }
            if block == 1 { b[2].brain.reserved = true }
            var grouped = false
            for k in 0..<80 {
                simNow = 200_000 + Double(k) * 3000; SigMoves.lastHouseholdStart = -1e9
                for r in b { r.brain.hoverLast = -1e9; r.brain.sigUrge = 0 }
                for r in b where r.brain.idleState.kind == nil { _ = r.brain.sigAutoMaybeStart(r.sim) }
                if SigMoves.gather != nil || b.filter({ $0.brain.idleState.kind == .alienHover }).count >= 2 { grouped = true }
                SigMoves.gather = nil
                for r in b where r.brain.idleState.kind != nil { r.brain.idleFinish(r.skinner) }
            }
            XCTAssertFalse(grouped, "blocker \(block): no group while one Matcha is asleep / held / in the park")
        }
        // a gather that is interrupted (one Matcha picked up half way) cancels with no Hover
        let g = matchaGroup(3)
        XCTAssertTrue(startGroupHover(g))
        for _ in 0..<30 { for r in g { r.tick() } }
        g[1].brain.reserved = true
        var hovered = false
        for _ in 0..<(60 * 9) { for r in g { r.tick() }; if g.contains(where: { $0.brain.idleState.kind == .alienHover }) { hovered = true } }
        XCTAssertFalse(hovered, "one got blocked: the gather is dropped, nobody hovers"); XCTAssertNil(SigMoves.gather)
        XCTAssertTrue(g.allSatisfy { $0.brain.hoverLast == -1e9 && !$0.brain.hoverHold }, "a cancelled gather stamps no Hover gap and releases everyone"); XCTAssertEqual(SigMoves.lastHouseholdStart, -1e9, "nor the household cap")
    }
}
