//
//  ParkFreshNamesTests.swift
//  A fresh install names its Park pool from the big name list (the persisted no-repeat bag) while every visitor's look stays exactly as before.
//  The golden values were measured on bc573d52 (before park-handwritten-r1) with the same fingerprint function.
//

import XCTest
@testable import BobV1

@MainActor
final class ParkFreshNamesTests: XCTestCase {
    private func freshDefaults() -> UserDefaults {
        let name = "ParkFreshNamesTests-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }
    /// id, colour, wear, style, signature and species of every visitor (names are NOT part of it), FNV-1a.
    nonisolated static func fp(_ vs: [ParkVisitor]) -> String {
        var h: UInt64 = 0xcbf29ce484222325
        for v in vs { for b in "\(v.id)|\(v.colour.rawValue)|\(String(describing: v.wear))|\(v.style.rawValue)|\(v.signature)|\(v.species.map(String.init) ?? "-")\n".utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 } }
        return String(h, radix: 16)
    }
    private static let seedB: UInt64 = 0x1234_5678_9ABC, seedC: UInt64 = 0x0F0F_AA55_1357

    func testLooksAreByteIdenticalToBeforeTheChange() {
        XCTAssertEqual(Self.fp(ParkPool.generate()), "37933e7e524c4fdb")
        XCTAssertEqual(Self.fp(ParkPool.generate(seed: Self.seedB)), "a930e2e8dc1842dc")
        XCTAssertEqual(Self.fp(ParkPool.generate(seed: Self.seedC)), "2fe11706353ac5e1")
        XCTAssertEqual(Self.fp(ParkPool.extras()), "45ae184e2c8283f0")
        XCTAssertEqual(Self.fp(ParkPool.extras(seed: Self.seedB)), "6a324d118d5da77")
        XCTAssertEqual(Self.fp(ParkPool.extras(seed: Self.seedC)), "78af388e59b0c78f")
        XCTAssertEqual(Self.fp(ParkPool.speciesVisitors()), "f702d448fa55a87d")          // (the two Tiger visitors were appended 2026-12-03: the stock pool and the extras above are untouched)
        XCTAssertEqual(Self.fp(ParkPool.all(reserved: ParkBook.reservedNames())), "e7e6b0d35611a630")
    }

    func testAFreshBooksLooksAreTheStockPoolsAndOnlyTheNamesChanged() {
        let stock = ParkPool.all(reserved: ParkBook.reservedNames())
        let book = ParkBook(defaults: freshDefaults())
        XCTAssertEqual(Self.fp(book.visitors), Self.fp(stock), "colour, wear, style, signature and species are untouched")
        XCTAssertEqual(book.visitors.map(\.id), stock.map(\.id))
        XCTAssertEqual(book.visitors.map(\.blurb), stock.map(\.blurb))
        let renamed = zip(book.visitors, stock).filter { $0.name != $1.name }.count
        XCTAssertGreaterThan(renamed, 40, "the names come from the big list, not the stock lists")
        XCTAssertTrue(book.visitors.allSatisfy { ParkWords.allNames.contains($0.name) })
    }

    func testNoDuplicateNamesAndNeverAReservedOne() {
        for _ in 0..<20 {
            let book = ParkBook(defaults: freshDefaults())
            let keys = book.visitors.map { ParkNames.key($0.name) }
            XCTAssertEqual(Set(keys).count, keys.count)
            XCTAssertTrue(Set(keys).isDisjoint(with: ParkBook.reservedNames()))
        }
        // a player's own Jelmiko names (typed names too) are never taken
        let d = freshDefaults()
        let mine = Set(ParkWords.allNames.prefix(200).map(ParkNames.key))
        var vs = ParkPool.all(reserved: [])
        var rng = SystemRandomNumberGenerator()
        ParkPool.renameFromBag(&vs, reserved: mine, defaults: d, using: &rng)
        let keys = vs.map { ParkNames.key($0.name) }
        XCTAssertEqual(Set(keys).count, keys.count)
        XCTAssertTrue(Set(keys).isDisjoint(with: mine))
    }

    func testTwoFreshInstallsWithDifferentBagsGetDifferentNames() {
        let a = ParkBook(defaults: freshDefaults()).visitors.map(\.name)
        let d = freshDefaults()
        var rng = SystemRandomNumberGenerator()
        for _ in 0..<57 { _ = ParkBags.draw("names", count: ParkWords.allNames.count, defaults: d, using: &rng) }          // a bag that is already partly used
        let b = ParkBook(defaults: d).visitors.map(\.name)
        XCTAssertNotEqual(a, b)
        XCTAssertLessThan(Set(a).intersection(b).count, 25, "mostly different names")
    }

    func testTheNamesAreSavedSoTheNextLaunchKeepsThem() {
        let d = freshDefaults()
        let first = ParkBook(defaults: d).visitors
        let second = ParkBook(defaults: d).visitors
        XCTAssertEqual(first, second)
    }
}
