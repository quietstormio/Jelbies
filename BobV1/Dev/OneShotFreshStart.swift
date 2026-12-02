//
//  OneShotFreshStart.swift
//  TEMPORARY, the owner's phone only. REMOVE before App Store submission (delete this file and its one call in StartFlow.applyLaunchArguments).
//
//  Owner 2026-12-01: "launch the game like it's new and give me 12000 JellyCoins, I want to start from the beginning". On the FIRST launch of this build the save is wiped exactly like a
//  brand-new install (StartFlow.applyNewGameFirst, the `-NewGame first` path: roster, Camp, store flags, progress, tips, story, park, trophies, rare offers all go; the intro, the free
//  first gift and every tutorial play as for a new player) and the first Jelmiko's arrival sets the wallet to 12,000 (instead of the usual 350). The marker is written AFTER the wipe
//  (a wipe removes the whole app domain), so it runs exactly once. StoreKit purchases live with the App Store and are not touched.
//

import Foundation

enum OneShotFreshStart {
    static let marker = "freshStart.1201.done"
    static let coins = 12_000
    static let coinsKey = "freshStart.1201.coins"

    /// True when it wiped. Never under a unit-test host (the tests own their defaults).
    @discardableResult
    static func applyIfNeeded(defaults d: UserDefaults = .standard,
                              isTesting: Bool = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil,
                              wipe: (() -> Void)? = nil) -> Bool {
        guard !isTesting, !d.bool(forKey: marker) else { return false }
        StartFlow.applyNewGameFirst(coins: coins, defaults: d, wipe: wipe)
        d.set(true, forKey: marker)
        d.set(coins, forKey: coinsKey)          // (after the wipe: the room settles the live wallet to this once the first Jelmiko is home)
        return true
    }

    /// The room's own wallet may have been read before the first Jelmiko came home (and then takes the 350 starter on top): once the room is up with a started game, the live wallet is brought to
    /// exactly 12,000 and the key goes. Whatever path the owner took (menu, intro, picker), the room opens on 12,000.
    @discardableResult
    static func settleCoins(wallet: DropsWallet, defaults d: UserDefaults = .standard) -> Bool {
        guard let want = d.object(forKey: coinsKey) as? Int, d.bool(forKey: StartFlow.startedKey) else { return false }
        if wallet.count < want { wallet.add(want - wallet.count, silent: true) }
        d.removeObject(forKey: coinsKey)
        return true
    }
}
