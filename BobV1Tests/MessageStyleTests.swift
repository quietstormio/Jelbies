//
//  MessageStyleTests.swift
//  The message style rule (docs/UI_MESSAGES.md): the big card (TipBook / CoachCard) is for tutorials and instructions only; every message, notification, reward or status is the one-line banner.
//

import XCTest
@testable import BobV1

@MainActor
final class MessageStyleTests: XCTestCase {
    /// Every TipBook id, each one an INSTRUCTION (it teaches how to use a feature). Adding an id to TipBook.ids means adding it here with a note why it is an instruction, not a message.
    static let tutorialAllowList: [String: String] = [
        "feed": "how to feed", "clean": "how to bathe", "tricks": "how to do a trick", "book": "how to use the trick book", "dress": "how to dress up",
        "play": "how to play with toys", "shop": "how to use the Shop", "town": "how to use the map", "spring": "how to use the Jelly Spring",
        "park": "how to use the Park", "trophies": "what the trophy room is", "race": "how to race", "show": "how to do the Show", "volley": "how to play volleyball",
        "camp": "how the Camp works", "powerup": "how power-up foods work", "styles": "how the Show style jars work",
    ]

    func testEveryTipCardIsAnAllowListedInstruction() {
        let extra = Set(TipBook.ids).subtracting(Self.tutorialAllowList.keys)
        XCTAssertTrue(extra.isEmpty, "TipBook ids not in the tutorial allow-list (a message / reward / status must be a banner, see docs/UI_MESSAGES.md): \(extra.sorted())")
        XCTAssertEqual(Set(TipBook.cards.map(\.id)), Set(TipBook.ids))
        XCTAssertNil(TipBook.card("streak"), "the streak is a banner, not a card")
    }

    func testStreakGoesThroughTheBannerAndPaysWhenItAppears() {
        let c = GameMessageCenter(); c.autoSchedule = false; c.tipShowing = { false }
        let t0 = Date()
        var paid = 0
        c.post("Rare thing", icon: "sparkles", identifier: "rare-spring-notice", now: t0)          // another line is up: the streak queues behind it
        XCTAssertTrue(GameCare.postStreakMessage(day: 3, coins: 40, center: c) { paid += 1 })
        XCTAssertEqual(c.queue.map(\.text), ["Day 3 streak! +40 JellyCoins"]); XCTAssertEqual(c.queue.first?.icon, "flame.fill")
        XCTAssertEqual(paid, 0, "queued is not paid")
        XCTAssertFalse(GameCare.postStreakMessage(day: 3, coins: 40, center: c) { paid += 100 }, "never posted twice")
        c.tick(now: t0 + 3)
        XCTAssertEqual(c.current?.identifier, GameCare.streakIdentifier); XCTAssertEqual(paid, 1, "paid when it comes up on the bar")
        c.tick(now: t0 + 3.5); XCTAssertEqual(paid, 1, "once")
    }

    func testAStreakLineThatNeverShowsIsNotPaid() {
        let c = GameMessageCenter(); c.autoSchedule = false; c.tipShowing = { true }          // a tip card holds the bar
        let t0 = Date()
        var paid = 0
        GameCare.postStreakMessage(day: 1, coins: 20, center: c) { paid += 1 }
        c.tick(now: t0 + 20)          // stale: dropped, never shown
        XCTAssertNil(c.current); XCTAssertEqual(paid, 0)
    }

    func testStreakSourceUsesNoTipCard() throws {
        let src = try String(contentsOfFile: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("BobV1/GameCare+Streak.swift").path, encoding: .utf8)
        XCTAssertFalse(src.contains("requestStreak"))
        XCTAssertFalse(src.contains("TipBook.shared.request"))
        XCTAssertTrue(src.contains("postStreakMessage"))
    }

    /// Disable Helpers stops tip and coach CARDS only: the one-line banners keep coming.
    func testDisabledHelpersDoNotTouchBanners() {
        let d = UserDefaults(suiteName: "MessageStyleTests.\(UUID().uuidString)")!
        let b = TipBook(defaults: d); b.disableHelpers()
        let c = GameMessageCenter(); c.autoSchedule = false; c.tipShowing = { false }
        c.post("Rare thing", icon: "sparkles", identifier: "rare-spring-notice", now: Date())
        XCTAssertNotNil(c.current, "a banner still shows with helpers disabled")
        let src = try? String(contentsOfFile: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("BobV1/UI/GameMessageCenter.swift").path, encoding: .utf8)
        XCTAssertFalse(src?.contains("isDisabled") == true, "the banner centre never reads the helpers flag")
    }
}
