//
//  VolleyParkNamesTests.swift
//  volley-story-r1: a visitor has ONE name. Volleyball takes the current name from the Park book (by id); the stock name is only the fallback.
//

import XCTest
@testable import BobV1

@MainActor
final class VolleyParkNamesTests: XCTestCase {
    func testVolleyPoolUsesTheBooksCurrentNamesById() {
        let stock = ParkPool.all(reserved: ParkBook.reservedNames())
        var book = stock
        for i in book.indices { book[i].name = "Book\(i)" }          // the book renamed everybody from the hand-written bag
        let pool = GameCare.volleyOpponentPool(stock: stock, book: book)
        XCTAssertEqual(pool.count, stock.count)
        for v in pool { XCTAssertEqual(v.name, "Book\(v.id)") }
        // everything but the name is the stock look
        for (a, b) in zip(pool, stock) { var x = a; x.name = b.name; XCTAssertEqual(x, b) }
    }

    func testVolleyPoolKeepsTheStockNameOnlyWhenTheBookHasNoEntry() {
        let stock = ParkPool.all(reserved: ParkBook.reservedNames())
        var book = Array(stock.prefix(5))
        for i in book.indices { book[i].name = "Renamed\(i)" }
        let pool = GameCare.volleyOpponentPool(stock: stock, book: book)
        for v in pool { XCTAssertEqual(v.name, v.id < 5 ? "Renamed\(v.id)" : stock[v.id].name) }
    }

    func testAMergedTwinIsNotAnOpponent() {
        let stock = ParkPool.all(reserved: ParkBook.reservedNames())
        var book = stock
        book[3].mergedInto = 2
        let pool = GameCare.volleyOpponentPool(stock: stock, book: book)
        XCTAssertFalse(pool.contains { $0.id == 3 })
    }

    func testARealBookAndTheMatchPoolAgree() {
        let d = UserDefaults(suiteName: "volley.names.\(UUID().uuidString)")!
        let pb = ParkBook(defaults: d)
        let pool = GameCare.volleyOpponentPool(stock: ParkPool.all(reserved: ParkBook.reservedNames()), book: pb.visitors)
        XCTAssertFalse(pool.isEmpty)
        for v in pool { XCTAssertEqual(v.name, pb.visitor(v.id)?.name, "visitor \(v.id)") }
    }
}
