//
//  ShippingSpringTests.swift
//  The Spring offers the shipping list at the shipping prices (no test unlock exists any more): the four starters, eleven specials on sale (the eight launch specials plus
//  Tiger, Rose Gold and Titanium), the 13 held-back looks hidden, and Berry never for sale.
//

import XCTest
@testable import BobV1

final class ShippingSpringTests: XCTestCase {
    private static let heldBack: Set<Int> = [JellyRoster.marbleID, JellyRoster.silverID, JellyRoster.rubyID, JellyRoster.sapphireID, JellyRoster.cocoaID, JellyRoster.blushID,
                                             JellyRoster.sunsetID, JellyRoster.oceanID, JellyRoster.lagoonID, JellyRoster.lemonLimeID, JellyRoster.emeraldID, JellyRoster.amethystID, JellyRoster.bronzeID]

    func testTheNormalListAndPrices() {
        let pages = SpeciesInfo.pages(includingSpecial: true)
        XCTAssertEqual(Set(pages).count, pages.count)
        XCTAssertEqual(SpeciesInfo.storeSpecials.count, 8)
        XCTAssertEqual(SpeciesInfo.launchSpecials.count, 11, "eight launch specials + Tiger + Rose Gold + Titanium")
        XCTAssertEqual(pages.count, 4 + SpeciesInfo.storeSpecials.count + 3)          // starters + the eight store specials + Tiger + Rose Gold + Titanium
        XCTAssertEqual(pages.count, 15)
        XCTAssertEqual(Set(pages).subtracting(SpeciesInfo.order), SpeciesInfo.storeSpecials.union([JellyRoster.tigerID, JellyRoster.roseGoldID, JellyRoster.titaniumID]))
        XCTAssertEqual(Array(pages.prefix(4)), SpeciesInfo.order)
        XCTAssertFalse(pages.contains(JellyRoster.berryID))
        XCTAssertFalse(pages.contains(JellyRoster.cocoaID))
        XCTAssertEqual(AdoptionPrice.next(home: 1, camp: 0, special: true, species: JellyRoster.teddyID), 2000)
        XCTAssertEqual(AdoptionPrice.next(home: 1, camp: 0, special: true, species: JellyRoster.mooID), 3000)
        XCTAssertEqual(AdoptionPrice.next(home: 1, camp: 0, special: true, species: JellyRoster.opalID), 4000)
        XCTAssertEqual(AdoptionPrice.next(home: 1, camp: 0, special: true, species: JellyRoster.roseGoldID), 4000)
        XCTAssertEqual(AdoptionPrice.next(home: 1, camp: 0, special: false, species: 0), 600)
        XCTAssertEqual(AdoptionPrice.next(home: 1, camp: 0, rare: true, special: false, species: 0), 900)
    }

    func testTheThirteenHeldBackLooksAndBerryAreNotOnSale() {
        XCTAssertEqual(Self.heldBack.count, 13)
        let pages = Set(SpeciesInfo.pages(includingSpecial: true)), sale = Set(SpeciesInfo.special)
        for id in Self.heldBack { XCTAssertFalse(pages.contains(id), "held back \(id) is not a page"); XCTAssertFalse(sale.contains(id), "held back \(id) is not on sale") }
        XCTAssertFalse(pages.contains(JellyRoster.berryID)); XCTAssertFalse(sale.contains(JellyRoster.berryID))
        XCTAssertEqual(JellyRoster.knownCount, 4 + 11 + 13 + 1, "starters + on sale + held back + Berry = every look")
        XCTAssertFalse(SpeciesInfo.captureAll, "the capture aid is off in a test run")
    }
}
