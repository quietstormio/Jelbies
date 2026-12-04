//
//  RaceFinishMusicTests.swift
//  The race's result song starts when the player crosses the line (1st: the win song, 2nd / 3rd: its chill version, never again at the results),
//  and the first-race tip card holds the countdown until the player closes it.
//

import XCTest
import simd
@testable import BobV1

@MainActor
final class RaceFinishMusicTests: XCTestCase {
    /// `strong` unbeatable rivals ahead of the player, the rest standing still.
    private struct Rivals: RivalSource {
        var strong: Int
        func rivals(count: Int, player: RacerStats, playerTint: SIMD3<Float>, seed: UInt64) -> [Rival] {
            (0..<count).map { Rival(name: "R\($0)", tint: .one, stats: $0 < strong ? RacerStats(waddle: 1, focus: 1) : RacerStats(waddle: 0.05, focus: 0)) }
        }
    }

    private struct Run { var songs: [Jingle]; var atSongPhase: [SimPhaseSnapshot]; var place: Int?; var f: RaceFlow }
    private struct SimPhaseSnapshot { var results: Bool; var settled: Bool; var finished: Bool }

    private func run(strong: Int, playerWaddle: Float) -> Run {
        let f = RaceFlow(); f.rivalSource = Rivals(strong: strong); f.cue = { _ in }; f.recentRivals = nil; f.autoRate = 6
        f.wallet = DropsWallet(persists: false); f.onSwap = { _ in }
        var songs: [Jingle] = [], snaps: [SimPhaseSnapshot] = []
        f.jingle = { [unowned f] j in songs.append(j); snaps.append(SimPhaseSnapshot(results: f.sim?.phase == .results, settled: f.settled, finished: f.sim?.playerFinished ?? false)) }
        f.begin(playerID: 0, name: "Bob", player: RacerStats(waddle: playerWaddle, focus: 1), playerTint: JellyRoster.tint(0), rivalCount: 3, seed: 5, course: .puddle)
        for _ in 0..<(60 * 200) { _ = f.tick(dt: 1 / 60, bodyFree: { _ in true }, bodyReady: { _ in true }); if f.hasResults { break } }
        XCTAssertTrue(f.hasResults)
        return Run(songs: songs, atSongPhase: snaps, place: f.sim?.playerPlace, f: f)
    }

    func testFirstPlaceWinSongAtTheLineOnce() {
        let r = run(strong: 0, playerWaddle: 0.9)
        XCTAssertEqual(r.place, 1)
        XCTAssertEqual(r.songs, [.win], "one song, the win song")
        XCTAssertEqual(r.atSongPhase.first?.finished, true, "he had crossed the line")
        XCTAssertEqual(r.atSongPhase.first?.settled, false, "it started before the settlement")
        XCTAssertTrue(r.f.finishJingleFired)
    }

    func testSecondAndThirdPlaceChillSongAtTheLineOnce() {
        for strong in [1, 2] {
            let r = run(strong: strong, playerWaddle: 0.5)
            XCTAssertEqual(r.place, strong + 1, "the player's place")
            XCTAssertEqual(r.songs, [.winChill], "place \(strong + 1): one chill song, nothing again at the results")
            XCTAssertEqual(r.atSongPhase.first?.settled, false)
            XCTAssertEqual(r.atSongPhase.first?.finished, true)
        }
    }

    func testIdlePlayerKeepsTodaysResultsJingle() {
        let f = RaceFlow(); f.rivalSource = Rivals(strong: 0); f.cue = { _ in }; f.recentRivals = nil
        var songs: [Jingle] = []; f.jingle = { songs.append($0) }
        f.begin(playerID: 0, name: "Bob", player: RacerStats(waddle: 0.9, focus: 1), playerTint: JellyRoster.tint(0), rivalCount: 2, seed: 5, course: .puddle)
        for _ in 0..<(60 * 300) { _ = f.tick(dt: 1 / 60, bodyFree: { _ in true }, bodyReady: { _ in true }); if f.hasResults { break } }
        XCTAssertTrue(f.hasResults)
        XCTAssertFalse(f.sim?.playerFinished ?? true)
        XCTAssertTrue(songs.isEmpty, "no finish, no line song, and a player who never crossed gets no jingle at the results either (as before)")
    }

    func testSongByPlace() {
        XCTAssertEqual(RaceFlow.finishJingle(place: 1), .win)
        XCTAssertEqual(RaceFlow.finishJingle(place: 2), .winChill)
        XCTAssertEqual(RaceFlow.finishJingle(place: 3), .winChill)
        XCTAssertNil(RaceFlow.finishJingle(place: 4))
        XCTAssertEqual(Jingle.winChill.rawValue, "results_win_chill_1")
        XCTAssertNotNil(Bundle.main.url(forResource: "results_win_chill_1", withExtension: "m4a"), "the file ships")
    }

    // MARK: the tip card

    func testTipCardHoldsTheCountdownUntilGotIt() {
        let f = RaceFlow(); f.rivalSource = Rivals(strong: 0); f.cue = { _ in }; f.jingle = { _ in }; f.recentRivals = nil
        f.control = .pull
        var seen = 0
        f.tutorialNeeded = { true }; f.tutorialSeen = { seen += 1 }
        f.begin(playerID: 0, name: "Bob", player: RacerStats(waddle: 0.9, focus: 1), playerTint: JellyRoster.tint(0), rivalCount: 2, seed: 5, course: .puddle)
        XCTAssertTrue(f.tutorialPending)
        for _ in 0..<(60 * 30) { _ = f.tick(dt: 1 / 60, bodyFree: { _ in true }, bodyReady: { _ in true }) }          // 30 s on the track
        XCTAssertEqual(f.phase, .racing)
        XCTAssertEqual(f.ui.phase, .countdown, "still waiting: the countdown never started")
        XCTAssertEqual(f.sim?.clock ?? 1, 0, accuracy: 0.0001)
        XCTAssertEqual(seen, 0)
        f.dismissTutorial()
        XCTAssertEqual(seen, 1)
        XCTAssertFalse(f.tutorialPending)
        for _ in 0..<(60 * 8) { _ = f.tick(dt: 1 / 60, bodyFree: { _ in true }, bodyReady: { _ in true }) }
        XCTAssertNotEqual(f.ui.phase, .countdown, "after Got it the countdown ran")
        f.dismissTutorial()
        XCTAssertEqual(seen, 1, "once")
    }

    func testNoTipCardWhenSeenOrTapsControl() {
        let f = RaceFlow(); f.cue = { _ in }; f.jingle = { _ in }; f.recentRivals = nil
        f.tutorialNeeded = { false }; f.control = .pull
        f.begin(playerID: 0, name: "Bob", player: RacerStats(waddle: 0.9, focus: 1), playerTint: JellyRoster.tint(0), rivalCount: 2, seed: 5, course: .puddle)
        XCTAssertFalse(f.tutorialPending)
        f.abort()
        f.tutorialNeeded = { true }; f.control = .taps
        f.begin(playerID: 0, name: "Bob", player: RacerStats(waddle: 0.9, focus: 1), playerTint: JellyRoster.tint(0), rivalCount: 2, seed: 5, course: .puddle)
        XCTAssertFalse(f.tutorialPending, "the card teaches the pull")
    }

    // MARK: the tip card's demo + streak line

    func testTipDemoLoopsInRealTimeAndStreakLineMatchesTheMechanic() {
        let c = RaceTipDemoClock.self
        XCTAssertEqual(c.length, 3.2, "one real-time loop")
        XCTAssertEqual(c.frame(at: 0), c.frame(at: c.length), "it loops")
        XCTAssertEqual(c.frame(at: 0.6 + c.length).pull, c.frame(at: 0.6).pull, accuracy: 1e-9)
        let top = c.frame(at: c.pullEnd + 0.1)
        XCTAssertTrue(top.letGo); XCTAssertTrue(top.pull >= c.greenLo && top.pull <= c.greenHi, "let go inside the green")
        XCTAssertEqual(c.frame(at: c.hopEnd + 0.1).hop, 1)
        // the streak line is the real rule: perfect x1.28 + 0.025 per perfect before it, five at most
        let t = RacePullTuning()
        func v0(_ streak: Int) -> Float { t.shot(pull: RacePullGesture.demoPull, streak: streak, widen: 0).v0 }
        XCTAssertGreaterThan(v0(1), v0(0)); XCTAssertGreaterThan(v0(5), v0(4)); XCTAssertEqual(v0(5), v0(9), accuracy: 1e-5, "capped at five")
        XCTAssertEqual(v0(5) / v0(0), (1.28 + 0.025 * 5) / 1.28, accuracy: 1e-4)
        XCTAssertLessThanOrEqual(RaceHelp.streak.split(separator: " ").count, 12)
        XCTAssertLessThanOrEqual(RaceHelp.tip.split(separator: " ").count, 16)
        XCTAssertTrue(RaceHelp.rows.contains { $0.2.contains("in a row") }, "the ? help explains it")
    }
}
