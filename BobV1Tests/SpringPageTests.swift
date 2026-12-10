//
//  SpringPageTests.swift
//  The Jelly Spring species page (owner 2026-12-01): the price is in the button before any tap, the page dots go to two rows when 25 do not fit, the room line only speaks when it
//  matters, and the first-time cards come back once (a one-shot that touches only the tip flags).
//

import XCTest
@testable import BobV1

@MainActor
final class SpringPageTests: XCTestCase {
    func testButtonShowsThePriceBeforeAnyTap() {
        // an original at 600, home has room
        var b = SpringStates.speciesButton(first: false, owned: false, coins: 600, wallet: 5000, home: 1, camp: 0, money: nil)
        XCTAssertEqual(b.price, .coins(600)); XCTAssertNil(b.note); XCTAssertFalse(b.dim)
        // a 4,000 special with the cash price loaded
        b = SpringStates.speciesButton(first: false, owned: false, coins: 4000, wallet: 5000, home: 1, camp: 0, money: "$2.99")
        XCTAssertEqual(b.price, .coins(4000)); XCTAssertEqual(b.note, "or $2.99")
        // too poor: dimmed with how many more
        b = SpringStates.speciesButton(first: false, owned: false, coins: 2000, wallet: 800, home: 1, camp: 0, money: nil)
        XCTAssertTrue(b.dim); XCTAssertEqual(b.note, "Need 1,200 more")
        // owned
        b = SpringStates.speciesButton(first: false, owned: true, coins: 0, wallet: 0, home: 1, camp: 0, money: nil)
        XCTAssertEqual(b.price, .yours); XCTAssertFalse(b.dim)
        // the free first gift
        XCTAssertEqual(SpringStates.speciesButton(first: true, owned: false, coins: 0, wallet: 0, home: 0, camp: 0, money: nil).price, .free)
        // home full: the Camp line; both full: the full line, no price
        b = SpringStates.speciesButton(first: false, owned: false, coins: 600, wallet: 5000, home: 3, camp: 0, money: nil)
        XCTAssertEqual(b.note, "Goes to Camp")
        b = SpringStates.speciesButton(first: false, owned: false, coins: nil, wallet: 5000, home: 3, camp: JellyCamp.cap, money: nil)
        XCTAssertNil(b.price); XCTAssertEqual(b.note, "Home and Camp are full")
    }

    func testEverySpeciesPageHasItsRightCoinPrice() {
        for id in SpeciesInfo.pages(includingSpecial: true) {
            let special = SpeciesInfo.of(id).isSpecial
            let c = AdoptionPrice.next(home: 1, camp: 0, rare: false, special: special, species: id)
            XCTAssertEqual(c, special ? AdoptionPrice.special(for: id) : 600, "\(id)")
        }
    }

    func testPageDotsGoToTwoBalancedRows() {
        XCTAssertEqual(AdoptionCenter.dotRows(4), [[0, 1, 2, 3]])
        XCTAssertEqual(AdoptionCenter.dotRows(12), [Array(0..<12)], "12 fit one row")
        XCTAssertEqual(AdoptionCenter.dotRows(13).count, 1)          // (the launch 4 + 9 with Tiger: still one row)
        let rows = AdoptionCenter.dotRows(25)
        XCTAssertEqual(rows.map(\.count), [13, 12])
        XCTAssertEqual(rows.flatMap { $0 }, Array(0..<25))
        XCTAssertEqual(SpeciesInfo.pages(includingSpecial: true).count, 15, "the four starters + the eight StoreKit specials + Tiger + Rose Gold + Titanium")
    }

    /// Any count of pages lays out in balanced rows that fit the canvas, and so every phone width and landscape (the canvas is scaled by `u <= screenWidth / 440`): measured as frames, no overlap.
    func testPageDotsFitAndNeverOverlapForAnyCount() {
        for n in [12, 16, 21, 25] {
            let rows = AdoptionCenter.dotRows(n)
            XCTAssertEqual(rows.flatMap { $0 }, Array(0..<n), "N=\(n): every dot once, in order")
            XCTAssertEqual(rows.count, n <= AdoptionCenter.dotsPerRow ? 1 : 2, "N=\(n)")
            XCTAssertLessThanOrEqual((rows.map(\.count).max() ?? 0) - (rows.map(\.count).min() ?? 0), 1, "N=\(n): balanced")
            var frames: [CGRect] = []
            for (r, row) in rows.enumerated() {
                let w = AdoptionCenter.dotRowWidth(row.count), x0 = (440 - w) / 2
                XCTAssertLessThanOrEqual(w, AdoptionCenter.dotUsableWidth, "N=\(n) row \(r) fits the canvas")
                for k in 0..<row.count {
                    frames.append(CGRect(x: x0 + CGFloat(k) * (AdoptionCenter.dotCell + AdoptionCenter.dotGap), y: CGFloat(r) * AdoptionCenter.dotCell, width: AdoptionCenter.dotCell, height: AdoptionCenter.dotCell))
                }
            }
            for i in 0..<frames.count {
                XCTAssertGreaterThanOrEqual(frames[i].minX, 0); XCTAssertLessThanOrEqual(frames[i].maxX, 440)
                for j in (i + 1)..<max(frames.count, i + 1) { XCTAssertFalse(frames[i].intersects(frames[j]), "N=\(n): dots \(i) and \(j) overlap") }
            }
            // on screen: small iPhone (320), mini / SE / 6.1 / Max portrait, and the half-screen stage column in landscape (the canvas is scaled to fit its column)
            for screenW: CGFloat in [320, 375, 393, 430, 568 / 2] {
                let u = min(screenW / 440, 1.2)
                XCTAssertLessThanOrEqual(AdoptionCenter.dotRowWidth(rows[0].count) * u, screenW, "N=\(n) at \(screenW) pt")
            }
        }
        XCTAssertGreaterThanOrEqual(AdoptionCenter.dotRows(50).count, 2)
        XCTAssertTrue(AdoptionCenter.dotRows(50).allSatisfy { AdoptionCenter.dotRowWidth($0.count) <= AdoptionCenter.dotUsableWidth }, "more pages than two rows hold still fit")
    }
}
