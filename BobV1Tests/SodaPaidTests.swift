//
//  SodaPaidTests.swift
//  soda-paid-r1 (owner: "make soda cost money from the store. Only water is always free and water gives no power up."): soda is a Shop drink at 8
//  coins with the Zoomies perk, used from the bag; water stays free, unlimited and perk-less; the picker lists soda only when one is owned.
//

import XCTest
@testable import BobV1

@MainActor
final class SodaPaidTests: XCTestCase {
    func testSodaIsSoldAtEightAndGrantsZoomies() throws {
        let item = try XCTUnwrap(StoreCatalog.item("soda"))
        XCTAssertEqual(item.price, 8); XCTAssertEqual(item.kind, .drink); XCTAssertEqual(item.food, "soda"); XCTAssertEqual(item.perk, .zoomies)
        XCTAssertTrue(ShopTab.drinks.kinds.contains(.drink))
        XCTAssertTrue(Consumables.soda.stored); XCTAssertEqual(Consumables.soda.storeID, "soda"); XCTAssertEqual(Consumables.soda.perk, .zoomies)
        let care = GameCare()
        care.store.grant("soda", 1)
        care.servingCharged = false
        for _ in 0..<DiningTiming.bitesPerServing { care.ate(jelly: 0, Consumables.soda, pieces: 1) }
        XCTAssertTrue(care.jelly(0)?.perks.isActive(.zoomies) ?? false, "drinking soda starts Zoomies")
        XCTAssertEqual(care.store.count("soda"), 0, "one soda is used from the bag")
    }

    func testWaterIsFreeUnlimitedAndHasNoPerk() {
        XCTAssertFalse(Consumables.water.stored); XCTAssertNil(Consumables.water.perk); XCTAssertTrue(Consumables.water.condition.isEmpty)
        XCTAssertNil(StoreCatalog.item(forFood: "water"))
        XCTAssertEqual(Consumables.drinks.map(\.id), ["water"])
        let care = GameCare()
        XCTAssertTrue(care.drinkIsAvailable("water"))
        let before = care.jelly(0)?.perks.active ?? []
        for _ in 0..<DiningTiming.bitesPerServing { care.ate(jelly: 0, Consumables.water, pieces: 1) }
        XCTAssertEqual(care.jelly(0)?.perks.active ?? [], before, "water gives no power-up")
    }

    func testPickerWithoutSodaListsOnlyWaterThenWithSoda() {
        let care = GameCare()
        XCTAssertEqual(care.drinkChoices.map(\.id), ["water"])
        XCTAssertFalse(care.drinkIsAvailable("soda"))
        care.drink("soda")
        XCTAssertFalse(care.trayOut, "no soda in the bag: nothing is served")
        care.store.grant("soda", 1)
        XCTAssertEqual(care.drinkChoices.map(\.id), ["water", "soda"])
        XCTAssertTrue(care.drinkIsAvailable("soda"))
    }

    /// drink-water-r1: the Drink picker always offers Water, first, free and perk-less, with zero sodas owned; owned sodas follow it.
    func testDrinkOptionsAlwaysIncludeWaterFirst() {
        let care = GameCare()
        XCTAssertEqual(care.store.count("soda"), 0)
        XCTAssertEqual(care.drinkChoices.first?.id, "water", "Water is listed first with no soda owned")
        XCTAssertFalse(care.drinkChoices.isEmpty)
        care.store.grant("soda", 2)
        XCTAssertEqual(care.drinkChoices.first?.id, "water", "Water stays first when sodas are owned")
        XCTAssertTrue(care.drinkChoices.map(\.id).contains("soda"))
        XCTAssertNil(Consumables.water.perk, "Water gives no power-up")
    }

    func testOldSaveWithSodaPreferredFallsBackToWater() {
        let care = GameCare()
        care.store.grant("soda", 1); care.drink("soda")          // soda is the remembered choice ...
        XCTAssertEqual(care.selectedDrinkID, "soda")
        _ = care.store.use("soda")          // ... and the bag has none now (an old save that still prefers it)
        XCTAssertFalse(care.drinkIsAvailable("soda"))
        XCTAssertEqual(care.drinkChoices.map(\.id), ["water"], "the picker is never empty")
        XCTAssertEqual(GameCare().selectedDrinkID, "water", "a fresh care starts on water")
        XCTAssertEqual(Consumables.with(id: "soda")?.name, "Soda", "a favourite 'soda' still has a name")
        XCTAssertEqual(AICatalogRegistry.foodAliases["soda"], ["pop", "fizzy"])
    }

    func testVoiceCatalogHidesUnownedSoda() {
        let care = GameCare()
        let none = AICatalogRegistry.catalog(jellies: [(0, "Bob")], store: care.store)
        XCTAssertFalse(none.items.contains { $0.id == "soda" })
        care.store.grant("soda", 1)
        XCTAssertTrue(AICatalogRegistry.catalog(jellies: [(0, "Bob")], store: care.store).items.contains { $0.id == "soda" })
    }
}
