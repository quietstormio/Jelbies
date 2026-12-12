//
//  EverySpeciesCompleteTests.swift
//  NEVER MISS A SPECIES (owner standing rule): one loop over 0..<JellyRoster.knownCount. Every species has a name, an epithet, lore, a swatch colour, a Spring tab, a coin price tier and,
//  when it is not one of the four originals, a StoreKit product slug (Berry, never for sale, is the one exception). Also pins the Shinies order and the launch sale of Rose Gold 27 / Titanium 28,
//  and that a save made before they existed loads unchanged.
//

import XCTest
@testable import BobV1

@MainActor
final class EverySpeciesCompleteTests: XCTestCase {
    private var saved = false
    override func setUp() { saved = TestAllSpecies.enabled }
    override func tearDown() { TestAllSpecies.enabled = saved }

    func testEverySpeciesHasEverything() {
        for id in 0..<JellyRoster.knownCount {
            let tag = "species \(id)"
            XCTAssertFalse(JellyRoster.baseNames[id].isEmpty, "\(tag) name")
            let info = SpeciesInfo.of(id)
            XCTAssertEqual(info.character, id, "\(tag) has its own SpeciesInfo")
            XCTAssertFalse(info.epithet.isEmpty, "\(tag) epithet"); XCTAssertFalse(info.lore.isEmpty, "\(tag) lore")
            XCTAssertFalse(info.loves.isEmpty, "\(tag) favourite food"); XCTAssertEqual(info.traits.count, 5, "\(tag) traits")
            let sw = JellyRoster.tint(id); XCTAssertTrue(sw.x >= 0 && sw.x <= 1 && sw.y >= 0 && sw.y <= 1 && sw.z >= 0 && sw.z <= 1, "\(tag) swatch")
            if id >= 1 { XCTAssertNotEqual(SpeciesLook.of(id).dot, SpeciesLook.of(0).dot, "\(tag) page colours") }
            XCTAssertNotNil(SpeciesInfo.springLayout.first { $0.id == id }, "\(tag) tab")
            XCTAssertFalse(JelbieA11yText.description(character: id).isEmpty, "\(tag) accessibility text")
            XCTAssertNotNil(JellyCandidates.lovedSnack(id).flatMap { Consumables.with(id: $0) }, "\(tag) favourite food exists in the shop")
            if id >= JellyRoster.characterCount {
                let price = AdoptionPrice.tierCoins(for: id)
                XCTAssertTrue([600, 2000, 3000, 4000].contains(price), "\(tag) price \(price)")
                XCTAssertNotNil(SpringProducts.productID(for: id), "\(tag) product")
            }
            if id >= 4 { XCTAssertEqual(NameIdeas.pool[id]?.isEmpty, false, "\(tag) name ideas") }
        }
        XCTAssertEqual(WidgetBridge.colorName(JellyRoster.roseGoldID), "rosegold"); XCTAssertEqual(WidgetBridge.colorName(JellyRoster.titaniumID), "titanium")
        for id in 0..<JellyRoster.knownCount { XCTAssertEqual(WidgetBridge.character(ofColor: WidgetBridge.colorName(id)), id, "widget colour name round trip \(id)") }
    }

    func testRoseGoldIsOnSaleAtLaunchInShiniesAndTitaniumIsHeldBack() {
        TestAllSpecies.enabled = false
        let shinies = SpeciesInfo.special.filter { SpeciesInfo.springTab(of: $0) == .shinies }
        XCTAssertEqual(shinies, [5, 10, 27], "Pearl, Goldie, Rose Gold on sale in price order (Titanium, Silver and Penny are held back)")
        XCTAssertEqual(SpeciesInfo.springLayout.filter { $0.tab == .shinies }.map(\.id), [5, 10, 27, 11, 26, 28])
        XCTAssertEqual(AdoptionPrice.special(for: JellyRoster.roseGoldID), 4000)
        XCTAssertEqual(AdoptionPrice.tierCoins(for: JellyRoster.roseGoldID), 4000)
        for id in [JellyRoster.roseGoldID, JellyRoster.titaniumID] {
            XCTAssertEqual(SpringProducts.productID(for: id), "io.mgsllc.BobV1.special." + (id == 27 ? "rose-gold" : "titanium"))
            XCTAssertFalse(SpringProducts.bundleSpecies.contains(id), "the bundle stays the same eight")
        }
        XCTAssertFalse(SpeciesInfo.special.contains(JellyRoster.titaniumID))
        XCTAssertEqual(SpringProducts.bundleSpecies.count, 8)
    }

    func testASaveFromBeforeTheTwoLooksLoadsUnchanged() {
        let d = UserDefaults(suiteName: "EverySpeciesCompleteTests")!
        d.removePersistentDomain(forName: "EverySpeciesCompleteTests")
        d.set([0, 10, 26], forKey: JellyRoster.rosterKey)
        d.set(Array(JellyRoster.baseNames.prefix(27)).enumerated().map { $0.offset == 10 ? "Sunny" : "" }, forKey: JellyRoster.namesKey)          // a 27-entry names list
        XCTAssertEqual(JellyRoster.launchIDs(d), [0, 10, 26])
        let names = JellyRoster.loadNames(d)
        XCTAssertEqual(names.count, 29)
        XCTAssertEqual(names[10], "Sunny"); XCTAssertEqual(names[27], "Rose Gold"); XCTAssertEqual(names[28], "Titanium")
        d.removePersistentDomain(forName: "EverySpeciesCompleteTests")
    }

    func testTheTwoNewMovesAreTheirOwnKindsWithTheSharedClips() {
        XCTAssertEqual(SpeciesInfo.of(27).moves.first?.move, .idle(.roseGleam))
        XCTAssertEqual(SpeciesInfo.of(28).moves.first?.move, .idle(.titaniumShine))
        XCTAssertEqual(SigMoveSound.clip(kind: .roseGleam, species: 27)?.sfx, SigMoveSound.clip(kind: .goldenGleam, species: 10)?.sfx)
        XCTAssertEqual(SigMoveSound.clip(kind: .titaniumShine, species: 28)?.sfx, SigMoveSound.clip(kind: .mirrorShine, species: 11)?.sfx)
    }
}
