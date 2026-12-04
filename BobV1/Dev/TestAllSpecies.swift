//
//  TestAllSpecies.swift
//  songs-allspecies-r1 (2026-12-04). PHONE-ONLY TEST UNLOCK: while `enabled`, the Jelly Spring offers EVERY species (0..<JellyRoster.knownCount, all 27: the four starters, the
//  1.0 specials, Tiger, Berry and the 13 held-back looks) for 0 coins, with no real-money button, so the owner can swap them in and watch every special move.
//  The room still holds 3 (JellyRoster.maxCount) and rare-colour offers / surcharges are untouched. Flag off = exactly the shipping Spring.
//
//  REMOVE BEFORE APP STORE: delete this file and its uses (SpeciesInfo.special / launchSpecials / allSpecialCandidates, AdoptionPrice.next / special(for:), AdoptionCenter money buttons).
//

import Foundation

nonisolated enum TestAllSpecies {
    /// REMOVE BEFORE APP STORE. On for the owner's phone build. Under XCTest it starts off (so the existing suites see the shipping Spring); tests flip it explicitly.
    nonisolated(unsafe) static var enabled: Bool = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil && !captureOff
    /// Capture aid (simulator only): `-TestAllSpeciesOff 1` shows the release state (flag off) in a real-app capture.
    private static var captureOff: Bool {
        #if targetEnvironment(simulator)
        return UserDefaults.standard.bool(forKey: "TestAllSpeciesOff")
        #else
        return false
        #endif
    }

    /// Every species id, enumerated (never a hand-kept list that could miss one).
    static var allSpecies: [Int] { Array(0..<JellyRoster.knownCount) }
}
