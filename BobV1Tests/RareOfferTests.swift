//
//  RareOfferTests.swift
//  A rare Jelly Spring colour lasts a full 24 hours from the first sighting (across midnight), and the room says so once, only when it can be paid for and placed.
//

import XCTest
@testable import BobV1

@MainActor
final class RareOfferTests: XCTestCase {
    private var cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()
    private var d: UserDefaults!
    private var suite = ""

    override func setUp() {
        suite = "rare-\(UUID().uuidString)"; d = UserDefaults(suiteName: suite)!
        FullGame.devGrant = true          // (a full-game player who has played a long while, unless a test says otherwise)
    }
    override func tearDown() { FullGame.reset(); UserDefaults().removePersistentDomain(forName: suite) }

    func testNoNoticeForAFreePlayerOrInTheFirstSixDays() throws {
        let now = try rareEvening(); roster([0])
        var said = 0
        func check(full: Bool, day: Int) -> Bool { GameCare.rareNoticeCheck(coins: 10_000, coverUp: false, tipUp: false, busyBar: false, now: now, calendar: cal, defaults: d, fullGame: full, gameDay: day, post: { _ in said += 1 }) }
        XCTAssertFalse(check(full: false, day: 30), "a free player cannot adopt: never")
        XCTAssertFalse(check(full: true, day: 1), "brand-new player: quiet")
        XCTAssertFalse(check(full: true, day: 2), "still quiet on game day 2")
        XCTAssertFalse(check(full: true, day: 3), "still quiet on game day 3")
        XCTAssertFalse(check(full: true, day: 6), "still quiet on game day 6")
        XCTAssertEqual(said, 0)
        XCTAssertTrue(check(full: true, day: 7), "from game day 7 a full-game player hears it"); XCTAssertEqual(said, 1)
    }

    func testFullGamePlayerLaterHearsIt() throws {
        let now = try rareEvening(); roster([0])
        var said = 0
        XCTAssertTrue(GameCare.rareNoticeCheck(coins: 10_000, coverUp: false, tipUp: false, busyBar: false, now: now, calendar: cal, defaults: d, fullGame: true, gameDay: 9, post: { _ in said += 1 })); XCTAssertEqual(said, 1)
    }

    /// 22:00 UTC on the first seeded-rare day for `species` whose next two days are not rare.
    private func rareEvening(species: Int = 0) throws -> Date {
        var day = cal.date(from: DateComponents(year: 2027, month: 1, day: 1, hour: 22))!
        for _ in 0..<4000 {
            let k = JellyVariantBook.dayKey(day, calendar: cal)
            if JellyVariantBook.offer(species: species, dayKey: k) != nil, JellyVariantBook.offer(species: species, dayKey: k + 1) == nil, JellyVariantBook.offer(species: species, dayKey: k + 2) == nil { return day }
            day = cal.date(byAdding: .day, value: 1, to: day)!
        }
        throw XCTSkip("no rare day found")
    }

    func testOfferLastsAFullDayAcrossMidnightAndIsGoneAfter() throws {
        let seen = try rareEvening()          // 22:00, two hours before midnight
        XCTAssertNotNil(RareOffers.offer(species: 0, now: seen, calendar: cal, d), "first sighting starts the window")
        let nextDay23h = seen.addingTimeInterval(23 * 3600)          // 21:00 the next day: the seed for that day is NOT rare, the window still is
        XCTAssertNil(JellyVariantBook.offer(species: 0, dayKey: JellyVariantBook.dayKey(nextDay23h, calendar: cal)))
        XCTAssertNotNil(RareOffers.offer(species: 0, now: nextDay23h, calendar: cal, d), "still on offer 23 h later, across midnight")
        XCTAssertEqual(RareOffers.timeLeft(species: 0, now: nextDay23h, d) ?? 0, 3600, accuracy: 1)
        XCTAssertNil(RareOffers.offer(species: 0, now: seen.addingTimeInterval(24 * 3600 + 1), calendar: cal, d), "gone after 24 h")
        XCTAssertNil(RareOffers.offer(species: 0, now: seen.addingTimeInterval(30 * 3600), calendar: cal, d))
    }

    func testAWindowIsNeverRestartedForTheSameSeed() throws {
        let seen = try rareEvening()
        _ = RareOffers.offer(species: 0, now: seen, calendar: cal, d)
        // 24 h + 1 s later it is the next day, which is not seeded: nothing. And a clock set back into the first day does not start a second window.
        XCTAssertNil(RareOffers.offer(species: 0, now: seen.addingTimeInterval(25 * 3600), calendar: cal, d))
        let start = RareOffers.records(d)["0"]?.start
        XCTAssertNotNil(start)
        _ = RareOffers.offer(species: 0, now: seen.addingTimeInterval(26 * 3600), calendar: cal, d)
        XCTAssertEqual(RareOffers.records(d)["0"]?.start, start, "the first window is still the only one recorded")
    }

    func testEndsText() {
        XCTAssertEqual(RareOffers.endsText(5 * 3600), "ends in 5 h")
        XCTAssertEqual(RareOffers.endsText(40 * 60), "ends in 40 min")
    }

    // MARK: the notice

    private func roster(_ home: [Int]) { JellyRoster.save(home, to: d) }
    private var rarePrice: Int { AdoptionPrice.next(home: 1, camp: 0, rare: true)! }

    func testNoNoticeBelowThePriceThenOnceWhenCoinsCross() throws {
        let now = try rareEvening(); roster([0])
        var said: [String] = []
        func check(_ coins: Int, cover: Bool = false, tip: Bool = false, busy: Bool = false, at t: Date? = nil) -> Bool {
            GameCare.rareNoticeCheck(coins: coins, coverUp: cover, tipUp: tip, busyBar: busy, now: t ?? now, calendar: cal, defaults: d, fullGame: true, gameDay: 9, post: { said.append($0) })
        }
        XCTAssertEqual(rarePrice, AdoptionPrice.original + AdoptionPrice.rareSurcharge)
        XCTAssertFalse(check(rarePrice - 1)); XCTAssertTrue(said.isEmpty, "coins below the price: no notice")
        XCTAssertTrue(check(rarePrice, at: now.addingTimeInterval(3600)), "coins crossed the price during the offer")
        XCTAssertEqual(said.count, 1); XCTAssertTrue(said[0].hasPrefix("A rare Deep Sea Blue is at the Jelly Spring"), said[0])
        XCTAssertFalse(check(rarePrice * 3, at: now.addingTimeInterval(7200)), "no repeat for the same offer")
        XCTAssertEqual(said.count, 1)
    }

    func testNoNoticeWhenFullOrCoveredOrBusy() throws {
        let now = try rareEvening(); roster([0])
        var said = 0
        func check(coins: Int = 10_000, cover: Bool = false, tip: Bool = false, busy: Bool = false) -> Bool {
            GameCare.rareNoticeCheck(coins: coins, coverUp: cover, tipUp: tip, busyBar: busy, now: now, calendar: cal, defaults: d, fullGame: true, gameDay: 9, post: { _ in said += 1 })
        }
        XCTAssertFalse(check(cover: true), "never over the loading cover")
        XCTAssertFalse(check(tip: true), "never over a tutorial card")
        XCTAssertFalse(check(busy: true), "never stacked on another message")
        XCTAssertEqual(said, 0)
        XCTAssertNil(RareOffers.noticeCandidate(coins: 10_000, home: 3, camp: JellyCamp.cap, now: now, calendar: cal, d), "home and Camp full")
        XCTAssertEqual(RareOffers.noticeCandidate(coins: 10_000, home: 3, camp: 0, now: now, calendar: cal, d), 0, "Camp has room")
        XCTAssertTrue(check()); XCTAssertEqual(said, 1, "and when nothing blocks it, it says it")
    }
}

/// The Spring's page dot glows only for a species whose rare colour is on offer (RareOffers), and only in the real Jelly Spring.
final class RareDotGlowTests: XCTestCase {
    func testGlowsOnlyForLiveOffer() {
        let d = UserDefaults(suiteName: "RareDotGlowTests")!; d.removePersistentDomain(forName: "RareDotGlowTests")
        defer { d.removePersistentDomain(forName: "RareDotGlowTests") }
        let now = Date(), cal = Calendar.current
        var recs: [String: RareOffers.Record] = [:]
        recs["1"] = RareOffers.Record(day: JellyVariantBook.dayKey(now, calendar: cal), start: now.addingTimeInterval(-3600).timeIntervalSinceReferenceDate)
        d.set(try! JSONEncoder().encode(recs), forKey: RareOffers.key)
        XCTAssertTrue(AdoptionCenter.dotGlows(species: 1, mode: .more, now: now, calendar: cal, d))
        XCTAssertFalse(AdoptionCenter.dotGlows(species: 1, mode: .first, now: now, calendar: cal, d), "the free first gift never sells a rare colour")
        XCTAssertFalse(AdoptionCenter.dotGlows(species: 4, mode: .more, now: now, calendar: cal, d), "specials have no rare colour")
        // expired: 25 h after the window began, no glow (unless that day's own seed starts a fresh one, which the test day does not rely on)
        let later = now.addingTimeInterval(24 * 3600 + 3600)
        XCTAssertEqual(AdoptionCenter.dotGlows(species: 1, mode: .more, now: later, calendar: cal, d), JellyVariantBook.offer(species: 1, dayKey: JellyVariantBook.dayKey(later, calendar: cal)) != nil)
    }

    func testDotsNeverReachTheEpithet() {
        for rows in 1...3 { XCTAssertGreaterThanOrEqual(AdoptionCenter.dotsCenterY(rows: rows) - CGFloat(rows) * AdoptionCenter.dotCell / 2 - AdoptionCenter.epithetBottom, 7) }
    }
}
