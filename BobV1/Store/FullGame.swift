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
    /// TRIAL ONLY (remove before release): the local grant the "Unlock Full Game" button gives when the product cannot load (it is not in App Store Connect yet). Persisted under `Trial20.grantKey`.
    nonisolated(unsafe) static var trialGrant = false
    static var unlocked: Bool { entitled || devGrant || trialGrant }

    /// May one more Jelmiko be added to a save that already holds `owned` (home + Camp)?
    static func canAdd(owned: Int) -> Bool { unlocked || owned < freeCap }

    /// `-FullGame 1` (dev arguments only): grants the Full Game for this run.
    static func applyLaunchArguments(_ d: UserDefaults = .standard) {
        guard DevArgs.enabled, d.bool(forKey: "FullGame") else { return }
        devGrant = true
    }
    /// Tests: back to a free install.
    static func reset() { entitled = false; devGrant = false; trialGrant = false }
}

/// TRIAL ONLY: remove before release (revert the commit "TRIAL ONLY: remove before release").
/// Trial 20 for the owner's phone: the first launch of this build starts a brand-new game (the same state as `-NewGame first`: no save, the intro, the first pick) with 15,000 JellyCoins
/// given once the first Jelmiko is home, and "Unlock Full Game" grants the Full Game locally (no charge) when the App Store product did not load.
@MainActor
enum Trial20 {
    static let freshKey = "trial20.fresh.done", grantKey = "trial20.fullgame", coins = 15_000

    /// First launch of this build only. Returns true when it wiped. (Skipped in a unit-test host and when a dev launch argument builds its own save.)
    @discardableResult
    static func applyFresh(_ d: UserDefaults = .standard, wipe: (() -> Void)? = nil) -> Bool {
        guard !d.bool(forKey: freshKey) else { return false }
        StartFlow.applyNewGameFirst(coins: coins, defaults: d, wipe: wipe)
        d.set(true, forKey: freshKey)
        return true
    }
    static func applyAtLaunch() {
        let d = UserDefaults.standard
        FullGame.trialGrant = d.bool(forKey: grantKey)
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil || d.string(forKey: StartFlow.newGameKey) != nil || d.integer(forKey: "ResetForAdoption") != 0 { return }
        applyFresh(d)
    }
    /// The local grant (no charge). Persists it.
    static func grantFullGame(_ d: UserDefaults = .standard) { FullGame.trialGrant = true; d.set(true, forKey: grantKey) }
    /// A wipe takes the whole defaults domain: these two markers are put back (otherwise a "Reset save" would make the next launch wipe again).
    static func keep(_ d: UserDefaults = .standard) -> (fresh: Bool, grant: Bool) { (d.bool(forKey: freshKey), d.bool(forKey: grantKey)) }
    static func restore(_ k: (fresh: Bool, grant: Bool), _ d: UserDefaults = .standard) { if k.fresh { d.set(true, forKey: freshKey) }; if k.grant { d.set(true, forKey: grantKey) } }
}
