//
//  ToysOnceTests.swift
//  Every decor toy (DecorKind.category == .toys, incl. the play-only soccer net) is bought once; furniture can still be bought again.
//

import XCTest
@testable import BobV1

@MainActor
final class ToysOnceTests: XCTestCase {
    nonisolated(unsafe) static var keep: [AnyObject] = []
    private func book(_ coins: Int = 2000) -> (StoreBook, DropsWallet) {
        let w = DropsWallet(persists: false); w.add(coins, silent: true)
        let b = StoreBook(wallet: w, persists: false); Self.keep.append(b)
        return (b, w)
    }

    func testSoccerBallOnce() {
        let (b, w) = book()
        let id = DecorKind.soccerball.storeID
        XCTAssertEqual(b.buy(id), .bought)
        let after = w.count
        XCTAssertEqual(b.buy(id), .alreadyOwned)
        XCTAssertEqual(w.count, after, "nothing spent")
        XCTAssertEqual(b.count(id), 1)
    }

    func testSaveWithTwoKeepsBothAndRefusesAnother() {
        let (b, w) = book()
        let id = DecorKind.soccerball.storeID
        b.grant(id, 2)
        XCTAssertEqual(b.count(id), 2)
        XCTAssertEqual(b.buy(id), .alreadyOwned)
        XCTAssertEqual(b.count(id), 2, "never removed")
        XCTAssertEqual(w.count, 2000)
    }

    func testFurnitureStillStacks() {
        let (b, w) = book()
        let id = DecorKind.cushion.storeID
        XCTAssertEqual(b.buy(id), .bought)
        XCTAssertEqual(b.buy(id), .bought)
        XCTAssertEqual(b.count(id), 2)
        XCTAssertEqual(w.count, 2000 - 2 * StoreCatalog.item(id)!.price)
    }

    func testEveryToyIsUniqueAndNoFurnitureIs() {
        var toys = 0, furniture = 0
        for k in DecorKind.allCases {
            guard let item = StoreCatalog.item(k.storeID), item.kind == .decor else { continue }
            if k.category == .toys { toys += 1; XCTAssertTrue(item.unique, "\(k) is a toy: once") }
            else { furniture += 1; XCTAssertFalse(item.unique, "\(k) is furniture: repeatable") }
        }
        XCTAssertGreaterThan(toys, 5); XCTAssertGreaterThan(furniture, 5)
        // buying each sold toy twice: one copy, second refused
        for k in DecorKind.allCases where k.category == .toys {
            guard let item = StoreCatalog.item(k.storeID) else { continue }
            let (b, w) = book(5000)
            XCTAssertEqual(b.buy(item.id), .bought, "\(k)")
            let left = w.count
            XCTAssertEqual(b.buy(item.id), .alreadyOwned, "\(k)")
            XCTAssertEqual(w.count, left); XCTAssertEqual(b.count(item.id), 1)
        }
    }

    func testPlacedToyIsStillOwned() {
        let (b, w) = book()
        let id = DecorKind.soccerball.storeID
        XCTAssertEqual(b.buy(id), .bought)
        XCTAssertNotNil(b.place(id))
        XCTAssertEqual(b.placedCount(id), 1)
        XCTAssertTrue(b.owns(StoreCatalog.item(id)!))
        let left = w.count
        XCTAssertEqual(b.buy(id), .alreadyOwned)
        XCTAssertEqual(w.count, left)
    }

    func testSoccerNetOnce() {
        let (b, w) = book()
        let id = DecorKind.minigoal.storeID
        XCTAssertEqual(b.buy(id), .bought)
        let left = w.count
        XCTAssertEqual(b.buy(id), .alreadyOwned)
        XCTAssertEqual(w.count, left); XCTAssertEqual(b.count(id), 1)
    }
}
