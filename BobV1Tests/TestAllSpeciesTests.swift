//
//  TestAllSpeciesTests.swift
//  The phone-only test unlock (Dev/TestAllSpecies.swift): on = the Spring offers all 27 species at 0 coins; off = the shipping list and prices.
//

import XCTest
@testable import BobV1

final class TestAllSpeciesTests: XCTestCase {
    private var saved = false
    override func setUp() { saved = TestAllSpecies.enabled }
    override func tearDown() { TestAllSpecies.enabled = saved }

    func testOnOffersAll29DistinctSpeciesAtZeroCoins() {
        TestAllSpecies.enabled = true
        let pages = SpeciesInfo.pages(includingSpecial: true)
        XCTAssertEqual(JellyRoster.knownCount, 29)
        XCTAssertEqual(pages.count, 29)
        XCTAssertEqual(Set(pages), Set(0..<JellyRoster.knownCount))
        for s in pages {
            let info = SpeciesInfo.of(s)
            XCTAssertEqual(info.character, s)
            for home in 0..<JellyRoster.maxCount {
                XCTAssertEqual(AdoptionPrice.next(home: home, camp: 0, special: info.isSpecial, species: s), 0, "species \(s) home \(home)")
            }
            XCTAssertEqual(AdoptionPrice.next(home: JellyRoster.maxCount, camp: 0, special: info.isSpecial, species: s), 0, "to Camp \(s)")
            XCTAssertNil(AdoptionPrice.next(home: JellyRoster.maxCount, camp: JellyCamp.cap, special: info.isSpecial, species: s))
        }
        XCTAssertEqual(JellyRoster.maxCount, 3)
    }

    func testOffIsTheNormalList() {
        TestAllSpecies.enabled = false
        let pages = SpeciesInfo.pages(includingSpecial: true)
        XCTAssertEqual(Set(pages).count, pages.count)
        XCTAssertEqual(pages.count, 4 + SpeciesInfo.storeSpecials.count + 3)          // starters + the eight store specials + Tiger + Rose Gold + Titanium
        XCTAssertFalse(pages.contains(JellyRoster.berryID))
        XCTAssertFalse(pages.contains(JellyRoster.cocoaID))
        XCTAssertEqual(AdoptionPrice.next(home: 1, camp: 0, special: true, species: JellyRoster.teddyID), 2000)
        XCTAssertEqual(AdoptionPrice.next(home: 1, camp: 0, special: false, species: 0), 600)
        XCTAssertEqual(AdoptionPrice.next(home: 1, camp: 0, rare: true, special: false, species: 0), 900)
    }
}
