//
//  SpringStoreTests.swift
//  Real-money purchases at the Jelly Spring, against StoreKit's test environment (SKTestSession + Store/JellySpring.storekit): buy, own, adopt free, restore after a wiped save,
//  the bundle, no double charge, cancel / pending, and the pure states for "products unavailable" and "home and Camp full".
//

import XCTest
import StoreKit
import StoreKitTest
@testable import BobV1

@MainActor
final class SpringStoreTests: XCTestCase {
    private var session: SKTestSession!
    private var suites: [String] = []

    private static var configURL: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("BobV1/Store/JellySpring.storekit")
    }
    override func setUp() async throws {
        session = try SKTestSession(contentsOf: Self.configURL)
        session.resetToDefaultState(); session.clearTransactions(); session.disableDialogs = true; session.askToBuyEnabled = false
        await StoreKitTestWarmup.waitForProducts(SpringProducts.allIDs)          // (a cold simulator answers the first product request empty: 5 of 12 tests failed that way)
    }
    override func tearDown() async throws {
        session.clearTransactions(); session = nil
        for s in suites { UserDefaults().removePersistentDomain(forName: s) }
    }
    private func freshStore() -> SpringStore {
        let name = "springstore-\(UUID().uuidString)"; suites.append(name)
        return SpringStore(defaults: UserDefaults(suiteName: name)!)
    }

    // MARK: ids

    func testSlugTableCoversEveryLookWithAProduct() {
        let n = SpringProducts.slugs.count          // 12-11: EVERY look 0..<knownCount has a product: the 18 on sale and the 11 held back = 29
        XCTAssertEqual(n, JellyRoster.knownCount)
        XCTAssertEqual(Set(SpringProducts.slugs.keys), Set(0..<JellyRoster.knownCount))
        XCTAssertTrue(SpeciesInfo.storeSpecials.isSubset(of: Set(SpringProducts.slugs.keys)))
        XCTAssertEqual(Set(SpringProducts.bundleSpecies), SpeciesInfo.storeSpecials, "the bundle still covers the eight launch specials")
        XCTAssertEqual(Set(SpringProducts.slugs.values).count, n)
        XCTAssertEqual(SpringProducts.allIDs.count, n + 1)
        XCTAssertEqual(Set(SpringProducts.allIDs).count, n + 1)
        XCTAssertEqual(SpringProducts.productID(for: JellyRoster.berryID), "io.mgsllc.BobV1.special.berry")
        XCTAssertEqual(SpringProducts.ownedSpecies(entitled: [SpringProducts.bundleID]), Set(SpringProducts.bundleSpecies))
        XCTAssertEqual(SpringProducts.productID(for: JellyRoster.teddyID), "io.mgsllc.BobV1.special.teddy")
        XCTAssertEqual(SpringProducts.productID(for: JellyRoster.cottonCandyID), "io.mgsllc.BobV1.special.cotton-candy")
        XCTAssertEqual(SpringProducts.productID(for: 0), "io.mgsllc.BobV1.special.blue", "an original sold singly in the cash Spring")
        XCTAssertEqual(SpringProducts.ownedSpecies(entitled: ["io.mgsllc.BobV1.special.lemon-drop"]), [1], "an original's product unlocks just that kind")
    }

    func testAllProductsLoadWithTheStoreKitPrices() async {
        let store = freshStore()
        await store.loadProducts()
        XCTAssertEqual(store.availability, .available)
        XCTAssertEqual(store.products.count, SpringProducts.allIDs.count)
        XCTAssertEqual(store.price(for: JellyRoster.teddyID)?.contains("1.99"), true)
        XCTAssertEqual(store.price(for: JellyRoster.mooID)?.contains("3.99"), true)
        XCTAssertEqual(store.price(for: JellyRoster.opalID)?.contains("3.99"), true)
        XCTAssertEqual(store.price(for: JellyRoster.berryID)?.contains("0.99"), true)
        XCTAssertEqual(store.bundlePrice?.contains("9.99"), true)
        // every on-sale product's cash price is its table price (SpringLineup): Classics $0.99, then $1.99 / $2.99 / $3.99 by position
        for s in SpringLineup.onSale { XCTAssertEqual(store.price(for: s)?.contains(String(SpringLineup.cash(for: s).dropFirst())), true, "species \(s)") }
    }

    // MARK: buy, own, adopt free

    func testBuyThenOwnedThenAdoptForZeroCoins() async throws {
        let store = freshStore(); await store.loadProducts()
        XCTAssertEqual(SpringStates.adoptPrice(coins: AdoptionPrice.next(home: 1, camp: 0, special: true, species: JellyRoster.teddyID), owned: store.owns(JellyRoster.teddyID)), 2000)
        let out = await store.buy(species: JellyRoster.teddyID)
        XCTAssertEqual(out, .success)
        XCTAssertTrue(store.owns(JellyRoster.teddyID)); XCTAssertFalse(store.owns(JellyRoster.pearlID))
        for (home, camp) in [(1, 0), (2, 0), (3, 0)] {
            let coins = AdoptionPrice.next(home: home, camp: camp, special: true, species: JellyRoster.teddyID)
            XCTAssertEqual(SpringStates.adoptPrice(coins: coins, owned: store.owns(JellyRoster.teddyID)), 0, "free at home \(home), camp \(camp)")
        }
        XCTAssertNil(SpringStates.adoptPrice(coins: AdoptionPrice.next(home: 3, camp: JellyCamp.cap, special: true, species: 4), owned: true), "no room: still nothing")
        // the real adoption path: pay(0) spends nothing and the creature is placed
        let name = "springstore-adopt-\(UUID().uuidString)"; suites.append(name)
        let d = UserDefaults(suiteName: name)!
        JellyRoster.save([0], to: d)
        let wallet = DropsWallet()
        let before = wallet.count
        XCTAssertTrue(AdoptionCenter.pay(0, wallet: wallet, defaults: d)); XCTAssertEqual(wallet.count, before)
        XCTAssertNotNil(StartFlow.placeNew(species: JellyRoster.teddyID, name: "Teddy", variant: nil, traits: nil, first: false, d))
    }

    func testRestoreAfterAWipedSave() async throws {
        let first = freshStore(); await first.loadProducts()
        _ = await first.buy(species: JellyRoster.pandaID)
        XCTAssertTrue(first.owns(JellyRoster.pandaID))
        let wiped = freshStore()          // a new empty save: no cache at all
        XCTAssertTrue(wiped.owned.isEmpty)
        await wiped.refreshEntitlements()
        XCTAssertEqual(wiped.owned, [JellyRoster.pandaID], "StoreKit is the truth")
        let again = freshStore()
        let ok = await again.restore()
        XCTAssertTrue(ok); XCTAssertTrue(again.owns(JellyRoster.pandaID))
    }

    func testBundleUnlocksAllEight() async {
        let store = freshStore(); await store.loadProducts()
        let out = await store.buyBundle()
        XCTAssertEqual(out, .success)
        XCTAssertEqual(store.owned, SpeciesInfo.storeSpecials)
        XCTAssertTrue(store.ownsAll); XCTAssertEqual(store.ownedCount, 8)
        let wiped = freshStore(); await wiped.refreshEntitlements()
        XCTAssertEqual(wiped.owned, SpeciesInfo.storeSpecials)
    }

    func testNoDoubleCharge() async throws {
        let store = freshStore(); await store.loadProducts()
        _ = await store.buy(species: JellyRoster.teddyID)
        let second = await store.buy(species: JellyRoster.teddyID)
        XCTAssertEqual(second, .alreadyOwned)
        _ = await store.buyBundle()          // the bundle is its own product (StoreKit does not discount): the Spring says what it includes
        let bundleAgain = await store.buyBundle()
        XCTAssertEqual(bundleAgain, .alreadyOwned)
        let teddyAfterBundle = await store.buy(species: JellyRoster.teddyID)
        XCTAssertEqual(teddyAfterBundle, .alreadyOwned)
        let ids = session.allTransactions().map(\.productIdentifier)
        XCTAssertEqual(ids.filter { $0 == "io.mgsllc.BobV1.special.teddy" }.count, 1)
        XCTAssertEqual(ids.filter { $0 == SpringProducts.bundleID }.count, 1)
    }

    func testCancelAndPendingLeaveNothingChanged() async {
        let store = freshStore(); await store.loadProducts()
        store.purchaser = { _ in .userCancelled }
        let c = await store.buy(species: JellyRoster.opalID)
        XCTAssertEqual(c, .cancelled); XCTAssertTrue(store.owned.isEmpty); XCTAssertTrue(store.pendingIDs.isEmpty)
        store.purchaser = { _ in .pending }
        let p = await store.buy(species: JellyRoster.opalID)
        XCTAssertEqual(p, .pending); XCTAssertTrue(store.owned.isEmpty)
        XCTAssertTrue(store.isPending(JellyRoster.opalID))
        let pill = SpringStates.money(owned: false, price: store.price(for: JellyRoster.opalID), pending: store.isPending(JellyRoster.opalID), home: 1, camp: 0)
        XCTAssertEqual(pill, .pending(store.price(for: JellyRoster.opalID)!)); XCTAssertFalse(SpringStates.moneyEnabled(pill))
        struct Boom: Error {}
        store.pendingIDs.removeAll()
        store.purchaser = { _ in throw Boom() }
        let f = await store.buy(species: JellyRoster.opalID)
        XCTAssertEqual(f, .failed); XCTAssertTrue(store.owned.isEmpty); XCTAssertNotNil(store.notice)
    }

    func testAskToBuyIsPendingThenApproved() async throws {
        session.askToBuyEnabled = true
        let store = freshStore(); await store.loadProducts(); store.start()
        defer { store.stop() }
        let out = await store.buy(species: JellyRoster.goldID)
        XCTAssertEqual(out, .pending); XCTAssertTrue(store.owned.isEmpty)
        let t = try XCTUnwrap(session.allTransactions().first)
        try session.approveAskToBuyTransaction(identifier: t.identifier)
        for _ in 0..<50 where !store.owns(JellyRoster.goldID) { try await Task.sleep(nanoseconds: 100_000_000) }
        XCTAssertTrue(store.owns(JellyRoster.goldID)); XCTAssertFalse(store.isPending(JellyRoster.goldID))
    }

    func testRefundTakesTheUnlockAway() async throws {
        let store = freshStore(); await store.loadProducts()
        _ = await store.buy(species: JellyRoster.mooID)
        let t = try XCTUnwrap(session.allTransactions().first)
        try session.refundTransaction(identifier: UInt(t.identifier))
        for _ in 0..<30 {
            await store.refreshEntitlements()
            if !store.owns(JellyRoster.mooID) { break }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        XCTAssertFalse(store.owns(JellyRoster.mooID))
    }

    // MARK: pure states

    /// Release rule: with no product loaded and the test unlock off, no on-sale Jelmiko (and no bundle) shows any price text, so the page reads "Not available right now", never a made-up price.
    func testNoProductAndTestModeOffMeansNoPriceForEveryOnSaleId() {
        let was = TestAllSpecies.enabled; TestAllSpecies.enabled = false; defer { TestAllSpecies.enabled = was }
        let store = freshStore()
        XCTAssertFalse(store.previewOn)
        for sp in SpringLineup.onSale { XCTAssertNil(store.price(for: sp), "species \(sp) must not show a price with no product") }
        XCTAssertNil(store.bundlePrice)
        XCTAssertFalse(store.moneyAvailable)
    }

    func testProductsUnavailableIsCoinsOnly() {
        let store = freshStore()          // never loaded: .loading
        XCTAssertFalse(store.moneyAvailable)
        XCTAssertNil(store.price(for: JellyRoster.teddyID)); XCTAssertNil(store.bundlePrice)
        XCTAssertEqual(SpringStates.money(owned: false, price: nil, pending: false, home: 1, camp: 0), .hidden)
        XCTAssertEqual(SpringStates.bundle(price: nil, ownedCount: 0, total: 8, pending: false, home: 1, camp: 0), .hidden)
        XCTAssertEqual(SpringStates.money(owned: true, price: nil, pending: false, home: 1, camp: 0), .yours, "owned stays Yours with no network")
    }

    func testHomeAndCampFullDisablesMoney() {
        let m = SpringStates.money(owned: false, price: "$1.99", pending: false, home: 3, camp: JellyCamp.cap)
        XCTAssertEqual(m, .full("$1.99")); XCTAssertFalse(SpringStates.moneyEnabled(m))
        XCTAssertEqual(SpringStates.bundle(price: "$9.99", ownedCount: 0, total: 8, pending: false, home: 3, camp: JellyCamp.cap), .full(price: "$9.99"))
        XCTAssertTrue(SpringStates.moneyEnabled(SpringStates.money(owned: false, price: "$1.99", pending: false, home: 3, camp: 0)), "Camp has room")
        XCTAssertEqual(SpringStates.bundle(price: "$9.99", ownedCount: 8, total: 8, pending: false, home: 1, camp: 0), .hidden, "all owned: no bundle row")
        XCTAssertEqual(SpringStates.bundleNote(total: 8, alreadyOwned: 2), "Includes the 2 you already own")
    }
}

/// The layout preview (REMOVE BEFORE APP STORE) exists only with the test unlock on and no loaded products.
@MainActor
final class SpringPreviewTests: XCTestCase {
    func testPreviewOnlyWithUnlockAndNoProducts() async {
        let saved = TestAllSpecies.enabled; defer { TestAllSpecies.enabled = saved }
        let name = "springpreview-\(UUID().uuidString)"; defer { UserDefaults().removePersistentDomain(forName: name) }
        let store = SpringStore(defaults: UserDefaults(suiteName: name)!)
        TestAllSpecies.enabled = false
        XCTAssertFalse(store.previewOn); XCTAssertNil(store.price(for: JellyRoster.teddyID)); XCTAssertNil(store.bundlePrice); XCTAssertFalse(store.moneyAvailable)
        let o = await store.buy(species: JellyRoster.teddyID)
        XCTAssertEqual(o, .unavailable); XCTAssertNil(store.previewRequest); XCTAssertFalse(store.owns(JellyRoster.teddyID))
        TestAllSpecies.enabled = true
        XCTAssertTrue(store.previewOn); XCTAssertEqual(store.price(for: JellyRoster.teddyID), "$1.99"); XCTAssertEqual(store.price(for: JellyRoster.opalID), "$3.99")
        XCTAssertEqual(store.bundlePrice, "$9.99"); XCTAssertEqual(store.price(for: JellyRoster.berryID), "$0.99"); XCTAssertEqual(store.price(for: 0), "$0.99")
        let t = Task { await store.buy(species: JellyRoster.teddyID) }
        for _ in 0..<50 where store.previewRequest == nil { try? await Task.sleep(nanoseconds: 20_000_000) }
        XCTAssertEqual(store.previewRequest, .init(name: "Teddy", price: "$1.99"))
        store.answerPreview(paid: false)
        let cancelled = await t.value
        XCTAssertEqual(cancelled, .cancelled); XCTAssertFalse(store.owns(JellyRoster.teddyID))
        let t2 = Task { await store.buy(species: JellyRoster.teddyID) }
        for _ in 0..<50 where store.previewRequest == nil { try? await Task.sleep(nanoseconds: 20_000_000) }
        store.answerPreview(paid: true)
        let paid = await t2.value
        XCTAssertEqual(paid, .success); XCTAssertTrue(store.owns(JellyRoster.teddyID))
        XCTAssertNil(UserDefaults(suiteName: name)!.stringArray(forKey: SpringStore.cacheKey), "never written to the entitlement cache")
        XCTAssertTrue(store.owned.isEmpty, "never StoreKit state")
    }
}
