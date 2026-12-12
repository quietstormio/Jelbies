//
//  ShippingSpringTests.swift
//  The Spring offers the shipping list at the shipping prices (no test unlock exists any more): the four starters, then the 1.0 lineup in `SpringLineup` (18 on sale, 11 held back,
//  every id in exactly one list), Berry among the Classics on sale, the held-back 11 hidden; the same 18 and no more in the premium store's cash page; no stand-in payment card;
//  and the first-time player's free first Jelmiko and starter coins.
//

import XCTest
@testable import BobV1

@MainActor
final class ShippingSpringTests: XCTestCase {
    func testTheNormalListAndPrices() {
        let pages = SpeciesInfo.pages(includingSpecial: true)
        XCTAssertEqual(Set(pages).count, pages.count)
        XCTAssertEqual(SpringLineup.onSale.count, 18)
        XCTAssertEqual(SpringLineup.later.count, 11)
        XCTAssertEqual(Array(pages.prefix(4)), SpeciesInfo.order)
        XCTAssertEqual(Set(pages), Set(SpeciesInfo.order).union(SpringLineup.onSale), "the four starters, then the 18 on sale (the starters are among the 18)")
        XCTAssertEqual(Set(SpeciesInfo.launchSpecials), Set(SpringLineup.onSale))
        // coins by step: Classics flat 600, the other four tabs 2,000 / 3,000 / 4,000 by position
        for id in SpringLineup.onSale {
            let expected: Int
            if SpeciesInfo.springTab(of: id) == .classics { expected = 600 }
            else { expected = [2000, 3000, 4000][SpringLineup.species(in: SpeciesInfo.springTab(of: id)).firstIndex(of: id)!] }
            XCTAssertEqual(SpringLineup.coins(for: id), expected, "coins \(id)")
            XCTAssertEqual(AdoptionPrice.special(for: id), expected, "AdoptionPrice follows SpringLineup \(id)")
        }
        XCTAssertEqual(AdoptionPrice.next(home: 1, camp: 0, special: true, species: JellyRoster.teddyID), 2000)
        XCTAssertEqual(AdoptionPrice.next(home: 1, camp: 0, special: true, species: JellyRoster.mooID), 4000, "Moomoo is third in Critters")
        XCTAssertEqual(AdoptionPrice.next(home: 1, camp: 0, special: true, species: JellyRoster.opalID), 4000, "Opal is third in Gems")
        XCTAssertEqual(AdoptionPrice.next(home: 1, camp: 0, special: true, species: JellyRoster.roseGoldID), 4000)
        XCTAssertEqual(AdoptionPrice.next(home: 1, camp: 0, special: false, species: 0), 600)
        XCTAssertEqual(AdoptionPrice.next(home: 1, camp: 0, rare: true, special: false, species: 0), 900)
    }

    func testTheElevenHeldBackLooksAreNotOnSale() {
        let pages = Set(SpeciesInfo.pages(includingSpecial: true)), sale = Set(SpeciesInfo.special)
        for id in SpringLineup.later { XCTAssertFalse(pages.contains(id), "held back \(id) is not a page"); XCTAssertFalse(sale.contains(id), "held back \(id) is not on sale") }
        XCTAssertEqual(Set(SpringLineup.onSale).union(SpringLineup.later), Set(0..<JellyRoster.knownCount), "on sale + held back = every look")
        XCTAssertTrue(Set(SpringLineup.onSale).isDisjoint(with: SpringLineup.later))
        XCTAssertEqual(JellyRoster.knownCount, 29)
        XCTAssertFalse(SpeciesInfo.captureAll, "the capture aid is off in a test run")
    }

    /// The premium store's cash Jelly Spring (SkinPackPage) walks `SpringLineup.onSale`: the 18, and every one of them has a product; no held-back look has a page there.
    func testThePremiumPageSellsExactlyTheEighteen() {
        XCTAssertEqual(SpringLineup.onSale.count, 18)
        XCTAssertEqual(SpringLineup.tabs.flatMap { SpringLineup.species(in: $0) }.sorted(), SpringLineup.onSale.sorted(), "the page's tab rows cover the 18 and nothing else")
        for id in SpringLineup.onSale { XCTAssertNotNil(SpringProducts.productID(for: id)) }
    }

    /// No stand-in payment card can exist: with nothing loaded a buy is just "unavailable", the store has no preview prices, and no price is made up.
    func testNoProductsMeansNoPriceNoPurchaseNoCard() async {
        let name = "shipping-noproducts-\(UUID().uuidString)"; defer { UserDefaults().removePersistentDomain(forName: name) }
        let store = SpringStore(defaults: UserDefaults(suiteName: name)!)
        XCTAssertFalse(store.moneyAvailable)
        for id in SpringLineup.onSale + SpringLineup.later { XCTAssertNil(store.price(for: id), "no product, no price: \(id)") }
        XCTAssertNil(store.bundlePrice)
        for id in SpringLineup.onSale { let o = await store.buy(species: id); XCTAssertEqual(o, .unavailable, "\(id)"); XCTAssertFalse(store.owns(id)) }
        for p in Packs.all { XCTAssertNil(store.price(for: p)); let o = await store.buy(pack: p); XCTAssertEqual(o, .unavailable) }
        XCTAssertTrue(store.owned.isEmpty); XCTAssertTrue(store.pendingIDs.isEmpty)
    }

    /// The first-time player: the first Jelmiko is free whichever one is picked, and the starter coins are given once.
    func testFirstTimePlayerKeepsTheFreeGiftAndStarterCoins() {
        for id in SpringLineup.onSale { XCTAssertEqual(AdoptionPrice.next(home: 0, camp: 0, special: false, species: id), 0, "first gift free \(id)") }
        XCTAssertEqual(AdoptionPrice.next(home: 0, camp: 0, special: true, species: JellyRoster.teddyID), 0)
        let d = UserDefaults(suiteName: "ShippingSpringTests.starter")!; d.removePersistentDomain(forName: "ShippingSpringTests.starter")
        let w = DropsWallet(persists: false)
        let b = StoreBook(wallet: w, persists: true, defaults: d)
        XCTAssertTrue(b.grantStarterIfNeeded()); XCTAssertEqual(w.count, StoreTuning.starterDrops)
        XCTAssertFalse(b.grantStarterIfNeeded(), "once")
        XCTAssertNil(DevArgs.phoneNewGameCoins, "no test balance outside a phone dev-args build")
    }
}
