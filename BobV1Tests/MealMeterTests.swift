//
//  MealMeterTests.swift
//  2026-11-29 "When they eat the meter isn't becoming full": a finished meal must leave the hunger meter full, for one diner and for three.
//

import XCTest
import simd
@testable import BobV1

@MainActor
final class MealMeterTests: XCTestCase {
    private var savedHour: Double?
    nonisolated(unsafe) static var keep: [AnyObject] = []
    override func setUp() { savedHour = DayClock.shared.forcedHour; DayClock.shared.forcedHour = 12 }          // (dining follows the real clock: pin noon)
    override func tearDown() { DayClock.shared.forcedHour = savedHour }

    /// Feeds berries to `count` Jelmiko who all start at `start` hunger (one tray, they eat together); returns each meter after the tray is gone.
    private func meal(count: Int, start: Float) -> [Float] {
        let r = DiningJellyTests.Room(count: count)
        Self.keep.append(r.care); Self.keep.append(contentsOf: r.actors)
        for a in r.actors { a.brain?.autonomy = false; a.profile?.needs.set(.hunger, start) }
        r.run(1)
        let c = r.care
        let before = (0..<count).map { r.level($0) }
        c.feed("berries", jelly: nil)
        r.run(60) { r.t > 3 && !c.trayOut && !c.groupActive }
        let after = (0..<count).map { r.level($0) }
        MotionLog.write("MEALMETER n=\(count) start=\(start) before=\(before) after=\(after)")
        XCTAssertFalse(c.trayOut, "the meal ended (n=\(count), start \(start))")
        return after
    }

    /// A finished meal leaves the hunger meter full for every diner, from every start that eats (Full >= 0.85 refuses): the old 0.3 per bite
    /// stopped at 0.85 from 0.25 (Hungry, 2 bites) and at 0.8 from 0.5 (Normal, 1 bite).
    func testFinishedMealFillsTheMeter() {
        for n in [1, 3] {
            for start in [Float(0.05), 0.25, 0.35, 0.5, 0.6, 0.8] {
                for (i, v) in meal(count: n, start: start).enumerated() {
                    XCTAssertGreaterThanOrEqual(v, 0.97, "n=\(n) diner \(i) from \(start): meter \(v) after the meal")
                }
            }
        }
    }

    func testEveryTierFinishesFullOnTheNumbers() {
        // the arithmetic behind it: the bites each tier takes, from the lowest level of that tier, reach 1
        for (t, lowest) in [(NeedTier.normal, NeedsTuning.normalFrom), (.hungry, NeedsTuning.famishedBelow), (.famished, 0)] {
            XCTAssertGreaterThanOrEqual(lowest + Float(MealAppetite.pieces(t)) * MealAppetite.gainPerPiece, 1, "\(t)")
        }
    }
}
