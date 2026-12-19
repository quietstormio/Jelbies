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
        let savedTip = c.tipShowing
        defer { care.guestBook.finish(); c.clear(); c.gamePage = nil; c.autoSchedule = true; c.tipShowing = savedTip }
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
}
