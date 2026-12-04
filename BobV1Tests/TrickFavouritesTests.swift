//
//  TrickFavouritesTests.swift
//  The Trick book's favourites: the 6 cap, unstar, persistence, an old save without the field, junk in a stored list, and the section split.
//

import XCTest
@testable import BobV1

@MainActor
final class TrickFavouritesTests: XCTestCase {
    private func book(_ suite: String) -> (StoreBook, UserDefaults) {
        let d = UserDefaults(suiteName: suite)!; d.removePersistentDomain(forName: suite)
        return (StoreBook(wallet: DropsWallet(persists: false), persists: true, defaults: d, key: "fav.book"), d)
    }

    func testCapIsSixAndSeventhIsRefused() {
        let (b, d) = book("TrickFavouritesTests.cap"); defer { d.removePersistentDomain(forName: "TrickFavouritesTests.cap") }
        let all = VoiceTrick.allCases.filter { $0 != .hug }
        for t in all.prefix(6) { XCTAssertEqual(b.toggleFavourite(t), .added) }
        XCTAssertEqual(b.favouriteTricks.count, 6)
        XCTAssertEqual(b.toggleFavourite(all[6]), .full)
        XCTAssertEqual(b.favouriteTricks.count, 6)
        XCTAssertFalse(b.isFavourite(all[6]))
        XCTAssertFalse(TrickFavourites.fullMessage.isEmpty)
    }

    func testUnstarFreesASlot() {
        let (b, d) = book("TrickFavouritesTests.unstar"); defer { d.removePersistentDomain(forName: "TrickFavouritesTests.unstar") }
        let all = VoiceTrick.allCases.filter { $0 != .hug }
        for t in all.prefix(6) { b.toggleFavourite(t) }
        XCTAssertEqual(b.toggleFavourite(all[0]), .removed)
        XCTAssertEqual(b.toggleFavourite(all[6]), .added)
        XCTAssertEqual(b.favouriteTricks, all[1...6].map(\.rawValue))
    }

    func testPersistsAcrossReload() {
        let (b, d) = book("TrickFavouritesTests.persist"); defer { d.removePersistentDomain(forName: "TrickFavouritesTests.persist") }
        b.toggleFavourite(.spin); b.toggleFavourite(.flip)
        let again = StoreBook(wallet: DropsWallet(persists: false), persists: true, defaults: d, key: "fav.book")
        XCTAssertEqual(again.favouriteTricks, [VoiceTrick.spin.rawValue, VoiceTrick.flip.rawValue])
    }

    func testOldSaveWithoutTheFieldLoadsEmptyAndKeepsGoods() throws {
        let suite = "TrickFavouritesTests.old"; let d = UserDefaults(suiteName: suite)!; d.removePersistentDomain(forName: suite); defer { d.removePersistentDomain(forName: suite) }
        d.set(Data(#"{"counts":{"berry":3},"pages":[],"starterGiven":true,"ownedTricks":{"0":["flip"]}}"#.utf8), forKey: "fav.old")
        let b = StoreBook(wallet: DropsWallet(persists: false), persists: true, defaults: d, key: "fav.old")
        XCTAssertEqual(b.favouriteTricks, [])
        XCTAssertEqual(b.saved.counts["berry"], 3)
        XCTAssertTrue(b.knows(.flip, character: 0))
        XCTAssertNil(d.data(forKey: "fav.old.corrupt"))
    }

    func testJunkInAStoredListIsDropped() {
        let raw = ["spin", "notATrick", "spin", "flip", "hop", "sit", "jacks", "look", "run", "come"]
        let clean = TrickFavourites.sanitised(raw)
        XCTAssertEqual(clean.count, 6)
        XCTAssertEqual(clean.first, "spin"); XCTAssertEqual(clean.filter { $0 == "spin" }.count, 1)
        XCTAssertFalse(clean.contains("notATrick"))
        XCTAssertEqual(TrickFavourites.sanitised(nil), [])
    }

    func testSectionsPinThenSortRestByStars() {
        let known: [VoiceTrick] = [.sit, .flip, .spin, .moonwalk, .look, .hop]
        let s = TrickFavourites.sections(known: known, favourites: ["flip", "bow"])          // (bow is not known: skipped)
        XCTAssertEqual(s.favourites, [.flip])
        XCTAssertEqual(Set(s.rest), Set(known).subtracting([.flip]))
        let stars = s.rest.map { ShowTrickInfo.difficulty($0) }
        XCTAssertEqual(stars, stars.sorted())
        XCTAssertEqual(s.favourites.count + s.rest.count, known.count)
    }
}
