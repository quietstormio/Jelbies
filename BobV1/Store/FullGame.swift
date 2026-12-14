//
//  FullGame.swift
//  The one-time "Full Game" unlock ($3.99, non-consumable `io.mgsllc.BobV1.fullgame`). The game is a free download: until the Full Game is owned a player has ONE Jelmiko and sees every other
//  look at the Jelly Spring without being able to adopt it. Owning it lifts that and nothing else changes (the Spring's JellyCoin prices, the $ singles and the clothing packs work as before).
//  The cap gates ACQUIRING a Jelmiko (`StartFlow.placeNew`, the Spring's buttons, the premium store's $ Jelmiko bars); it never shrinks a roster (`JellyRoster.maxCount` stays 3, a save with 2-3 Jelmiko keeps them).
//  No coin products exist anywhere. StoreKit calls live in SpringStore.swift; this file is the pure rule plus the process-wide flag the non-UI code reads.
//

import Foundation

nonisolated enum FullGame {
    static let productID = "io.mgsllc.BobV1.fullgame"
    static let title = "Full Game"
    /// Jelmiko a free player may own (home + Camp together).
    static let freeCap = 1

    /// True while StoreKit (or its last-known cache, see SpringStore) says the Full Game is owned.
    nonisolated(unsafe) static var entitled = false
    /// Development / test grant (`-FullGame 1`, dev-args builds only; tests set it in setUp): ORed in so a StoreKit refresh never clears it.
    nonisolated(unsafe) static var devGrant = false
    static var unlocked: Bool { entitled || devGrant }

    /// May one more Jelmiko be added to a save that already holds `owned` (home + Camp)?
    static func canAdd(owned: Int) -> Bool { unlocked || owned < freeCap }

    /// `-FullGame 1` (dev arguments only): grants the Full Game for this run.
    static func applyLaunchArguments(_ d: UserDefaults = .standard) {
        guard DevArgs.enabled, d.bool(forKey: "FullGame") else { return }
        devGrant = true
    }
    /// Tests: back to a free install.
    static func reset() { entitled = false; devGrant = false }
}

/// What the locked pages' one "Unlock Full Game" button does. No price (not loaded yet, failed, offline): it opens the premium store, whose Full Game card asks the App Store again; with a price: the hold check, then the buy.
/// Never a disabled dead end for a locked page.
nonisolated enum FullGameCTA: Equatable {
    case openStore, buy, wait
    static func action(hasPrice: Bool, pending: Bool, busy: Bool) -> FullGameCTA {
        if pending { return .wait }
        if !hasPrice { return .openStore }
        return busy ? .wait : .buy
    }
    static func label(price: String?, pending: Bool) -> String {
        if pending { return "Waiting for approval" }
        return price.map { "Unlock Full Game \u{00B7} \($0)" } ?? "Unlock Full Game"
    }
    static let accessibilityNoPrice = "Unlock Full Game, opens the premium store"
}
