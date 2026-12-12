//
//  SpringTabs.swift
//  spring-categories-r1 (2026-12-04). The Jelly Spring's page dots are grouped into five look-based tabs: Classics / Critters / Fades / Gems / Shinies. Pure data + logic (no view):
//  every species 0..<JellyRoster.knownCount sits in exactly ONE tab, and a tab with no page on offer is hidden. The Spring's page list (`SpeciesInfo.special`) follows `springLayout`
//  below, so the arrows and swipes walk the tabs in order without bouncing between them. The Welcome first-pick screen (mode .first, four starters) never shows tabs.
//
//  PER UPDATE: add the new species id to `springLayout` (in its tab, at the place it should have in the page order). Release the look itself by adding its id to
//  `launchSpecials` as before (project-held-back-specials).
//

import Foundation

nonisolated enum SpringTab: Int, CaseIterable, Sendable {
    case classics, critters, fades, gems, shinies
    var title: String {
        switch self { case .classics: return "Classics"; case .critters: return "Critters"; case .fades: return "Fades"; case .gems: return "Gems"; case .shinies: return "Shinies" }
    }
}

extension SpeciesInfo {
    /// THE ONE TABLE: every species id (JellyRoster ids) with its tab, in Spring page order (tab by tab, inside a tab in this order). A hand-written list, not derived from anything else.
    /// Classics: 0 Blue, 1 Lemon Drop, 3 Taro, 2 Matcha, 8 Berry, 18 Stargazer. Critters: 4 Teddy, 6 Panda, 7 Tiger, 13 Moomoo, 14 Cocoa, 15 Rosie.
    /// Fades: 16 Sunset, 19 Sugar Cloud, 20 Ocean, 22 Lagoon, 21 Fizzy Pop. Gems: 12 Opal, 17 Ruby, 23 Clover, 24 Sapphire, 25 Daydream, 9 Marble. Shinies: 10 Goldie, 11 Silver, 26 Penny, 5 Pearl, 27 Rose Gold, 28 Titanium.
    static let springLayout: [(id: Int, tab: SpringTab)] = {
        let t: [(id: Int, tab: SpringTab)] = [
            (0, .classics), (1, .classics), (3, .classics), (2, .classics), (8, .classics), (18, .classics),
            (4, .critters), (6, .critters), (13, .critters), (7, .critters), (14, .critters), (15, .critters),
            (16, .fades), (20, .fades), (19, .fades), (22, .fades), (21, .fades),
            (17, .gems), (24, .gems), (12, .gems), (23, .gems), (25, .gems), (9, .gems),
            (5, .shinies), (10, .shinies), (27, .shinies), (11, .shinies), (26, .shinies), (28, .shinies),
        ]
        // Fail loudly: all of 0..<knownCount, each exactly once.
        precondition(t.count == JellyRoster.knownCount && Set(t.map(\.id)) == Set(0..<JellyRoster.knownCount), "springLayout must list every species id exactly once")
        return t
    }()

    /// The one tab a species lives in (an id outside the table, which cannot happen for 0..<knownCount, counts as Classics).
    static func springTab(of species: Int) -> SpringTab { springLayout.first { $0.id == species }?.tab ?? .classics }

    /// The tabs present for `pages` (page order = the picker's page list) and the PAGE INDICES each holds. Empty tabs are left out.
    static func springTabs(pages: [Int]) -> [(tab: SpringTab, pages: [Int])] {
        SpringTab.allCases.compactMap { t in
            let idx = pages.indices.filter { springTab(of: pages[$0]) == t }
            return idx.isEmpty ? nil : (t, idx)
        }
    }
}
