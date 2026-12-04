//
//  ShopPremiumEntryTests.swift
//  The premium store opened from the coin Shop runs on the LIVE save book: a pack piece put on from the pack page is seen at once and survives a save + reload; trying on pieces of
//  a pack that is not owned never reaches the save; pack pieces never enter `saved.wearables` and cannot be sold back. Setting the process-wide roster (what the 3D preview does)
//  persists nothing, so a killed app comes back with the real roster.
//

import XCTest
@testable import BobV1

@MainActor
final class ShopPremiumEntryTests: XCTestCase {
    private var suites: [String] = []
    private let key = "shoppremium.book"
    private var capital: Pack { Packs.featured }

    override func setUp() async throws { PackAccess.reset() }
    override func tearDown() async throws {
        PackAccess.reset()
        for s in suites { UserDefaults().removePersistentDomain(forName: s) }
    }
    private func defaults() -> UserDefaults {
        let name = "shoppremium-\(UUID().uuidString)"; suites.append(name)
        return UserDefaults(suiteName: name)!
    }
    private func liveBook(_ d: UserDefaults) -> StoreBook {
        var s = StoreBook.Saved(); s.starterGiven = true; s.unlistedRefunded = true; s.gardenRefunded = true; s.headbandsRefunded = true
        d.set(try! JSONEncoder().encode(s), forKey: key)
        return StoreBook(wallet: DropsWallet(), persists: true, defaults: d, key: key)
    }
    private func entitle() { PackAccess.set([capital.productID], fromStoreKit: false) }

    func testWearingAnOwnedPackPieceIsSeenAtOnceAndSurvivesSaveAndReload() {
        entitle()
        let d = defaults(), live = liveBook(d)
        live.characterOf = { [5, 7, 9][$0] }          // the room's slots are not the characters: the store knows the CHARACTER
        let rev = live.revision
        XCTAssertTrue(live.wearPack(.snapbackDc, character: 7))
        XCTAssertEqual(live.wornPack(7, .head), .snapbackDc)
        XCTAssertEqual(live.worn(1, .head), .snapbackDc, "the room reads slot 1 (character 7) through the same book, at once")
        XCTAssertNil(live.worn(0, .head)); XCTAssertNil(live.worn(2, .head))
        XCTAssertGreaterThan(live.revision, rev, "views that read the book are woken")
        XCTAssertEqual(live.characterOf(2), 9, "the slot mapping is put back")
        live.save()          // the live book saves again (anything does this): the piece is still there
        let again = StoreBook(wallet: DropsWallet(), persists: true, defaults: d, key: key)
        XCTAssertEqual(again.wornPack(7, .head), .snapbackDc, "survives a save + reload")
        live.takeOffPack(.head, character: 7)
        XCTAssertNil(live.worn(1, .head)); XCTAssertNil(live.wornPack(7, .head))
        XCTAssertNil(StoreBook(wallet: DropsWallet(), persists: true, defaults: d, key: key).wornPack(7, .head), "Take off is saved too")
    }

    func testTheOldSecondBookWasLostOnTheLiveBooksNextSave() {
        // The mechanism the store used to have: a second persisting book on the same key. Its Wear is written, then the live book's own next save writes its stale copy over it.
        entitle()
        let d = defaults(), live = liveBook(d)
        let second = StoreBook(wallet: DropsWallet(), persists: true, defaults: d, key: key)
        XCTAssertTrue(second.wear(.snapbackDc, on: 0))
        XCTAssertNil(live.worn(0, .head), "the room's book never saw it")
        live.save()
        XCTAssertNil(StoreBook(wallet: DropsWallet(), persists: true, defaults: d, key: key).worn(0, .head), "and it is gone after the live book saves")
    }

    func testTryingOnAPackThatIsNotOwnedNeverChangesTheRealSave() {
        let d = defaults(), live = liveBook(d)
        let before = d.data(forKey: key)
        XCTAssertFalse(live.wearPack(.snapbackDc, character: 0), "not owned: nothing goes on")
        XCTAssertFalse(live.wearPack(.mdCap, character: 3))
        XCTAssertNil(live.wornPack(0, .head)); XCTAssertNil(live.worn(0, .head)); XCTAssertFalse(live.ownsLook(.snapbackDc))
        XCTAssertTrue(live.saved.wearables.isEmpty); XCTAssertTrue(live.saved.worn.values.allSatisfy(\.isEmpty))
        XCTAssertEqual(d.data(forKey: key), before, "the saved bytes are untouched")

        // The store's try-on: the stage's own preview book (never persisting) is dressed; the live book and the defaults are not.
        let standardBefore = UserDefaults.standard.data(forKey: StoreBook.key)
        let m = GameScreen.makeGameModel(jellyCount: 1, preview: true)
        PremiumDress.apply(m, base: [:], looks: [.snapbackDc, .watchSport])
        XCTAssertEqual(m.care.store.worn(0, .head), .snapbackDc, "the preview wears the try-on")
        XCTAssertEqual(UserDefaults.standard.data(forKey: StoreBook.key), standardBefore, "the preview book saves nothing")
        XCTAssertNil(live.worn(0, .head)); XCTAssertEqual(d.data(forKey: key), before)
        // Nothing remains after the store closes: a fresh book from the same save has no piece, no copy.
        let after = StoreBook(wallet: DropsWallet(), persists: true, defaults: d, key: key)
        XCTAssertNil(after.worn(0, .head)); XCTAssertTrue(after.saved.wearables.isEmpty); XCTAssertFalse(after.ownsLook(.snapbackDc))
    }

    func testPackPiecesNeverEnterWearablesAndCannotBeSold() {
        entitle()
        let d = defaults(), live = liveBook(d), coins = live.wallet.count
        for l in capital.clothing { XCTAssertTrue(live.wearPack(l, character: 0), "\(l)") }
        XCTAssertTrue(live.saved.wearables.isEmpty, "entitlement-owned: never a copy")
        for l in capital.clothing {
            let item = StoreItem(id: l.row.storeID, name: l.title, kind: .wear, price: 60, perk: nil, description: "", symbol: "", wear: l)
            XCTAssertEqual(live.sellState(item), .no, "\(l)"); XCTAssertNil(live.sell(l.row.storeID))
        }
        XCTAssertEqual(live.wallet.count, coins); XCTAssertTrue(live.saved.wearables.isEmpty)
        XCTAssertFalse(live.wearPack(.bootsFuzzy, character: 0), "only pack pieces go through the pack path")
    }

    func testSettingTheProcessRosterPersistsNothing() {
        let saved = JellyRoster.savedIDs(), launch = JellyRoster.launchIDs(), current = JellyRoster.current
        defer { JellyRoster.current = current }
        JellyRoster.current = [saved.last ?? 0]          // what the store's 3D preview does
        XCTAssertEqual(JellyRoster.savedIDs(), saved, "the saved roster is not the in-memory one")
        XCTAssertEqual(JellyRoster.launchIDs(), launch, "a new launch rebuilds from the save, not from the preview's roster")
    }
}
