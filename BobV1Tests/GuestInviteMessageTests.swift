//
//  GuestInviteMessageTests.swift
//  sleepover-msg-r1: arranging a visit for LATER always puts a line on the message bar ("<name> is coming for a sleepover this evening, once you are home!"),
//  it survives the way home from the park and leaving the Friends page, it is said once, and nothing is said when the friend comes at once.
//

import XCTest
@testable import BobV1

@MainActor
final class GuestInviteMessageTests: XCTestCase {
    private func suite() -> UserDefaults { UserDefaults(suiteName: "GuestInviteMsg.\(UUID().uuidString)")! }
    private func careWithFriend() -> (GameCare, Int, String) {
        let care = GameCare(jellyCount: 1, persistent: false, defaults: suite())
        care.guestBook.finish()
        let vid = 0
        care.parkBook.markSeen([vid], at: Date().timeIntervalSince1970)
        _ = care.parkBook.add(points: 100, visitor: vid, character: care.jellies[0].character)
        return (care, vid, care.parkBook.visitors[vid].name)
    }

    func testTheLinesWordingAndWhen() {
        XCTAssertEqual(GameCare.inviteLine(name: "Zippy", kind: .sleepover, hour: 10, atPark: false), "Zippy is coming for a sleepover this evening!")
        XCTAssertEqual(GameCare.inviteLine(name: "Zippy", kind: .sleepover, hour: 10, atPark: true), "Zippy is coming for a sleepover this evening, once you are home!")
        XCTAssertEqual(GameCare.inviteLine(name: "Zippy", kind: .playDate, hour: 10, atPark: true), "Zippy will come over when you get home!")
        XCTAssertNil(GameCare.inviteLine(name: "Zippy", kind: .sleepover, hour: 19, atPark: false), "he comes at once: no line")
        XCTAssertNil(GameCare.inviteLine(name: "Zippy", kind: .playDate, hour: 10, atPark: false), "he comes at once: no line")
        XCTAssertEqual(GameCare.inviteLine(name: "Zippy", kind: .sleepover, hour: 22, atPark: true), "Zippy is coming for a sleepover tonight, once you are home!")
    }

    func testArrangingALaterVisitPostsOneLineThatWaitsForTheRoom() {
        let (care, vid, name) = careWithFriend()
        let c = GameMessageCenter.shared
        let savedTip = c.tipShowing, savedMenu = c.menuUp, savedTour = c.tourHold
        defer { care.guestBook.finish(); c.clear(); c.gamePage = nil; c.autoSchedule = true; c.tipShowing = savedTip; c.menuUp = savedMenu; c.tourHold = savedTour }
        c.menuUp = false; c.tourHold = false
        c.clear(); c.autoSchedule = false; c.tipShowing = { false }
        c.gamePage = "friends"          // invited from the Friends page, which is left at once
        // (under XCTest the clock is frozen at noon: a daytime sleepover)
        XCTAssertTrue(care.inviteFriend(vid, kind: .sleepover))
        let want = "\(name) is coming for a sleepover \(GuestRules.when(hour: DayClock.shared.hour))!"
        XCTAssertEqual(c.queue.map(\.text) + [c.current?.text].compactMap { $0 }, [want], "exactly one line, held under the page")
        c.gamePage = nil          // home again: the line is shown (not dropped with the page)
        XCTAssertEqual(c.current?.text, want)
        XCTAssertFalse(care.inviteFriend(vid, kind: .sleepover), "a second invite while one is open is refused, not said again")
    }

    // MARK: toys with a friend over

    nonisolated(unsafe) static var keep: [AnyObject] = []

    /// A friend over never refuses a toy by himself: with him settled in the room the ball and the wand start; during his arrival moment the tap is held with a line (not silently refused) and the toy comes out when he has settled.
    func testToysWorkWithAFriendOverAndWaitForHisArrival() {
        let r = FocusAnyRun(count: 3); Self.keep.append(r)
        let care = r.care
        r.run(0.5)
        care.tickPlay(r.actors, dt: 1 / 60)
        let c = GameMessageCenter.shared
        let savedTip = c.tipShowing, savedMenu = c.menuUp, savedTour = c.tourHold
        defer { care.endPlay(); care.guestBook.finish(); c.clear(); c.gamePage = nil; c.autoSchedule = true; c.tipShowing = savedTip; c.menuUp = savedMenu; c.tourHold = savedTour }
        c.menuUp = false; c.tourHold = false; c.autoSchedule = false; c.tipShowing = { false }; c.clear()
        care.guestBook.finish()
        XCTAssertTrue(care.guestBook.invite(visitor: 1, kind: .sleepover, now: 100))
        care.guestBook.markArrived(now: 200)
        XCTAssertEqual(care.canPlay, care.canPlayIgnoringGuest, "a friend who has settled in is no reason to refuse a toy")
        XCTAssertTrue(care.canPlay)
        care.beginPlay(wand: BubbleWand.shared)
        XCTAssertTrue(care.play.active, "the bubble wand comes out with a friend over")
        care.endPlay()
        care.beginPlay(ball: .ball)
        XCTAssertTrue(care.play.active, "the ball comes out with a friend over")
        care.endPlay()
        // his arrival party: the tap is held and says so, then the toy starts by itself
        care.guestBook.party.begin()
        care.beginPlay(wand: BubbleWand.shared)
        XCTAssertFalse(care.play.active)
        XCTAssertNotNil(care.pendingToy, "held, not dropped")
        XCTAssertEqual(c.current?.text, "Your friend is just arriving. Play starts in a moment!", "a refusal always says why")
        care.guestBook.party.cancel()
        care.tickPlay(r.actors, dt: 1 / 60)
        XCTAssertTrue(care.play.active, "the wand came out when he had settled")
        XCTAssertNil(care.pendingToy)
    }
}
