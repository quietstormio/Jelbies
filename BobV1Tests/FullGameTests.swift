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

    func testLockedWithNoProductRetries() {
        XCTAssertEqual(FullGameCTA.action(hasPrice: false, pending: false, busy: false), .retry)
        XCTAssertEqual(FullGameCTA.action(hasPrice: false, pending: false, busy: true), .retry)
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
        XCTAssertEqual(FullGameCTA.label(price: "$3.99", pending: true), "Waiting for Approval")
    }

    // MARK: the Full Game page (its own screen, not a card in the premium store)

    private func source(_ f: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("BobV1")
        return try String(contentsOf: root.appendingPathComponent(f), encoding: .utf8)
    }

    func testEveryEntryPointOpensTheFullGamePage() throws {
        for e in FullGamePageKit.Entry.allCases {
            for a in [FullGameCTA.retry, .buy] { XCTAssertTrue(FullGamePageKit.opensPage(entry: e, action: a), "\(e) with \(a): opens the page") }
            XCTAssertFalse(FullGamePageKit.opensPage(entry: e, action: .wait), "\(e): a pending approval holds the button")
        }
        let spring = try source("Start/AdoptionCenter.swift"), town = try source("Store/TownUI.swift"), skins = try source("Start/SkinPackPage.swift"), store = try source("Start/PremiumStoreView.swift")
        XCTAssertTrue(spring.contains("FullGameHost(") && spring.contains("onClosed: handBackCamera"), "the Spring opens the page and hands its camera back")
        XCTAssertTrue(town.contains("FullGameHost("))
        XCTAssertFalse(skins.contains("unlockButton") || skins.contains("Unlock Full Game"), "the pack page has no Full Game bar: free players never reach it")
        XCTAssertTrue(try self.source("Start/PremiumEntry.swift").contains("guard FullGame.unlocked else { fullGameRequest = true; return }"), "a free player who reaches the store gets the Full Game page")
        XCTAssertFalse(spring.contains("PremiumStoreHost"), "the Spring no longer opens the premium store"); XCTAssertFalse(town.contains("PremiumStoreHost"), "nor the Town")
        XCTAssertFalse(store.contains("premium-fullgame") || store.contains("fullGameCard") || store.contains("buyFullGame"), "the premium store front is packs only")
    }

    func testOwnedShowsUnlockedWithNoButton() {
        XCTAssertEqual(FullGamePageKit.state(owned: true, price: "$3.99", pending: false, busy: false), .unlocked)
        XCTAssertEqual(FullGamePageKit.state(owned: true, price: nil, pending: false, busy: false), .unlocked)
    }

    func testNoPriceButtonRetriesAndPriceButtonBuys() {
        XCTAssertEqual(FullGamePageKit.state(owned: false, price: nil, pending: false, busy: false), .offer(label: "Unlock Full Game", action: .retry), "no price: the button asks again")
        XCTAssertEqual(FullGamePageKit.state(owned: false, price: "$3.99", pending: false, busy: false), .offer(label: "Unlock Full Game \u{00B7} $3.99", action: .buy))
        XCTAssertEqual(FullGamePageKit.state(owned: false, price: "$3.99", pending: true, busy: false), .offer(label: "Waiting for Approval", action: .wait))
    }

    func testPageListsOnlyWhatTheCodeGates() throws {
        XCTAssertEqual(FullGamePageKit.perks.map(\.text), ["Adopt Up to Three Jelmiko", "Every Colour at the Jelly Spring", "Rare Colour Alerts at Home", "Unlocks the Premium Kit Store"])
        XCTAssertEqual(JellyRoster.maxCount, 3); XCTAssertEqual(FullGame.freeCap, 1)
        XCTAssertTrue(try source("Start/AdoptionCenter.swift").contains("mode == .more && !store.hasFullGame"))
        XCTAssertTrue(try source("GameCare+RareNotice.swift").contains("guard fullGame,"))
        XCTAssertTrue(try source("Store/SpringStore.swift").contains("guard FullGame.unlocked else { return .unavailable }"), "the premium pack store needs the Full Game")
        XCTAssertEqual(FullGamePageKit.heroSpecies.map { SpeciesInfo.springTab(of: $0) }, [.gems, .critters, .shinies])
        XCTAssertEqual(Set(FullGamePageKit.heroIDs()).count, 3)
    }

    // MARK: premium packs are for Full Game owners only

    func testFreePlayerHasNoPremiumEntryAndOwnerHasThemAll() throws {
        let shop = try source("Store/ShopUI.swift")
        XCTAssertTrue(shop.contains("if bannerShown, spring.hasFullGame"), "the Shop's big banner: owners only")
        XCTAssertTrue(shop.contains("if spring.hasFullGame { PremiumSmallEntry"), "the Shop's small entry: owners only")
        for f in ["Start/AdoptionCenter.swift", "Store/TownUI.swift"] { XCTAssertFalse(try source(f).contains("PremiumStoreHost"), "\(f): no premium entry (the Full Game page only)") }
        XCTAssertFalse(try source("Start/AdoptionCenter.swift").contains("PremiumBanner") || source("Store/TownUI.swift").contains("PremiumBanner"))
    }

    func testPackAndPremiumJelmikoPurchasesAreRefusedWithoutTheFullGame() async throws {
        FullGame.reset()
        let store = freshStore(); await store.loadProducts()
        let pack = try XCTUnwrap(Packs.all.first)
        let a = await store.buy(pack: pack); let b = await store.buy(species: SpringProducts.bundleSpecies.first ?? 4); let c = await store.buy(species: SpringProducts.bundleSpecies.last ?? 5)
        XCTAssertEqual([a, b, c], [.unavailable, .unavailable, .unavailable])
        XCTAssertEqual(session.allTransactions().count, 0, "nothing was charged")
        FullGame.devGrant = true
        let d = await store.buy(pack: pack)
        XCTAssertEqual(d, .success, "an owner buys a pack as before")
    }

    // MARK: the Town's "Where to?" filter always opens on All

    func testTownFilterIsNeverSavedAndResetsOnEveryEntry() throws {
        let town = try source("Store/TownUI.swift")
        XCTAssertFalse(town.contains("@AppStorage(\"townCategory\")"), "the filter is not persisted")
        XCTAssertTrue(town.contains("@State private var categoryRaw = TownCategory.all.rawValue"))
        XCTAssertEqual(town.components(separatedBy: "categoryRaw = TownCategory.all.rawValue").count - 1, 4, "initial value + appear + disappear + background")
    }
}
