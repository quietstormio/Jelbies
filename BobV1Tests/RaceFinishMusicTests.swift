//
//  RaceFinishMusicTests.swift
//  The race's result song starts when the player crosses the line (1st: the win song, 2nd / 3rd: its chill version, never again at the results),
//  and the first-race tip card holds the countdown until the player closes it.
//

import XCTest
import AVFoundation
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

    private struct Run { var songs: [Jingle]; var delays: [TimeInterval]; var atSongPhase: [SimPhaseSnapshot]; var place: Int?; var f: RaceFlow }
    private struct SimPhaseSnapshot { var results: Bool; var settled: Bool; var finished: Bool }

    private func run(strong: Int, playerWaddle: Float) -> Run {
        let f = RaceFlow(); f.rivalSource = Rivals(strong: strong); f.cue = { _ in }; f.recentRivals = nil; f.autoRate = 6
        f.wallet = DropsWallet(persists: false); f.onSwap = { _ in }
        var songs: [Jingle] = [], snaps: [SimPhaseSnapshot] = [], delays: [TimeInterval] = []
        f.jingle = { [unowned f] j, d in delays.append(d); songs.append(j); snaps.append(SimPhaseSnapshot(results: f.sim?.phase == .results, settled: f.settled, finished: f.sim?.playerFinished ?? false)) }
        f.begin(playerID: 0, name: "Bob", player: RacerStats(waddle: playerWaddle, focus: 1), playerTint: JellyRoster.tint(0), rivalCount: 3, seed: 5, course: .puddle)
        for _ in 0..<(60 * 200) { _ = f.tick(dt: 1 / 60, bodyFree: { _ in true }, bodyReady: { _ in true }); if f.hasResults { break } }
        XCTAssertTrue(f.hasResults)
        return Run(songs: songs, delays: delays, atSongPhase: snaps, place: f.sim?.playerPlace, f: f)
    }

    func testFirstPlaceWinSongAtTheLineOnce() {
        let r = run(strong: 0, playerWaddle: 0.9)
        XCTAssertEqual(r.place, 1)
        XCTAssertEqual(r.songs, [.win], "one song, the win song")
        XCTAssertEqual(r.atSongPhase.first?.finished, true, "he had crossed the line")
        XCTAssertEqual(r.atSongPhase.first?.settled, false, "it started before the settlement")
        XCTAssertTrue(r.f.finishJingleFired)
    }

    /// Owner 12-09: the finish effect and the win song must not sound together. The song's start (delay after the line, where the effect starts) is not before the
    /// effect's end: the longest bundled race_finish take, plus the gap.
    func testFirstPlaceWinSongWaitsForTheFinishEffect() throws {
        let r = run(strong: 0, playerWaddle: 0.9)
        XCTAssertEqual(r.delays, [RaceWinAudio.jingleDelay], "the win song is asked with the delay")
        var longest = 0.0
        for n in 1...2 {
            let u = try XCTUnwrap(Bundle.main.url(forResource: "race_finish_\(n)", withExtension: "m4a"))
            let f = try AVAudioFile(forReading: u)
            longest = max(longest, Double(f.length) / f.processingFormat.sampleRate)
        }
        XCTAssertGreaterThanOrEqual(RaceWinAudio.finishEffectLength, longest, "the assumed effect length covers every take (\(longest) s)")
        XCTAssertGreaterThanOrEqual(r.delays[0], longest + 0.15 - 0.001, "music start >= effect end + the gap")
        XCTAssertLessThan(r.delays[0], 2.6, "still a prompt song")
    }

    /// 2nd / 3rd place: the chill song waits for the finish effect too (same delay as the win song).
    func testPodiumChillSongWaitsForTheFinishEffect() {
        for strong in [1, 2] {
            let r = run(strong: strong, playerWaddle: 0.5)
            XCTAssertEqual(r.songs, [.winChill]); XCTAssertEqual(r.delays, [RaceWinAudio.jingleDelay], "place \(strong + 1)")
            XCTAssertGreaterThanOrEqual(r.delays[0], 2.019 + 0.15 - 0.001)
        }
    }

    /// Going home / a forfeit / an abort drops a song still waiting.
    func testLeavingCancelsAWaitingSong() {
        let f = RaceFlow(); f.rivalSource = Rivals(strong: 0); f.cue = { _ in }; f.recentRivals = nil; f.autoRate = 6
        f.wallet = DropsWallet(persists: false); f.onSwap = { _ in }; f.jingle = { _, _ in }
        var cancels = 0; f.jingleCancel = { cancels += 1 }
        f.begin(playerID: 0, name: "Bob", player: RacerStats(waddle: 0.9, focus: 1), playerTint: JellyRoster.tint(0), rivalCount: 3, seed: 5, course: .puddle)
        for _ in 0..<(60 * 200) { _ = f.tick(dt: 1 / 60, bodyFree: { _ in true }, bodyReady: { _ in true }); if f.hasResults { break } }
        let before = cancels
        f.goHome()
        XCTAssertGreaterThan(cancels, before, "goHome cancels the waiting song")
        let g = RaceFlow(); var c2 = 0; g.jingleCancel = { c2 += 1 }
        g.abort()          // (not started: nothing to cancel)
        XCTAssertEqual(c2, 0)
    }

    /// The hub: a delayed song is pending, can be cancelled, and never starts after a cancel.
    @MainActor func testHubDelayedSongCancel() {
        let hub = AudioHub.shared
        hub.playJingle(.win, after: 5); XCTAssertTrue(hub.jinglePending)
        hub.cancelPendingJingle(); XCTAssertFalse(hub.jinglePending)
    }

    /// The real hub's schedule, wall clock: a first-place finish asks for the finish effect, then the win song; the song's request comes after the effect has ended
    /// (the hub is muted under XCTest, so the requests are seen by their drop reason; the timing is the real `DispatchQueue` one).
    func testRealHubFinishEffectThenSongTimeline() throws {
        var log: [(String, Double)] = []
        let t0 = CACurrentMediaTime()
        AudioHub.dropTap = { what, _ in if what == "play:race_finish" || what.hasPrefix("jingle:") { log.append((what, CACurrentMediaTime() - t0)) } }
        defer { AudioHub.dropTap = nil; AudioHub.shared.cancelPendingJingle() }
        let f = RaceFlow(); f.rivalSource = Rivals(strong: 0); f.recentRivals = nil; f.autoRate = 6          // (cue and jingle: the real AudioHub)
        f.wallet = DropsWallet(persists: false); f.onSwap = { _ in }
        f.begin(playerID: 0, name: "Bob", player: RacerStats(waddle: 0.9, focus: 1), playerTint: JellyRoster.tint(0), rivalCount: 3, seed: 5, course: .puddle)
        for _ in 0..<(60 * 200) { _ = f.tick(dt: 1 / 60, bodyFree: { _ in true }, bodyReady: { _ in true }); if f.hasResults { break } }
        XCTAssertTrue(f.hasResults)
        let tEffect = try XCTUnwrap(log.first { $0.0 == "play:race_finish" }?.1)
        XCTAssertFalse(log.contains { $0.0.hasPrefix("jingle:") }, "the song does not start together with the effect")
        let e = expectation(description: "song"); DispatchQueue.main.asyncAfter(deadline: .now() + RaceWinAudio.jingleDelay + 0.6) { e.fulfill() }
        wait(for: [e], timeout: 5)
        let tSong = try XCTUnwrap(log.first { $0.0.hasPrefix("jingle:") }?.1)
        print("RACEWIN-TIMELINE", log.map { String(format: "%@ @ %.3f s", $0.0, $0.1 - tEffect) }.joined(separator: " | "))
        XCTAssertGreaterThanOrEqual(tSong - tEffect, 2.02 + 0.15 - 0.01, "the song starts after the longest finish effect plus the gap")
        XCTAssertLessThan(tSong - tEffect, 2.17 + 0.5)
        XCTAssertEqual(log.filter { $0.0.hasPrefix("jingle:") }.count, 1, "one song")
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
        var songs: [Jingle] = []; f.jingle = { j, _ in songs.append(j) }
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
        let f = RaceFlow(); f.rivalSource = Rivals(strong: 0); f.cue = { _ in }; f.jingle = { _, _ in }; f.recentRivals = nil
        f.control = .pull
        var seen = 0
        f.tutorialNeeded = { true }; f.tutorialSeen = { seen += 1 }
        f.begin(playerID: 0, name: "Bob", player: RacerStats(waddle: 0.9, focus: 1), playerTint: JellyRoster.tint(0), rivalCount: 2, seed: 5, course: .puddle)
        XCTAssertTrue(f.tutorialPending)
        XCTAssertTrue(f.tutorialThisRace)
        for _ in 0..<(60 * 30) { _ = f.tick(dt: 1 / 60, bodyFree: { _ in true }, bodyReady: { _ in true }) }          // 30 s on the track
        XCTAssertEqual(f.phase, .racing)
        XCTAssertEqual(f.ui.phase, .countdown, "still waiting: the countdown never started")
        XCTAssertEqual(f.sim?.clock ?? 1, 0, accuracy: 0.0001)
        XCTAssertEqual(seen, 0)
        f.dismissTutorial()
        XCTAssertEqual(seen, 1)
        XCTAssertFalse(f.tutorialPending)
        XCTAssertTrue(f.tutorialThisRace, "stays true through this race's countdown")
        for _ in 0..<(60 * 8) { _ = f.tick(dt: 1 / 60, bodyFree: { _ in true }, bodyReady: { _ in true }) }
        XCTAssertNotEqual(f.ui.phase, .countdown, "after Got it the countdown ran")
        f.dismissTutorial()
        XCTAssertEqual(seen, 1, "once")
    }

    /// Skip: the card goes, the countdown runs, and the countdown hint is back (like a race that never had a card).
    func testSkipOnTheTipCardStartsTheRaceLikeNoCard() {
        let f = RaceFlow(); f.rivalSource = Rivals(strong: 0); f.cue = { _ in }; f.jingle = { _, _ in }; f.recentRivals = nil
        f.control = .pull; f.tutorialNeeded = { true }
        f.begin(playerID: 0, name: "Bob", player: RacerStats(waddle: 0.9, focus: 1), playerTint: JellyRoster.tint(0), rivalCount: 2, seed: 5, course: .puddle)
        XCTAssertTrue(f.tutorialPending); XCTAssertTrue(f.tutorialThisRace)
        f.skipTutorial()
        XCTAssertFalse(f.tutorialPending); XCTAssertFalse(f.tutorialThisRace)
        for _ in 0..<(60 * 8) { _ = f.tick(dt: 1 / 60, bodyFree: { _ in true }, bodyReady: { _ in true }) }
        XCTAssertNotEqual(f.ui.phase, .countdown, "after Skip the countdown ran")
    }

    func testNoTipCardWhenSeenOrTapsControl() {
        let f = RaceFlow(); f.cue = { _ in }; f.jingle = { _, _ in }; f.recentRivals = nil
        f.tutorialNeeded = { false }; f.control = .pull
        f.begin(playerID: 0, name: "Bob", player: RacerStats(waddle: 0.9, focus: 1), playerTint: JellyRoster.tint(0), rivalCount: 2, seed: 5, course: .puddle)
        XCTAssertFalse(f.tutorialPending)
        XCTAssertFalse(f.tutorialThisRace)
        f.abort()
        f.tutorialNeeded = { true }; f.control = .taps
        f.begin(playerID: 0, name: "Bob", player: RacerStats(waddle: 0.9, focus: 1), playerTint: JellyRoster.tint(0), rivalCount: 2, seed: 5, course: .puddle)
        XCTAssertFalse(f.tutorialPending, "the card teaches the pull")
    }

    func testStreakLineMatchesTheMechanic() {
        let t = RacePullTuning()
        func v0(_ streak: Int) -> Float { t.shot(pull: RacePullGesture.demoPull, streak: streak, widen: 0).v0 }
        XCTAssertGreaterThan(v0(1), v0(0)); XCTAssertGreaterThan(v0(5), v0(4)); XCTAssertEqual(v0(5), v0(9), accuracy: 1e-5, "capped at five")
        XCTAssertEqual(v0(5) / v0(0), (1.28 + 0.025 * 5) / 1.28, accuracy: 1e-4)
        XCTAssertLessThanOrEqual(RaceHelp.streak.split(separator: " ").count, 12)
        XCTAssertLessThanOrEqual(RaceHelp.tip.split(separator: " ").count, 16)
        XCTAssertTrue(RaceHelp.rows.contains { $0.2.contains("in a row") }, "the ? help explains it")
    }
}
