//
//  BackgroundCloseTests.swift
//  Owner 2026-12-14: a menu left open when he leaves must be closed when he returns. `HomePanelState.closeForBackground` + `GameCare.closePanelsForBackground`.
//

import XCTest
@testable import BobV1

@MainActor
final class BackgroundCloseTests: XCTestCase {
    private func allOpen() -> HomePanelState {
        HomePanelState(menuOpen: true, rosterOpen: true, bookOpen: true, soundOpen: true, bagOpen: true, settingsOpen: true, a11yOpen: true, extrasOpen: true, openPicker: .food, profileWho: 1, town: .shop)
    }

    func testBackgroundClosesEveryPanel() {
        var p = allOpen()
        p.closeForBackground(purchasing: false, competing: false)
        XCTAssertEqual(p, HomePanelState(), "every sheet, menu, picker and the Town screen are down")
    }

    func testPurchaseInProgressKeepsItsScreen() {
        var p = allOpen()
        p.closeForBackground(purchasing: true, competing: false)
        XCTAssertEqual(p.town, .shop, "the screen the purchase is on stays")
        XCTAssertFalse(p.bookOpen); XCTAssertFalse(p.menuOpen); XCTAssertNil(p.openPicker)
    }

    func testMatchLeftUnchanged() {
        var p = allOpen()
        p.closeForBackground(purchasing: false, competing: true)
        XCTAssertEqual(p, allOpen(), "a race / Show / volleyball match has its own pause logic")
    }

    func testCareSidePanelsClose() {
        let care = GameCare()
        care.trophyCardOpen = true; care.wallAlbumOpen = true
        care.closePanelsForBackground()
        XCTAssertFalse(care.trophyCardOpen); XCTAssertFalse(care.wallAlbumOpen); XCTAssertNil(care.trophyFocusID)
    }
}
