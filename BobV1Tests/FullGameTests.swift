//
//  FullGameTests.swift
//  The free game keeps ONE Jelmiko until the one-time "Full Game" ($3.99, `io.mgsllc.BobV1.fullgame`) is bought: the cap, the unlock, the Spring's lock and Restore (StoreKit test environment).
//

import XCTest
import StoreKitTest
@testable import BobV1

@MainActor
final class FullGameTests: XCTestCase {
    private var session: SKTestSession!
    private var suites: [String] = []
    private static var configURL: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("BobV1/Store/JellySpring.storekit")
    }
    private var savedMap: [Int: Int] = [:], savedNames: [Int: String] = [:], savedCurrent: [Int] = []

    override func setUp() async throws {
        FullGame.reset()
        savedMap = JellyRoster.speciesMap; savedNames = JellyRoster.extraNames; savedCurrent = JellyRoster.current
        session = try SKTestSession(contentsOf: Self.configURL)
        session.resetToDefaultState(); session.clearTransactions(); session.disableDialogs = true; session.askToBuyEnabled = false
        await StoreKitTestWarmup.waitForProducts(SpringProducts.allIDs + [FullGame.productID])
    }
    override func tearDown() async throws {
        session.clearTransactions(); session = nil
        FullGame.reset()
        JellyRoster.speciesMap = savedMap; JellyRoster.extraNames = savedNames; JellyRoster.current = savedCurrent
        for s in suites { UserDefaults().removePersistentDomain(forName: s) }
    }
    private func suite() -> UserDefaults { let n = "fullgame-\(UUID().uuidString)"; suites.append(n); return UserDefaults(suiteName: n)! }
    private func freshStore() -> SpringStore { SpringStore(defaults: suite()) }

    func testFreeGameKeepsOneJelmiko() {
        let d = suite()
        JellyRoster.save([0], to: d)
        XCTAssertFalse(FullGame.unlocked)
        XCTAssertNil(StartFlow.placeNew(species: 1, name: "Pip", variant: nil, traits: nil, first: false, d), "a free player cannot adopt a second Jelmiko")
        XCTAssertEqual(JellyRoster.savedIDs(d), [0], "nothing was written")
        XCTAssertNotNil(StartFlow.placeNew(species: 0, name: "Bob", variant: nil, traits: nil, first: true, d), "the free first gift is never gated")
    }

    func testFreeCapCountsCampToo() {
        let d = suite()
        JellyRoster.save([0], to: d)
        XCTAssertFalse(FullGame.canAdd(owned: 1)); XCTAssertTrue(FullGame.canAdd(owned: 0))
        FullGame.devGrant = true
        XCTAssertTrue(FullGame.canAdd(owned: 3))
    }

    func testOldSaveWithThreeKeepsThemButCannotAdd() {
        let d = suite()
        JellyRoster.save([0, 1, 3], to: d)
        XCTAssertEqual(JellyRoster.savedIDs(d), [0, 1, 3], "no Jelmiko is removed")
        XCTAssertNil(StartFlow.placeNew(species: 2, name: "Moss", variant: nil, traits: nil, first: false, d))
        XCTAssertEqual(JellyRoster.maxCount, 3)
    }

    func testUnlockLiftsTheCap() async throws {
        let store = freshStore(); await store.loadProducts()
        XCTAssertFalse(store.hasFullGame)
        XCTAssertEqual(store.fullGamePrice, "$3.99")
        let out = await store.buyFullGame()
        XCTAssertEqual(out, .success)
        XCTAssertTrue(store.hasFullGame); XCTAssertTrue(FullGame.unlocked)
        let d = suite(); JellyRoster.save([0], to: d)
        XCTAssertNotNil(StartFlow.placeNew(species: 1, name: "Pip", variant: nil, traits: nil, first: false, d))
        let again = await store.buyFullGame()
        XCTAssertEqual(again, .alreadyOwned, "never charged twice")
        XCTAssertEqual(session.allTransactions().filter { $0.productIdentifier == FullGame.productID }.count, 1)
    }

    func testFullGameIsItsOwnProduct() async throws {
        let store = freshStore(); await store.loadProducts()
        XCTAssertNotNil(store.fullGameProduct)
        XCTAssertNil(store.products[FullGame.productID]); XCTAssertNil(store.packProducts[FullGame.productID])
        XCTAssertFalse(SpringProducts.allIDs.contains(FullGame.productID))
        XCTAssertTrue(store.owned.isEmpty, "it unlocks no look by itself")
    }

    func testSpringBuyIsHiddenWhenLockedAndShownWhenOwned() async throws {
        let store = freshStore(); await store.loadProducts()
        XCTAssertFalse(store.hasFullGame, "locked: the Spring and the $ Jelmiko bars show the one Unlock button")
        _ = await store.buyFullGame()
        XCTAssertTrue(store.hasFullGame, "owned: the regular Spring")
        XCTAssertEqual(store.owned, [], "the Full Game does not hand out a single look")
    }

    func testRestoreGrantsIt() async throws {
        let first = freshStore(); await first.loadProducts()
        _ = await first.buyFullGame()
        FullGame.reset()
        let wiped = freshStore()          // a new empty save: no cache
        XCTAssertFalse(wiped.hasFullGame)
        let ok = await wiped.restore()
        XCTAssertTrue(ok); XCTAssertTrue(wiped.hasFullGame); XCTAssertTrue(FullGame.unlocked)
    }

    func testDevGrantSurvivesAStoreKitRefresh() async {
        FullGame.devGrant = true
        let store = freshStore(); await store.refreshEntitlements()
        XCTAssertTrue(store.hasFullGame, "a refresh that finds nothing never clears the dev grant")
    }

    func testBerryIsAFreePickAndRareTagged() {
        XCTAssertEqual(AdoptionCenter.pageList(.first), [0, 1, 3, 2, JellyRoster.berryID])
        XCTAssertEqual(AdoptionCenter.pageList(.more), SpeciesInfo.pages(includingSpecial: true))
        XCTAssertEqual(SpeciesInfo.springTab(of: JellyRoster.berryID), .classics)
    }

    func testWelcomeGiftExcludesStargazerAndRareSetIsBerryAndStargazer() {
        let gift = AdoptionCenter.pageList(.first)
        XCTAssertFalse(gift.contains(JellyRoster.midnightID)); XCTAssertTrue(gift.contains(JellyRoster.berryID))
        XCTAssertEqual(JellyRoster.rareSpecies, [8, 18])
        XCTAssertEqual(SpeciesInfo.springTab(of: 18), .classics)
        XCTAssertTrue(SpeciesInfo.pages(includingSpecial: true).contains(18))
    }

    // MARK: the locked button never dead-ends (FullGameCTA)

    func testLockedWithNoProductOpensThePremiumStore() {
        XCTAssertEqual(FullGameCTA.action(hasPrice: false, pending: false, busy: false), .openStore)
        XCTAssertEqual(FullGameCTA.action(hasPrice: false, pending: false, busy: true), .openStore)
        XCTAssertEqual(FullGameCTA.label(price: nil, pending: false), "Unlock Full Game")
    }

    func testLockedWithProductBuys() {
        XCTAssertEqual(FullGameCTA.action(hasPrice: true, pending: false, busy: false), .buy)
        XCTAssertEqual(FullGameCTA.action(hasPrice: true, pending: false, busy: true), .wait)
        XCTAssertEqual(FullGameCTA.label(price: "$3.99", pending: false), "Unlock Full Game \u{00B7} $3.99")
    }

    func testPendingWaitsWhateverThePrice() {
        XCTAssertEqual(FullGameCTA.action(hasPrice: false, pending: true, busy: false), .wait)
        XCTAssertEqual(FullGameCTA.action(hasPrice: true, pending: true, busy: false), .wait)
        XCTAssertEqual(FullGameCTA.label(price: "$3.99", pending: true), "Waiting for approval")
    }
}
