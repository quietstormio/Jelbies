//
//  AdoptionPriceTiersTests.swift
//  The Jelly Spring's price table (owner 2026-12-01): originals a flat 600, specials 2,000 / 3,000 / 4,000 by tier, one source of truth in AdoptionPrice.
//

import XCTest
@testable import BobV1

final class AdoptionPriceTiersTests: XCTestCase {
    func testOriginalsAreAFlat600InEverySlotAndAtCamp() {
        XCTAssertEqual(AdoptionPrice.original, 600)
        XCTAssertEqual(AdoptionPrice.next(home: 0), 0, "the first is the free welcome gift")
        for home in 1...2 { XCTAssertEqual(AdoptionPrice.next(home: home), 600); XCTAssertEqual(AdoptionPrice.next(home: home, camp: 0), 600) }
        for camp in [0, 4, JellyCamp.cap - 1] { XCTAssertEqual(AdoptionPrice.next(home: 3, camp: camp), 600, "Camp costs the same") }
        XCTAssertEqual(AdoptionPrice.next(home: 2, rare: true), 900, "a rare colour still adds 300")
        XCTAssertEqual(AdoptionPrice.next(home: 3, camp: 0, rare: true), 900)
        XCTAssertNil(AdoptionPrice.next(home: 3, camp: JellyCamp.cap))
    }

    /// 12-11: the price follows the Spring's tab and the place in it (Classics flat 600; the other tabs 2,000 / 3,000 / 4,000); the full table is pinned in SpringLineupTests.
    func testEachSpecialTier() {
        let tiers: [(coins: Int, species: [Int])] = [
            (600, [18]),
            (2000, [JellyRoster.teddyID, JellyRoster.sunsetID, JellyRoster.rubyID, JellyRoster.pearlID]),
            (3000, [JellyRoster.pandaID, JellyRoster.oceanID, JellyRoster.sapphireID, JellyRoster.goldID]),
            (4000, [JellyRoster.mooID, JellyRoster.cottonCandyID, JellyRoster.opalID, JellyRoster.roseGoldID])]
        for t in tiers {
            for s in t.species {
                XCTAssertEqual(AdoptionPrice.special(for: s), t.coins)
                for home in 1...2 { XCTAssertEqual(AdoptionPrice.next(home: home, special: true, species: s), t.coins) }
                XCTAssertEqual(AdoptionPrice.next(home: 3, camp: 0, special: true, species: s), t.coins, "Camp too")
                XCTAssertNil(AdoptionPrice.next(home: 3, camp: JellyCamp.cap, special: true, species: s))
            }
        }
    }
}
