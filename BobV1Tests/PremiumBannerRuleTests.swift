//
//  PremiumBannerRuleTests.swift
//  The Shop's premium entry: the small pill is always there; the big banner shows only after "played a while" (30 foreground minutes or a second calendar day) and not
//  once closed for the current pack set (a new pack slug makes it eligible again, when the play rule also holds).
//

import XCTest
@testable import BobV1

final class PremiumBannerRuleTests: XCTestCase {
    private var suites: [String] = []
    private let cal = Calendar(identifier: .gregorian)
    private let day1 = Date(timeIntervalSince1970: 1_800_000_000)
    private var day2: Date { day1.addingTimeInterval(26 * 3600) }
    override func tearDown() { for s in suites { UserDefaults().removePersistentDomain(forName: s) }; suites = [] }
    private func suite() -> UserDefaults { let n = "premiumbanner-\(UUID().uuidString)"; suites.append(n); return UserDefaults(suiteName: n)! }
    private func played(_ s: TimeInterval, first: Date?, now: Date) -> Bool { PremiumBannerRule.playedAWhile(seconds: s, firstPlayed: first, now: now, calendar: cal) }
    private func banner(_ played: Bool, _ closed: [String]?, _ cur: [String]) -> Bool { PremiumBannerRule.bannerVisible(played: played, closedWith: closed, current: cur) }

    func testBrandNewPlayerHasNoBannerButHasThePill() {
        let p = played(0, first: day1, now: day1)
        XCTAssertFalse(p)
        XCTAssertFalse(banner(p, nil, ["a"]))
        XCTAssertTrue(PremiumBannerRule.pillVisible)
    }
    func testThirtyMinutesMakesItEligible() {
        XCTAssertFalse(played(PremiumBannerRule.playedThreshold - 1, first: day1, now: day1))
        let p = played(PremiumBannerRule.playedThreshold, first: day1, now: day1)
        XCTAssertTrue(p); XCTAssertTrue(banner(p, nil, ["a"]))
        XCTAssertEqual(PremiumBannerRule.playedThreshold, 1800)
    }
    func testASecondCalendarDayMakesItEligibleWhateverTheMinutes() {
        XCTAssertTrue(played(0, first: day1, now: day2))
        XCTAssertTrue(played(0, first: .distantPast, now: day1))
    }
    func testClosingHidesIt() {
        XCTAssertFalse(banner(true, ["a", "b"], ["a", "b"]))
        XCTAssertTrue(PremiumBannerRule.pillVisible)
    }
    func testClosedSurvivesANewStoreInstance() {
        let d = suite()
        PremiumBannerStore(defaults: d).close(current: ["a", "b"])
        XCTAssertEqual(PremiumBannerStore(defaults: d).closedSlugs, ["a", "b"])
    }
    func testANewSlugBringsItBackOnlyWhenPlayedAWhile() {
        XCTAssertTrue(banner(true, ["a", "b"], ["a", "b", "c"]))
        XCTAssertFalse(banner(false, ["a", "b"], ["a", "b", "c"]))
        XCTAssertFalse(banner(true, ["a", "b", "c"], ["a", "b", "c"]), "closing again records the new list")
        XCTAssertFalse(banner(true, ["a", "b"], ["a"]), "a removed pack is not a new one")
    }
    func testThePillIsPresentInEveryCase() {
        for p in [false, true] { for closed in [nil, [], ["a"], ["a", "b"]] as [[String]?] { _ = banner(p, closed, ["a", "b"]); XCTAssertTrue(PremiumBannerRule.pillVisible) } }
    }
    func testPlayTimeSumsAcrossSessionsAndBootstrapsOldSaves() {
        let d = suite(); let pt = PlayTime(defaults: d)
        pt.bootstrap(now: day1, hasSave: false)
        XCTAssertEqual(pt.firstPlayed, day1)
        pt.becameActive(now: day1); pt.leftForeground(now: day1.addingTimeInterval(600))
        let pt2 = PlayTime(defaults: d); pt2.becameActive(now: day1.addingTimeInterval(1000))
        XCTAssertEqual(pt2.totalSeconds(now: day1.addingTimeInterval(1600)), 1200, accuracy: 0.01)
        let od = suite(); od.set(day1.addingTimeInterval(-60).timeIntervalSince1970, forKey: StartFlow.lastOnScreenKey)
        let old = PlayTime(defaults: od); old.bootstrap(now: day1, hasSave: true)
        XCTAssertTrue(played(0, first: old.firstPlayed, now: day1), "an existing save (last on screen a minute ago) counts as played a while at once")
        let fresh = PlayTime(defaults: suite()); fresh.bootstrap(now: day1, hasSave: false)
        XCTAssertFalse(played(0, first: fresh.firstPlayed, now: day1), "a brand-new install does not")
        old.bootstrap(now: day1.addingTimeInterval(9999), hasSave: false)
        XCTAssertEqual(old.firstPlayed, .distantPast, "written only once")
    }
    func testLivePackListIsNotEmpty() { XCTAssertFalse(PremiumBannerStore.liveSlugs.isEmpty) }
}
