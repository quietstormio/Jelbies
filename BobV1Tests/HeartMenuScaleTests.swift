//
//  HeartMenuScaleTests.swift
//  The heart menu's one size token (HUDLayout.menuScale) and the coin Shop's Tricks tab listing every trick for sale.
//

import XCTest
@testable import BobV1

@MainActor
final class HeartMenuScaleTests: XCTestCase {
    func testTallPhoneUprightGetsTheBiggerMenu() {
        // (on a simulator that is an iPhone; the iPad branch follows padScale)
        guard !HUDLayout.isPad else { return }
        XCTAssertEqual(HUDLayout.menuScale(padScale: 1, tight: false, shortPhone: false), HUDLayout.phoneMenuScale)
        XCTAssertEqual(HUDLayout.phoneMenuScale, 1.15, accuracy: 0.001)
    }
    func testShortPhoneAndSidewaysPhoneKeepTheOldSize() {
        guard !HUDLayout.isPad else { return }
        XCTAssertEqual(HUDLayout.menuScale(padScale: 1, tight: false, shortPhone: true), 1)
        XCTAssertEqual(HUDLayout.menuScale(padScale: 1, tight: true, shortPhone: false), 1)
    }
    /// The owner's "moonwalk isn't in my store list": every coin trick (Moonwalk, Headstand, Bow, Dizzy spin included) is on the Shop's Tricks tab.
    func testShopTricksTabListsEverySaleTrick() {
        let ids = Set(ShopTab.tricks.items.compactMap(\.trick))
        for t in [VoiceTrick.moonwalk, .headstand, .bow, .dizzySpin] { XCTAssertTrue(ids.contains(t), "\(t) missing from the Shop's Tricks tab") }
        XCTAssertTrue(TrickCatalog.forSale.allSatisfy { ids.contains($0.trick) })
    }
}
