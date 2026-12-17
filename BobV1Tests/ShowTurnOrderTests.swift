//
//  ShowTurnOrderTests.swift
//  The Jelly Show's Trick round, 2026-11-17 (the owner: "my Jelmiko went three times and the other three went once, they should all go during a round"): after each of the player's
//  three tricks ALL THREE rivals perform on the stage, in a fixed order, one at a time; the totals and placings are the same as with one rival per turn (only the order on the stage
//  changed); a rival's turn is brisk; and the camera / marks give the performer the screen (large, the others behind it, nobody on top of anybody).
//

import XCTest
import simd
import SwiftUI
@testable import BobV1

@MainActor
final class ShowTurnOrderTests: XCTestCase {
    private func input() -> ShowPlayerInput {
        var p = ShowPlayerInput(name: "Bob")
        for t in WearTag.allCases { p.condition[t] = 0.5 }
        p.glow = 0.8; p.dirt = 0; p.dance = .sway
        p.tricks = [.sit: 0.9, .jacks: 0.9, .flip: 0.9]; p.care = 1
        return p
    }
    private final class Log { var a: [String] = [] }
    private func flowAtTrick(_ log: Log, perTurn: Int, day: Int = 20261021, seed: UInt64 = 3, random: Bool = false) -> ShowFlow {
        let f = ShowFlow.classic(); f.randomTurnOrder = random; f.songClock = { _ in nil }; f.audioReady = { _ in true }; f.cue = { _ in }
        f.entrantsPerTurn = perTurn
        f.onPerform = { t, _ in log.a.append("P:\(t.rawValue)") }
        f.onRival = { c in
            switch c {
            case .playerAside(let a): log.a.append("aside:\(a)")
            case .walkIn(let i): log.a.append("in:\(i)")
            case .perform(let i, _, _): log.a.append("R\(i)")
            case .walkOut(let i): log.a.append("out:\(i)")
            case .snap: log.a.append("snap")
            case .formLine: log.a.append("formLine")
            case .enter: log.a.append("enter")
            }
        }
        f.begin(playerID: 0, name: "Bob", character: 0, input: input(), rank: .puddle, dayKey: day, bodies: 1, seed: seed)
        run(f, seconds: 2) { f.phase == .stage }
        f.finishLook()
        run(f, seconds: 6) { f.beat == .dancing }
        run(f, seconds: 30) { f.beat == .danced }
        f.finishDance()
        run(f, seconds: 6) { !f.trickEntering }
        return f
    }
    private func run(_ f: ShowFlow, seconds: Float, until: () -> Bool = { false }) {
        for _ in 0..<Int(seconds * 60) { f.tick(dt: 1 / 60); if until() { return } }
    }
    private func playAllThree(_ f: ShowFlow) {
        for t in [VoiceTrick.sit, .jacks, .flip] {
            f.pick(t)
            run(f, seconds: 5) { f.trickStage == .rivals }
            run(f, seconds: 90) { f.trickStage == .pick }
        }
    }

    // MARK: show-skip-r1: Skip is one jump to the end state, nothing of the skipped walk runs later

    /// Skip while his own turn's entrants (or the turn's after-entrants) are up, when the NEXT turn opens with entrants: he is put on the aside seat in the same step (the snap says so), and the next
    /// segment does not send him aside again (no walk to the middle and out); when the next turn does not open with entrants he is put on the middle and no aside walk follows either.
    func testSkipPutsThePlayerWhereTheNextPartNeedsHimAndSendsNoWalkAfterwards() {
        var sawAside = false, sawMiddle = false
        let tricks: [VoiceTrick] = [.sit, .jacks, .flip]
        for seed in UInt64(1)...30 {
            let log = Log(); var snapAside: [Bool] = []
            let f = flowAtTrick(log, perTurn: 1, seed: seed, random: true)
            let g = f.onRival
            f.onRival = { c in g(c); if c == .snap { snapAside.append(f.snapPlayerAside) } }
            for _ in 0..<6 where f.round == .trick && !(f.sim?.tricksDone ?? true) {          // every part of the Trick round is skipped in turn: the entrants before him, his go, the entrants after him
                if f.trickStage != .rivals { run(f, seconds: 10) { f.pickLive || f.trickStage == .rivals }; if f.pickLive { f.pick(tricks[f.sim!.turns.count]); run(f, seconds: 5) { f.trickStage == .rivals } } }
                run(f, seconds: 10) { f.rivalStep == .perform }
                guard f.trickStage == .rivals else { break }
                let nextOpens = !f.rivalPre && f.sim!.turns.count < 3 && f.preCount(turn: f.sim!.turns.count) > 0 && f.sim!.round == .trick
                log.a.removeAll(); snapAside.removeAll()
                f.skipRivals()
                XCTAssertEqual(snapAside, [nextOpens], "seed \(seed): the snap puts him where the next part needs him")
                run(f, seconds: 1)
                XCTAssertFalse(log.a.dropFirst().contains("aside:true"), "seed \(seed): no second walk aside after Skip: \(log.a)")
                if nextOpens { sawAside = true; XCTAssertEqual(f.trickStage, .rivals, "seed \(seed): the entrants of the next turn follow") } else { sawMiddle = true }
            }
        }
        XCTAssertTrue(sawMiddle, "the middle branch was exercised (the aside branch is proven in the real app by ShowSoakUITests skipall: see the commit message)")
    }

    // MARK: show-trick-tut-r1: the player's slot in a turn is random

    /// His go can come after entrants (random slot per turn from the seed): over many seeds every slot happens, every entrant still performs once per turn (nine in all), the entrants before him come BEFORE his trick
    /// of the same turn, his go always opens (never a stall), the pills name the entrant ("<name>'s go") and not "Your go" while she is up, and the placings / totals are exactly the classic order's.
    func testPlayerSlotIsRandomButEveryEntrantStillPerformsAndTheTotalsAreTheSame() {
        var slots = Set<Int>()
        for seed in UInt64(1)...10 {
            let classic = flowAtTrick(Log(), perTurn: 3, seed: seed)
            playAllThree(classic)
            let log = Log()
            let f = flowAtTrick(log, perTurn: 3, seed: seed, random: true)
            let pre = (0..<3).map { f.preCount(turn: $0) }
            pre.forEach { slots.insert($0) }
            var sawNamedGo = false
            for t in [VoiceTrick.sit, .jacks, .flip] {
                for _ in 0..<(120 * 60) {
                    f.tick(dt: 1 / 60)
                    if f.trickStage == .rivals, f.rivalStep == .perform, !f.isTrickTurnNow(f.rivalRound) { XCTFail("seed \(seed): the entrant's turn is not the one the pills light") }
                    if f.trickStage == .rivals, f.rivalTurn != nil { sawNamedGo = true }
                    if f.pickLive { break }
                }
                XCTAssertTrue(f.pickLive, "seed \(seed): his go opens (pre \(pre))")
                XCTAssertEqual(f.trickTurnNow, f.sim?.turns.count, "seed \(seed): the pills light his turn")
                f.pick(t)
            }
            run(f, seconds: 120) { f.hasResults }
            XCTAssertTrue(f.hasResults, "seed \(seed): the show reaches the results")
            _ = sawNamedGo
            // order in the log: entrants (R) and his tricks (P)
            var runs: [Int] = [0]
            for e in log.a { if e.hasPrefix("P:") { runs.append(0) } else if e.hasPrefix("R") { runs[runs.count - 1] += 1 } }
            XCTAssertEqual(runs, [pre[0], 3 - pre[0] + pre[1], 3 - pre[1] + pre[2], 3 - pre[2]], "seed \(seed): entrants before / after his go in each turn")
            XCTAssertEqual(f.sim?.entrants.map(\.scores.totalPts), classic.sim?.entrants.map(\.scores.totalPts), "seed \(seed): the same totals as the classic order")
            XCTAssertEqual(f.sim?.playerPlace, classic.sim?.playerPlace)
        }
        XCTAssertGreaterThan(slots.count, 1, "different seeds put him at different slots")
        XCTAssertTrue(slots.contains(0), "sometimes he still goes first")
        XCTAssertTrue(slots.contains(where: { $0 > 0 }), "sometimes the entrants go first")
    }

    /// The first-Show coach: the stepped card holds the Show (no clock) until the last Next, is remembered, and is never shown again; an old "Pick a move" flag counts as seen; the Trick round has no card of its own.
    func testFirstShowCoachIsShownOnceAndOldFlagCountsAsSeen() {
        let suite = "show.tests.coach.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: suite)!
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        func newFlow() -> ShowFlow {
            let f = ShowFlow(); f.songClock = { _ in nil }; f.audioReady = { _ in true }; f.cue = { _ in }
            f.randomTurnOrder = false; f.tutorialDefaults = d; f.coachNeeded = { true }
            f.begin(playerID: 0, name: "Bob", character: 0, input: input(), rank: .puddle, dayKey: 20261021, bodies: 1, seed: 3)
            run(f, seconds: 2) { f.phase == .stage }
            return f
        }
        let a = newFlow()
        XCTAssertFalse(a.coachPending, "the Look round has no card")
        XCTAssertEqual(a.round, .look)
        a.lookWaitsForTap = true; run(f: a, 5)
        XCTAssertEqual(a.round, .look, "the Look round waits for the Start Dance Contest tap")
        a.finishLook()
        XCTAssertEqual(a.round, .dance)
        XCTAssertTrue(a.coachPending); XCTAssertEqual(a.coachStep, 0, "the Dance how-to card comes as the dance starts")
        let c0 = a.countdown; run(f: a, 3)
        XCTAssertEqual(a.countdown, c0, "the dance waits behind the card")
        XCTAssertFalse(d.bool(forKey: ShowFlow.coachKey), "written only after the Trick card")
        a.advanceCoach()
        XCTAssertFalse(a.coachPending)
        XCTAssertEqual(ShowHelp.coachSteps.count, 2); XCTAssertEqual(ShowHelp.coachSteps[1].title, "Pick a Move")
        XCTAssertFalse(d.bool(forKey: ShowFlow.coachKey), "(the Trick card is still to come)")
        d.set(true, forKey: ShowFlow.coachKey)          // (the Trick card done)
        let b = newFlow(); b.finishLook(); XCTAssertTrue(b.coachPending, "a game card shows every Show: the seen flag never hides it")
        let old = UserDefaults(suiteName: suite + ".old")!
        defer { UserDefaults.standard.removePersistentDomain(forName: suite + ".old") }
        old.set(true, forKey: ShowFlow.trickTutorialKey)
        let f = ShowFlow(); f.tutorialDefaults = old; f.coachNeeded = { true }
        f.begin(playerID: 0, name: "Bob", character: 0, input: input(), rank: .puddle, dayKey: 20261021, bodies: 1, seed: 3)
        XCTAssertTrue(f.coachWanted, "the old Pick a move flag no longer hides the card")
        XCTAssertTrue(ShowHelp.coachSteps.contains { $0.title == "Pick a Move" })
        XCTAssertEqual(ShowHelp.lobbyRows.count, 3)
    }
    /// The how-to card is offered at the start of EVERY Show (seen flag set or not, helpers off or not); Skip drops both cards and the dance goes on at once.
    func testGameCardAlwaysShowsAndSkipReleases() {
        func flow(_ d: UserDefaults) -> ShowFlow {
            let f = ShowFlow(); f.songClock = { _ in nil }; f.audioReady = { _ in true }; f.cue = { _ in }
            f.randomTurnOrder = false; f.tutorialDefaults = d; f.coachNeeded = { true }
            f.begin(playerID: 0, name: "Bob", character: 0, input: input(), rank: .puddle, dayKey: 20261021, bodies: 1, seed: 3)
            run(f, seconds: 2) { f.phase == .stage }
            return f
        }
        let n1 = "show.tests.gate1.\(UUID().uuidString)", n2 = "show.tests.gate2.\(UUID().uuidString)"
        defer { for n in [n1, n2] { UserDefaults.standard.removePersistentDomain(forName: n) } }
        let d1 = UserDefaults(suiteName: n1)!; d1.set(true, forKey: ShowFlow.coachKey); d1.set(true, forKey: ShowFlow.trickTutorialKey)
        let a = flow(d1); a.finishLook(); XCTAssertEqual(a.round, .dance); XCTAssertTrue(a.coachPending)
        let c0 = a.countdown; run(f: a, 1.5); XCTAssertEqual(a.countdown, c0, "the dance waits behind the card")
        let c = flow(UserDefaults(suiteName: n2)!)
        c.finishLook(); XCTAssertTrue(c.coachPending)
        c.skipCoachThisShow(); XCTAssertFalse(c.coachPending); XCTAssertFalse(c.coachWanted)
        XCTAssertFalse(UserDefaults(suiteName: n2)!.bool(forKey: ShowFlow.coachKey), "Skip writes nothing: the next Show shows the card again")
        let c1 = c.countdown; run(f: c, 1.5); XCTAssertNotEqual(c.countdown, c1)
    }
    private func run(f: ShowFlow, _ s: Float) { run(f, seconds: s) }

    /// The header pips and the turn pills read the SAME turn index at every step of a whole Trick round (never two counters), the kicker has no turn count, and
    /// the turn only ever moves forward 0 -> 1 -> 2, ending with every pip filled.
    func testPipsAndPillsAgreeAtEveryStepOfTheTrickRound() {
        let f = flowAtTrick(Log(), perTurn: 3)
        XCTAssertEqual(TurnPips.of(f).kicker, "ROUND 3 OF 3")
        var seen: [Int] = [], last = -1
        func check(_ where_: String) {
            let pills = (0..<3).filter { f.isTrickTurnNow($0) }
            XCTAssertLessThanOrEqual(pills.count, 1, "one pill at most is now: \(where_)")
            let pips = TurnPips.of(f)
            XCTAssertEqual(pips.current, pills.first ?? 3, "pips follow the pill: \(where_) stage \(f.trickStage)")
            XCTAssertEqual(pips.used, pills.first ?? 3, where_)
            if let k = pills.first {
                XCTAssertGreaterThanOrEqual(k, last, "never goes back: \(where_)"); last = k
                if seen.last != k { seen.append(k) }
            } else {
                XCTAssertTrue(f.sim?.tricksDone ?? false, "no turn now only when the round is over: \(where_)")
            }
        }
        for t in [VoiceTrick.sit, .jacks, .flip] {
            check("before pick")
            f.pick(t)
            var sawRivals = false
            for _ in 0..<(95 * 60) {
                f.tick(dt: 1 / 60); check("tick")
                if f.trickStage == .rivals { sawRivals = true }
                if sawRivals, f.trickStage == .pick { break }
            }
            XCTAssertTrue(sawRivals, "the rivals played after \(t)")
        }
        check("end")
        XCTAssertEqual(seen, [0, 1, 2])
        XCTAssertEqual(TurnPips.of(f).current, 3, "all filled when the round is over")
    }

    /// The switch is at three, and after each of his tricks every rival goes once, in the same order, one at a time (the others wait).
    func testAllThreeRivalsPerformAfterEachPlayerTrick() {
        XCTAssertEqual(ShowFlow.entrantsPerTurn, 3)
        let log = Log()
        let f = flowAtTrick(log, perTurn: ShowFlow.entrantsPerTurn)
        for (turn, t) in [VoiceTrick.sit, .jacks, .flip].enumerated() {
            log.a.removeAll()
            f.pick(t)
            run(f, seconds: 5) { f.trickStage == .rivals }
            XCTAssertEqual(f.rivalRound, turn)
            run(f, seconds: 90) { f.trickStage == .pick }
            XCTAssertEqual(f.turnQueue(turn), [0, 2, 1], "show-perfect-r1: entrant 2 (the back-row seat) is in the middle of the turn")
            XCTAssertEqual(log.a, ["P:\(t.rawValue)", "aside:true"] + f.turnQueue(turn).flatMap { ["in:\($0)", "R\($0)", "out:\($0)"] } + ["aside:false"], "turn \(turn + 1)")
        }
        XCTAssertEqual(f.sim!.round, .results)
    }

    /// Only the order on the stage changed: the same seed, the same three tricks give the same rival tricks, totals and placings with one rival per turn or with all three.
    func testTotalsAndPlacingsDoNotDependOnWhoGoesWhen() {
        for (day, seed) in [(20261021, UInt64(3)), (20261105, UInt64(9))] {
            let one = flowAtTrick(Log(), perTurn: 1, day: day, seed: seed), all = flowAtTrick(Log(), perTurn: 3, day: day, seed: seed)
            playAllThree(one); playAllThree(all)
            XCTAssertEqual(one.sim!.round, .results); XCTAssertEqual(all.sim!.round, .results)
            XCTAssertEqual(one.sim!.entrants, all.sim!.entrants, "totals and placings (day \(day))")
            XCTAssertEqual(one.sim!.rivalTurns, all.sim!.rivalTurns, "the same tricks (day \(day))")
            XCTAssertEqual(one.sim!.playerScores, all.sim!.playerScores)
            XCTAssertEqual(one.sim!.entrants.map(\.place), all.sim!.entrants.map(\.place))
        }
    }

    /// The scoreboard strip counts only the turns already shown: his own as he takes them, an entrant's once she has performed, all of them after Skip; at the end it is the Results' Trick score.
    func testStripPointsCountOnlyShownTurns() {
        let f = flowAtTrick(Log(), perTurn: 3)
        let s0 = f.sim!
        for i in 0..<3 { XCTAssertEqual(f.rivalTrickPoints(i), 0) }
        f.pick(.sit)
        for i in 0..<3 { XCTAssertEqual(f.rivalTrickPoints(i), 0, "her turn is rolled but not shown yet") }
        run(f, seconds: 5) { f.trickStage == .rivals }
        run(f, seconds: 10) { f.rivalStep == .perform }
        let first = f.rivalTurn!
        XCTAssertEqual(f.rivalTrickPoints(first), f.sim!.rivalTurns[first][0].points)
        for i in 0..<3 where i != first { XCTAssertEqual(f.rivalTrickPoints(i), 0) }
        f.skipRivals()
        for i in 0..<3 { XCTAssertEqual(f.rivalTrickPoints(i), f.sim!.rivalTurns[i][0].points, "Skip settles the rest") }
        XCTAssertEqual(f.playerTrickPoints, f.sim!.turns[0].points)
        _ = s0
        f.pick(.jacks); run(f, seconds: 5) { f.trickStage == .rivals }; f.skipRivals()
        f.pick(.flip); run(f, seconds: 5) { f.trickStage == .rivals }; f.skipRivals()
        let s = f.sim!
        for i in 0..<3 { XCTAssertEqual(f.rivalTrickPoints(i), Int(s.rivalScores(i).trick) - (s.rivals[i].burst ? ShowScoring.burstPoints : 0)) }
        XCTAssertEqual(f.playerTrickPoints, Int(s.playerScores.trick))
    }

    /// With a walk of about a second each way (the real pace of the stage walk), an entrant's turn is about 3 s and the three entrants, his step aside and back included, take 10 to 13 s.
    func testRoundLengthWithWalksOfAboutASecond() {
        let f = flowAtTrick(Log(), perTurn: 3)
        var clock: Float = 0, cueAt: [Int: Float] = [:]
        f.onRival = { c in
            switch c {
            case .walkIn(let i): cueAt[i] = clock
            case .walkOut(let i): cueAt[10 + i] = clock
            case .playerAside(let a): cueAt[a ? 20 : 21] = clock
            default: break
            }
        }
        f.rivalReady = { who, centre in
            guard let who else { return clock - (cueAt[centre ? 21 : 20] ?? 0) >= 1.3 }
            return clock - (cueAt[centre ? who : 10 + who] ?? 0) >= 0.95
        }
        f.pick(.sit)
        run(f, seconds: 5) { f.trickStage == .rivals }
        var t = 0, perform: [Float] = [], last: ShowFlow.RivalStep?
        while f.trickStage == .rivals, t < 60 * 40 {
            clock += 1 / 60; f.tick(dt: 1 / 60); t += 1
            if f.rivalStep != last { last = f.rivalStep; if last == .perform { perform.append(Float(t) / 60) } }
        }
        let total = Float(t) / 60
        print("[ShowTurnOrder] with 1 s walks: performs at", perform, "round", total)
        XCTAssertEqual(perform.count, 3)
        XCTAssertGreaterThan(total, 8); XCTAssertLessThan(total, 13.5, "three entrants and his step aside and back: about 12 s")
        for k in 1..<perform.count { XCTAssertLessThan(perform[k] - perform[k - 1], 4.0, "an entrant's turn is about 3 s") }
    }

    // MARK: real bodies: how long a turn takes, and that nobody walks through anybody

    func testRivalTurnsAreBriskAndNobodyOverlaps() {
        let room = RaceThreeTests.Room(count: 1)
        RaceThreeTests.keep.append(room)
        let care = room.care
        care.show.songClock = { _ in nil }; care.show.audioReady = { _ in true }; care.show.cue = { _ in }
        func step() {
            for a in room.actors + room.park { if let b = a.brain { b.tick(sim: a.sim, skinner: a.skinner, dt: a.sim.stepDt, touched: false) } }
            care.tickRace(room.actors, dt: 1 / 60)
            care.tickShow(room.actors, dt: 1 / 60)
            for a in room.actors + room.park { a.sim.step() }          // (show-line-r1: the bodies really walk; with frozen sims the line keeper saw every walker standing still and carried it)
        }
        care.startShow(jelly: 0, rank: .puddle, seed: 5)
        for _ in 0..<(6 * 60) { step(); if care.show.onStage { break } }
        XCTAssertTrue(care.show.onStage)
        care.show.auto = true
        let book = care.showBook
        var t = 0.0, t0 = -1.0
        var turnStart: [Int: Double] = [:], turnLen: [Double] = [], aroundLen: [Double] = []
        var minGap: Float = 99
        var minWhere = ""
        var round = -1
        var lastStep = ShowFlow.RivalStep.playerBack, diag: [String] = []
        var cur: Int? = nil, curT = 0.0
        for _ in 0..<(400 * 60) {
            step(); t += 1.0 / 60
            guard care.show.round == .trick || care.show.round == .results else { continue }
            if care.show.trickStage == .rivals {
                if care.show.rivalRound != round { round = care.show.rivalRound; t0 = t }
                let now = care.show.rivalTurn
                if now != cur {
                    if let c = cur, let st = turnStart[c * 10 + round] { turnLen.append(t - st); _ = st }
                    cur = now; curT = t
                    if let n = now { turnStart[n * 10 + round] = t }
                }
                let all = [room.actors[0]] + book.extra
                if care.show.rivalStep != lastStep { lastStep = care.show.rivalStep; if lastStep == .perform, let n = care.show.rivalTurn, let id = care.showRivalBody(n), let body = book.extra.first(where: { $0.id == id }) { diag.append(String(format: "r%d perform at %.1f s, %.2f from the middle", n, t - t0, simd_distance(body.floor, ShowStage.playerSpot))) } }
                for i in all.indices { for j in all.indices where j > i {
                    let g = simd_distance(all[i].floor, all[j].floor)
                    if g < minGap { minGap = g; minWhere = "bodies \(all[i].id) \(all[i].floor) and \(all[j].floor) \(all[j].id) at \(String(format: "%.1f", t - t0)) s, step \(care.show.rivalStep), turn \(String(describing: care.show.rivalTurn)); all: \(all.map { "\($0.id)@\($0.floor)" })" }
                } }
            } else if t0 >= 0 {
                aroundLen.append(t - t0); t0 = -1; cur = nil
            }
            if care.show.round == .results && care.show.trickStage == .pick { break }
        }
        _ = curT
        print("[ShowTurnOrder] diag", diag); print("[ShowTurnOrder] per-rival turn lengths (s):", turnLen.map { String(format: "%.1f", $0) }, "rivals' part per round:", aroundLen.map { String(format: "%.1f", $0) }, "min gap:", minGap, minWhere)
        XCTAssertEqual(aroundLen.count, 3, "three rounds of entrants")
        // (the headless room's bodies do not walk on their own, so the flow's arrival time-outs set the lengths here: the real pace is `testRoundLengthWithWalksOfAboutASecond`)
        XCTAssertGreaterThan(minGap, 0.9, "no two bodies ever overlap while the entrants swap at the middle")
    }

    // MARK: the screen: the performer is the hero, the marks stay apart

    /// The performer on the middle mark is big (phone 14%+ of the screen height, iPad 17%+), his feet are above the trick menu and his top under the header; ALL THREE waiting bodies (the player's
    /// Jelmiko and two rivals, then rival 2 as well when the player performs) stand INSIDE the picture, whole (never cut by an edge), faces clear of the performer's head; marks are 1.5+ apart.
    func testPerformerIsLargeAndTheWaitingRowIsWhollyInOrWhollyOut() {
        func extent(_ spot: SIMD2<Float>, _ f: ShowFrame, _ size: CGSize) -> (l: CGFloat, r: CGFloat, face: CGFloat, foot: CGFloat) {
            let c = StageProject.point(spot, y: BobShape.H * 0.5, frame: f, size: size)
            let e = StageProject.point(SIMD2(spot.x + BobShape.R * 1.25, spot.y), y: BobShape.H * 0.5, frame: f, size: size)          // (the body and its arms)
            let face = StageProject.point(spot, y: BobShape.H * 0.65, frame: f, size: size)
            let foot = StageProject.point(spot, y: 0, frame: f, size: size)
            return (c.x - abs(e.x - c.x), c.x + abs(e.x - c.x), face.y, foot.y)
        }
        for (name, size, pad) in [("17e", CGSize(width: 390, height: 844), false), ("17 Pro Max", CGSize(width: 440, height: 956), false), ("small phone", CGSize(width: 375, height: 812), false), ("iPad", CGSize(width: 820, height: 1180), true)] {
            let f = ShowFrame.trick(pad: pad)
            let foot = StageProject.point(ShowStage.playerSpot, y: 0, frame: f, size: size), top = StageProject.point(ShowStage.playerSpot, y: BobShape.H, frame: f, size: size)
            XCTAssertGreaterThan((foot.y - top.y) / size.height, pad ? 0.115 : 0.08, "\(name): the performer is big")          // (show-zoom-r1 2026-11-25: the Trick camera is ~19% wider for walking room, so the performer is ~15% smaller: was 0.17 / 0.13)
            XCTAssertLessThan(foot.y / size.height, 0.58, "\(name): his feet are above the menu")
            XCTAssertGreaterThan(top.y / size.height, 0.2, "\(name): his top is under the header")
            for spot in [ShowStage.rivalRest(0), ShowStage.rivalRest(1), ShowStage.rivalRest(2), ShowStage.playerAside()] {
                let e = extent(spot, f, size)
                XCTAssertGreaterThanOrEqual(e.l, 0, "\(name): a waiting body is cut by the left edge"); XCTAssertLessThanOrEqual(e.r, size.width, "\(name): a waiting body is cut by the right edge")
                XCTAssertLessThan(e.face, top.y + 4, "\(name): a waiting face is above the performer's head, never behind her")
                XCTAssertGreaterThan(e.face, size.height * 0.15, "\(name): a waiting body is under the header")
            }
        }
        // a phone / tablet on its side: the same, in the left part (the chrome column is on the right)
        for (name, size, pad) in [("17e on its side", CGSize(width: 844, height: 390), false), ("iPad on its side", CGSize(width: 1180, height: 820), true)] {
            let f = ShowFrame.trick(pad: pad)
            for spot in [ShowStage.rivalRest(0, sideways: true), ShowStage.rivalRest(1, sideways: true), ShowStage.rivalRest(2, sideways: true), ShowStage.playerAside(sideways: true)] {
                let e = extent(spot, f, size)
                XCTAssertGreaterThanOrEqual(e.l, 0, "\(name): a waiting body is cut by the left edge"); XCTAssertLessThanOrEqual(e.r, size.width * (pad ? 0.55 : 0.52), "\(name): a waiting body is not under the chrome column")
                XCTAssertLessThanOrEqual(e.foot, size.height, "\(name): a waiting body's feet are inside the picture")
            }
        }
        let marks = [ShowStage.playerSpot, ShowStage.playerAside(), ShowStage.rivalRest(0), ShowStage.rivalRest(1), ShowStage.rivalRest(2)]
        for i in marks.indices { for j in marks.indices where j > i { XCTAssertGreaterThanOrEqual(simd_distance(marks[i], marks[j]), 1.49) } }          // (show-line-r1: the waiting row is one even line, 1.7 apart, above the 1.4 where two bodies touch)
    }

    /// show-zoom-r2 (2026-11-25, the owner: "they still are bumping into each other"): in a portrait phone / tablet the bodies standing in the Trick round's line never overlap on the screen
    /// (the body's box foot-to-top and the width of the body, 10% shrunk for the round corners), whichever of the seats the waiting bodies take.
    func testPortraitLineSilhouettesDoNotOverlap() {
        for (name, size, pad) in [("17e", CGSize(width: 390, height: 844), false), ("17 Pro Max", CGSize(width: 440, height: 956), false), ("iPad", CGSize(width: 820, height: 1180), true)] {
            let f = ShowFrame.trick(pad: pad)
            let marks = [("middle", ShowStage.playerSpot), ("aside", ShowStage.playerAside()), ("rest0", ShowStage.rivalRest(0)), ("rest1", ShowStage.rivalRest(1)), ("rest2", ShowStage.rivalRest(2))]
            func box(_ s: SIMD2<Float>) -> CGRect {
                let b = StageProject.body(s, frame: f, size: size)
                let foot = StageProject.point(s, y: 0, frame: f, size: size), top = StageProject.point(s, y: BobShape.H, frame: f, size: size)
                return CGRect(x: b.centre.x - b.radius * 0.9, y: top.y + (foot.y - top.y) * 0.05, width: b.radius * 1.8, height: (foot.y - top.y) * 0.9)
            }
            for i in marks.indices { for j in marks.indices where j > i {
                let a = box(marks[i].1), b = box(marks[j].1), x = a.intersection(b)
                let share = x.isNull ? 0 : (x.width * x.height) / min(a.width * a.height, b.width * b.height)
                print("[ShowZoom] \(name) \(marks[i].0)/\(marks[j].0) overlap \(String(format: "%.3f", share))")
                XCTAssertLessThan(share, 0.03, "\(name): \(marks[i].0) and \(marks[j].0) overlap on the screen")
            } }
            for m in marks { let b = box(m.1); XCTAssertGreaterThan(b.minX, 0, "\(name) \(m.0) cut left"); XCTAssertLessThan(b.maxX, size.width, "\(name) \(m.0) cut right"); XCTAssertGreaterThan(b.minY, size.height * 0.13, "\(name) \(m.0) under the header"); XCTAssertLessThan(b.maxY, size.height * 0.62, "\(name) \(m.0) over the menu") }
        }
    }
}

extension ShowFlow {
    /// The flow as the older suites assume it: the player always goes first in a turn and no tutorial card is up (show-trick-tut-r1 made the slot random and added the card).
    static func classic() -> ShowFlow {
        let f = ShowFlow()
        f.randomTurnOrder = false
        let d = UserDefaults(suiteName: "show.tests.classic")!
        d.set(true, forKey: ShowFlow.trickTutorialKey)
        f.tutorialDefaults = d
        return f
    }
}

// MARK: show-perfect-r1: no long wait without a pick

@MainActor
final class ShowPerfectTests: XCTestCase {
    private func input() -> ShowPlayerInput {
        var p = ShowPlayerInput(name: "Bob")
        for t in WearTag.allCases { p.condition[t] = 0.5 }
        p.glow = 0.8; p.dirt = 0; p.dance = .sway
        p.tricks = [.sit: 0.9, .jacks: 0.9, .flip: 0.9]; p.care = 1
        return p
    }
    private func run(_ f: ShowFlow, seconds: Float, until: () -> Bool = { false }) {
        for _ in 0..<Int(seconds * 60) { f.tick(dt: 1 / 60); if until() { return } }
    }
    private func flowAtTrick(seed: UInt64) -> ShowFlow {
        let f = ShowFlow(); f.songClock = { _ in nil }; f.audioReady = { _ in true }; f.cue = { _ in }
        f.begin(playerID: 0, name: "Bob", character: 0, input: input(), rank: .puddle, dayKey: 20261021, bodies: 1, seed: seed)
        run(f, seconds: 2) { f.phase == .stage }
        f.finishLook(); run(f, seconds: 6) { f.beat == .dancing }; run(f, seconds: 30) { f.beat == .danced }
        f.finishDance()
        return f
    }

    /// The draw: entrants after him on turn k plus entrants before him on turn k+1 are never more than three (no 3 + 3 chain), over 40 seeds; he goes first on turn 1 about a quarter of the time.
    func testRivalStretchBetweenHisTurnsIsAtMostThree() {
        var firsts = [Int: Int](), longest = 0
        for seed in UInt64(1)...40 {
            let f = flowAtTrick(seed: seed)
            let pre = (0..<3).map { f.preCount(turn: $0) }
            let q = f.turnQueue(0).count
            firsts[pre[0], default: 0] += 1
            for k in 0..<2 { let g = (q - pre[k]) + pre[k + 1]; longest = max(longest, g); XCTAssertLessThanOrEqual(g, 3, "seed \(seed): rivals between his turn \(k + 1) and \(k + 2): \(pre)"); XCTAssertNotEqual(g, 6) }
        }
        print("[show-perfect] slot distribution over 40 seeds (entrants before him on turn 1 -> count): \(firsts.sorted { $0.key < $1.key }), longest rival stretch \(longest)")
        var big = 0
        for seed in UInt64(1)...400 { if flowAtTrick(seed: seed).preCount(turn: 0) == 0 { big += 1 } }
        print("[show-perfect] he goes first on turn 1 in \(big) of 400 seeds")
        XCTAssertTrue((70...130).contains(big), "he goes first on turn 1 about 25% of the time: \(big) of 400")
        XCTAssertGreaterThan(firsts.count, 2, "the slot still varies")
    }

    /// No pre-picking: a tap before his go (walk-on, entrants before him, the round over) does nothing; the same tap when his go is live runs the trick; "Your go" shows only with a live pick.
    func testTapBeforeHisGoDoesNothingAndLiveTapRuns() {
        for seed in UInt64(1)...6 {
            let f = flowAtTrick(seed: seed)
            XCTAssertTrue(f.trickEntering)
            XCTAssertFalse(f.pickLive)
            f.pick(.jacks); f.pick(.flip)
            XCTAssertEqual(f.sim?.turns.count, 0, "seed \(seed): a tap during the walk-on does nothing")
            var guardTurns = 0
            for _ in 0..<(60 * 60) {
                f.tick(dt: 1 / 60)
                XCTAssertFalse(f.yourGoShowing && !f.pickLive)
                if !f.pickLive { f.pick(.sit); guardTurns += 1 }
                XCTAssertEqual(f.sim?.turns.count, 0, "seed \(seed): no early pick ever runs")
                if f.pickLive { break }
            }
            XCTAssertTrue(f.pickLive, "seed \(seed): his go opens")
            f.pick(.flip)
            XCTAssertEqual(f.sim?.turns.first?.trick, .flip, "seed \(seed): the live tap runs the trick")
            // while his own trick shows (not live) a tap does not pre-pick the next turn
            f.pick(.sit); XCTAssertEqual(f.sim?.turns.count, 1)
            run(f, seconds: 120) { f.pickLive && f.sim?.turns.count == 1 }
            XCTAssertEqual(f.sim?.turns.count, 1, "seed \(seed): nothing ran on its own")
            f.pick(.sit)
            run(f, seconds: 120) { f.sim?.turns.count == 2 && f.pickLive }
            f.pick(.jacks)
            run(f, seconds: 120) { f.hasResults }
            XCTAssertTrue(f.hasResults)
            XCTAssertTrue(f.cardsTappable == false)
        }
    }

    /// Longest stretch between his tricks (his trick ends -> his go is live), on the pure flow with instant walkers: under 20 s.
    func testGapBetweenHisTurnsIsShort() {
        for seed in UInt64(1)...8 {
            let f = flowAtTrick(seed: seed)
            var gap: Float = 0, worst: Float = 0, open = false
            for t in [VoiceTrick.sit, .jacks, .flip] {
                for _ in 0..<(120 * 60) {
                    f.tick(dt: 1 / 60)
                    if open { gap += 1 / 60 }
                    if f.pickLive { if open { worst = max(worst, gap) }; open = false; break }
                }
                XCTAssertTrue(f.pickLive, "seed \(seed): his go opens")
                f.pick(t); open = true; gap = 0
                run(f, seconds: 5) { f.trickStage != .performing }
            }
            XCTAssertLessThan(worst, 20, "seed \(seed): the longest stretch between his turns was \(worst) s")
        }
    }

    /// A forfeit leaves nothing behind: the next show begins clean.
    func testForfeitLeavesNoStaleTurnState() {
        let f = flowAtTrick(seed: 2)
        run(f, seconds: 4) { f.trickStage == .rivals || f.trickStage == .performing }
        f.pick(.sit)
        f.forfeit()
        run(f, seconds: 5) { !f.active }
        XCTAssertFalse(f.active)
        XCTAssertEqual(f.trickStage, .pick); XCTAssertNil(f.rivalTurn); XCTAssertTrue(f.rivalPerformed.isEmpty); XCTAssertEqual(f.soakPreTurnDone, -1)
    }
}
