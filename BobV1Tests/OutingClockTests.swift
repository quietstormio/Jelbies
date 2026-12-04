import XCTest
@testable import BobV1

/// 2026-11-06: game time runs `outingRateMul` times faster while the player is out (Town, competitions, café, park, groomer); home stays 1x.
@MainActor
final class OutingClockTests: XCTestCase {
    private var uptime = 1000.0

    private func makeClock(follow: Bool = false, forced: Double? = nil) -> DayClock {
        let suite = UUID().uuidString
        let d = UserDefaults(suiteName: suite)!
        d.removePersistentDomain(forName: suite)
        if follow { d.set(true, forKey: DayClock.followKey) }
        if let f = forced { d.set(f, forKey: "ClockHour") }
        uptime = 1000
        return DayClock(defaults: d, now: { Date(timeIntervalSince1970: 1_800_000_000) }, uptime: { self.uptime }, calendar: .current)
    }

    /// Runs `seconds` real seconds in 0.5 s frames (the clock ignores a step over 1 s).
    private func run(_ c: DayClock, _ seconds: Double) {
        for _ in 0..<Int(seconds * 2) { uptime += 0.5; c.refresh() }
    }

    func testHomeIsOneGameHourPerMinute() {
        let c = makeClock(); let t0 = c.gameTime
        run(c, 60)
        XCTAssertEqual(c.gameTime - t0, 1, accuracy: 1e-6)
    }

    func testOutingRunsTwiceAsFast() {
        let c = makeClock(); let t0 = c.gameTime
        c.setOutingRate(true)
        run(c, 60)
        XCTAssertEqual(c.gameTime - t0, GameClockTuning.outingRateMul, accuracy: 1e-6)
        XCTAssertEqual(GameClockTuning.outingRateMul, 2.0)
        c.setOutingRate(false)
        let t1 = c.gameTime
        run(c, 60)
        XCTAssertEqual(c.gameTime - t1, 1, accuracy: 1e-6, "home is back at 1x")
    }

    func testTheSwitchIsClean() {
        let c = makeClock(); let t0 = c.gameTime
        run(c, 30)                                     // 30 s at home = 0.5 h
        uptime += 0.4                                  // 0.4 s pass with no frame, THEN the player goes out: they belong to the home rate
        c.setOutingRate(true)
        XCTAssertEqual(c.gameTime - t0, 0.5 + 0.4 / 60, accuracy: 1e-6)
        uptime += 0.4                                  // 0.4 s out, then home again: those belong to the outing rate
        c.setOutingRate(false)
        XCTAssertEqual(c.gameTime - t0, 0.5 + 0.4 / 60 + 0.8 / 60, accuracy: 1e-6)
    }

    func testSleepoverSecondsFollowTheCurrentRate() {
        let c = makeClock()
        let home = c.secondsToSleepoverEnd!
        c.setOutingRate(true)
        XCTAssertEqual(c.secondsToSleepoverEnd!, home / 2, accuracy: 0.5)
    }

    func testRealClockAndForcedHourAreUntouched() {
        let f = makeClock(follow: true)
        f.setOutingRate(true)
        XCTAssertEqual(f.effectiveRateMul, 1)
        let h = makeClock(forced: 12)
        h.setOutingRate(true)
        XCTAssertEqual(h.effectiveRateMul, 1)
        XCTAssertEqual(h.hour, 12, accuracy: 1e-9)
        XCTAssertEqual(DayClock.shared.effectiveRateMul, 1, "under XCTest the shared clock is forced to noon")
    }
}

/// 2026-12-03: coming home from a competition or the park nudges the game clock ahead (returnHomeAdvanceHours), never into bedtime, only in game-clock mode.
@MainActor
final class ReturnHomeAdvanceTests: XCTestCase {
    private func makeClock(hour: Double, follow: Bool = false, forced: Double? = nil) -> DayClock {
        let suite = UUID().uuidString
        let d = UserDefaults(suiteName: suite)!
        d.removePersistentDomain(forName: suite)
        if follow { d.set(true, forKey: DayClock.followKey) }
        if let f = forced { d.set(f, forKey: "ClockHour") }
        d.set(hour, forKey: DayClock.gameKey)
        return DayClock(defaults: d, now: { Date(timeIntervalSince1970: 1_800_000_000) }, uptime: { 1000 }, calendar: .current)
    }

    func testTuning() {
        XCTAssertEqual(GameClockTuning.returnHomeAdvanceHours, 0.75)
        XCTAssertEqual(GameClockTuning.returnHomeSweep, 1.5)
    }

    /// Each of the four places comes home once: one nudge each (the screen calls `advance` once per true -> false).
    func testEachPlaceFiresOnce() {
        for place in ["race", "show", "volley", "park"] {
            let c = makeClock(hour: 24 + 12)
            let t0 = c.gameTime, skips = c.skipCount
            XCTAssertEqual(c.advance(), 0.75, accuracy: 1e-9, place)
            XCTAssertEqual(c.gameTime - t0, 0.75, accuracy: 1e-6, place)
            XCTAssertEqual(c.skipCount, skips + 1, place)
            XCTAssertTrue(c.isLapsing, place)
            XCTAssertEqual(c.day, 2)
        }
    }

    func testCapsAtBedtimeStart() {
        let c = makeClock(hour: 20.2)
        let got = c.advance()
        XCTAssertGreaterThan(got, 0); XCTAssertLessThan(got, 0.75)
        XCTAssertFalse(SleepHours.isNight(hour: c.hour), "lands on the day side of bedtime")
        XCTAssertTrue(SleepHours.isNight(hour: c.hour + 1.0 / 30), "...right at its start")
    }

    func testNoJumpAtOrAfterBedtimeAndNeverNewDay() {
        for h in [20.6, 22.0, 23.5, 3.0, 5.9] {
            let c = makeClock(hour: 24 + h)
            let t0 = c.gameTime
            XCTAssertEqual(c.advance(), 0, "\(h)")
            XCTAssertEqual(c.gameTime, t0, "\(h)")
            XCTAssertFalse(c.isLapsing)
        }
        let c = makeClock(hour: 24 + 20.0); let d = c.day
        c.advance()
        XCTAssertEqual(c.day, d)
    }

    func testOffInFollowRealAndForcedHour() {
        let f = makeClock(hour: 36, follow: true)
        XCTAssertEqual(f.advance(), 0); XCTAssertEqual(f.skipCount, 0); XCTAssertEqual(f.offsetHours, 0)
        let k = makeClock(hour: 36, forced: 12)
        XCTAssertEqual(k.advance(), 0); XCTAssertEqual(k.skipCount, 0); XCTAssertEqual(k.offsetHours, 0)
    }

    func testNoSweepStillMovesClock() {
        let c = makeClock(hour: 36); let t0 = c.gameTime
        c.advance(sweep: false)
        XCTAssertEqual(c.gameTime - t0, 0.75, accuracy: 1e-6)
        XCTAssertFalse(c.isLapsing)
    }
}
