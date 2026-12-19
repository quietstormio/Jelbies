//
//  RealPurchaseFlowTests.swift
//  The REAL StoreKit purchase path, end to end, against StoreKit's test environment (SKTestSession + JellySpring.storekit): the real SpringStore with its DEFAULT productFetcher and purchaser
//  (no closure swaps, no `-FullGame` grant, no test switches). Every id the app asks for must exist in the .storekit file; Full Game buy, restore, a pack, cancel / fail / Ask to Buy, and refund.
//

import XCTest
import StoreKit
import StoreKitTest
@testable import BobV1

@MainActor
final class RealPurchaseFlowTests: XCTestCase {
    private var session: SKTestSession!
    private var suites: [String] = []

    /// The .storekit file: the test bundle (or the app bundle) when it was copied in, else the repo file next to this source.
    private static var configURL: URL {
        for b in [Bundle(for: RealPurchaseFlowTests.self), Bundle.main] {
            if let u = b.url(forResource: "JellySpring", withExtension: "storekit") { return u }
        }
        return URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("BobV1/Store/JellySpring.storekit")
    }
    private var capital: Pack { Packs.featured }

    override func setUp() async throws {
        session = try SKTestSession(contentsOf: Self.configURL)
        session.resetToDefaultState(); session.clearTransactions(); session.disableDialogs = true; session.askToBuyEnabled = false
        PackAccess.reset(); FullGame.reset()          // (a free install: no dev grant, no cache)
        await StoreKitTestWarmup.waitForProducts(Self.requestedIDs)
    }
    override func tearDown() async throws {
        session.resetToDefaultState(); session.clearTransactions(); session = nil
        PackAccess.reset(); FullGame.reset()
        for s in suites { UserDefaults().removePersistentDomain(forName: s) }
    }
    /// A real store: default fetcher, default purchaser; only its UserDefaults is private to the test.
    private func freshStore() -> SpringStore {
        let name = "realbuy-\(UUID().uuidString)"; suites.append(name)
        return SpringStore(defaults: UserDefaults(suiteName: name)!)
    }
    private static var requestedIDs: [String] { SpringProducts.allIDs + Packs.allProductIDs + [FullGame.productID] }
    private func book() -> StoreBook { StoreBook(wallet: DropsWallet(), persists: false) }
    private func waitUntil(_ what: String, seconds: Double = 8, _ cond: () -> Bool) async {
        let end = Date().addingTimeInterval(seconds)
        while !cond(), Date() < end { try? await Task.sleep(nanoseconds: 100_000_000) }
        XCTAssertTrue(cond(), what)
    }
    private func buyFullGame(_ store: SpringStore) async {
        await store.loadProducts()
        let out = await store.buyFullGame()
        XCTAssertEqual(out, .success)
    }

    // MARK: 1. every id the app asks for exists in the .storekit file

    func testEveryProductIDTheAppAsksForIsInTheStorekitFile() throws {
        let data = try Data(contentsOf: Self.configURL)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let inFile = Set((json["products"] as? [[String: Any]] ?? []).compactMap { $0["productID"] as? String })
        XCTAssertFalse(inFile.isEmpty)
        var asked = Set(Self.requestedIDs)
        for sp in SpringLineup.onSale { asked.insert(try XCTUnwrap(SpringProducts.productID(for: sp), "on-sale species \(sp) has no product id")) }
        let missing = asked.subtracting(inFile).sorted()
        XCTAssertTrue(missing.isEmpty, "RELEASE BLOCKER: ids the app asks for that are NOT in JellySpring.storekit: \(missing)")
        let unused = inFile.subtracting(asked).sorted()
        print("REALBUY asked=\(asked.count) inFile=\(inFile.count) missing=\(missing) fileOnlyNeverAsked=\(unused)")
    }

    func testEveryAskedProductLoadsThroughTheRealStore() async {
        let store = freshStore()
        await store.loadProducts()          // default productFetcher = Product.products(for:)
        XCTAssertEqual(store.availability, .available); XCTAssertTrue(store.packsLoaded)
        XCTAssertNotNil(store.fullGameProduct, "Full Game \(FullGame.productID) did not load")
        XCTAssertNotNil(store.fullGamePrice)
        for p in Packs.all { XCTAssertNotNil(store.packProducts[p.productID], "pack \(p.productID) did not load"); XCTAssertNotNil(store.price(for: p)) }
        for sp in SpringLineup.onSale {
            XCTAssertNotNil(SpringProducts.productID(for: sp), "species \(sp)")
            XCTAssertNotNil(store.price(for: sp), "on-sale species \(sp) (\(SpringProducts.productID(for: sp) ?? "?")) has no product")
        }
        for id in SpringProducts.allIDs { XCTAssertNotNil(store.products[id], "\(id) did not load") }
        XCTAssertNil(store.products[SpringProducts.bundleID], "the retired bundle is not asked for")
        XCTAssertNotEqual(store.cardPhase, .failed)
        let direct = (try? await Product.products(for: Self.requestedIDs)) ?? []
        XCTAssertEqual(Set(direct.map(\.id)), Set(Self.requestedIDs), "ids StoreKit did not return: \(Set(Self.requestedIDs).subtracting(direct.map(\.id)).sorted())")
    }

    // MARK: 2. buying the Full Game

    func testBuyFullGameUnlocksAndOpensThePremiumStore() async {
        let store = freshStore(); await store.loadProducts()
        XCTAssertFalse(FullGame.unlocked); XCTAssertFalse(store.hasFullGame); XCTAssertFalse(FullGame.canAdd(owned: 1))
        XCTAssertEqual(store.availability, .available, "the premium store has products before the buy")
        let out = await store.buyFullGame()
        XCTAssertEqual(out, .success)
        XCTAssertTrue(FullGame.entitled); XCTAssertTrue(FullGame.unlocked, "FullGame.unlocked via the real entitlement, no devGrant"); XCTAssertFalse(FullGame.devGrant)
        XCTAssertTrue(store.hasFullGame); XCTAssertTrue(FullGame.canAdd(owned: 1)); XCTAssertTrue(FullGame.canAdd(owned: 2))
        XCTAssertEqual(store.availability, .available); XCTAssertTrue(store.moneyAvailable)
        XCTAssertEqual(session.allTransactions().filter { $0.productIdentifier == FullGame.productID }.count, 1)
        let again = await store.buyFullGame()
        XCTAssertEqual(again, .alreadyOwned)
        XCTAssertEqual(session.allTransactions().count, 1, "no double charge")
        XCTAssertTrue(store.busyIDs.isEmpty); XCTAssertNil(store.notice)
    }

    // MARK: 3. restore / entitlement refresh

    func testFullGameComesBackAfterLocalStateIsClearedWhenTheTransactionStillExists() async {
        let first = freshStore(); await buyFullGame(first)
        FullGame.reset(); PackAccess.reset()          // the local flag and caches are gone (a reinstall / a wiped save)
        let second = freshStore()                      // no UserDefaults cache either
        XCTAssertFalse(second.hasFullGame); XCTAssertFalse(FullGame.unlocked)
        await second.refreshEntitlements()
        XCTAssertTrue(second.hasFullGame); XCTAssertTrue(FullGame.unlocked, "launch refresh alone restores it")
        FullGame.reset()
        let third = freshStore()
        let ok = await third.restore()
        XCTAssertTrue(ok); XCTAssertTrue(third.hasFullGame); XCTAssertTrue(FullGame.unlocked, "Restore Purchases brings it back")
    }

    func testRestoreWithNoTransactionsGivesBackNothing() async {
        let first = freshStore(); await buyFullGame(first)
        session.clearTransactions()          // the Apple ID never bought it
        FullGame.reset(); PackAccess.reset()
        let second = freshStore()
        let ok = await second.restore()
        XCTAssertTrue(ok); XCTAssertFalse(second.hasFullGame); XCTAssertFalse(FullGame.unlocked, "nothing to restore")
        // and an already-running store loses a cached answer once StoreKit says no
        let third = freshStore(); await third.refreshEntitlements()
        XCTAssertFalse(third.hasFullGame)
    }

    // MARK: 4. a pack as a Full Game owner

    func testPackBuyNeedsFullGameThenGrantsItsClothes() async {
        let store = freshStore(); await store.loadProducts()
        let b = book()
        let blocked = await store.buy(pack: capital)
        XCTAssertEqual(blocked, .unavailable, "packs are for Full Game owners only"); XCTAssertTrue(session.allTransactions().isEmpty, "nothing charged")
        let fg = await store.buyFullGame(); XCTAssertEqual(fg, .success)
        let lockedTricks = VoiceTrick.allCases.filter { !b.knows($0, character: 0) }
        for l in capital.clothing { XCTAssertFalse(b.ownsLook(l)) }
        let out = await store.buy(pack: capital)
        XCTAssertEqual(out, .success); XCTAssertTrue(store.owns(pack: capital)); XCTAssertTrue(PackAccess.refreshed)
        for l in capital.clothing { XCTAssertTrue(b.ownsLook(l), "\(l)"); XCTAssertTrue(PackAccess.grants(l)) }
        for t in lockedTricks { XCTAssertFalse(b.knows(t, character: 0), "design note: a pack grants clothes only, never a trick (\(t))") }
        for p in Packs.all where p != capital { XCTAssertFalse(store.owns(pack: p)) }
        let again = await store.buy(pack: capital); XCTAssertEqual(again, .alreadyOwned)
        XCTAssertEqual(session.allTransactions().count, 2)
    }

    func testBuyingAnOnSaleDollarJelmikoGrantsIt() async {
        let store = freshStore(); await store.loadProducts(); _ = await store.buyFullGame()
        let sp = SpringLineup.onSale.first { SpringProducts.productID(for: $0) != nil && !SpringProducts.bundleSpecies.contains($0) } ?? SpringLineup.onSale[0]
        XCTAssertFalse(store.owns(sp))
        let out = await store.buy(species: sp)
        XCTAssertEqual(out, .success); XCTAssertTrue(store.owns(sp))
    }

    // MARK: 5. cancelled, failed, pending

    func testFailedPurchaseLeavesNothingBoughtAndTakesTheDidNotGoThroughPath() async {
        let store = freshStore(); await store.loadProducts()
        session.failTransactionsEnabled = true
        let out = await store.buyFullGame()
        // FullGamePage.buy() shows "That did not go through. Nothing was bought." for exactly .failed and .unavailable
        XCTAssertTrue(out == .failed || out == .unavailable, "got \(out)")
        XCTAssertFalse(FullGame.unlocked); XCTAssertFalse(store.hasFullGame)
        XCTAssertTrue(session.allTransactions().allSatisfy { $0.state != .purchased }, "no purchased transaction"); XCTAssertTrue(store.busyIDs.isEmpty); XCTAssertTrue(store.pendingIDs.isEmpty)
        if out == .failed { XCTAssertNotNil(store.notice) }
        session.resetToDefaultState(); session.clearTransactions(); session.disableDialogs = true
        let retry = await store.buyFullGame()
        XCTAssertEqual(retry, .success, "a failed attempt does not block the next one"); XCTAssertTrue(FullGame.unlocked)
    }

    func testUserCancelledPurchaseLeavesNothingBought() async {
        let store = freshStore(); await store.loadProducts()
        session.failTransactionsEnabled = true; session.failureError = .paymentCancelled
        let out = await store.buyFullGame()
        XCTAssertTrue(out == .cancelled || out == .failed, "got \(out)")          // (the StoreKit test environment reports a cancel as a result or a throw)
        XCTAssertFalse(FullGame.unlocked); XCTAssertTrue(session.allTransactions().allSatisfy { $0.state != .purchased }); XCTAssertTrue(store.pendingIDs.isEmpty)
        print("REALBUY cancel via failureError=.paymentCancelled -> \(out)")
    }

    func testAskToBuyIsPendingThenApprovedByTheRealListener() async throws {
        session.askToBuyEnabled = true
        let store = freshStore(); store.start(); defer { store.stop() }
        await store.loadProducts()
        let out = await store.buyFullGame()
        XCTAssertEqual(out, .pending); XCTAssertTrue(store.isFullGamePending); XCTAssertFalse(FullGame.unlocked); XCTAssertFalse(store.hasFullGame)
        let t = try XCTUnwrap(session.allTransactions().first)
        try session.approveAskToBuyTransaction(identifier: t.identifier)
        await waitUntil("approval reaches the app through Transaction.updates") { store.hasFullGame }
        XCTAssertTrue(FullGame.unlocked); XCTAssertFalse(store.isFullGamePending)
    }

    func testAskToBuyDeclinedStaysLocked() async throws {
        session.askToBuyEnabled = true
        let store = freshStore(); store.start(); defer { store.stop() }
        await store.loadProducts()
        let out = await store.buyFullGame(); XCTAssertEqual(out, .pending)
        let t = try XCTUnwrap(session.allTransactions().first)
        try session.declineAskToBuyTransaction(identifier: t.identifier)
        try await Task.sleep(nanoseconds: 1_000_000_000)
        XCTAssertFalse(FullGame.unlocked); XCTAssertFalse(store.hasFullGame)
        print("REALBUY declined Ask to Buy: isFullGamePending=\(store.isFullGamePending) (in memory only; clears on relaunch)")
    }

    // MARK: 6. refund / revocation

    func testRefundRevokesTheFullGameThroughTransactionUpdates() async throws {
        let store = freshStore(); store.start(); defer { store.stop() }
        await store.loadProducts(); _ = await store.buyFullGame()
        XCTAssertTrue(store.hasFullGame)
        let t = try XCTUnwrap(session.allTransactions().first { $0.productIdentifier == FullGame.productID })
        try session.refundTransaction(identifier: UInt(t.identifier))
        await waitUntil("a refund takes the Full Game away without any manual refresh (Transaction.updates listener)") { !store.hasFullGame }
        XCTAssertFalse(FullGame.unlocked); XCTAssertFalse(FullGame.canAdd(owned: 1))
        let again = await store.buyFullGame()
        print("REALBUY re-buy after refund -> \(again)")
    }

    func testRefundOfAPackTakesItsClothesAway() async throws {
        let store = freshStore(); store.start(); defer { store.stop() }
        await store.loadProducts(); _ = await store.buyFullGame(); _ = await store.buy(pack: capital)
        XCTAssertTrue(store.owns(pack: capital))
        let t = try XCTUnwrap(session.allTransactions().first { $0.productIdentifier == capital.productID })
        try session.refundTransaction(identifier: UInt(t.identifier))
        await waitUntil("pack revoked via the listener") { !store.owns(pack: self.capital) }
        for l in capital.clothing { XCTAssertFalse(PackAccess.grants(l)) }
        XCTAssertTrue(FullGame.unlocked, "the Full Game is a separate entitlement")
    }
}
