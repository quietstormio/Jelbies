//
//  SpringDeliveryTests.swift
//  A Jelmiko bought for real money (or restored, or an old bundle) becomes ONE Jelmiko: home while there is room, else Jelmiko Camp, never lost and never charged for when both are full.
//  Real StoreKit test sessions (SKTestSession + JellySpring.storekit) against a private UserDefaults suite, like SpringStoreTests.
//

import XCTest
import StoreKit
import StoreKitTest
@testable import BobV1

@MainActor
final class SpringDeliveryTests: XCTestCase {
    private var session: SKTestSession!
    private var suites: [String] = []

    private static var configURL: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("BobV1/Store/JellySpring.storekit")
    }
    override func setUp() async throws {
        session = try SKTestSession(contentsOf: Self.configURL)
        session.resetToDefaultState(); session.clearTransactions(); session.disableDialogs = true; session.askToBuyEnabled = false
        FullGame.devGrant = true
        await StoreKitTestWarmup.waitForProducts(SpringProducts.allIDs)
    }
    override func tearDown() async throws {
        session.resetToDefaultState(); session.clearTransactions(); session = nil
        FullGame.reset()
        for s in suites { UserDefaults().removePersistentDomain(forName: s) }
    }

    /// A save with `home` Jelmiko at home and `camp` at Camp, and a placing store over it that records what it placed (and tells nobody).
    private func make(home: Int, camp: Int) -> (SpringStore, UserDefaults, Box) {
        let name = "springdelivery-\(UUID().uuidString)"; suites.append(name)
        let d = UserDefaults(suiteName: name)!
        JellyRoster.save([0], to: d)
        for i in 1..<max(home, 1) { _ = StartFlow.placeNew(species: [1, 3][(i - 1) % 2], name: "Home \(i)", variant: nil, traits: nil, first: false, d) }
        for i in 0..<camp { _ = StartFlow.placeNew(species: 2, name: "Camp \(i)", variant: nil, traits: nil, first: false, d) }
        let store = SpringStore(defaults: d, delivers: true)
        let box = Box()
        store.onDelivered = { placed, _ in box.placed += placed; box.tellings += 1 }
        return (store, d, box)
    }
    private final class Box { var placed: [StartFlow.Placement] = []; var tellings = 0; var purchaseCalls = 0 }
    private func lists(_ d: UserDefaults) -> JellyCamp.Lists { JellyCamp.savedLists(d) }
    private func species(_ ids: [Int]) -> [Int] { ids.map { JellyRoster.species($0) } }

    // MARK: single purchase

    func testSinglePurchaseWithRoomComesHome() async {
        let (store, d, box) = make(home: 1, camp: 0)
        await store.loadProducts()
        let out = await store.buy(species: JellyRoster.teddyID)
        XCTAssertEqual(out, .success)
        let l = lists(d)
        XCTAssertEqual(l.home.count, 2); XCTAssertEqual(species(l.home).last, JellyRoster.teddyID); XCTAssertTrue(l.camp.isEmpty)
        XCTAssertEqual(box.placed.map(\.destination), [.home]); XCTAssertEqual(box.tellings, 1)
        XCTAssertTrue(SpringDelivery.ledger(d).contains(JellyRoster.teddyID))
        XCTAssertEqual(session.allTransactions().filter { $0.productIdentifier == "io.mgsllc.BobV1.special.teddy" }.count, 1)
    }

    func testSinglePurchaseWithHomeFullGoesStraightToCamp() async {
        let (store, d, box) = make(home: 3, camp: 0)
        await store.loadProducts()
        let out = await store.buy(species: JellyRoster.teddyID)
        XCTAssertEqual(out, .success)
        let l = lists(d)
        XCTAssertEqual(l.home.count, 3, "home is untouched"); XCTAssertEqual(l.camp.count, 1); XCTAssertEqual(species(l.camp), [JellyRoster.teddyID])
        XCTAssertEqual(box.placed.map(\.destination), [.camp])
        XCTAssertEqual(SpringStates.roomNote(name: JellyRoster.nameOf(l.camp[0])), "Teddy is at Jelmiko Camp", "the existing banner line names the Jelmiko")
        XCTAssertEqual(SpringStates.roomText(home: 3, camp: 0), "3/3 at home \u{00B7} new one goes to Camp", "the buy page's line before the purchase")
    }

    func testHomeAndCampFullBlocksBeforeAnyPayment() async {
        let (store, d, box) = make(home: 3, camp: JellyCamp.cap)
        XCTAssertEqual(lists(d).camp.count, JellyCamp.cap)
        await store.loadProducts()
        store.purchaser = { _ in box.purchaseCalls += 1; return .userCancelled }
        let out = await store.buy(species: JellyRoster.teddyID)
        XCTAssertEqual(out, .noRoom)
        XCTAssertEqual(box.purchaseCalls, 0, "the payment sheet was never started")
        XCTAssertEqual(session.allTransactions().count, 0, "nothing was charged")
        XCTAssertTrue(store.owned.isEmpty); XCTAssertTrue(store.busyIDs.isEmpty)
        XCTAssertEqual(store.notice, SpringDelivery.noRoomText)
        XCTAssertEqual(lists(d).camp.count, JellyCamp.cap)
    }

    func testCampOneUnderTheCapStillTakesTheNewOne() async {
        let (store, d, _) = make(home: 3, camp: JellyCamp.cap - 1)
        await store.loadProducts()
        let out = await store.buy(species: JellyRoster.pearlID)
        XCTAssertEqual(out, .success); XCTAssertEqual(lists(d).camp.count, JellyCamp.cap)
    }

    // MARK: the retired bundle, restore, no duplicates

    func testAnOldBundleTransactionIsHonouredAndPlacedByTheRule() async throws {
        let (store, d, box) = make(home: 1, camp: 0)
        try await session.buyProduct(identifier: SpringProducts.bundleID)
        await store.refreshEntitlements()
        XCTAssertEqual(store.owned, SpeciesInfo.storeSpecials)
        let placed = store.deliverOwned(userInitiated: true)
        XCTAssertEqual(placed.count, 8)
        let l = lists(d)
        XCTAssertEqual(l.home.count, 3); XCTAssertEqual(l.camp.count, 6)
        let order = SpringDelivery.order(SpeciesInfo.storeSpecials)
        XCTAssertEqual(species(l.home).suffix(2), Array(order.prefix(2)), "the first two in Spring order come home")
        XCTAssertEqual(species(l.camp), Array(order.suffix(6)), "the rest go to Camp in the same order")
        XCTAssertEqual(placed.map(\.destination), [.home, .home] + Array(repeating: .camp, count: 6))
        XCTAssertEqual(box.tellings, 1)
        // nothing duplicated: a second delivery, a second restore
        XCTAssertTrue(store.deliverOwned().isEmpty)
        _ = await store.restore()
        XCTAssertEqual(lists(d).home.count, 3); XCTAssertEqual(lists(d).camp.count, 6)
    }

    func testRestoreOverThreePutsTheFirstHomeAndTheRestInCampOnce() async throws {
        for sp in [JellyRoster.teddyID, JellyRoster.pearlID, JellyRoster.pandaID, JellyRoster.opalID, JellyRoster.mooID] { try await session.buyProduct(identifier: SpringProducts.productID(for: sp)!) }
        let (store, d, _) = make(home: 1, camp: 0)          // a fresh install: only the starter is there
        let ok = await store.restore()
        XCTAssertTrue(ok)
        let l = lists(d)
        XCTAssertEqual(l.home.count, 3); XCTAssertEqual(l.camp.count, 3)
        let order = SpringDelivery.order([JellyRoster.teddyID, JellyRoster.pearlID, JellyRoster.pandaID, JellyRoster.opalID, JellyRoster.mooID])
        XCTAssertEqual(species(l.home), [0] + order.prefix(2), "Spring page order: the first ones go home after the starter")
        XCTAssertEqual(species(l.camp), Array(order.suffix(3)))
        _ = await store.restore(); store.deliverOwned()
        XCTAssertEqual(lists(d).home, l.home); XCTAssertEqual(lists(d).camp, l.camp, "a second restore places nobody again")
        let relaunch = SpringStore(defaults: d, delivers: true); relaunch.onDelivered = { _, _ in XCTFail("nothing to place") }
        await relaunch.refreshEntitlements(); XCTAssertTrue(relaunch.deliverOwned().isEmpty)
    }

    func testNothingIsPlacedFromTheLaunchCacheOnlyAfterStoreKitAnswers() async throws {
        try await session.buyProduct(identifier: SpringProducts.productID(for: JellyRoster.teddyID)!)
        let (store, d, _) = make(home: 1, camp: 0)
        d.set([SpringProducts.productID(for: JellyRoster.teddyID)!], forKey: SpringStore.cacheKey)          // the launch cache says Teddy is owned
        _ = store
        let cached = SpringStore(defaults: d, delivers: true)          // (its owned set comes from the cache, if any: here StoreKit has not answered yet)
        XCTAssertTrue(cached.owns(JellyRoster.teddyID)); XCTAssertFalse(cached.verified); XCTAssertTrue(cached.deliverOwned().isEmpty); XCTAssertEqual(lists(d).home, [0])
    }

    func testFullHomeAndCampKeepsTheEntitlementAndPlacesTheRestLater() async throws {
        for sp in [JellyRoster.teddyID, JellyRoster.pearlID, JellyRoster.pandaID] { try await session.buyProduct(identifier: SpringProducts.productID(for: sp)!) }
        let (store, d, _) = make(home: 3, camp: JellyCamp.cap - 1)
        _ = await store.restore()
        XCTAssertEqual(lists(d).camp.count, JellyCamp.cap)
        let order = SpringDelivery.order([JellyRoster.teddyID, JellyRoster.pearlID, JellyRoster.pandaID])
        XCTAssertEqual(SpringDelivery.ledger(d), [order[0]], "only the one that fit is marked placed")
        XCTAssertEqual(store.owned, [JellyRoster.teddyID, JellyRoster.pearlID, JellyRoster.pandaID], "the others are still owned: nothing is lost")
        d.set(Array(lists(d).camp.dropLast(2)), forKey: JellyCamp.key)          // the player says goodbye to two at Camp
        let more = store.deliverOwned()
        XCTAssertEqual(more.count, 2); XCTAssertEqual(lists(d).camp.count, JellyCamp.cap)
        XCTAssertEqual(SpringDelivery.ledger(d), Set(order))
    }

    func testAnEstablishedSaveThatAlreadyAdoptedWhatItOwnsGetsNoDuplicates() async throws {
        try await session.buyProduct(identifier: SpringProducts.productID(for: 1)!)          // Pip, already at home from the adoption flow
        let (store, d, _) = make(home: 2, camp: 0)          // species 0 and 1 at home
        XCTAssertEqual(species(lists(d).home), [0, 1])
        _ = await store.restore()
        XCTAssertEqual(lists(d).home.count, 2); XCTAssertTrue(lists(d).camp.isEmpty)
        XCTAssertEqual(SpringDelivery.ledger(d), [1])
    }

    func testAFreshInstallRestoringItsStarterKindStillGetsThePurchase() async throws {
        try await session.buyProduct(identifier: SpringProducts.productID(for: 0)!)          // Blue, sold singly; the new install's starter is also a Blue
        let (store, d, _) = make(home: 1, camp: 0)
        _ = await store.restore()
        XCTAssertEqual(species(lists(d).home), [0, 0])
    }

    // MARK: Ask to Buy, free game, no save

    func testAskToBuyPendingPlacesNothing() async {
        session.askToBuyEnabled = true
        let (store, d, _) = make(home: 1, camp: 0)
        await store.loadProducts()
        let out = await store.buy(species: JellyRoster.teddyID)
        XCTAssertEqual(out, .pending)
        XCTAssertEqual(lists(d).home.count, 1); XCTAssertTrue(store.owned.isEmpty); XCTAssertTrue(store.deliverOwned().isEmpty)
    }

    func testTheFreeGameNeverPlacesAnything() async throws {
        try await session.buyProduct(identifier: SpringProducts.productID(for: JellyRoster.teddyID)!)
        let (store, d, _) = make(home: 1, camp: 0)
        await store.refreshEntitlements()
        FullGame.reset()
        XCTAssertTrue(store.deliverOwned().isEmpty); XCTAssertEqual(lists(d).home.count, 1)
    }

    func testAStoreThatDoesNotDeliverNeverTouchesASave() async throws {
        try await session.buyProduct(identifier: SpringProducts.productID(for: JellyRoster.teddyID)!)
        let name = "springdelivery-off-\(UUID().uuidString)"; suites.append(name)
        let d = UserDefaults(suiteName: name)!; JellyRoster.save([0], to: d)
        let store = SpringStore(defaults: d)
        await store.refreshEntitlements()
        XCTAssertTrue(store.deliverOwned().isEmpty); XCTAssertEqual(lists(d).home, [0])
    }

    // MARK: pure rules

    func testNoBundleAnywhereInWhatIsSold() {
        XCTAssertFalse(SpringProducts.allIDs.contains(SpringProducts.bundleID))
        XCTAssertEqual(SpringProducts.bundleID, "io.mgsllc.BobV1.special.bundle", "the id is permanent: a past purchase still restores")
        XCTAssertEqual(SpringProducts.ownedSpecies(entitled: [SpringProducts.bundleID]), Set(SpringProducts.bundleSpecies))
    }

    func testOrderIsTheSpringPageOrderThenById() {
        let order = SpringDelivery.order([5, 4, 7, 6])
        XCTAssertEqual(order.filter(SpringLineup.onSale.contains), SpringLineup.onSale.filter { [4, 5, 6].contains($0) })
        XCTAssertEqual(SpringDelivery.pending(owned: [4, 5], delivered: [4]), [5])
        XCTAssertEqual(SpringDelivery.noRoomText, "Home and Camp are full. Say goodbye to one at Camp to make room.")
    }
}
