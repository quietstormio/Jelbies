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
        var tip = false
        c.tipShowing = { tip }
        defer { c.tipShowing = { TipBook.shared.current != nil } }
        c.gamePage = "shop"          // the premium store is an overlay on the Shop
        let out = await store.buy(species: JellyRoster.teddyID)
        XCTAssertEqual(out, .success)
        let camp = JellyCamp.savedLists(d).camp
        XCTAssertEqual(camp.count, 1)
        let line = SpringStates.roomNote(name: JellyRoster.nameOf(camp[0]))
        XCTAssertEqual(line, "Teddy is at Jelmiko Camp")
        XCTAssertNil(c.current, "not drawn under the store"); XCTAssertEqual(c.queue.map(\.text), [line]); XCTAssertTrue(said.isEmpty, "VoiceOver hears it when it appears, not before")
        c.tick(now: Date().addingTimeInterval(60)); XCTAssertEqual(c.queue.map(\.text), [line], "held, not stale, under the page")
        tip = true          // a tip card holds the bar when the room is back
        c.gamePage = nil
        XCTAssertNil(c.current)
        c.tick(now: Date().addingTimeInterval(120)); XCTAssertEqual(c.queue.map(\.text), [line], "a tip card for longer than the usual wait does not eat it")
        tip = false
        c.tick(now: Date().addingTimeInterval(121))
        XCTAssertEqual(c.current?.text, line); XCTAssertEqual(said, [line], "announced once")
        store.deliverOwned(userInitiated: true)          // a second pass places nothing and says nothing
        XCTAssertEqual(said, [line]); XCTAssertTrue(c.queue.isEmpty)
    }
}
