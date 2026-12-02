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

    /// The STABLE key of each launch special (never the display name: the lineup was renamed on 11-30). Must cover exactly `SpeciesInfo.launchSpecials` (a test pins it).
    /// Tiers (`AdoptionPrice.special(for:)`): $0.99 / 2,000 coins: teddy, panda, pearl. $1.99 / 3,000: moo, cotton-candy. $2.99 / 4,000: opal, gold, midnight.
    static let slugs: [Int: String] = [4: "teddy", 5: "pearl", 6: "panda", 12: "opal", 13: "moo", 10: "gold", 18: "midnight", 19: "cotton-candy"]

    /// The launch specials in the Spring's page order.
    static var species: [Int] { SpeciesInfo.special.filter { slugs[$0] != nil } }          // (the looks that are coins only have no product)
    static func productID(for species: Int) -> String? { slugs[species].map { prefix + $0 } }
    static var allIDs: [String] { species.compactMap(productID(for:)) + [bundleID] }
    static func species(forProductID id: String) -> Int? { slugs.first { prefix + $0.value == id }?.key }

    /// The species an entitled product id set unlocks: each species' own product, or every launch special when the bundle is in.
    static func ownedSpecies(entitled ids: Set<String>) -> Set<Int> {
        if ids.contains(bundleID) { return Set(species) }
        return Set(ids.compactMap(species(forProductID:)))
    }
    /// Stored form (UserDefaults cache): sorted product ids.
    static func ownedFromCache(_ ids: [String]) -> Set<Int> { ownedSpecies(entitled: Set(ids)) }
}
