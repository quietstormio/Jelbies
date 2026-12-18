//
//  VolleyPlayTests.swift
//  How Jelly Volleyball PLAYS (volley-play-r1): prints the measuring table and pins the rules the work puts in. Seeded matches of the pure sim against the scripted players of VolleyHarness.
//

import XCTest
import simd
@testable import BobV1

@MainActor
final class VolleyPlayTests: XCTestCase {
    /// `TEST_RUNNER_VOLLEY_N` matches a cell (default 60; the ordinary script always plays at least 400).
    func testPlayTable() {
        let n = Int(ProcessInfo.processInfo.environment["VOLLEY_N"] ?? "") ?? 60
        print("VOLLEYPLAY n=\(n)\n" + VolleyPlayRig.table(n: n))
    }

    func testComputerServeFaults() {
        let want = Int(ProcessInfo.processInfo.environment["VOLLEY_SERVES"] ?? "") ?? 500
        print("VOLLEYSERVES\n" + VolleyPlayRig.serveFaults(want: want))
    }

    // MARK: 1 · the computer's serve

    /// No computer serve is thrown away: over 500+ seeded serves a court, none would land in the net body, none on the server's own side, none over the tape; the ones that would land out are the
    /// serve's own tiny fault chance (3 percent on the first two courts, 2 on the last two), and no serve is left unstruck.
    func testComputerServeIsStruckAndLandsIn() {
        for t in VolleyTier.allCases {
            let r = VolleyPlayRig.serveStats(tier: t, want: 2000)
            let out = Float(r.intent["out", default: 0]) / Float(r.serves)
            XCTAssertEqual(r.never, 0, "\(t.title): serves never struck")
            XCTAssertEqual(r.intent["net", default: 0], 0, "\(t.title): serves into the net")
            XCTAssertEqual(r.intent["own side", default: 0], 0, "\(t.title): serves on the server's own side")
            XCTAssertEqual(r.intent["tape", default: 0], 0, "\(t.title): serves over the tape")
            XCTAssertLessThanOrEqual(out, VolleySim.serveFault(t) + 0.012, "\(t.title): \(out * 100)% would land out")
            print("VOLLEYSERVE \(t.title) \(r.serves) serves, untouched out \(out * 100)%, \(r.intent)")
        }
    }

    // MARK: 3 · the player's own serve, and the serve line

    /// The player's serve is never thin air: whatever the scripted server does (taps at random moments, never taps again, walks the stick away from the toss, hammers the button), the ball is struck
    /// (0 whiffs), and it would land on the far court (not in the net, not on his own side, not over the tape).
    func testPlayerServeIsNeverThinAir() {
        let bots: [VolleyScriptProfile] = [.ordinary, VolleyScriptProfile.ordinary.with("randServe") { $0.serveTapRandom = true }, VolleyScriptProfile.ordinary.with("walkServe") { $0.serveWalk = true; $0.serveNoSecond = true },
                                           VolleyScriptProfile.ordinary.with("chaosServe") { $0.serveChaos = true }, VolleyScriptProfile.ordinary.with("eagerServe") { $0.serveEager = true }]
        for b in bots { for t in VolleyTier.allCases {
            var serves = 0, whiffs = 0, intent: [String: Int] = [:]
            for k in 0..<25 { let m = VolleyHarness.play(tier: t, seed: 700 + UInt64(k) * 7919, profile: b); serves += m.hServes; whiffs += m.hServeWhiffs; for (a, c) in m.hServeIntent { intent[a, default: 0] += c } }
            XCTAssertGreaterThan(serves, 30)
            XCTAssertEqual(whiffs, 0, "\(b.name) vs \(t.title): \(whiffs) of \(serves) serves lost with the ball never touched")
            for bad in ["net", "own side", "tape", "never"] { XCTAssertEqual(intent[bad, default: 0], 0, "\(b.name) vs \(t.title): \(bad) \(intent[bad, default: 0]) of \(serves) serves") }
        } }
    }

    /// "Ensure the user can't serve until they're behind the line": a server who taps as early and as often as he can and holds the stick toward the net the whole time (and the computer's servers)
    /// never tosses with his body ahead of the drawn line, and never strikes ahead of it: over 300 seeded player serves, 0 and 0.
    func testNoTossOrStrikeAheadOfTheServeLine() {
        let eager = VolleyScriptProfile.ordinary.with("eager") { $0.serveEager = true }
        var serves = 0, tossAhead = 0, strikeAhead = 0, allToss = 0, allAhead = 0
        var k: UInt64 = 0
        while serves < 300, k < 400 {
            let m = VolleyHarness.play(tier: VolleyTier.allCases[Int(k % 4)], seed: 4100 + k * 7919, profile: eager); k += 1
            serves += m.hServes; tossAhead += m.hTossAhead; strikeAhead += m.hStrikeAhead; allToss += m.tosses; allAhead += m.tossAhead + m.strikeAhead
        }
        XCTAssertGreaterThanOrEqual(serves, 300)
        XCTAssertEqual(tossAhead, 0, "tosses with the body ahead of the line")
        XCTAssertEqual(strikeAhead, 0, "strikes with the body ahead of the line")
        XCTAssertEqual(allAhead, 0, "any server (computer, teammate): \(allAhead) of \(allToss) tosses / strikes ahead of the line")
    }

    /// The button reads "Toss" all through the walk and is dimmed until the whole body is behind the line (or the stall guard has run out), and a tap before that does nothing.
    func testButtonSaysTossOnlyBehindTheLine() {
        let T = VolleyTuning.self
        var s = VolleySim(mode: .match(.sandcastle), mine: [VolleyStats(), VolleyStats()], seed: 5, firstServe: 0)
        for _ in 0..<2000 { s.tick(dt: 1.0 / 60); if s.phase == .serveWait { break } }
        XCTAssertEqual(s.phase, .serveWait)
        let i = s.servingPlayer
        s.setBody(i, x: -(T.drawnLine + T.bodyHalf - 0.05), z: 0, lift: 0, top: 1.35, grounded: true)          // (the body still overlaps the line)
        XCTAssertFalse(s.serverBehindLine); XCTAssertEqual(s.hitLabel, "Toss", "the serve label all through the walk, never Hit"); XCTAssertTrue(s.hitDimmed)
        s.tap(); XCTAssertEqual(s.phase, .serveWait, "a tap in front of the line does nothing")
        s.setBody(i, x: -(T.drawnLine + T.bodyHalf + 0.01), z: 0, lift: 0, top: 1.35, grounded: true)
        XCTAssertTrue(s.serverBehindLine); XCTAssertEqual(s.hitLabel, "Toss"); XCTAssertFalse(s.hitDimmed)
    }

    // MARK: 5 · teaching the controls

    /// The help words are short, five rows (the coach card has five steps), Title Case headings, and say nothing about screen directions beyond the left half to walk and the big button.
    func testHelpRowsAreShortAndPlain() {
        let rows = VolleyHelp.rows
        XCTAssertEqual(rows.count, VolleyFlow.coachSteps)
        XCTAssertEqual(rows.map { $0.1 }, ["Tap to Hit", "Time It", "Spike", "Aim (Extra)", "Serve and Win"])
        for r in rows {
            XCTAssertLessThanOrEqual(r.2.count, 175, "\(r.1): too long to read aloud")
            XCTAssertFalse(r.2.localizedCaseInsensitiveContains("swipe"), r.1)
            XCTAssertFalse(r.2.localizedCaseInsensitiveContains("toward"), r.1)
            XCTAssertFalse(r.2.localizedCaseInsensitiveContains("press"), "\(r.1): the game says tap")
        }
        XCTAssertTrue(rows.map { $0.2 }.joined(separator: " ").contains("left half of the screen"))
        XCTAssertEqual(rows.map { $0.2 }.joined(separator: " ").components(separatedBy: "left").count - 1, 1, "no direction words except the left half to walk")
        XCTAssertTrue(rows[3].2.contains("You never have to"), "aiming is optional")
    }

    /// The button says Spike in the air only when a second tap would really lean him into one (never when the spike is already planned): over whole matches of a player who also taps a second time.
    func testSpikeLabelInTheAirIsTruthful() {
        let bot = VolleyScriptProfile.ordinary.with("spike") { $0.alwaysSpike = true }
        var air = 0, planned = 0
        for t in VolleyTier.allCases { for k in 0..<12 { let m = VolleyHarness.play(tier: t, seed: 90 + UInt64(k) * 7919, profile: bot); air += m.spikeLabelAir; planned += m.spikeLabelAirPlanned } }
        XCTAssertEqual(planned, 0, "the label said Spike in the air \(planned) times with the spike already planned (of \(air))")
    }

    // MARK: 2 and 6 · honest mistakes, no double hits, no smash into the tape

    /// The computer's mistakes on a smash or a free ball look like honest play: not a habit of balls driven into the net, none far wide, and only an occasional ball just past the line.
    func testComputerMistakesLookLikeHonestPlay() {
        for t in [VolleyTier.sandcastle, .shore] {
            let r = VolleyPlayRig.measure(.ordinary, tier: t, n: 120)
            func n(_ k: String) -> Int { r.reasons[k, default: 0] }
            let netted = n("H dropped(free)") + n("H dropped(spike)")          // (the computer's own ball came down on its own side: into the net)
            let out = n("H out(C free)") + n("H out(C spike)")
            XCTAssertLessThanOrEqual(Float(netted) / Float(r.points), 0.05, "\(t.title): \(netted) of \(r.points) points were a free ball or smash that came down on the computer's own side")          // (the old play had 3.3% of those on Shore: short free balls count too, not only mistakes)
            XCTAssertLessThanOrEqual(Float(out) / Float(r.points), 0.06, "\(t.title): \(out) of \(r.points) points were a free ball or smash out")
            print("VOLLEYHONEST \(t.title) points \(r.points) netted \(netted) out \(out)")
        }
    }

    /// The double hit (a body hitting the ball that has only just left it, which ended in a fourth-touch fault) is gone: well under one fourth-touch fault a match on every court (it was 1 to 2.5).
    func testFourTouchFaultsAreRare() {
        for t in VolleyTier.allCases {
            let r = VolleyPlayRig.measure(.ordinary, tier: t, n: 100)
            XCTAssertLessThan(Float(r.faults4) / 100, 0.5, "\(t.title): \(r.faults4) fourth-touch faults in 100 matches")
            XCTAssertLessThanOrEqual(r.doubles, 5, "\(t.title): \(r.doubles) double hits in 100 matches")
        }
    }

    /// With the fixes the win rates of the ordinary scripted player (200 matches, seeds from 777) keep the gentle climb and the bands: a decent player wins most of the first court, a little less of each next one.
    func testWinRatesKeepTheirBands() {
        var rate: [VolleyTier: Float] = [:]
        for t in VolleyTier.allCases { rate[t] = VolleyPlayRig.measure(.ordinary, tier: t, n: 200, seed0: 777).win }
        print("VOLLEYBANDS ordinary \(rate)")
        XCTAssertTrue((68...90).contains(rate[.sandcastle]!), "Sandcastle \(rate[.sandcastle]!)")
        XCTAssertTrue((52...75).contains(rate[.shore]!), "Shore \(rate[.shore]!)")
        XCTAssertTrue((36...60).contains(rate[.reef]!), "Reef \(rate[.reef]!)")
        XCTAssertTrue((36...62).contains(rate[.tidal]!), "Tidal \(rate[.tidal]!)")
        XCTAssertGreaterThan(rate[.sandcastle]!, rate[.shore]!); XCTAssertGreaterThan(rate[.shore]!, rate[.reef]!)
    }

    // MARK: 4 · no serve dead-lock

    /// A server who cannot reach the serve spot (his body held in front of the line, as a blocked or clamped body would be) cannot stall the match: the serve starts after `serveStallSeconds`, for both teams.
    func testBlockedServerCannotStallTheMatch() {
        let T = VolleyTuning.self
        for first in 0...1 {
            var s = VolleySim(mode: .match(.sandcastle), mine: [VolleyStats(), VolleyStats()], seed: 11, firstServe: first)
            var waited: Float = 0, started = false
            for _ in 0..<4000 {
                s.tick(dt: 1.0 / 60)
                if s.phase == .serveWait {
                    let i = s.servingPlayer
                    s.setBody(i, x: Float(i < 2 ? -1 : 1) * 1.0, z: 0, lift: 0, top: 1.35, grounded: true)          // (held in front of the line)
                    waited = s.phaseT
                    if i < 2, s.serverMayToss { XCTAssertEqual(s.hitLabel, "Toss"); s.tap() }
                } else if s.phase == .rally { started = true; break }
            }
            XCTAssertTrue(started, "team \(first) never served")
            XCTAssertLessThanOrEqual(waited, T.serveStallSeconds + 0.5, "team \(first) waited \(waited) s")
        }
    }

    /// 2000 seeded serves a court all start within a sane time after the ready call (the longest wait is printed).
    func testEverySeededServeStartsInSaneTime() {
        var longest: Float = 0
        for t in VolleyTier.allCases {
            var tosses = 0, k: UInt64 = 0, worst: Float = 0
            while tosses < 2000, k < 4000 {
                let m = VolleyHarness.play(tier: t, seed: 30000 + k * 7919, profile: .ordinary); k += 1
                tosses += m.tosses; worst = max(worst, m.maxServeWait)
            }
            print("VOLLEYSERVEWAIT \(t.title): \(tosses) serves, longest wait \(worst) s")
            XCTAssertGreaterThanOrEqual(tosses, 2000)
            XCTAssertLessThan(worst, 8.0, "\(t.title): a serve took \(worst) s to start")
            longest = max(longest, worst)
        }
        XCTAssertLessThan(longest, 8.0)
    }
}
