//
//  RetiredSkateboardTests.swift (toy-sweep-r1)
//  2026-12-03 ("Remove the skateboard"): not sold; a save with a placed and a bagged one loads with none left, 2 x 60 coins back once, never twice.
//

import XCTest
@testable import BobV1

@MainActor
final class RetiredSkateboardTests: XCTestCase {
    nonisolated(unsafe) static var keep: [AnyObject] = []

    func testSkateboardIsRetiredAndNotSold() {
        XCTAssertTrue(DecorKind.skateboard.isRetired)
        XCTAssertNil(StoreCatalog.item(DecorKind.skateboard.storeID))
        XCTAssertEqual(DecorKind.retiredPrices[.skateboard], 60)
        XCTAssertNotNil(DecorKind(rawValue: "skateboard"), "the case stays so old saves decode")
    }

    func testPlacedAndBaggedSkateboardsAreRefundedOnce() {
        let suite = "RetiredSkateboardTests.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: suite)!
        defer { d.removePersistentDomain(forName: suite) }
        let old = #"""
        {"counts":{"decor-skateboard":2,"decor-plant":1},"pages":[],"wearables":[],"worn":{},"starterGiven":true,"newItems":0,"placed":[],
         "placedAt":[{"uid":1,"kind":"skateboard","x":1.0,"z":0.5},{"uid":2,"kind":"plant","x":-2.0,"z":1.0}],"nextDecorUID":3,"retiredDecorRefunded":true}
        """#
        d.set(Data(old.utf8), forKey: "k")
        let w = DropsWallet(persists: false)
        let a = StoreBook(wallet: w, persists: true, defaults: d, key: "k"); Self.keep.append(a)
        XCTAssertEqual(w.count, 120)
        XCTAssertEqual(a.count("decor-skateboard"), 0)
        XCTAssertEqual(a.placedDecor.map(\.kind), [.plant])
        XCTAssertEqual(a.count("decor-plant"), 1)
        let w2 = DropsWallet(persists: false)
        let b = StoreBook(wallet: w2, persists: true, defaults: d, key: "k"); Self.keep.append(b)
        XCTAssertEqual(w2.count, 0, "the second launch pays nothing")
        XCTAssertEqual(b.count("decor-skateboard"), 0)
    }
}
