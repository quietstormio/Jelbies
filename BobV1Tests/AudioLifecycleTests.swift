//
//  AudioLifecycleTests.swift
//  The audio hub after the system's audio service restarts (media services reset), after a memory warning, and the opening story's music after a trip to the background.
//  The observers are registered in `start()`, so the hub tests go through `start()` (scene engine off, a real effect name) and cancel the 1.5 s effect preload
//  so the pool holds only what the test fires.
//

import XCTest
import AVFoundation
@testable import BobV1

@MainActor
final class AudioLifecycleTests: XCTestCase {
    private func makeHub() -> AudioHub {
        let hub = AudioHub(defaults: UserDefaults(suiteName: UUID().uuidString)!, muted: false)
        hub._sceneEngineDisabled = true
        hub.start()
        hub._cancelPreloadForTest()
        return hub
    }
    override func tearDown() { AudioHub.playedTap = nil; AudioHub._playQueueHold?.signal(); AudioHub._playQueueHold = nil; super.tearDown() }

    /// Polls the main actor (a test, not the app) until `cond` holds or `seconds` pass.
    private func waitFor(_ seconds: Double = 5, _ cond: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end { if cond() { return true }; try? await Task.sleep(nanoseconds: 20_000_000) }
        return cond()
    }

    // MARK: commit 1: the reset rebuild

    /// A real reset notification (three times, as the phone logged) -> ONE rebuild after the session is back: the effect pool is empty, the ambience player is a new
    /// object at the same fader level, the next real effect makes a fresh player and plays it.
    func testThreeResetsRebuildOnceAndEffectsComeBack() async throws {
        let hub = makeHub()
        hub._fire("boop_1")
        let made = await waitFor { hub._poolCount("boop_1") == 1 }
        XCTAssertTrue(made, "the first effect builds a pooled player")
        let oldPool = hub._poolPlayers("boop_1")          // (strong references: a freed player's address is reused by the next one, so identity is compared on live objects)
        let oldAmb = try XCTUnwrap(hub._ambDayPlayer)
        hub._setAmbDayFaderForTest(0.6)

        hub._injectMediaServicesReset(); hub._injectMediaServicesReset(); hub._injectMediaServicesReset()
        let rebuilt = await waitFor { hub._mediaResetRebuilds >= 1 && !hub._pendingResume && !hub._sessionRetryInFlight }
        await hub._settleResume()
        XCTAssertTrue(rebuilt, "the rebuild runs once the session is back (rebuilds=\(hub._mediaResetRebuilds))")
        try? await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertEqual(hub._mediaResetRebuilds, 1, "three notifications, one rebuild")
        XCTAssertFalse(hub._mediaResetPending)
        XCTAssertEqual(hub._poolCount("boop_1"), 0, "the dead pool is dropped")
        XCTAssertTrue(try XCTUnwrap(hub._ambDayPlayer) !== oldAmb, "the day-room ambience is a new player")
        XCTAssertEqual(try XCTUnwrap(hub._ambDayFaderLevel), 0.6, accuracy: 0.0001, "...at the same level")
        XCTAssertNotNil(hub._ambEvePlayer)

        var played = 0
        AudioHub.playedTap = { if $0 == "boop_1" { played += 1 } }
        hub._fire("boop_1")
        let fresh = await waitFor { hub._poolCount("boop_1") == 1 }
        XCTAssertTrue(fresh, "the next effect builds a fresh player")
        XCTAssertFalse(hub._poolPlayers("boop_1").contains { p in oldPool.contains { $0 === p } }, "the dead player is not reused")
        let heard = await waitFor { played >= 1 }
        XCTAssertTrue(heard, "and it plays")
    }

    /// The same through the seam the observer calls, three times in a row.
    func testThreeDirectResetsRebuildExactlyOnce() async throws {
        let hub = makeHub()
        hub._mediaResetForTest(); hub._mediaResetForTest(); hub._mediaResetForTest()
        XCTAssertTrue(hub._mediaResetPending)
        let done = await waitFor { hub._mediaResetRebuilds >= 1 && !hub._pendingResume && !hub._sessionRetryInFlight }
        await hub._settleResume()
        XCTAssertTrue(done)
        try? await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertEqual(hub._mediaResetRebuilds, 1)
        XCTAssertEqual(hub._mediaResetPasses, 2, "three notifications: the first acts at once, the other two share ONE more pass (not three)")
    }

    /// A reset that arrives in the background is rebuilt on the next return to the foreground (not in the background, not twice).
    func testResetInBackgroundRebuildsOnReturn() async throws {
        let hub = makeHub()
        let oldAmb = try XCTUnwrap(hub._ambDayPlayer)
        hub.setForeground(false)
        hub._mediaResetForTest()
        try? await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertEqual(hub._mediaResetRebuilds, 0, "nothing is built while the app is away")
        XCTAssertTrue(hub._mediaResetPending)
        XCTAssertTrue(hub._ambDayPlayer === oldAmb)
        hub.setForeground(true)
        let done = await waitFor { hub._mediaResetRebuilds >= 1 && !hub._pendingResume && !hub._sessionRetryInFlight }
        await hub._settleResume()
        XCTAssertTrue(done, "rebuilt on the return")
        XCTAssertEqual(hub._mediaResetRebuilds, 1)
        XCTAssertTrue(try XCTUnwrap(hub._ambDayPlayer) !== oldAmb)
    }

    /// The looped sounds a scene still wants come back as new players; the ones nobody wants are dropped (built again when asked for).
    func testResetRebuildsWantedLoops() async throws {
        let hub = makeHub()
        hub.beachAmbience(true)
        hub.raceCrowd(true)
        hub._installScrubForTest()
        let beach = try XCTUnwrap(hub._beachPlayer), crowd = hub._crowdPlayers, scrub = try XCTUnwrap(hub._scrubPlayer)
        XCTAssertEqual(crowd.count, 2)
        hub._mediaResetForTest()
        let done = await waitFor { hub._mediaResetRebuilds >= 1 && !hub._pendingResume && !hub._sessionRetryInFlight }
        await hub._settleResume()
        XCTAssertTrue(done)
        XCTAssertTrue(try XCTUnwrap(hub._beachPlayer) !== beach, "the beach loop (its scene still wants it) is a new player")
        XCTAssertEqual(hub._crowdPlayers.count, 2)
        XCTAssertFalse(hub._crowdPlayers.contains { p in crowd.contains { $0 === p } }, "the crowd loop (still wanted) is new")
        XCTAssertTrue(try XCTUnwrap(hub._scrubPlayer, "the scrub loop is rebuilt (nothing else would build it again)") !== scrub)
    }

    /// The mic (or Ears) holds the session: every pass starts the players at once, so a burst of notifications must still rebuild once, not three times.
    func testBurstWhileTheMicHoldsTheSessionRebuildsOnce() async throws {
        let hub = makeHub()
        hub.micSessionBegan()
        hub._mediaResetForTest(); hub._mediaResetForTest(); hub._mediaResetForTest()
        let done = await waitFor { hub._mediaResetRebuilds >= 1 }
        XCTAssertTrue(done)
        try? await Task.sleep(nanoseconds: 600_000_000)
        XCTAssertEqual(hub._mediaResetRebuilds, 1, "three notifications, one rebuild, also on the mic's synchronous path")
        _ = hub.micSessionEnded()
        await hub._settleResume()
    }

    // MARK: commit 2: a memory warning keeps a queued sound

    func testMemoryWarningKeepsQueuedPlayerAndDropsIdleOnes() async throws {
        let hub = makeHub()
        hub._fire("boop_1"); hub._fire("uitap_1")
        let ready = await waitFor { hub._poolCount("boop_1") == 1 && hub._poolCount("uitap_1") == 1 }
        XCTAssertTrue(ready)
        hub._stopPoolPlayers()          // both pooled players are idle now

        let hold = DispatchSemaphore(value: 0)
        AudioHub._playQueueHold = hold
        var played = 0
        AudioHub.playedTap = { if $0 == "boop_1" { played += 1 } }
        hub._fire("boop_1")          // hands the pooled player to the play queue, which is held: queued, not started
        XCTAssertEqual(hub._queuedCount, 1)

        hub._relieveMemoryForTest()
        XCTAssertEqual(hub._poolCount("boop_1"), 1, "the queued player survives the memory warning")
        XCTAssertEqual(hub._poolCount("uitap_1"), 0, "an idle prepared player is still dropped")

        hold.signal()
        AudioHub._playQueueHold = nil
        let heard = await waitFor { played >= 1 }
        XCTAssertTrue(heard, "the queued sound plays")
        XCTAssertEqual(hub._queuedCount, 0)
    }

    // MARK: commit 3: the opening story's music continues

    private func musicPlayer(at seconds: Double?) throws -> AVAudioPlayer {
        let u = try XCTUnwrap(Bundle(for: AudioHub.self).url(forResource: "opening_underscore", withExtension: "m4a"))
        let p = try AVAudioPlayer(contentsOf: u)
        p.prepareToPlay()
        if let s = seconds { p.currentTime = s }
        return p
    }

    func testResumeMusicPlaysOnlyPlayersPausedMidTrack() throws {
        let q = OpeningAudioPlayers()
        let mid = try musicPlayer(at: 5)
        let fresh = try musicPlayer(at: nil)
        let nearEnd = try musicPlayer(at: nil); nearEnd.currentTime = nearEnd.duration - 0.1
        let sfx = try musicPlayer(at: 5)
        q._adopt("mid", mid); q._adopt("fresh", fresh); q._adopt("end", nearEnd); q._adopt("beep#3", sfx)
        XCTAssertFalse(mid.isPlaying)
        q.resumeMusic()
        q._drain()
        XCTAssertTrue(mid.isPlaying, "music paused in the middle of the track plays on")
        XCTAssertFalse(fresh.isPlaying, "a player that never started is left alone")
        XCTAssertFalse(nearEnd.isPlaying, "a finished track is not restarted")
        XCTAssertFalse(sfx.isPlaying, "a one-shot sound (key with #) is never resumed")
        q.stop(fade: 0); q._drain()
    }

    /// The hub's gate: like `playOpening`, the story's music does not come back while the Music setting is off (or another app is playing).
    func testOpeningMusicStaysSilentWhenMusicIsOffAndPlaysWhenOn() throws {
        let hub = AudioHub(defaults: UserDefaults(suiteName: UUID().uuidString)!, muted: false)
        let p = try musicPlayer(at: 5)
        hub._adoptOpeningMusicForTest("mid", p)
        hub.settings.musicOn = false
        hub.resumeOpeningMusic(); hub._drainOpeningForTest()
        XCTAssertFalse(p.isPlaying, "music setting off: the story's music stays silent")
        hub.settings.musicOn = true
        hub.resumeOpeningMusic(); hub._drainOpeningForTest()
        XCTAssertTrue(p.isPlaying, "music setting on: it plays on")
        hub.stopOpening(fade: 0); hub._drainOpeningForTest()
    }

    func testSkippedStoryNeverRestarts() throws {
        let q = OpeningAudioPlayers()
        let mid = try musicPlayer(at: 5)
        q._adopt("mid", mid)
        q.stop(fade: 0)          // a skip / the end: the players leave the dictionary
        q.resumeMusic()
        q._drain()
        XCTAssertFalse(mid.isPlaying, "after a skip nothing restarts")
    }

    func testResumeIsIdempotentForAPlayingTrack() throws {
        let q = OpeningAudioPlayers()
        let mid = try musicPlayer(at: 5)
        q._adopt("mid", mid)
        q.resumeMusic(); q.resumeMusic(); q._drain()
        XCTAssertTrue(mid.isPlaying)
        let t = mid.currentTime
        q.resumeMusic(); q._drain()
        XCTAssertGreaterThanOrEqual(mid.currentTime, t, "a track that is already playing is not restarted")
        q.stop(fade: 0); q._drain()
    }
}
