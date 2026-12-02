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

    /// True when it wiped. Never under a unit-test host (the tests own their defaults).
    @discardableResult
    static func applyIfNeeded(defaults d: UserDefaults = .standard,
                              isTesting: Bool = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil,
                              wipe: (() -> Void)? = nil) -> Bool {
        guard !isTesting, !d.bool(forKey: marker) else { return false }
        StartFlow.applyNewGameFirst(coins: coins, defaults: d, wipe: wipe)
        d.set(true, forKey: marker)
        return true
    }
}
