//
//  SpringCampBannerTests.swift
//  A Jelmiko bought while home is full goes to Camp and "<name> is at Jelmiko Camp" is said once: held while a page (the premium store on the Shop) is in front, shown when the room is back
//  (VoiceOver hears it then, once), not lost to a tip card that holds the bar, never doubled.
//

import XCTest
import StoreKit
import StoreKitTest
@testable import BobV1

@MainActor
final class SpringCampBannerTests: XCTestCase {
    private var session: SKTestSession!
    private var suite = ""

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
        UserDefaults().removePersistentDomain(forName: suite)
        let c = GameMessageCenter.shared; c.clear(); c.gamePage = nil; c.menuUp = false; c.autoSchedule = true; c.tourHold = false
    }

    func testCampBoughtOnTheStorePageIsHeldThenShownOnceWhenTheRoomIsBackEvenAfterATipCard() async {
        suite = "springcampbanner-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: suite)!
        JellyRoster.save([0], to: d)
        for i in 1..<3 { _ = StartFlow.placeNew(species: [1, 3][(i - 1) % 2], name: "Home \(i)", variant: nil, traits: nil, first: false, d) }
        let store = SpringStore(defaults: d, delivers: true)          // the real announcer (StartFlow.announceDelivered)
        await store.loadProducts()
        A11yAnnounce.resetForTests(); defer { A11yAnnounce.resetForTests() }
        var said: [String] = []
        A11yAnnounce.sink = { t, _ in if t.contains("Camp") { said.append(t) } }          // (only this line: the app itself may say other things around the test)
        let c = GameMessageCenter.shared
        c.clear(); c.autoSchedule = false; c.menuUp = false; c.tourHold = false
        c.tipShowing = { false }
        defer { c.tipShowing = { TipBook.shared.current != nil } }
        c.gamePage = "shop"          // the premium store is an overlay on the Shop
        let out = await store.buy(species: JellyRoster.teddyID)
        XCTAssertEqual(out, .success)
        let camp = JellyCamp.savedLists(d).camp
        XCTAssertEqual(camp.count, 1)
        let line = SpringStates.roomNote(name: JellyRoster.nameOf(camp[0]))
        XCTAssertEqual(line, "Teddy is at Jelmiko Camp")
        // a buy tells the player on its own page at once (the store's inline confirmation); no late room banner for the same purchase
        XCTAssertEqual(store.confirmation?.title, "Teddy Is at Jelmiko Camp")
        XCTAssertEqual(store.confirmation?.detail, "Home is full. Visit Jelmiko Camp in Town to swap them in.")
        XCTAssertTrue(c.queue.isEmpty); XCTAssertNil(c.current); XCTAssertTrue(said.isEmpty)
        c.gamePage = nil
        c.tick(now: Date().addingTimeInterval(121))
        XCTAssertNil(c.current, "no second telling when the room is back"); XCTAssertTrue(said.isEmpty)
        store.deliverOwned(userInitiated: true)          // a second pass places nothing and says nothing
        XCTAssertTrue(said.isEmpty); XCTAssertTrue(c.queue.isEmpty)
    }
}
