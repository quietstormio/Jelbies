//
//  SpringLineupTests.swift
//  cash-spring (12-11): the 1.0 lineup (18 on sale, 11 held back), the price by tab and position, and a product for every on-sale id: one source of truth (SpringLineup).
//

import XCTest
@testable import BobV1

@MainActor
final class SpringLineupTests: XCTestCase {
    func testEighteenOnSaleElevenLaterEveryIdExactlyOnce() {
        XCTAssertEqual(SpringLineup.onSale.count, 18)
        XCTAssertEqual(SpringLineup.later.count, 11)
        XCTAssertEqual(Set(SpringLineup.onSale).count, 18)
        XCTAssertEqual(Set(SpringLineup.onSale).union(SpringLineup.later), Set(0..<JellyRoster.knownCount))
        XCTAssertTrue(Set(SpringLineup.onSale).isDisjoint(with: SpringLineup.later))
        XCTAssertEqual(Set(SpringLineup.later), [7, 14, 15, 22, 21, 23, 25, 9, 28, 11, 26])
        XCTAssertEqual(JellyRoster.knownCount, SpringLineup.onSale.count + SpringLineup.later.count)
    }

    func testPriceByTabAndPosition() {
        let expect: [(SpringTab, [Int], [Int])] = [
            (.classics, [0, 1, 3, 2, 8, 18], [600, 600, 600, 600, 600, 600]),
            (.critters, [4, 6, 13], [2000, 3000, 4000]),
            (.fades, [16, 20, 19], [2000, 3000, 4000]),
            (.gems, [17, 24, 12], [2000, 3000, 4000]),
            (.shinies, [5, 10, 27], [2000, 3000, 4000])]
        let cash = [600: "$0.99", 2000: "$1.99", 3000: "$2.99", 4000: "$3.99"]
        for (tab, ids, coins) in expect {
            XCTAssertEqual(SpringLineup.species(in: tab), ids, "\(tab) page order")
            for (id, c) in zip(ids, coins) {
                XCTAssertEqual(SpringLineup.coins(for: id), c, "\(id)")
                XCTAssertEqual(AdoptionPrice.tierCoins(for: id), c, "\(id)")
                XCTAssertEqual(SpringLineup.cash(for: id), cash[c], "\(id)")
                XCTAssertEqual(SpringStore.previewTierPrice(id), cash[c], "stand-in price \(id)")
            }
        }
        XCTAssertEqual(SpringLineup.tabs, SpringTab.allCases)
    }

    func testEveryOnSaleIdHasAProductAndTheSpringListMatches() {
        for id in SpringLineup.onSale { XCTAssertNotNil(SpringProducts.productID(for: id), "product for \(id)") }
        for id in SpringLineup.later { XCTAssertNotNil(SpringProducts.productID(for: id), "the held-back id keeps its product \(id)") }
        TestAllSpecies.enabled = false
        let pages = SpeciesInfo.pages(includingSpecial: true)
        XCTAssertEqual(Set(pages), Set(SpringLineup.onSale), "the Spring offers exactly the 18")
        XCTAssertEqual(pages, SpringLineup.onSale, "in the same order")
        XCTAssertEqual(SpringProducts.bundleSpecies.count, 8)
        XCTAssertTrue(Set(SpringProducts.bundleSpecies).isSubset(of: SpringLineup.onSale))
    }

    func testStorekitFileHasEveryProductAtTheTablePrice() throws {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<2 { url.deleteLastPathComponent() }
        let data = try Data(contentsOf: url.appendingPathComponent("BobV1/Store/JellySpring.storekit"))
        let root = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let products = try XCTUnwrap(root["products"] as? [[String: Any]])
        let price = Dictionary(uniqueKeysWithValues: products.compactMap { p -> (String, String)? in
            guard let id = p["productID"] as? String, let d = p["displayPrice"] as? String else { return nil }; return (id, d) })
        for id in SpringLineup.onSale + SpringLineup.later { XCTAssertNotNil(price[SpringProducts.productID(for: id)!], "storekit has \(id)") }
        for id in SpringLineup.onSale { XCTAssertEqual("$" + (price[SpringProducts.productID(for: id)!] ?? "?"), SpringLineup.cash(for: id), "storekit price \(id)") }
    }
}
