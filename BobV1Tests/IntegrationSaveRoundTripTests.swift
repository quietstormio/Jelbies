//
//  IntegrationSaveRoundTripTests.swift
//  pickers-int-r1: every persisted StoreBook field from wardrobe-redesign-r1 and pickers-tricks-spring-r1 survives encode/decode; an old save without them loads cleanly.
//

import XCTest
@testable import BobV1

@MainActor
final class IntegrationSaveRoundTripTests: XCTestCase {
    func testEveryNewFieldSurvivesARoundTrip() throws {
        var s = StoreBook.Saved()
        s.looks = [SavedLook(id: 1, name: "Party", pieces: ["head": "crownGold"])]
        s.boughtAt = ["crownGold": 1_700_000_000]
        s.wornLookAt = ["capeHero": 1_700_000_100]
        s.showWho = "0"
        s.lastShow = ["0": ["head": "crownGold"]]
        let data = try JSONEncoder().encode(s)
        let back = try JSONDecoder().decode(StoreBook.Saved.self, from: data)
        XCTAssertEqual(back.looks?.count, 1)
        XCTAssertEqual(back.looks?.first?.name, "Party")
        XCTAssertEqual(back.looks?.first?.pieces, ["head": "crownGold"])
        XCTAssertEqual(back.boughtAt, ["crownGold": 1_700_000_000])
        XCTAssertEqual(back.wornLookAt, ["capeHero": 1_700_000_100])
        XCTAssertEqual(back.showWho, "0")
        XCTAssertEqual(back.lastShow, ["0": ["head": "crownGold"]])
    }

    func testAnOldSaveWithoutAnyNewFieldLoadsCleanly() throws {
        let json = #"{"counts":{},"starterGiven":true,"nextDecorUID":4}"#
        let s = try JSONDecoder().decode(StoreBook.Saved.self, from: Data(json.utf8))
        XCTAssertNil(s.looks); XCTAssertNil(s.boughtAt); XCTAssertNil(s.wornLookAt)
        XCTAssertNil(s.showWho); XCTAssertNil(s.lastShow);
        XCTAssertTrue(s.starterGiven)
        // a save written while the old star feature existed still loads (the stale key is ignored)
        let stale = #"{"counts":{},"starterGiven":true,"favouriteTricks":["spin"]}"#
        XCTAssertTrue(try JSONDecoder().decode(StoreBook.Saved.self, from: Data(stale.utf8)).starterGiven)
        let d = UserDefaults(suiteName: "IntegrationSaveRoundTripTests")!; d.removePersistentDomain(forName: "IntegrationSaveRoundTripTests")
        d.set(Data(json.utf8), forKey: "k")
        let w = DropsWallet(persists: false)
        let b = StoreBook(wallet: w, persists: true, defaults: d, key: "k")
        XCTAssertTrue(b.saved.starterGiven)
        XCTAssertTrue(b.looks.isEmpty)
    }
}
