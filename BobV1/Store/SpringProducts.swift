//
//  SpringProducts.swift
//  The real-money side of the Jelly Spring, pure parts: which App Store product unlocks which special species, and what a set of entitled product ids means.
//  One non-consumable per launch special (`io.mgsllc.BobV1.special.<slug>`) (the old bundle id is kept for restores only, see `bundleID`). Owning one means adopting it costs 0 coins
//  (SpringStore.swift owns the StoreKit calls; the coin price path is untouched: AdoptionPrice).
//

import Foundation

nonisolated enum SpringProducts {
    static let prefix = "io.mgsllc.BobV1.special."
    /// RETIRED (owner 12-18: Jelmiko are bought one at a time): the "All 8 Specials" bundle is no longer on sale and is never asked for or offered. The id stays for good so an old purchase
    /// (or a restore) still resolves: `ownedSpecies` turns it into its eight Jelmiko, which SpringStore.deliverOwned places like any other purchase.
    static let bundleID = prefix + "bundle"

    /// The STABLE key of each special that has a product (never the display name: the lineup was renamed on 11-30). EVERY non-original look that can be a Spring page has one (owner 12-09:
    /// "for money they all should be for real money except the originals"); 12-11: the five originals (Blue, Lemon Drop, Taro, Matcha, Berry) have one too, sold singly in the premium store's cash Jelly Spring. A test pins this to every id 0..<knownCount.
    /// Cash follows the Spring (`SpringLineup`): every Classic is $0.99; in the other four tabs the price steps by position in the tab, $1.99 / $2.99 / $3.99.
    static let slugs: [Int: String] = [0: "blue", 1: "lemon_drop", 3: "taro", 2: "matcha", 8: "berry", 4: "teddy", 5: "pearl", 6: "panda", 12: "opal", 13: "moo", 10: "gold", 18: "midnight", 19: "cotton_candy",
                                       9: "marble", 11: "silver", 14: "cocoa", 15: "blush", 16: "sunset", 17: "ruby", 20: "ocean", 21: "lemon_lime", 22: "lagoon",
                                       23: "emerald", 24: "sapphire", 25: "amethyst", 26: "bronze", 7: "tiger", 27: "rose_gold", 28: "titanium"]
    /// The eight the retired bundle ("All 8", $9.99) unlocked: the 1.0 launch specials. Only an old purchase uses this now.
    static let bundleSpecies: [Int] = [4, 5, 6, 12, 13, 10, 18, 19]

    /// The specials with a product, in the Spring's page order (what is shown depends on the launch list).
    static var species: [Int] { SpeciesInfo.special.filter { slugs[$0] != nil } }
    static func productID(for species: Int) -> String? { slugs[species].map { prefix + $0 } }
    /// Every product id the store asks StoreKit for: all the single specials (shown or not: a held-back look's purchase must resolve when it is released). NOT the retired bundle: it is not on sale,
    /// so it is never fetched, priced or offered (an entitlement for it still arrives through `Transaction.currentEntitlements` without the product being fetched).
    static var allIDs: [String] { slugs.keys.sorted().compactMap(productID(for:)) }
    static func species(forProductID id: String) -> Int? { slugs.first { prefix + $0.value == id }?.key }

    /// The species an entitled product id set unlocks: each species' own product, or the bundle's eight when the bundle is in (plus any later look bought singly).
    static func ownedSpecies(entitled ids: Set<String>) -> Set<Int> {
        if ids.contains(bundleID) { return Set(bundleSpecies).union(ids.compactMap(species(forProductID:))) }
        return Set(ids.compactMap(species(forProductID:)))
    }
    /// Stored form (UserDefaults cache): sorted product ids.
    static func ownedFromCache(_ ids: [String]) -> Set<Int> { ownedSpecies(entitled: Set(ids)) }
}
