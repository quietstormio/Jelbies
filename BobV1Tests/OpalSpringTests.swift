//
//  OpalSpringTests.swift
//  Opal (character 12) is a Jelly Spring special like Teddy / Pearl / Panda: its own page, the specials' price (4,000 JellyCoins), never a starter, only ever met in the park by a
//  player who owns one, and every table keyed by species has an entry for it. Tiger, Berry and the other lineup ids stay offered nowhere.
//

import XCTest
@testable import BobV1

@MainActor
final class OpalSpringTests: XCTestCase {
    let opal = JellyRoster.opalID
    private var suites: [String] = []
    private var savedMap: [Int: Int] = [:], savedNames: [Int: String] = [:], savedCurrent: [Int] = []

    override func setUp() {
        super.setUp()
        FullGame.devGrant = true          // (these tests adopt more than one Jelmiko: the Full Game lifts the free cap)
        savedMap = JellyRoster.speciesMap; savedNames = JellyRoster.extraNames; savedCurrent = JellyRoster.current
    }
    override func tearDown() {
        FullGame.reset()
        JellyRoster.speciesMap = savedMap; JellyRoster.extraNames = savedNames; JellyRoster.current = savedCurrent
        for s in suites { UserDefaults(suiteName: s)?.removePersistentDomain(forName: s) }
        suites = []
        super.tearDown()
    }
    private func suite() -> UserDefaults { let s = "OpalSpringTests.\(UUID().uuidString)"; suites.append(s); return UserDefaults(suiteName: s)! }

    /// 12-11: the ones of the old seven that are STILL held back (Cocoa, Blush, Lagoon); Moo, Sunset, Sugar Cloud and Ocean are on sale now (SpringLineup).
    static let springSeven = [14, 15, 22]

    // MARK: the Spring

    func testTheSevenNewSpringLooksAreSpecialsAtOpalsPriceAndRules() {
        let gradients = [16, 19, 20, 22]
        XCTAssertEqual(SpeciesInfo.gradientIDs, gradients)
        XCTAssertEqual(SpeciesInfo.cowIDs, [13, 14, 15])
        for id in Self.springSeven {
            XCTAssertEqual(SpeciesInfo.of(id).character, id, "an info entry for \(id)")
            XCTAssertEqual(SpeciesInfo.of(id).name, JellyRoster.baseNames[id])
            XCTAssertEqual(SpeciesInfo.of(id).traits, JellyCandidates.baseJars(id))
            XCTAssertFalse(SpeciesInfo.order.contains(id))
            XCTAssertFalse(SpeciesInfo.pages(includingSpecial: false).contains(id))
            XCTAssertFalse(JellyRoster.defaultIDs.contains(id))
            XCTAssertFalse(JellyVariants.takesVariant(id))
            XCTAssertNotNil(NameIdeas.pool[id])
            XCTAssertTrue(id == JellyRoster.tigerID || id == JellyRoster.titaniumID || ParkPool.all().allSatisfy { $0.species != id }, "no park visitor of \(id)")
            let listed = SpeciesInfo.launchSpecials.contains(id)
            XCTAssertEqual(SpeciesInfo.special.contains(id), listed, "\(id)")
            XCTAssertEqual(SpeciesInfo.pages(includingSpecial: true).contains(id), listed, "\(id)")
            XCTAssertEqual(SpeciesInfo.of(id).isSpecial, listed, "\(id)")
            if listed {
                XCTAssertEqual(AdoptionPrice.next(home: 1, special: true, species: id), AdoptionPrice.special(for: id))
                let c = AdoptionCenter.makeCandidates(mode: .more, species: id, dayKey: 800_001, home: [0])
                XCTAssertTrue(c.allSatisfy { $0.variant == nil })
            }
        }
    }

    func testOpalIsOnTheSpringListWithTheSpecialsPriceAndRules() {
        XCTAssertEqual(opal, 12)
        XCTAssertEqual(SpeciesInfo.special, [8, 18, 4, 6, 13, 16, 20, 19, 17, 24, 12, 5, 10, 27], "the 14 non-starter looks on sale in page order (grouped by Spring tab, inside a tab in price order)")
        XCTAssertEqual(SpeciesInfo.pages(includingSpecial: true), [0, 1, 3, 2] + SpeciesInfo.special, "its own page in the Gems group")
        XCTAssertTrue(SpeciesInfo.of(opal).isSpecial)
        XCTAssertEqual(SpeciesInfo.of(opal).name, "Opal")
        // never a starter / free first gift
        XCTAssertFalse(SpeciesInfo.order.contains(opal))
        XCTAssertFalse(SpeciesInfo.pages(includingSpecial: false).contains(opal))
        XCTAssertFalse(JellyRoster.defaultIDs.contains(opal))
        XCTAssertEqual(JellyRoster.characterCount, 4)
        // the same rules as Teddy / Pearl / Panda (its price is the top tier, 8,000): the same whichever slot, at Camp too, nothing when both are full, never a rare colour
        XCTAssertEqual(AdoptionPrice.special(for: opal), 8000)
        let sp = SpeciesInfo.of(opal).isSpecial
        XCTAssertEqual(AdoptionPrice.next(home: 1, special: sp, species: opal), 8000)
        XCTAssertEqual(AdoptionPrice.next(home: 2, special: sp, species: opal), 8000)
        XCTAssertEqual(AdoptionPrice.next(home: 3, camp: 0, special: sp, species: opal), 8000)
        XCTAssertNil(AdoptionPrice.next(home: 3, camp: JellyCamp.cap, special: sp, species: opal))
        for d in 800_000..<800_100 {
            let c = AdoptionCenter.makeCandidates(mode: .more, species: opal, dayKey: d, home: [0])
            XCTAssertEqual(c.count, 3)
            XCTAssertTrue(c.allSatisfy { $0.variant == nil }, "classic for all three, never a rare colour")
        }
        XCTAssertFalse(JellyVariants.takesVariant(opal))
    }

    /// economy-r1: the Jelly Spring offers EXACTLY the launch set; the other 13 looks are held back for later updates; Tiger and Berry never.
    func testTheStoreOffersExactlyTheLaunchSet() {
        XCTAssertEqual(SpeciesInfo.storeSpecials, [4, 5, 6, 12, 13, 19, 10, 18], "the eight of the bundle")
        XCTAssertEqual(SpeciesInfo.launchSpecials, Set(SpringLineup.onSale), "launch: the 18 on sale (12-11)")
        XCTAssertEqual(Set(SpeciesInfo.special), SpeciesInfo.launchSpecials.subtracting(SpeciesInfo.order), "the specials are the on-sale ones that are not starters")
        XCTAssertEqual(Set(SpeciesInfo.pages(includingSpecial: true)), Set(SpeciesInfo.order).union(SpeciesInfo.launchSpecials))
        XCTAssertEqual(SpeciesInfo.pages(includingSpecial: true).count, 18, "no duplicates")
        let held = SpringLineup.later
        for id in held {
            XCTAssertFalse(SpeciesInfo.special.contains(id), "\(id) held back")
            XCTAssertFalse(SpeciesInfo.pages(includingSpecial: true).contains(id), "\(id) held back")
            XCTAssertFalse(SpeciesInfo.of(id).isSpecial, "\(id)")
            XCTAssertTrue(id == JellyRoster.tigerID || id == JellyRoster.titaniumID || ParkPool.all().allSatisfy { $0.species != id }, "no park visitor of \(id)")
        }
        XCTAssertEqual(held.count + SpringLineup.onSale.count, JellyRoster.knownCount, "every look is on sale or held back")
        XCTAssertFalse(SpeciesInfo.special.contains(7), "Tiger is held back"); XCTAssertTrue(SpeciesInfo.special.contains(8), "Berry is on sale (a Classic)")
        XCTAssertEqual(SpeciesInfo.pages(includingSpecial: false), [0, 1, 3, 2])
    }

    /// economy-r1: a save that ALREADY owns a held-back look keeps it: it loads, shows its own info, sits at home and in Camp.
    func testASaveThatOwnsAHeldBackLookKeepsIt() {
        let d = suite()
        JellyRoster.save([0, 14, 15], to: d)
        XCTAssertEqual(JellyRoster.savedIDs(d), [0, 14, 15])
        XCTAssertEqual(JellyRoster.launchIDs(d), [0, 14, 15], "loads at home")
        d.set([16, 9], forKey: JellyCamp.key)
        XCTAssertEqual(JellyCamp.saved(d), [16, 9], "and in Camp")
        for id in [14, 15, 16, 9] {
            XCTAssertEqual(SpeciesInfo.of(id).character, id)
            XCTAssertEqual(SpeciesInfo.of(id).name, JellyRoster.baseNames[id])
            XCTAssertEqual(JellyRoster.species(id), id)
            XCTAssertNotNil(JellyRoster.palette(id))
        }
    }

    func testOtherLineupIdsAreStillOfferedNowhere() {
        let pool = ParkPool.all()
        for id in 7...28 where !SpeciesInfo.launchSpecials.contains(id) && !Self.springSeven.contains(id) {
            XCTAssertFalse(SpeciesInfo.order.contains(id), "\(id)")
            XCTAssertFalse(SpeciesInfo.special.contains(id), "\(id)")
            XCTAssertFalse(SpeciesInfo.pages(includingSpecial: true).contains(id), "\(id)")
            XCTAssertFalse(SpeciesInfo.pages(includingSpecial: false).contains(id), "\(id)")
            XCTAssertFalse(SpeciesInfo.of(id).isSpecial, "\(id)")
            XCTAssertFalse(JellyRoster.defaultIDs.contains(id), "\(id)")
            XCTAssertTrue(id == JellyRoster.tigerID || id == JellyRoster.titaniumID || pool.allSatisfy { $0.species != id }, "no park visitor of \(id)")          // (Tiger and Titanium stay park visitors: 12-11 they left the sale list only)
        }
        XCTAssertEqual(JellyRoster.tigerID, 7); XCTAssertEqual(JellyRoster.berryID, 8)
    }

    // MARK: new game, adoption, save

    func testANewGameNeverStartsWithOpal() {
        let d = suite()
        XCTAssertFalse(JellyRoster.launchIDs(d).contains(opal))
        XCTAssertFalse(JellyRoster.savedIDs(d).contains(opal))
        for n in 1...3 { XCTAssertFalse(JellyRoster.sanitised(Array(0..<n)).contains(opal)) }
        XCTAssertFalse(JellyRoster.sanitised([]).contains(opal))
    }

    func testAdoptingOpalPutsSpecies12InTheRosterAndSurvivesASaveRoundTripAndAnImport() throws {
        let d = suite()
        JellyRoster.save([0], to: d)
        let p = try XCTUnwrap(StartFlow.placeNew(species: opal, name: "Opal", variant: nil, traits: nil, first: false, d))
        XCTAssertEqual(p.destination, .home)
        XCTAssertEqual(p.id, opal, "the first Opal is its own instance id")
        XCTAssertEqual(JellyRoster.species(p.id), opal)
        XCTAssertEqual(JellyRoster.savedIDs(d), [0, opal])
        // a relaunch
        JellyRoster.speciesMap = [:]; JellyRoster.reloadSpecies(d)
        XCTAssertEqual(JellyRoster.savedIDs(d), [0, opal])
        XCTAssertEqual(JellyRoster.species(JellyRoster.savedIDs(d)[1]), opal)
        // a second Opal is an instance whose species is remembered (home holds three: it goes to the Camp)
        JellyRoster.save([0, 1, opal], to: d)
        let p2 = try XCTUnwrap(StartFlow.placeNew(species: opal, name: "Opal 2", variant: nil, traits: nil, first: false, d))
        XCTAssertEqual(p2.destination, .camp)
        XCTAssertGreaterThanOrEqual(p2.id, JellyRoster.firstInstanceID)
        JellyRoster.speciesMap = [:]; JellyRoster.reloadSpecies(d)
        XCTAssertEqual(JellyRoster.species(p2.id), opal)
        // an import (an old save's room) leaves the roster, and so the Opal, alone
        let report = ImportSave.merge(old: [:], into: d)
        XCTAssertTrue(report.applied)
        XCTAssertEqual(JellyRoster.savedIDs(d), [0, 1, opal])
    }

    // MARK: the park, rivals, guests: never without one owned

    func testParkCastNeverHasOpalWithoutOneOwned() {
        let pool = ParkPool.all(reserved: ParkBook.reservedNames())
        XCTAssertTrue(pool.allSatisfy { $0.species != opal }, "no Opal visitor exists: the park shows only the player's own Opal (Teddy / Pearl / Panda keep their six)")
        XCTAssertEqual(pool.count, ParkTuning.fullPoolSize)
        XCTAssertTrue(pool.filter { $0.species == nil }.allSatisfy { [0, 1, 2, 3].contains($0.kind) })
        for unlocked: Set<Int> in [[], [4, 5, 6], [7, 8, 9, 11, 13]] {
            for seed in 0..<600 {
                var rng = SplitMix(s: UInt64(seed) &* 0x9E37_79B9 &+ 7)
                let cast = ParkPool.pickCast(from: pool, count: 1 + seed % 4, characters: [0, 1], now: 1_000_000, household: [0], unlocked: unlocked, using: &rng)
                XCTAssertFalse(cast.contains { $0.species == opal }, "Opal came without being owned")
            }
        }
        // what the park counts as unlocked
        let d = suite()
        XCTAssertFalse(GameCare.parkUnlockedSpecials(owned: [0, 1, 4], defaults: d).contains(opal))
        XCTAssertTrue(GameCare.parkUnlockedSpecials(owned: [opal], defaults: d).contains(opal))
    }

    func testGuestCafeVolleyPoolsHoldNoOpal() {
        // the guest / café-regular / volley friend pools all filter on `species == nil` (the special visitors are park-only): none of them can be Opal
        let classic = ParkPool.all().filter { $0.species == nil }
        XCTAssertFalse(classic.isEmpty)
        XCTAssertTrue(classic.allSatisfy { $0.kind <= 3 })
        XCTAssertFalse(LocalRivalSource.hues.isEmpty, "a race rival is a pastel tint on a borrowed body, never a species")
    }

    // MARK: tables

    func testEverySpeciesIndexedTableHasAnEntryForOpal() {
        XCTAssertEqual(JellyRoster.baseNames.count, JellyRoster.knownCount)
        XCTAssertEqual(JellyRoster.baseNames[opal], "Opal")
        XCTAssertEqual(JellyRoster.names.count, JellyRoster.knownCount)
        XCTAssertNotNil(JellyRoster.palette(opal)); XCTAssertEqual(JellyRoster.feature(opal), .none)
        XCTAssertEqual(JellyRoster.tint(opal), GradientLook.Opal.swatch)
        XCTAssertEqual(SpeciesInfo.all.filter { $0.character == opal }.count, 1)
        XCTAssertEqual(SpeciesInfo.of(opal).defaultName, "Opal")
        XCTAssertEqual(JellyCandidates.baseJars(opal), SpeciesInfo.of(opal).traits)
        XCTAssertEqual(JellyCandidates.lovedSnack(opal), "popsicle")
        // widget, Shortcuts / Siri, accessibility
        XCTAssertEqual(WidgetBridge.colorName(opal), "opal"); XCTAssertEqual(WidgetBridge.character(ofColor: "opal"), opal)
        XCTAssertEqual(JelbieRoster.colorName(opal), "opal")
        XCTAssertTrue(JelbieA11yText.label(name: "Glim", character: opal).hasPrefix("Glim, pearly pastel"))
        // voice name, the voice set, the sleep mask, the naming chips
        XCTAssertEqual(JellyNameRoster.name(opal)?.base, "opal")
        XCTAssertFalse(JellyVoiceSet.file(character: opal, .happy).isEmpty)
        XCTAssertFalse(JellyVoiceSet.snoreFile(character: opal, roll: 0.5).isEmpty)
        XCTAssertEqual(EyeMaskModel.maskIndex(opal), 9)
        XCTAssertEqual(NameIdeas.ideas(species: opal, index: 1, taken: []).count, 3)
        XCTAssertEqual(NameIdeas.ideas(species: opal, index: 0, taken: ["Opal"]).count, 3)
        XCTAssertTrue(NameIdeas.pool[opal]!.allSatisfy { $0.count <= 12 })
        // preview scratch ids
        XCTAssertEqual(JellyRoster.species(JellyRoster.previewID(species: opal, slot: 1)), opal)
        // every id resolves in the widget tables and has an accessibility line, so nothing falls back to a wrong species
        for id in 0..<JellyRoster.knownCount {
            XCTAssertFalse(JelbieA11yText.description(character: id).isEmpty, "\(id)")
            XCTAssertEqual(WidgetBridge.character(ofColor: WidgetBridge.colorName(id)), id, "\(id)")
            XCTAssertEqual(JelbieRoster.colorName(id), WidgetBridge.colorName(id), "\(id)")
        }
    }
}
