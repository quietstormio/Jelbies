//
//  StreakTests.swift
//  The daily streak numbers and rules (Start/StreakBook.swift).
//

import XCTest
@testable import BobV1

final class StreakTests: XCTestCase {
    private var cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/New_York")!; return c }()
    private var d: UserDefaults!
    private let start = Date(timeIntervalSince1970: 1_800_000_000)          // a fixed day, midday in New York

    override func setUp() {
        super.setUp()
        d = UserDefaults(suiteName: "StreakTests.\(UUID().uuidString)")
    }
    private func day(_ n: Int, hour: Int = 0) -> Date { cal.date(byAdding: .day, value: n, to: start)!.addingTimeInterval(Double(hour) * 3600) }
    private func claim(_ n: Int, ready: Bool = true) -> StreakBook.Claim? { StreakBook.claim(ready: ready, now: day(n), calendar: cal, d) }

    func testDayOnePaysThirty() {
        let c = claim(0)
        XCTAssertEqual(c?.day, 1); XCTAssertEqual(c?.coins, 30); XCTAssertEqual(c?.bonus, false)
    }
    func testConsecutiveDaysRiseThenCap() {
        let paid = (0..<8).compactMap { claim($0)?.coins }
        XCTAssertEqual(paid, [30, 45, 60, 75, 90, 105, 270, 120])          // day 7: the 120 cap + the 150 bonus; day 8: the cap again
    }
    func testEverySeventhDayAddsTheBonus() {
        XCTAssertEqual([7, 14, 21, 28].map { StreakBook.coins(day: $0) }, [270, 270, 270, 270])
        XCTAssertEqual([6, 8, 13, 15, 30].map { StreakBook.coins(day: $0) }, [105, 120, 120, 120, 120])
    }
    func testSkippingADayStartsOverAndKeepsTheBest() {
        for n in 0..<4 { _ = claim(n) }
        let c = claim(5)          // day 4 missed
        XCTAssertEqual(c?.day, 1); XCTAssertEqual(c?.coins, 30)
        XCTAssertEqual(StreakBook.read(d), StreakBook.Record(last: StreakBook.dayKey(day(5), calendar: cal), current: 1, best: 4))
    }
    func testSameDayTwiceIsOneClaim() {
        XCTAssertNotNil(claim(0))
        XCTAssertNil(StreakBook.claim(ready: true, now: day(0, hour: 9), calendar: cal, d))
        XCTAssertNil(StreakBook.claim(ready: true, now: day(0, hour: 11), calendar: cal, d))
        XCTAssertEqual(StreakBook.read(d)?.current, 1)
    }
    func testClockMovedBackPaysNothingAndChangesNothing() {
        _ = claim(0); _ = claim(1); _ = claim(2)
        let before = StreakBook.read(d)
        XCTAssertNil(claim(1)); XCTAssertNil(claim(0)); XCTAssertNil(claim(-5))
        XCTAssertEqual(StreakBook.read(d), before)
        XCTAssertEqual(claim(3)?.day, 4)          // and the streak carries on from where it was
    }
    func testNotReadyClaimsNothingUntilTheWelcomeIsDone() {
        XCTAssertNil(claim(0, ready: false))          // the welcome gift / home tour is still going
        XCTAssertNil(StreakBook.read(d))
        XCTAssertEqual(claim(0)?.coins, 30)           // done: day 1 pays
    }
    func testFirstStreakWaitsForTenMinutesOfPlay() {
        XCTAssertFalse(StreakBook.mayOffer(hasRecord: false, totalPlaySeconds: 5 * 60, homeSecondsThisLaunch: 5 * 60))
        XCTAssertFalse(StreakBook.mayOffer(hasRecord: false, totalPlaySeconds: 599, homeSecondsThisLaunch: 599))
        XCTAssertTrue(StreakBook.mayOffer(hasRecord: false, totalPlaySeconds: 600, homeSecondsThisLaunch: 0))
        // play time is summed across sessions: 4 + 7 minutes in two launches is enough, even with little time at home in this launch
        let pt = PlayTime(defaults: d)
        pt.becameActive(now: start); pt.leftForeground(now: start.addingTimeInterval(240))
        pt.becameActive(now: start.addingTimeInterval(9000))
        XCTAssertFalse(StreakBook.mayOffer(hasRecord: false, totalPlaySeconds: pt.totalSeconds(now: start.addingTimeInterval(9000 + 300)), homeSecondsThisLaunch: 10))
        XCTAssertTrue(StreakBook.mayOffer(hasRecord: false, totalPlaySeconds: pt.totalSeconds(now: start.addingTimeInterval(9000 + 420)), homeSecondsThisLaunch: 10))
    }
    func testLaterDaysWaitOneMinuteAtHome() {
        _ = claim(0)          // a record exists now
        XCTAssertFalse(StreakBook.mayOffer(hasRecord: true, totalPlaySeconds: 99_999, homeSecondsThisLaunch: 0))
        XCTAssertFalse(StreakBook.mayOffer(hasRecord: true, totalPlaySeconds: 99_999, homeSecondsThisLaunch: 59))
        XCTAssertTrue(StreakBook.mayOffer(hasRecord: true, totalPlaySeconds: 0, homeSecondsThisLaunch: 60))
        XCTAssertNotNil(StreakBook.read(d))
    }
    func testWordsAndDays() {
        XCTAssertEqual(StreakBook.days(1), "1 day"); XCTAssertEqual(StreakBook.days(0), "0 days"); XCTAssertEqual(StreakBook.days(12), "12 days")
    }
    func testSeedMakesTheNextClaimThatDay() {
        StreakBook.seed(day: 7, now: day(0), calendar: cal, d)
        XCTAssertEqual(StreakBook.claim(ready: true, now: day(0), calendar: cal, d)?.day, 7)
        XCTAssertEqual(StreakBook.read(d)?.best, 7)
    }
    @MainActor private func bar() -> GameMessageCenter { let c = GameMessageCenter(); c.autoSchedule = false; c.tipShowing = { false }; return c }
    @MainActor func testTheBannerPaysOnceWhenItAppearsAndNeverBlocksTheNextDay() {
        let c = bar(); let t0 = Date()
        var paid = 0
        GameCare.postStreakMessage(day: 3, coins: 60, center: c) { paid += 1 }
        XCTAssertEqual(c.current?.text, "Day 3 streak! +60 JellyCoins"); XCTAssertEqual(paid, 1)
        c.tick(now: t0 + 0.5); c.tick(now: t0 + 1)
        XCTAssertEqual(paid, 1, "once")
        c.tick(now: t0 + 10)
        XCTAssertNil(c.current)
        GameCare.postStreakMessage(day: 4, coins: 50, center: c) { paid += 1 }          // the next day's line is never blocked
        XCTAssertEqual(c.current?.text, "Day 4 streak! +50 JellyCoins")
    }
    @MainActor func testABannerHeldBehindATipIsNotPaidUntilItComesUp() {
        let c = bar()
        var tip = true
        c.tipShowing = { tip }
        var paid = 0
        GameCare.postStreakMessage(day: 1, coins: 20, center: c) { paid += 1 }
        c.tick(now: Date())
        XCTAssertNil(c.current); XCTAssertEqual(paid, 0)
        tip = false
        c.tick(now: Date())
        XCTAssertEqual(c.current?.text, "Day 1 streak! +20 JellyCoins"); XCTAssertEqual(paid, 1, "paid when it comes up, not before")
    }
    @MainActor func testTheStreakLineStaysUpAtLeastFiveSeconds() {
        let c = bar(); let t0 = Date()
        GameCare.postStreakMessage(day: 1, coins: 30, center: c) { }
        let shown = c.current?.shownAt ?? t0
        c.tick(now: shown + 4.5)
        XCTAssertNotNil(c.current, "still readable at 4.5 s")
        c.tick(now: shown + 5.5)
        XCTAssertNil(c.current)
    }
    func testNewGameRestartsTheStreakPlayClockOnly() {
        let play = PlayTime(defaults: d); let t0 = Date(timeIntervalSince1970: 1_000)
        play.becameActive(now: t0)
        XCTAssertEqual(play.streakSeconds(now: t0 + 700), 700, accuracy: 0.01)
        play.resetStreakClock(now: t0 + 700)
        XCTAssertEqual(play.streakSeconds(now: t0 + 710), 10, accuracy: 0.01, "the running session before New Game does not count")
        XCTAssertEqual(play.totalSeconds(now: t0 + 710), 710, accuracy: 0.01, "the shared total (rating / Shop banner) is untouched")
        play.leftForeground(now: t0 + 720)
        XCTAssertEqual(play.streakSeconds(now: t0 + 800), 20, accuracy: 0.01)
    }
}
