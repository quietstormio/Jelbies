//
//  SpringTabs.swift
//  spring-categories-r1 (2026-12-04). The Jelly Spring's page dots are grouped into four look-based tabs: Originals / Animals / Metals / Gradients. Pure data + logic (no view):
//  every species 0..<JellyRoster.knownCount sits in exactly ONE tab, and a tab with no page on offer is hidden. The Spring's page list (`SpeciesInfo.special`) follows `springLayout`
//  below, so the arrows and swipes walk the tabs in order without bouncing between them. The Welcome first-pick screen (mode .first, four starters) never shows tabs.
//
//  PER UPDATE: add the new species id to `springLayout` (in its tab, at the place it should have in the page order). Release the look itself by adding its id to
//  `launchSpecials` as before (project-held-back-specials).
//

import Foundation

nonisolated enum SpringTab: Int, CaseIterable, Sendable {
    case originals, animals, metals, gradients
    var title: String {
        switch self { case .originals: return "Originals"; case .animals: return "Animals"; case .metals: return "Metals"; case .gradients: return "Gradients" }
    }
}

extension SpeciesInfo {
    /// THE ONE TABLE: every species id (JellyRoster ids) with its tab, in Spring page order (tab by tab, inside a tab in this order). A hand-written list, not derived from anything else.
    /// Originals: 0 Blue, 1 Lemon Drop, 3 Taro, 2 Matcha, 8 Berry. Animals: 4 Teddy, 6 Panda, 7 Tiger, 13 Moomoo, 14 Cocoa, 15 Rosie.
    /// Metals: 10 Goldie, 11 Silver, 26 Penny, 5 Pearl, 17 Ruby, 23 Clover, 24 Sapphire, 25 Daydream, 18 Stargazer. Gradients: 12 Opal, 16 Sunset, 19 Sugar Cloud, 20 Ocean, 22 Lagoon, 21 Fizzy Pop, 9 Marble.
    static let springLayout: [(id: Int, tab: SpringTab)] = [
        (0, .originals), (1, .originals), (3, .originals), (2, .originals), (8, .originals),
        (4, .animals), (6, .animals), (7, .animals), (13, .animals), (14, .animals), (15, .animals),
        (10, .metals), (11, .metals), (26, .metals), (5, .metals), (17, .metals), (23, .metals), (24, .metals), (25, .metals), (18, .metals),
        (12, .gradients), (16, .gradients), (19, .gradients), (20, .gradients), (22, .gradients), (21, .gradients), (9, .gradients),
    ]

    /// The one tab a species lives in (an id outside the table, which cannot happen for 0..<knownCount, counts as Originals).
    static func springTab(of species: Int) -> SpringTab { springLayout.first { $0.id == species }?.tab ?? .originals }

    /// The tabs present for `pages` (page order = the picker's page list) and the PAGE INDICES each holds. Empty tabs are left out.
    static func springTabs(pages: [Int]) -> [(tab: SpringTab, pages: [Int])] {
        SpringTab.allCases.compactMap { t in
            let idx = pages.indices.filter { springTab(of: pages[$0]) == t }
            return idx.isEmpty ? nil : (t, idx)
        }
    }
}
