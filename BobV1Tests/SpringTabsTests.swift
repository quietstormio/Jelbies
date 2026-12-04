//
//  SpringTabsTests.swift
//  The Spring's New / Originals / Specials / Seasons tabs: every one of the 27 is in exactly one tab with the test flag on; the release state (flag off) hides what is empty.
//

import XCTest
@testable import BobV1

final class SpringTabsTests: XCTestCase {
    private var saved = false
    override func setUp() { saved = TestAllSpecies.enabled }
    override func tearDown() { TestAllSpecies.enabled = saved }

    func testFlagOnEveryOf27IsInExactlyOneTab() {
        TestAllSpecies.enabled = true
        let pages = SpeciesInfo.pages(includingSpecial: true)
        XCTAssertEqual(pages.count, JellyRoster.knownCount)
        let tabs = SpeciesInfo.springTabs(pages: pages)
        XCTAssertEqual(tabs.map(\.tab), SpringTab.allCases, "all four tabs have something with everything on offer")
        var seen: [Int: Int] = [:]
        for t in tabs { for i in t.pages { seen[pages[i], default: 0] += 1; XCTAssertEqual(SpeciesInfo.springTab(of: pages[i]), t.tab) } }
        for s in 0..<JellyRoster.knownCount { XCTAssertEqual(seen[s], 1, "species \(s) must sit in exactly one tab") }
        for t in tabs { XCTAssertLessThanOrEqual(t.pages.count, 16, "\(t.tab.title) is a short row, not the 27 grid") }
    }

    func testTabMeaning() {
        XCTAssertEqual(Set((0..<4).map { SpeciesInfo.springTab(of: $0) }), [.originals])
        for s in SpeciesInfo.launchSpecialSet where !SpeciesInfo.newlyReleased.contains(s) { XCTAssertEqual(SpeciesInfo.springTab(of: s), .specials) }
        for s in SpeciesInfo.newlyReleased { XCTAssertEqual(SpeciesInfo.springTab(of: s), .new) }
        XCTAssertEqual(SpeciesInfo.springTab(of: JellyRoster.cocoaID), .seasons)
        XCTAssertEqual(SpeciesInfo.springTab(of: JellyRoster.berryID), .seasons)
    }

    func testReleaseStateHidesSeasonsAndShowsTheRest() {
        TestAllSpecies.enabled = false
        let tabs = SpeciesInfo.springTabs(pages: SpeciesInfo.pages(includingSpecial: true))
        XCTAssertFalse(tabs.contains { $0.tab == .seasons })
        XCTAssertEqual(tabs.map(\.tab), [.new, .originals, .specials])
        let all = tabs.flatMap { $0.pages }
        XCTAssertEqual(Set(all).count, all.count)
        XCTAssertEqual(all.count, SpeciesInfo.pages(includingSpecial: true).count)
    }

    func testReleasingAHeldBackLookMakesSeasonsAppearWithoutAnEmptyTab() {
        // A page list with Cocoa released: Seasons shows with just that one.
        let tabs = SpeciesInfo.springTabs(pages: SpeciesInfo.order + [JellyRoster.cocoaID])
        XCTAssertEqual(tabs.map(\.tab), [.originals, .seasons])
    }

    func testWelcomePickHasNoTabsJustFourStarters() {
        let first = SpeciesInfo.pages(includingSpecial: false)
        XCTAssertEqual(first, SpeciesInfo.order)
        XCTAssertEqual(SpeciesInfo.springTabs(pages: first).map(\.tab), [.originals])          // (one tab: the strip is not drawn; mode .first never draws it either)
    }
}
