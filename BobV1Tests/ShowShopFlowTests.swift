//
//  ShowShopFlowTests.swift
//  show-flow-r1: the Shop's Wear tab knows today's Jelly Show theme (banner + badges), Dress up's empty state has a way to the Shop, the buy sheet's "Wear it" swaps a taken slot,
//  the Show card explains the loop, and the everyday outfit survives a Show (the show outfit is show-only by the show-wardrobe-r1 rule).
//

import XCTest
@testable import BobV1

@MainActor
final class ShowShopFlowTests: XCTestCase {
    nonisolated(unsafe) static var suites: [String] = []
    override func tearDown() { for s in Self.suites { UserDefaults(suiteName: s)?.removePersistentDomain(forName: s) }; Self.suites = []; ShopTab.pending = nil; StudioScreen.reopenDressUp = false }
    private func book() -> StoreBook {
        let n = "ShowShopFlow.\(UUID().uuidString)"; Self.suites.append(n)
        return StoreBook(wallet: DropsWallet(persists: false), persists: true, defaults: UserDefaults(suiteName: n)!, key: "ShowShopFlowTests.book")
    }

    func testBannerNamesTheThemeAndItsTwoTags() {
        XCTAssertEqual(ShopShowTheme.banner(.bunnyPicnic), "Today\u{2019}s Jelly Show: Bunny Picnic \u{2014} Cute + Sweet")
        XCTAssertEqual(ShopShowTheme.today, ShowSchedule.theme(dayKey: GameCare.showDay), "the same source as the lobby")
    }

    func testBadgeFollowsTheShowsOwnMatchRule() {
        for theme in ShowTheme.allCases {
            for item in StoreCatalog.items where item.isWearable {
                let b = ShopShowTheme.badge(item, theme: theme), m = theme.match(item.wear?.tags ?? [])
                XCTAssertEqual(b != nil, m >= 0.5, "\(item.id) in \(theme.title)")
                if let b { XCTAssertEqual(b.full, m == 1); XCTAssertEqual(b.tag, b.full ? theme.main : theme.friend) }
            }
        }
        XCTAssertNil(ShopShowTheme.badge(StoreCatalog.items.first { !$0.isWearable }!, theme: .bunnyPicnic))
        XCTAssertTrue(StoreCatalog.items.contains { ShopShowTheme.badge($0, theme: .bunnyPicnic)?.full == true }, "some Wear item is a full match")
    }

    func testWearItSwapsATakenSlotAndKeepsEverythingOwned() {
        let b = book()
        b.saved.wearables = [WearLook.partyHat, .flowerCrown].map(\.rawValue); b.save()
        XCTAssertTrue(b.wear(.partyHat, on: 0))
        XCTAssertTrue(b.wear(.flowerCrown, on: 0), "the slot is taken: it swaps")
        XCTAssertEqual(b.outfit(0)[.head], .flowerCrown)
        XCTAssertEqual(b.saved.wearables.sorted(), [WearLook.partyHat, .flowerCrown].map(\.rawValue).sorted())
    }

    func testWearItNeedsTheLookOwned() {
        let b = book()
        XCTAssertFalse(b.wear(.partyHat, on: 0), "nothing owned, nothing worn")
        XCTAssertTrue(b.outfit(0).isEmpty)
    }

    func testTheShopOpensOnWearFromDressUp() {
        ShopTab.pending = .wear
        XCTAssertTrue(ShopTab.shown.contains(.wear))
        XCTAssertEqual(ShopTab.pending, .wear)
    }

    func testEverydayOutfitSurvivesTheLobbyAndTheShop() {
        let b = book()
        b.saved.wearables = [WearLook.flowerCrown, .partyHat].map(\.rawValue); b.save()
        XCTAssertTrue(b.wear(.flowerCrown, on: 0))
        b.rememberEveryday(0)                               // the lobby opens (and again on coming back from the Shop: the first memory is kept)
        b.takeOff(.head, from: 0); XCTAssertTrue(b.wear(.partyHat, on: 0))
        b.rememberEveryday(0)
        b.restoreEveryday()
        XCTAssertEqual(b.outfit(0)[.head], .flowerCrown, "the outfit worn at home is never wiped by a Show")
    }

    func testShowCardExplainsTheLoop() {
        let body = TipBook.card("show")?.body ?? ""
        XCTAssertTrue(body.contains("theme") && body.contains("Shop") && body.contains("dance") && body.contains("trick"), body)
    }
}
