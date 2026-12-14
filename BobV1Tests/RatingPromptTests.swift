import XCTest
@testable import BobV1

@MainActor
final class RatingPromptTests: XCTestCase {
    private let v = "1.0"
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    private func ok(days: Int = 2, hours: Double = 3, sessions: Int = 5, askedVersion: String? = nil, askedAt: Date? = nil, now: Date? = nil) -> Bool {
        RatingRules.eligible(days: days, seconds: hours * 3600, sessions: sessions, askedVersion: askedVersion, askedAt: askedAt, version: v, now: now ?? t0)
    }

    func testEligibleAtTheThresholds() { XCTAssertTrue(ok()) }
    func testOneDayIsNotEnough() { XCTAssertFalse(ok(days: 1)) }
    func testTwoHoursFiftyNineIsNotEnough() { XCTAssertFalse(ok(hours: 2.98)) }
    func testFourSessionsIsNotEnough() { XCTAssertFalse(ok(sessions: 4)) }
    func testOncePerVersion() {
        XCTAssertFalse(ok(askedVersion: "1.0", askedAt: t0.addingTimeInterval(-400 * 86_400)))
        XCTAssertTrue(ok(askedVersion: "0.9", askedAt: t0.addingTimeInterval(-400 * 86_400)))
    }
    func testHundredTwentyDayGap() {
        XCTAssertFalse(ok(askedVersion: "0.9", askedAt: t0.addingTimeInterval(-119 * 86_400)))
        XCTAssertTrue(ok(askedVersion: "0.9", askedAt: t0.addingTimeInterval(-120 * 86_400)))
    }
    func testHomeOnly() {
        XCTAssertTrue(RatingRules.calm(.init()))
        XCTAssertFalse(RatingRules.calm(.init(home: false)))
        XCTAssertFalse(RatingRules.calm(.init(active: false)))
    }
    func testCalmOnly() {
        XCTAssertFalse(RatingRules.calm(.init(overlayOpen: true)))
        XCTAssertFalse(RatingRules.calm(.init(micOpen: true)))
        XCTAssertFalse(RatingRules.calm(.init(busy: true)))
    }

    // the helper end to end on a private suite and a fake clock
    private func made(_ name: String) -> (RatingPrompt, PlayTime, () -> Date, (TimeInterval) -> Void) {
        let d = UserDefaults(suiteName: "RatingPromptTests.\(name).\(UUID())")!
        let play = PlayTime(defaults: d)
        let p = RatingPrompt(defaults: d, play: play)
        var clock = t0
        p.now = { clock }; p.version = v
        return (p, play, { clock }, { clock = clock.addingTimeInterval($0) })
    }
    private func playedEnough(_ p: RatingPrompt, _ play: PlayTime, advance: (TimeInterval) -> Void) {
        for _ in 0..<5 { p.noteLaunch() }
        advance(86_400); p.noteDay()
        play.becameActive(now: t0); play.leftForeground(now: t0.addingTimeInterval(3 * 3600))
    }
    func testCountersCountDistinctDaysAndSessions() {
        let (p, _, _, advance) = made("count")
        p.noteLaunch(); p.noteDay(); XCTAssertEqual(p.daysPlayed, 1); XCTAssertEqual(p.sessions, 1)
        advance(86_400); p.noteDay(); p.noteDay(); XCTAssertEqual(p.daysPlayed, 2)
    }
    func testNothingFiresWithoutAHappyMoment() {
        let (p, play, _, advance) = made("nohappy")
        playedEnough(p, play, advance: advance)
        XCTAssertTrue(p.eligible)
        for _ in 0..<10 { advance(1); XCTAssertFalse(p.tick(.init())) }
    }
    func testFiresOnceAfterThreeCalmSecondsThenNeverAgainThisVersion() {
        let (p, play, _, advance) = made("fire")
        playedEnough(p, play, advance: advance)
        p.noteHappy()
        XCTAssertFalse(p.tick(.init()))          // calm starts
        advance(2.9); XCTAssertFalse(p.tick(.init()))
        advance(0.2); XCTAssertTrue(p.tick(.init()))
        p.noteHappy(); advance(10)
        XCTAssertFalse(p.eligible); XCTAssertFalse(p.tick(.init()))
    }
    func testAMenuOpeningRestartsTheWait() {
        let (p, play, _, advance) = made("restart")
        playedEnough(p, play, advance: advance)
        p.noteHappy(); _ = p.tick(.init())
        advance(2.5); XCTAssertFalse(p.tick(.init(overlayOpen: true)))
        advance(2.5); XCTAssertFalse(p.tick(.init()))          // calm restarts here
        advance(3.1); XCTAssertTrue(p.tick(.init()))
    }
    func testNeverAwayFromHome() {
        let (p, play, _, advance) = made("away")
        playedEnough(p, play, advance: advance)
        p.noteHappy()
        for _ in 0..<20 { advance(1); XCTAssertFalse(p.tick(.init(home: false))) }
    }
    func testIneligiblePlayerIsNeverArmed() {
        let (p, _, _, advance) = made("young")
        p.noteLaunch(); p.noteHappy()
        XCTAssertFalse(p.armed)
        for _ in 0..<10 { advance(1); XCTAssertFalse(p.tick(.init())) }
    }
    func testAnOldHappyMomentExpires() {
        let (p, play, _, advance) = made("expire")
        playedEnough(p, play, advance: advance)
        p.noteHappy(); advance(RatingRules.armedSeconds + 1)
        XCTAssertFalse(p.armed); XCTAssertFalse(p.tick(.init()))
    }
}
