//
//  ProfileTrophyDupeTests.swift
//  profile-trophy-dupe-r1: one win is ONE row on the Profile's Trophies card ("Sandcastle Jelly Volleyball winner", ×N for repeats), never a second "Volleyball Sandcastle ×1" row.
//

import XCTest
@testable import BobV1

@MainActor
final class ProfileTrophyDupeTests: XCTestCase {
    nonisolated(unsafe) static var keep: [AnyObject] = []
    private func care() -> GameCare {
        let c = GameCare(jellyCount: 1, persistent: false, defaults: UserDefaults(suiteName: "ProfileTrophyDupe")!)
        Self.keep.append(c); return c
    }
    private func chips(_ c: GameCare) -> [ProfileTrophyChip] { ProfileScreen.trophyChips(care: c, who: 0).chips }

    func testOneVolleyWinIsOneRow() {
        let c = care(), ch = c.jelly(0)?.character ?? 0
        c.race.trophies.recordVolleyWin(character: ch, tier: .sandcastle)
        let rows = chips(c).filter { $0.caption.contains("Volleyball") }
        XCTAssertEqual(rows.map(\.caption), ["Sandcastle Jelly Volleyball winner"])
    }

    func testTwoVolleyWinsAreOneRowTimesTwo() {
        let c = care(), ch = c.jelly(0)?.character ?? 0
        c.race.trophies.recordVolleyWin(character: ch, tier: .sandcastle)
        c.race.trophies.recordVolleyWin(character: ch, tier: .sandcastle)
        let rows = chips(c).filter { $0.caption.contains("Volleyball") }
        XCTAssertEqual(rows.map(\.caption), ["Sandcastle Jelly Volleyball winner \u{00D7}2"])
    }

    func testOldSaveWithWinsButNoTrophyStillShowsOnce() {
        let c = care(), ch = c.jelly(0)?.character ?? 0
        var s = c.race.trophies.shelf(character: ch)
        s.volleyWins = ["sandcastle": 3]
        c.race.trophies.setShelf(s, character: ch)
        let rows = chips(c).filter { $0.caption.contains("Volleyball") }
        XCTAssertEqual(rows.map(\.caption), ["Sandcastle Jelly Volleyball winner \u{00D7}3"])
    }

    func testRaceWinsAreOneRowPerCourse() {
        let c = care(), ch = c.jelly(0)?.character ?? 0
        _ = c.race.trophies.recordRace(character: ch, tier: .puddle, place: 1)
        XCTAssertEqual(chips(c).filter { $0.caption.contains("Puddle") }.map(\.caption), ["Puddle winner"])
        _ = c.race.trophies.recordRace(character: ch, tier: .puddle, place: 1)
        XCTAssertEqual(chips(c).filter { $0.caption.contains("Puddle") }.count, 1)
    }
}
