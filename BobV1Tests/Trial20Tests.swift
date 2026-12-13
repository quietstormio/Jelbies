//
//  Trial20Tests.swift
//  TRIAL ONLY: remove before release (with the commit "TRIAL ONLY: remove before release"). The first launch of trial 20 starts a new game with 15,000 coins once the first Jelmiko is home;
//  the Full Game button grants the Full Game locally when the product did not load.
//

import XCTest
@testable import BobV1

@MainActor
final class Trial20Tests: XCTestCase {
    private var suites: [String] = []
    override func setUp() { FullGame.reset() }
    override func tearDown() { FullGame.reset(); for s in suites { UserDefaults().removePersistentDomain(forName: s) } }
    private func suite() -> UserDefaults { let n = "trial20-\(UUID().uuidString)"; suites.append(n); return UserDefaults(suiteName: n)! }

    func testFirstLaunchWipesOnceAndWaitsToGive15000CoinsUntilTheFirstJelmikoIsHome() {
        let d = suite(); var wipes = 0
        d.set(7, forKey: DropsWallet.key)          // an old save's coins
        XCTAssertTrue(Trial20.applyFresh(d, wipe: { wipes += 1; d.removeObject(forKey: DropsWallet.key) }))
        XCTAssertEqual(wipes, 1)
        XCTAssertTrue(d.bool(forKey: "trial20.fresh.done"))
        XCTAssertEqual(d.object(forKey: StartFlow.firstCoinsKey) as? Int, 15_000, "waiting for the first Jelmiko")
        XCTAssertNil(d.object(forKey: DropsWallet.key), "no balance before the first Jelmiko is home")
        XCTAssertFalse(Trial20.applyFresh(d, wipe: { wipes += 1 }), "second launch: nothing")
        XCTAssertEqual(wipes, 1)
        // the first Jelmiko comes home
        XCTAssertEqual(StartFlow.applyPendingFirstCoins(d.object(forKey: StartFlow.firstCoinsKey) as? Int, first: true, defaults: d), 15_000)
        XCTAssertEqual(d.integer(forKey: DropsWallet.key), 15_000)
        XCTAssertNil(d.object(forKey: StartFlow.firstCoinsKey), "given once")
    }

    func testTheWipeKeepsTheTrialMarkersSoAResetDoesNotWipeAgain() {
        let d = UserDefaults.standard
        let before = Trial20.keep(d)
        defer { d.removeObject(forKey: Trial20.freshKey); d.removeObject(forKey: Trial20.grantKey); Trial20.restore(before, d) }
        d.set(true, forKey: Trial20.freshKey); d.set(true, forKey: Trial20.grantKey)
        let k = Trial20.keep(d)
        d.removeObject(forKey: Trial20.freshKey); d.removeObject(forKey: Trial20.grantKey)
        Trial20.restore(k, d)
        XCTAssertTrue(d.bool(forKey: Trial20.freshKey)); XCTAssertTrue(d.bool(forKey: Trial20.grantKey))
    }

    func testFullGameButtonGrantsLocallyWhenTheProductDidNotLoad() async {
        let d = suite()
        let store = SpringStore(defaults: d)
        store.productFetcher = { _ in [] }          // not in App Store Connect: no products
        XCTAssertFalse(store.trialLocalUnlock, "not settled yet")
        await store.loadProducts()
        XCTAssertNil(store.fullGamePrice)
        XCTAssertTrue(store.trialLocalUnlock)
        XCTAssertFalse(FullGame.unlocked)
        let outcome = await store.buyFullGame()
        XCTAssertEqual(outcome, .success)
        XCTAssertTrue(FullGame.unlocked); XCTAssertTrue(store.hasFullGame)
        XCTAssertTrue(d.bool(forKey: Trial20.grantKey))
        XCTAssertTrue(FullGame.canAdd(owned: 1))
        let again = await store.buyFullGame()
        XCTAssertEqual(again, .alreadyOwned)
        d.removeObject(forKey: Trial20.grantKey)
    }
}
