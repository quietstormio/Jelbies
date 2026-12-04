//
//  SpringTabs.swift
//  pickers-tricks-spring-r1 (2026-12-04). The Jelly Spring's page dots are grouped into small tabs (New / Originals / Specials / Seasons) so the row never grows past one
//  short line as looks are released. Pure data + logic (no view): every species 0..<JellyRoster.knownCount belongs to exactly ONE tab, and a tab with no page on offer is hidden.
//  The Welcome first-pick screen (mode .first, four starters) never shows tabs.
//
//  PER UPDATE: append the ids you release to `SpeciesInfo.releaseWaves` (a new last wave = what the "New" tab shows). Release the look itself by adding its id to
//  `launchSpecials` as before (project-held-back-specials).
//

import Foundation

nonisolated enum SpringTab: Int, CaseIterable, Sendable {
    case new, originals, specials, seasons
    var title: String {
        switch self { case .new: return "New"; case .originals: return "Originals"; case .specials: return "Specials"; case .seasons: return "Seasons" }
    }
}

extension SpeciesInfo {
    /// Release waves, oldest first. Wave 0 is the launch line-up (so it is never "new"); the LAST wave, when there is more than one, is what the New tab holds.
    /// Set per update: append `[ids]`. (Tiger 7 arrived after the first launch list.)
    static let releaseWaves: [[Int]] = [Array(0..<JellyRoster.characterCount) + Array(storeSpecials).sorted(), [JellyRoster.tigerID]]
    /// The species the New tab holds right now.
    static var newlyReleased: [Int] { releaseWaves.count > 1 ? releaseWaves[releaseWaves.count - 1] : [] }
    /// The launch specials as a fixed set (what the Specials tab means), whatever the test flag does to `launchSpecials`.
    static var launchSpecialSet: Set<Int> { storeSpecials.union([JellyRoster.tigerID]) }

    /// The one tab a species lives in: New (the newest wave) > Originals (starters 0-3) > Specials (the launch specials) > Seasons (held-back looks, Berry, anything later).
    static func springTab(of species: Int) -> SpringTab {
        if newlyReleased.contains(species) { return .new }
        if species < JellyRoster.characterCount { return .originals }
        if launchSpecialSet.contains(species) { return .specials }
        return .seasons
    }

    /// The tabs present for `pages` (page order = the picker's `order`) and the PAGE INDICES each holds. Empty tabs are left out.
    static func springTabs(pages: [Int]) -> [(tab: SpringTab, pages: [Int])] {
        SpringTab.allCases.compactMap { t in
            let idx = pages.indices.filter { springTab(of: pages[$0]) == t }
            return idx.isEmpty ? nil : (t, idx)
        }
    }
}
