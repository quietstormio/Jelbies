//
//  PackStoreTests.swift
//  Premium packs (Store/Packs.swift): the pure content rules, then StoreKit's test environment (SKTestSession + JellySpring.storekit) for buy, Ask to Buy, refund, Restore,
//  entitlement-owned wearables and tricks, no sell-back, and the not-loaded state (no price, no buy).
//

import XCTest
import StoreKit
import StoreKitTest
@testable import BobV1

/// A cold simulator needs a moment before StoreKit's test session answers (the first product request on a fresh boot can come back empty):
/// wait, bounded, until every id loads.
enum StoreKitTestWarmup {
    static func waitForProducts(_ ids: [String], seconds: Double = 12) async {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if let found = try? await Product.products(for: ids), found.count == ids.count { return }
            try? await Task.sleep(nanoseconds: 250_000_000)
        }
    }
}

@MainActor
final class PackStoreTests: XCTestCase {
    private var session: SKTestSession!
    private var suites: [String] = []
    private static var configURL: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("BobV1/Store/JellySpring.storekit")
    }
    override func setUp() async throws {
        session = try SKTestSession(contentsOf: Self.configURL)
        session.resetToDefaultState(); session.clearTransactions(); session.disableDialogs = true; session.askToBuyEnabled = false
        PackAccess.reset()
        await StoreKitTestWarmup.waitForProducts(SpringProducts.allIDs + Packs.allProductIDs)
    }
    override func tearDown() async throws {
        session.clearTransactions(); session = nil
        PackAccess.reset()
        for s in suites { UserDefaults().removePersistentDomain(forName: s) }
    }
    private func freshStore() -> SpringStore {
        let name = "packstore-\(UUID().uuidString)"; suites.append(name)
        return SpringStore(defaults: UserDefaults(suiteName: name)!)
    }
    private func book() -> StoreBook { StoreBook(wallet: DropsWallet(), persists: false) }
    private var capital: Pack { Packs.featured }

    // MARK: pure content

    func testPackContentRules() {
        XCTAssertEqual(Packs.all.count, 6); XCTAssertEqual(Packs.featured.slug, "capital")
        for p in Packs.all {
            XCTAssertEqual(p.productID, "io.mgsllc.BobV1.pack." + p.slug)
            XCTAssertFalse(p.title.isEmpty); XCTAssertFalse(p.line.isEmpty); XCTAssertFalse(p.clothing.isEmpty)
            XCTAssertTrue(p.pilot, "pilot content is marked until the owner signs it off")
            for l in p.clothing { XCTAssertTrue(WearLook.unlisted.contains(l), "\(l) is an unlisted pack-2 pilot, so no coin shop sells it too") }
            for t in p.tricks { XCTAssertFalse(TrickCatalog.isDefault(t)); XCTAssertNotNil(VoiceCoordinator.idleKind(for: t), "\(t) can be played as a preview") }
        }
        XCTAssertEqual(Set(Packs.allProductIDs).count, Packs.all.count)
    }

    func testFuzzyBootsAndSkiGogglesAreInTheChillPackAndOutOfTheCoinShop() {
        XCTAssertTrue(Packs.allLooks.isDisjoint(with: Packs.excludedLooks))
        XCTAssertTrue(Packs.excludedLooks.isEmpty)
        let chill = Packs.pack(slug: "chill")!
        XCTAssertTrue(chill.clothing.contains(.skiGoggles) && chill.clothing.contains(.bootsFuzzy))
        XCTAssertTrue(Packs.isPackLook(.skiGoggles) && Packs.isPackLook(.bootsFuzzy))
        XCTAssertFalse(PackAccess.grants(.skiGoggles) || PackAccess.grants(.bootsFuzzy), "not owned: not granted")
        PackAccess.set([chill.productID], fromStoreKit: true)
        XCTAssertTrue(PackAccess.grants(.skiGoggles) && PackAccess.grants(.bootsFuzzy), "owning Chill grants both")
        PackAccess.reset()
        for l in [WearLook.skiGoggles, .bootsFuzzy] {
            XCTAssertTrue(WearLook.unlisted.contains(l), "\(l) is held out of the coin shop")
            XCTAssertNil(StoreCatalog.item(wearing: l), "\(l) is not a coin item")
        }
    }

    func testNoPackPieceIsInTheCoinShop() {
        for l in Packs.allLooks { XCTAssertNil(StoreCatalog.item(wearing: l), "\(l) must not be a coin item") }
    }

    func testNoPriceIsHardcodedInPackUI() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("BobV1")
        for f in ["Start/PremiumStoreView.swift", "Start/PremiumEntry.swift", "Start/PackPageKit.swift", "Store/Packs.swift"] {
            let text = try String(contentsOf: root.appendingPathComponent(f), encoding: .utf8)
            let code = text.split(separator: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }.joined(separator: "\n")
            XCTAssertNil(code.range(of: #"\$\s?\d+\.\d"#, options: .regularExpression), "\(f) must take every price from StoreKit")
            XCTAssertFalse(code.contains("App Store"), "\(f): no store brand names in the UI")
        }
    }

    // MARK: loading and prices

    func testPackProductsLoadWithStoreKitPrices() async {
        let store = freshStore(); await store.loadProducts()
        XCTAssertTrue(store.packsLoaded); XCTAssertEqual(store.packProducts.count, Packs.all.count)
        XCTAssertEqual(store.products.count, SpringProducts.allIDs.count, "the specials stay apart from the packs")
        for p in Packs.all { XCTAssertEqual(store.price(for: p), store.packProducts[p.productID]?.displayPrice); XCTAssertNotNil(store.price(for: p)) }
        XCTAssertEqual(store.price(for: capital)?.contains("2.99"), true)
    }

    func testNotLoadedShowsNoPriceAndCannotBeBought() async {
        let store = freshStore()
        XCTAssertNil(store.price(for: capital)); XCTAssertFalse(store.packsLoaded)
        let out = await store.buy(pack: capital)
        XCTAssertEqual(out, .unavailable)
        XCTAssertTrue(store.ownedPackIDs.isEmpty); XCTAssertTrue(session.allTransactions().isEmpty, "nothing was charged")
        await store.loadProducts(); store.packProducts = [:]
        XCTAssertNil(store.price(for: capital))
        let again = await store.buy(pack: capital)
        XCTAssertEqual(again, .unavailable)
    }

    // MARK: buy, entitlement grants everything

    func testBuyGrantsEveryPieceAndTrickAndNothingIsCounted() async {
        let store = freshStore(); await store.loadProducts()
        let b = book()
        for l in capital.clothing { XCTAssertFalse(b.ownsLook(l)) }
        for t in capital.tricks { XCTAssertFalse(b.knows(t, character: 0)) }
        let out = await store.buy(pack: capital)
        XCTAssertEqual(out, .success); XCTAssertTrue(store.owns(pack: capital)); XCTAssertFalse(store.owns(pack: Packs.all[1]))
        for l in capital.clothing { XCTAssertTrue(b.ownsLook(l), "\(l)"); XCTAssertEqual(b.copies(l), 0, "never a copy"); XCTAssertTrue(PackAccess.grants(l)) }
        for t in capital.tricks { XCTAssertTrue(b.knows(t, character: 0)); XCTAssertTrue(b.knows(t, character: 7), "every Jelmiko"); XCTAssertEqual(b.trickScope(t, character: 0), .everyone) }
        XCTAssertTrue(b.saved.wearables.isEmpty)
        let again = await store.buy(pack: capital)
        XCTAssertEqual(again, .alreadyOwned)
        XCTAssertEqual(session.allTransactions().filter { $0.productIdentifier == capital.productID }.count, 1, "no double charge")
    }

    func testEveryJelmikoCanWearAPackPieceAtTheSameTime() async {
        let store = freshStore(); await store.loadProducts(); _ = await store.buy(pack: capital)
        let b = book(); let look = WearLook.snapbackDc
        XCTAssertTrue(b.wear(look, on: 0)); XCTAssertTrue(b.wear(look, on: 1)); XCTAssertTrue(b.wear(look, on: 2))
        XCTAssertEqual(b.worn(0, .head), look); XCTAssertEqual(b.worn(1, .head), look); XCTAssertEqual(b.worn(2, .head), look)
        XCTAssertNil(b.wearVictim(look, for: 1)); XCTAssertEqual(b.freeCopies(look), 1)
        XCTAssertTrue(b.wear(.mdCap, on: 1)); XCTAssertEqual(b.worn(1, .head), .mdCap, "one piece per slot per Jelmiko")
        XCTAssertEqual(b.worn(0, .head), look)
    }

    func testPackLoadDoesNotTrimSharedWearers() async {
        let store = freshStore(); await store.loadProducts(); _ = await store.buy(pack: capital)
        let d = UserDefaults(suiteName: "packbook-\(UUID().uuidString)")!
        var s = StoreBook.Saved(); s.starterGiven = true; s.unlistedRefunded = true
        s.worn = ["0": ["head": "snapbackDc"], "1": ["head": "snapbackDc"]]
        d.set(try! JSONEncoder().encode(s), forKey: "t.book")
        let b = StoreBook(wallet: DropsWallet(), persists: true, defaults: d, key: "t.book")
        XCTAssertEqual(b.worn(0, .head), .snapbackDc); XCTAssertEqual(b.worn(1, .head), .snapbackDc)
    }

    // MARK: no sell-back

    func testPackPiecesCanNeverBeSold() async {
        let store = freshStore(); await store.loadProducts(); _ = await store.buy(pack: capital)
        let b = book(); let before = b.wallet.count
        for l in capital.clothing {
            let item = StoreItem(id: l.row.storeID, name: l.title, kind: .wear, price: 60, perk: nil, description: "", symbol: "", wear: l)
            XCTAssertEqual(b.sellState(item), .no, "\(l)")
            XCTAssertNil(b.sell(l.row.storeID))
        }
        XCTAssertEqual(b.wallet.count, before, "no coins minted")
    }

    // MARK: refund, revoke, restore

    func testRefundRemovesAccessAndTakesWornPiecesOff() async throws {
        let store = freshStore(); await store.loadProducts(); _ = await store.buy(pack: capital)
        let b = book()
        _ = b.wear(.snapbackDc, on: 0); _ = b.wear(.mdCap, on: 1); _ = b.wear(.watchSport, on: 0)
        b.saved.lastShow = ["0": ["head": "snapbackDc"]]
        let t = try XCTUnwrap(session.allTransactions().first { $0.productIdentifier == capital.productID })
        try session.refundTransaction(identifier: UInt(t.identifier))
        for _ in 0..<40 {
            await store.refreshEntitlements()
            if !store.owns(pack: capital) { break }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        XCTAssertFalse(store.owns(pack: capital))
        for l in capital.clothing { XCTAssertFalse(b.ownsLook(l)) }
        for t in capital.tricks { XCTAssertFalse(b.knows(t, character: 0)) }
        XCTAssertNil(b.worn(0, .head)); XCTAssertNil(b.worn(1, .head)); XCTAssertNil(b.worn(0, .hands))
        XCTAssertNil(b.saved.lastShow?["0"]?["head"])
    }

    func testOtherWornPiecesStayWhenAPackIsRevoked() async throws {
        let store = freshStore(); await store.loadProducts(); _ = await store.buy(pack: capital)
        let b = book(); b.grant(StoreCatalog.item(wearing: .beanieHoney)!.id); _ = b.wear(.beanieHoney, on: 2); _ = b.wear(.snapbackDc, on: 0)
        let t = try XCTUnwrap(session.allTransactions().first)
        try session.refundTransaction(identifier: UInt(t.identifier))
        for _ in 0..<40 { await store.refreshEntitlements(); if !store.owns(pack: capital) { break }; try await Task.sleep(nanoseconds: 100_000_000) }
        XCTAssertEqual(b.worn(2, .head), .beanieHoney); XCTAssertNil(b.worn(0, .head))
    }

    func testCacheNeverUndressesBeforeStoreKitAnswers() {
        PackAccess.reset()
        let b = book(); b.saved.worn = ["0": ["head": "snapbackDc"]]
        XCTAssertFalse(b.reconcilePackWear(), "before the first StoreKit refresh nothing is taken off")
        XCTAssertEqual(b.worn(0, .head), .snapbackDc)
        PackAccess.set([capital.productID], fromStoreKit: false)
        XCTAssertFalse(b.reconcilePackWear()); XCTAssertEqual(b.worn(0, .head), .snapbackDc)
        PackAccess.set([], fromStoreKit: true)
        XCTAssertNil(b.worn(0, .head), "an answered, empty entitlement takes it off at once")
    }

    func testRestoreGrantsAgainAfterAWipedSave() async {
        let store = freshStore(); await store.loadProducts(); _ = await store.buy(pack: capital)
        let second = freshStore()          // a fresh install: no cache
        XCTAssertFalse(second.owns(pack: capital))
        let ok = await second.restore()
        XCTAssertTrue(ok); XCTAssertTrue(second.owns(pack: capital)); XCTAssertTrue(PackAccess.grants(.mdCap))
    }

    // MARK: Ask to Buy, cancel

    func testAskToBuyIsPendingThenApproved() async throws {
        session.askToBuyEnabled = true
        let store = freshStore(); await store.loadProducts(); store.start()
        defer { store.stop() }
        let out = await store.buy(pack: capital)
        XCTAssertEqual(out, .pending); XCTAssertTrue(store.isPending(pack: capital)); XCTAssertFalse(store.owns(pack: capital))
        XCTAssertFalse(PackAccess.grants(.snapbackDc), "nothing is granted while a grown-up has not approved")
        let t = try XCTUnwrap(session.allTransactions().first)
        try session.approveAskToBuyTransaction(identifier: t.identifier)
        for _ in 0..<50 where !store.owns(pack: capital) { try await Task.sleep(nanoseconds: 100_000_000) }
        XCTAssertTrue(store.owns(pack: capital)); XCTAssertFalse(store.isPending(pack: capital)); XCTAssertTrue(PackAccess.grants(.snapbackDc))
    }

    func testCancelChangesNothing() async {
        let store = freshStore(); await store.loadProducts()
        store.purchaser = { _ in .userCancelled }
        let out = await store.buy(pack: capital)
        XCTAssertEqual(out, .cancelled); XCTAssertTrue(store.ownedPackIDs.isEmpty); XCTAssertTrue(store.pendingIDs.isEmpty)
    }
}
