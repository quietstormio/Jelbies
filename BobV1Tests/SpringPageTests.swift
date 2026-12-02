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
        XCTAssertEqual(AdoptionCenter.dotRows(13).count, 1)
        let rows = AdoptionCenter.dotRows(25)
        XCTAssertEqual(rows.map(\.count), [13, 12])
        XCTAssertEqual(rows.flatMap { $0 }, Array(0..<25))
        XCTAssertEqual(SpeciesInfo.pages(includingSpecial: true).count, 25)
    }

    // MARK: the one-shot fresh start (TEMPORARY, the owner's phone)

    func testTheFreshStartRunsOnceAndLeavesTheSecondLaunchAlone() {
        let name = "SpringPageTests.fresh.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!; defer { d.removePersistentDomain(forName: name) }
        JellyRoster.save([0, 4, 5], to: d); d.set(777, forKey: DropsWallet.key); d.set(true, forKey: StartFlow.startedKey); TipBook(defaults: d).markSeen("spring")
        let wipe = { d.removePersistentDomain(forName: name) }          // (what StartFlow.wipeAll does to the app's own domain)
        XCTAssertTrue(OneShotFreshStart.applyIfNeeded(defaults: d, isTesting: false, wipe: wipe))
        XCTAssertTrue(d.bool(forKey: OneShotFreshStart.marker), "the marker survives its own wipe")
        XCTAssertNil(d.object(forKey: JellyRoster.rosterKey), "no roster: a true first launch")
        XCTAssertFalse(d.bool(forKey: StartFlow.startedKey))
        XCTAssertFalse(TipBook(defaults: d).isSeen("spring"), "every tutorial plays again")
        XCTAssertNil(d.object(forKey: DropsWallet.key))
        XCTAssertEqual(d.object(forKey: OneShotFreshStart.coinsKey) as? Int, 12_000)
        // the first Jelmiko comes home: the balance is 12,000
        XCTAssertEqual(StartFlow.applyPendingFirstCoins(d.object(forKey: StartFlow.firstCoinsKey) as? Int, first: true, defaults: d), 12_000)
        XCTAssertEqual(d.integer(forKey: DropsWallet.key), 12_000)
        // the second launch: nothing happens
        d.set(55, forKey: DropsWallet.key); JellyRoster.save([0, 1], to: d)
        XCTAssertFalse(OneShotFreshStart.applyIfNeeded(defaults: d, isTesting: false, wipe: wipe))
        XCTAssertEqual(d.integer(forKey: DropsWallet.key), 55)
        XCTAssertEqual(JellyRoster.savedIDs(d), [0, 1])
        // a unit-test host never wipes
        let other = UserDefaults(suiteName: name + ".b")!; defer { other.removePersistentDomain(forName: name + ".b") }
        XCTAssertFalse(OneShotFreshStart.applyIfNeeded(defaults: other, isTesting: true, wipe: wipe))
        XCTAssertFalse(other.bool(forKey: OneShotFreshStart.marker))
    }

    func testTheRoomSettlesOnTwelveThousandWhateverTheWalletHeld() {
        let name = "SpringPageTests.settle.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!; defer { d.removePersistentDomain(forName: name) }
        let w = DropsWallet(persists: false)
        w.add(350, silent: true)          // (the starter taken on top of a stale read)
        d.set(12_000, forKey: OneShotFreshStart.coinsKey)
        XCTAssertFalse(OneShotFreshStart.settleCoins(wallet: w, defaults: d), "not before a game is started")
        XCTAssertEqual(w.count, 350)
        d.set(true, forKey: StartFlow.startedKey)
        XCTAssertTrue(OneShotFreshStart.settleCoins(wallet: w, defaults: d))
        XCTAssertEqual(w.count, 12_000)
        XCTAssertFalse(OneShotFreshStart.settleCoins(wallet: w, defaults: d), "once")
        w.add(-0, silent: true)
        XCTAssertEqual(w.count, 12_000)
    }
}
