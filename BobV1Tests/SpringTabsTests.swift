//
//  SpringTabsTests.swift
//  The Spring's Classics / Critters / Fades / Gems / Shinies tabs: every one of the 29 is in exactly one tab with the exact membership below, the page list is grouped by tab
//  (no bouncing), and the release state (flag off) hides what is empty.
//

import XCTest
@testable import BobV1

final class SpringTabsTests: XCTestCase {
    private static let expected: [SpringTab: [Int]] = [
        .classics: [0, 1, 3, 2, 8, 18],
        .critters: [4, 6, 13, 7, 14, 15],
        .fades: [16, 20, 19, 22, 21],
        .gems: [17, 24, 12, 23, 25, 9],
        .shinies: [5, 10, 27, 11, 26, 28],
    ]

    func testTitlesAndOrder() {
        XCTAssertEqual(SpringTab.allCases.map(\.title), ["Classics", "Critters", "Fades", "Gems", "Shinies"])
    }

    func testTableIsTotalWithExactlyOneTabPerSpecies() {
        XCTAssertEqual(SpeciesInfo.springLayout.count, JellyRoster.knownCount)
        XCTAssertEqual(Set(SpeciesInfo.springLayout.map(\.id)), Set(0..<JellyRoster.knownCount), "no id twice, none missing")
        for s in 0..<JellyRoster.knownCount { XCTAssertEqual(SpeciesInfo.springLayout.filter { $0.id == s }.count, 1, "species \(s)") }
    }

    func testExactMembershipInPageOrder() {
        for t in SpringTab.allCases {
            XCTAssertEqual(SpeciesInfo.springLayout.filter { $0.tab == t }.map(\.id), Self.expected[t], "\(t.title)")
            for id in Self.expected[t]! { XCTAssertEqual(SpeciesInfo.springTab(of: id), t, "species \(id)") }
        }
        XCTAssertEqual(Self.expected.values.map(\.count).reduce(0, +), 29)
        XCTAssertEqual(SpeciesInfo.of(4).name, "Teddy"); XCTAssertEqual(SpeciesInfo.of(21).name, "Fizzy Pop"); XCTAssertEqual(SpeciesInfo.of(26).name, "Penny")
    }

    private func checkGrouped(_ pages: [Int], file: StaticString = #filePath, line: UInt = #line) {
        let tabIdx = pages.map { SpeciesInfo.springTab(of: $0).rawValue }
        XCTAssertEqual(tabIdx, tabIdx.sorted(), "tab index never decreases along the pages (no bouncing)", file: file, line: line)
        XCTAssertEqual(Array(pages.prefix(4)), SpeciesInfo.order, "starters first in the existing order", file: file, line: line)
        XCTAssertEqual(Set(pages).count, pages.count, "no duplicates", file: file, line: line)
        let tabs = SpeciesInfo.springTabs(pages: pages)
        XCTAssertEqual(tabs.map(\.tab), SpringTab.allCases.filter { t in pages.contains { SpeciesInfo.springTab(of: $0) == t } }, "empty tabs are hidden", file: file, line: line)
        XCTAssertEqual(tabs.flatMap(\.pages), Array(pages.indices), "each tab's page indices are contiguous and in order", file: file, line: line)
        for t in tabs { XCTAssertEqual(t.pages.map { pages[$0] }, (Self.expected[t.tab] ?? []).filter { pages.contains($0) }, t.tab.title, file: file, line: line) }
    }

    func testEverySpeciesOnOfferIsGroupedAndAllFiveTabsShow() {
        let pages = SpeciesInfo.springLayout.map(\.id)          // every look that could ever be offered, in table order
        XCTAssertEqual(pages.count, JellyRoster.knownCount)
        XCTAssertEqual(Set(pages), Set(0..<JellyRoster.knownCount))
        checkGrouped(pages)
        XCTAssertEqual(SpeciesInfo.springTabs(pages: pages).map(\.tab), SpringTab.allCases)
        for t in SpeciesInfo.springTabs(pages: pages) { XCTAssertLessThanOrEqual(t.pages.count, 9, "\(t.tab.title) fits one row of 9 dots") }
    }

    func testLaunchListIsGroupedAndHidesNothingItNeeds() {
        let pages = SpeciesInfo.pages(includingSpecial: true)
        XCTAssertEqual(pages, [0, 1, 3, 2, 8, 18, 4, 6, 13, 16, 20, 19, 17, 24, 12, 5, 10, 27], "the 18 on sale (SpringLineup.onSale), tab by tab in price order")
        XCTAssertEqual(pages, SpringLineup.onSale)
        XCTAssertEqual(Set(pages).union(SpringLineup.later), Set(0..<JellyRoster.knownCount), "18 on sale + 11 later = every species")
        XCTAssertEqual(SpringLineup.later.count, 11)
        checkGrouped(pages)
        XCTAssertEqual(SpeciesInfo.springTabs(pages: pages).map(\.tab), SpringTab.allCases)
    }

    func testAHeldBackLookAloneShowsOnlyItsTabAndEmptyTabsAreHidden() {
        let tabs = SpeciesInfo.springTabs(pages: SpeciesInfo.order + [JellyRoster.cocoaID])
        XCTAssertEqual(tabs.map(\.tab), [.classics, .critters])
    }

    func testWelcomePickHasNoTabsJustFourStarters() {
        let first = SpeciesInfo.pages(includingSpecial: false)
        XCTAssertEqual(first, [0, 1, 3, 2])
        XCTAssertEqual(first, SpeciesInfo.order)
        XCTAssertEqual(SpeciesInfo.springTabs(pages: first).map(\.tab), [.classics])          // (one tab: the strip is not drawn; mode .first never draws it either)
    }

    func testEverySpeciesHasItsOwnLookAndDotsAreUniquePerTab() {
        let blue = SpeciesLook.of(0).dot
        for s in 1..<JellyRoster.knownCount { XCTAssertNotEqual(SpeciesLook.of(s).dot, blue, "species \(s) falls back to Blue's page") }
        for t in SpringTab.allCases {
            let ids = SpeciesInfo.springLayout.filter { $0.tab == t }.map(\.id)
            for (i, a) in ids.enumerated() { for b in ids.dropFirst(i + 1) { XCTAssertNotEqual(SpeciesLook.of(a).dot, SpeciesLook.of(b).dot, "\(t.title): \(a) and \(b) share a dot colour") } }
        }
    }
}
