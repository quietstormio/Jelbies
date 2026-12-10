//
//  SpringProducts.swift
//  The real-money side of the Jelly Spring, pure parts: which App Store product unlocks which special species, and what a set of entitled product ids means.
//  One non-consumable per launch special (`io.mgsllc.BobV1.special.<slug>`) plus one bundle that unlocks all of them. Owning one means adopting it costs 0 coins
//  (SpringStore.swift owns the StoreKit calls; the coin price path is untouched: AdoptionPrice).
//

import Foundation

nonisolated enum SpringProducts {
    static let prefix = "io.mgsllc.BobV1.special."
    static let bundleID = prefix + "bundle"

    /// The STABLE key of each special that has a product (never the display name: the lineup was renamed on 11-30). EVERY non-original look that can be a Spring page has one (owner 12-09:
    /// "for money they all should be for real money except the originals"); only Berry 8 (never for sale) has none. A test pins this to `SpeciesInfo.allSpecialCandidates` minus Berry.
    /// Cash tiers follow `AdoptionPrice.special(for:)`: $0.99 / 2,000 coins: teddy, panda, pearl, tiger. $1.99 / 3,000: moo, cotton-candy, cocoa, blush, sunset, ocean, lagoon, lemon-lime, emerald, amethyst, bronze.
    /// $2.99 / 4,000: opal, gold, midnight, marble, silver, ruby, sapphire, rose-gold, titanium.
    static let slugs: [Int: String] = [4: "teddy", 5: "pearl", 6: "panda", 12: "opal", 13: "moo", 10: "gold", 18: "midnight", 19: "cotton-candy",
                                       9: "marble", 11: "silver", 14: "cocoa", 15: "blush", 16: "sunset", 17: "ruby", 20: "ocean", 21: "lemon-lime", 22: "lagoon",
                                       23: "emerald", 24: "sapphire", 25: "amethyst", 26: "bronze", 7: "tiger", 27: "rose-gold", 28: "titanium"]
    /// The eight the bundle ("All 8", $9.99) unlocks: the 1.0 launch specials. The later looks are bought one by one.
    static let bundleSpecies: [Int] = [4, 5, 6, 12, 13, 10, 18, 19]

    /// The specials with a product, in the Spring's page order (what is shown depends on the launch list).
    static var species: [Int] { SpeciesInfo.special.filter { slugs[$0] != nil } }
    static func productID(for species: Int) -> String? { slugs[species].map { prefix + $0 } }
    /// Every product id the store asks StoreKit for: all the single specials (shown or not: a held-back look's purchase must resolve when it is released) plus the bundle.
    static var allIDs: [String] { slugs.keys.sorted().compactMap(productID(for:)) + [bundleID] }
    static func species(forProductID id: String) -> Int? { slugs.first { prefix + $0.value == id }?.key }

    /// The species an entitled product id set unlocks: each species' own product, or the bundle's eight when the bundle is in (plus any later look bought singly).
    static func ownedSpecies(entitled ids: Set<String>) -> Set<Int> {
        if ids.contains(bundleID) { return Set(bundleSpecies).union(ids.compactMap(species(forProductID:))) }
        return Set(ids.compactMap(species(forProductID:)))
    }
    /// Stored form (UserDefaults cache): sorted product ids.
    static func ownedFromCache(_ ids: [String]) -> Set<Int> { ownedSpecies(entitled: Set(ids)) }
}
