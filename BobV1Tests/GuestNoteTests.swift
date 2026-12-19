//
//  GuestNoteTests.swift
//  guest-rest-r1: the visit's own notes ("came over", "went home", "waved goodbye") are held room lines: a page that is open, or one opened while the note is on the bar, does not lose them.
//

import XCTest
@testable import BobV1

@MainActor
final class GuestNoteTests: XCTestCase {
    private func withCenter(_ body: (GameMessageCenter, GameCare) -> Void) {
        let care = GameCare(jellyCount: 1, persistent: false, defaults: UserDefaults(suiteName: "GuestNote.\(UUID().uuidString)")!)
        let c = GameMessageCenter.shared
        let savedTip = c.tipShowing, savedMenu = c.menuUp, savedTour = c.tourHold
        defer { c.clear(); c.gamePage = nil; c.autoSchedule = true; c.tipShowing = savedTip; c.menuUp = savedMenu; c.tourHold = savedTour }
        c.menuUp = false; c.tourHold = false; c.gamePage = nil; c.clear(); c.autoSchedule = false; c.tipShowing = { false }
        body(c, care)
    }

    func testANoteSaidUnderAPageWaitsForTheRoom() {
        withCenter { c, care in
            c.gamePage = "shop"
            care.guestSay("Zippy went home after the sleepover")
            XCTAssertNil(c.current, "held under the page")
            c.gamePage = nil
            XCTAssertEqual(c.current?.text, "Zippy went home after the sleepover", "not dropped with the page")
        }
    }

    func testANoteOnTheBarComesBackWhenAPageIsOpenedAndLeft() {
        withCenter { c, care in
            care.guestSay("Zippy came over for a sleepover!")
            XCTAssertEqual(c.current?.text, "Zippy came over for a sleepover!")
            c.gamePage = "profile"          // a page opens a moment after the note went up
            XCTAssertNil(c.current)
            c.gamePage = nil
            XCTAssertEqual(c.current?.text, "Zippy came over for a sleepover!", "the page did not eat the note")
        }
    }

    /// A visit that ended while the app was closed: the app opens with the launch cover up, the note waits, and is said once the cover lifts (it used to be lost behind the "no visit, no body" return).
    func testTheWentHomeNoteIsSaidAfterTheLaunchCoverEvenWhenAPageIsOpen() {
        withCenter { c, care in
            care.parkBook.markSeen([0], at: Date().timeIntervalSince1970)
            _ = care.parkBook.add(points: 100, visitor: 0, character: care.jellies[0].character)
            let name = care.parkBook.visitors[0].name
            care.guestBook.finish()
            XCTAssertTrue(care.guestBook.invite(visitor: 0, kind: .sleepover, now: 100))
            care.guestBook.markArrived(now: 200)          // (the end is decades past: wentHome)
            LaunchGate.shared.hold(.resume)
            XCTAssertTrue(LaunchGate.shared.visible)
            defer { LaunchGate.shared.introCoveredLaunch() }
            care.tickGuest([], dt: 1 / 60)
            XCTAssertNil(care.guestBook.visit, "the visit is over")
            XCTAssertNil(c.current, "nothing is said under the cover")
            care.tickGuest([], dt: 1 / 60)
            XCTAssertNil(c.current)
            LaunchGate.shared.introCoveredLaunch()
            c.gamePage = "shop"          // the player opened a page before the first tick after the cover
            care.tickGuest([], dt: 1 / 60)
            XCTAssertNil(c.current, "held under the page")
            c.gamePage = nil
            XCTAssertEqual(c.current?.text, GuestRules.note(name, .sleepover), "the went-home note is on the bar once the room is back")
        }
    }
}
