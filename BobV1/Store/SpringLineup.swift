//
//  SpringLineup.swift
//  ONE source of truth for what the Jelly Spring and the premium store's cash Jelly Spring sell in 1.0, and for what it costs: 18 Jelmiko on sale, 11 held back, every id 0..<knownCount in exactly
//  one of the two lists. The price follows the Spring's own tab (Classics / Critters / Fades / Gems / Shinies): JellyCoins at the Spring, the same step in dollars at the premium store (the
//  dollar amounts are App Store product prices (Store/JellySpring.storekit); `cash` here is only the stand-in text of the layout preview, never a shown price when a product loaded).
//

import Foundation

nonisolated enum SpringLineup {
    /// On sale in 1.0, tab by tab, inside a tab in PRICE ORDER (the Spring's page order follows it): the price steps up by position (owner 12-11).
    /// Classics: Blue 0, Lemon Drop 1, Taro 3, Matcha 2, Berry 8, Stargazer 18 (all 600 / $0.99). Critters: Teddy 4, Panda 6, Moomoo 13. Fades: Sunset 16, Ocean 20, Sugar Cloud 19.
    /// Gems: Ruby 17, Sapphire 24, Opal 12. Shinies: Pearl 5, Goldie 10, Rose Gold 27. (Each of the last four tabs: 4,000 / 6,000 / 8,000 coins = $1.99 / $2.99 / $3.99; economy 12-19: a regular player takes about 30 days to buy everything.)
    static let onSale: [Int] = [0, 1, 3, 2, 8, 18, 4, 6, 13, 16, 20, 19, 17, 24, 12, 5, 10, 27]
    /// Held back (not on sale anywhere in 1.0; a save that already owns one keeps it). No price.
    static let later: [Int] = [7, 14, 15, 22, 21, 23, 25, 9, 28, 11, 26]
    static func isOnSale(_ species: Int) -> Bool { onSale.contains(species) }

    /// The step of each on-sale Jelmiko: 0 = 600 / $0.99 (EVERY Classic, Stargazer included: one flat price), then 1 / 2 / 3 by position in the other four tabs = 4,000 / 6,000 / 8,000 coins = $1.99 / $2.99 / $3.99.
    private static func step(_ species: Int) -> Int? {
        guard onSale.contains(species) else { return nil }
        let tab = SpeciesInfo.springTab(of: species)
        if tab == .classics { return 0 }
        return (onSale.filter { SpeciesInfo.springTab(of: $0) == tab }.firstIndex(of: species) ?? 0) + 1
    }
    /// JellyCoins at the Spring. A held-back Jelmiko (not on sale) keeps its old Fades-like price so nothing that reads it breaks; it is never shown for sale.
    static func coins(for species: Int) -> Int {
        switch step(species) { case 0?: return 600; case 1?: return 4000; case 2?: return 6000; case 3?: return 8000; default: return 6000 }
    }
    static func cash(for species: Int) -> String {
        switch step(species) { case 0?: return "$0.99"; case 1?: return "$1.99"; case 2?: return "$2.99"; case 3?: return "$3.99"; default: return "$2.99" }
    }

    /// The on-sale Jelmiko of one tab, in page order (empty for a tab with nothing on sale).
    static func species(in tab: SpringTab) -> [Int] { onSale.filter { SpeciesInfo.springTab(of: $0) == tab } }
    /// The tabs that have something on sale, in the Spring's tab order.
    static var tabs: [SpringTab] { SpringTab.allCases.filter { !species(in: $0).isEmpty } }
}
