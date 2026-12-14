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

    func testDayOnePaysTwenty() {
        let c = claim(0)
        XCTAssertEqual(c?.day, 1); XCTAssertEqual(c?.coins, 20); XCTAssertEqual(c?.bonus, false)
    }
    func testConsecutiveDaysRiseThenCap() {
        let paid = (0..<8).compactMap { claim($0)?.coins }
        XCTAssertEqual(paid, [20, 30, 40, 50, 60, 70, 180, 80])          // day 7: the 80 cap + the 100 bonus; day 8: the cap again
    }
    func testEverySeventhDayAddsTheBonus() {
        XCTAssertEqual([7, 14, 21, 28].map { StreakBook.coins(day: $0) }, [180, 180, 180, 180])
        XCTAssertEqual([6, 8, 13, 15, 30].map { StreakBook.coins(day: $0) }, [70, 80, 80, 80, 80])
    }
    func testSkippingADayStartsOverAndKeepsTheBest() {
        for n in 0..<4 { _ = claim(n) }
        let c = claim(5)          // day 4 missed
        XCTAssertEqual(c?.day, 1); XCTAssertEqual(c?.coins, 20)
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
        XCTAssertEqual(claim(0)?.coins, 20)           // done: day 1 pays
    }
    func testWordsAndDays() {
        XCTAssertEqual(StreakBook.days(1), "1 day"); XCTAssertEqual(StreakBook.days(0), "0 days"); XCTAssertEqual(StreakBook.days(12), "12 days")
    }
    func testSeedMakesTheNextClaimThatDay() {
        StreakBook.seed(day: 7, now: day(0), calendar: cal, d)
        XCTAssertEqual(StreakBook.claim(ready: true, now: day(0), calendar: cal, d)?.day, 7)
        XCTAssertEqual(StreakBook.read(d)?.best, 7)
    }
    @MainActor func testTheCardPaysOnceWhenItAppearsAndNeverBlocksTheNextDay() {
        let book = TipBook(defaults: d)
        book.landscapePhone = { false }
        var paid = 0
        book.onStreakAppeared = { paid += 1 }
        book.requestStreak(day: 3, coins: 40)
        XCTAssertEqual(TipBook.card("streak")?.title, "Day 3 streak!"); XCTAssertEqual(TipBook.card("streak")?.body, "+40 JellyCoins")
        XCTAssertEqual(book.queue, ["streak"]); XCTAssertEqual(paid, 0, "queued is not paid")
        book.tick()
        XCTAssertEqual(book.current, "streak"); XCTAssertEqual(paid, 1)
        book.tick(); book.tick()
        XCTAssertEqual(paid, 1, "once")
        book.dismiss()
        XCTAssertNil(book.current)
        book.requestStreak(day: 4, coins: 50)          // a dismissed card never blocks the next day's
        XCTAssertEqual(book.queue, ["streak"])
    }
    @MainActor func testACardHeldByACoverIsNotPaid() {
        let book = TipBook(defaults: d)
        book.landscapePhone = { false }
        var cover = true
        book.coverUp = { cover }
        var paid = 0
        book.onStreakAppeared = { paid += 1 }
        book.requestStreak(day: 1, coins: 20)
        book.tick()
        XCTAssertNil(book.current); XCTAssertEqual(paid, 0)
        cover = false
        book.tick()
        XCTAssertEqual(book.current, "streak"); XCTAssertEqual(paid, 1, "paid when it comes up, not before")
    }
}
