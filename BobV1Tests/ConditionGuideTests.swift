//
//  ConditionGuideTests.swift
//  The Condition screen's words and lists (Show/ConditionGuide.swift): the foods that fill a jar (owned first, never empty for any of the five styles,
//  drinks too), the Glow wording, the "Today" tags and the meals that filled a jar. Display only.
//

import XCTest
@testable import BobV1

@MainActor
final class ConditionGuideTests: XCTestCase {
    func testEveryStyleHasFoodsToListWithAnEmptyBag() {
        for k in ConditionKey.allCases {
            let l = ConditionGuide.fillers(raising: k, count: { _ in 0 })
            XCTAssertFalse(l.isEmpty, "\(k.title) lists foods")
            XCTAssertLessThanOrEqual(l.count, 3, "an empty bag lists at most three Shop foods")
            for f in l {
                XCTAssertFalse(f.owned)
                XCTAssertGreaterThan(Consumables.with(id: f.item.food ?? "")?.condition[k] ?? 0, 0, "\(f.item.name) raises \(k.title)")
            }
        }
    }

    func testOwnedFoodsComeFirstThenAtMostThreeShopFoods() {
        for k in ConditionKey.allCases {
            let all = ConditionGuide.allFoods(raising: k)
            guard let own = all.last else { return XCTFail("\(k.title) has no food") }
            let l = ConditionGuide.fillers(raising: k, count: { $0 == own.item.id ? 2 : 0 })
            XCTAssertEqual(l.first?.item.id, own.item.id, "\(k.title): the owned food is first even when it gives the least")
            XCTAssertEqual(l.first?.count, 2)
            XCTAssertTrue(l.dropFirst().allSatisfy { !$0.owned })
            XCTAssertEqual(l.count, 1 + min(3, all.count - 1))
        }
        let everything = ConditionGuide.fillers(raising: .sweet, count: { _ in 1 })
        XCTAssertEqual(everything.count, ConditionGuide.allFoods(raising: .sweet).count, "every owned food is listed")
        XCTAssertTrue(everything.allSatisfy(\.owned))
    }

    func testDrinksFillJarsToo() {
        XCTAssertTrue(ConditionKey.allCases.contains { k in ConditionGuide.allFoods(raising: k).contains { $0.item.kind == .drink } }, "some drink raises a jar")
        for k in ConditionKey.allCases {
            let all = ConditionGuide.allFoods(raising: k)
            for drinkFirst in [true, false] {          // own only the drinks, then only the foods: owned come first, at most three Shop rows in all
                let owned = Set(all.filter { ($0.item.kind == .drink) == drinkFirst }.map(\.item.id))
                let l = ConditionGuide.fillers(raising: k, count: { owned.contains($0) ? 1 : 0 })
                XCTAssertEqual(l.prefix(owned.count).filter(\.owned).count, owned.count, "\(k.title): owned rows first")
                XCTAssertTrue(l.dropFirst(owned.count).allSatisfy { !$0.owned })
                XCTAssertLessThanOrEqual(l.count - owned.count, 3, "\(k.title): at most three Shop rows in all")
                XCTAssertEqual(l.contains { $0.owned && $0.isDrink }, drinkFirst && !owned.isEmpty, "\(k.title): the Drink button shows only with an owned drink")
            }
        }
    }

    func testGlowWordsMapZeroToFive() {
        XCTAssertEqual((0...5).map { ConditionGuide.glowWord(of5: $0) }, ["none", "a little", "a little", "a little", "full", "full"])
        XCTAssertEqual(ConditionGuide.glowWord(0), "none")
        XCTAssertEqual(ConditionGuide.glowWord(1), "full")
        XCTAssertEqual(ConditionGuide.glowWord(0.5), "a little")
    }

    func testTodayJarsAndLine() {
        for ord in 0..<5 {
            let th = ShowSchedule.theme(ordinal: ord)
            XCTAssertEqual(WearTag.jarOrder.filter { ConditionGuide.isTodays($0, theme: th) }.count, 2)
            XCTAssertTrue(ConditionGuide.isTodays(th.main, theme: th)); XCTAssertTrue(ConditionGuide.isTodays(th.friend, theme: th))
            XCTAssertEqual(ConditionGuide.todayLine(th), "Today's show: \(th.title) — \(th.main.title) and \(th.friend.title) count most")
        }
        XCTAssertFalse(ConditionGuide.isTodays(.cute, theme: nil))
    }

    func testMealsThatFilledAJar() {
        let ms = [MealEntry(food: "Sushi", at: 3, gains: [ConditionKey.cute.rawValue: 0.1, ConditionKey.sparkle.rawValue: 0.1]),
                  MealEntry(food: "Donut", at: 2, gains: [ConditionKey.sweet.rawValue: 0.14]),
                  MealEntry(food: "Taco", at: 1, gains: [:])]
        XCTAssertEqual(ConditionGuide.meals(filling: .sweet, in: ms).map(\.food), ["Donut"])
        XCTAssertEqual(ConditionGuide.meals(filling: .cute, in: ms).map(\.food), ["Sushi"])
        XCTAssertTrue(ConditionGuide.meals(filling: .sporty, in: ms).isEmpty)
        XCTAssertEqual(ConditionGuide.styleLine(.sweet), "Sweet foods and drinks fill this jar.")
        XCTAssertEqual(ConditionGuide.rivalsLine(.lagoon), "Fill past the gold line to keep up with the Lagoon rivals.")
    }
}

/// show-ready-r1: one serving moves the Food bar visibly (the listed gains are scaled by `ConditionTuning.mealScale`).
@MainActor
final class MealGainScaleTests: XCTestCase {
    private func shown(_ food: Consumable, key: ConditionKey) -> (before: Int, after: Int) {
        let r = DiningJellyTests.Room(count: 1)
        DiningJellyTests.keep.append(r.care); DiningJellyTests.keep.append(contentsOf: r.actors)
        let id = r.care.jellies[0].id
        let st = r.care.jelly(id)!.stats
        st.setCondition(key, 0.30)
        let before = ShowUI.pts(st.condition(key))
        r.care.ate(jelly: id, food, pieces: DiningTiming.bitesPerServing)
        return (before, ShowUI.pts(st.condition(key)))
    }
    func testFriesAndMatchingFoodMoveTheBar() {
        let fries = shown(Consumables.fries, key: .cool), friesSporty = shown(Consumables.fries, key: .sporty)
        let nuggets = shown(Consumables.nuggets, key: .sporty), taco = shown(Consumables.taco, key: .sporty)
        Swift.print("[MealGain] fries cool \(fries.before)->\(fries.after), fries sporty \(friesSporty.before)->\(friesSporty.after), nuggets sporty \(nuggets.before)->\(nuggets.after), taco sporty \(taco.before)->\(taco.after)")
        XCTAssertEqual(fries.after - fries.before, 25)
        XCTAssertEqual(friesSporty.after - friesSporty.before, 13, accuracy: 1)
        XCTAssertEqual(nuggets.after - nuggets.before, 30)
        XCTAssertEqual(taco.after - taco.before, 25)
        // a matching serving is ~+25..30: four of them fill a jar from 0.3
        XCTAssertGreaterThanOrEqual(0.3 + 3 * 0.12 * ConditionTuning.mealScale, 1)
    }
    /// shop-chips-r1: the number on a Shop chip is the number the jar gains from one serving (fries, nuggets, taco and a drink), and equals the Show bar's `ShowUI.pts`.
    func testShopChipNumbersEqualMeasuredJarGain() {
        XCTAssertEqual(SK.points(0.10 * ConditionTuning.mealScale), 25)
        for item in StoreCatalog.items where item.food != nil {
            for g in SK.foodGains(item) { XCTAssertEqual(SK.points(g.gain), max(1, ShowUI.pts(g.gain)), item.id) }
        }
        let drinks = StoreCatalog.items.filter { $0.kind == .drink && !SK.foodGains($0).isEmpty }
        XCTAssertFalse(drinks.isEmpty, "a drink with gains is covered")
        var items = ["fries", "nuggets", "taco"].compactMap { id in StoreCatalog.items.first { $0.food == id } }
        items.append(contentsOf: drinks.prefix(2))
        XCTAssertGreaterThanOrEqual(items.count, 4)
        var checked = 0
        for item in items {
            guard let food = item.food.flatMap({ Consumables.with(id: $0) }) else { XCTFail("no consumable for \(item.id)"); continue }
            for g in SK.foodGains(item) {
                let m = shown(food, key: g.key)
                Swift.print("[ShopChip] \(item.id) \(g.key.title) chip +\(SK.points(g.gain)) jar \(m.before)->\(m.after)")
                XCTAssertEqual(m.after - m.before, SK.points(g.gain), "\(item.id) \(g.key.title)")
                checked += 1
            }
        }
        XCTAssertGreaterThanOrEqual(checked, 6)
    }
    func testListedGainsShowTheScaledNumbers() {
        let top = ConditionGuide.allFoods(raising: .sporty).first
        XCTAssertEqual(top?.gain ?? 0, 0.12 * ConditionTuning.mealScale, accuracy: 0.001)
    }
}
