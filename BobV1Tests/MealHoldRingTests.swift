//
//  MealHoldRingTests.swift
//  stuck-meal-r1: the meal line-up's lane hold can make a ring of waits (0 waits for 1, 1 for 2, 2 for 0): nobody walks until `holdMax`. `DiningGroup.laneWaits` with `breakRings` ends it.
//

import XCTest
import simd
@testable import BobV1

@MainActor
final class MealHoldRingTests: XCTestCase {
    typealias V = SIMD2<Float>
    /// The three rings of the 780-meal soak, at full precision (floors and per-diner stands from the meal trace).
    static let cases: [(name: String, floors: [V], stands: [V])] = [
        ("c3P_s6_k26", [V(-0.114653036, 3.098785), V(-1.4495986, 2.5456614), V(-0.33755863, 1.6273577)], [V(-1.6, 0.099999994), V(-2.85, 1.1200001), V(-0.35000002, 1.1200001)]),
        ("c3P_s16_k11", [V(0.027519956, 2.835315), V(-1.185898, 3.6199439), V(0.10031924, 4.2784805)], [V(0.05000007, 2.3200004), V(-2.4499998, 2.3200004), V(-1.1999999, 1.3000003)]),
        ("hug_P_s3_k20_shortest_is_not_clearest", [V(-2.0465834, 0.499891), V(-1.3611526, 1.7719797), V(-0.60220677, 0.5423351)], [V(-1.4499999, 1.7200003), V(-0.19999997, 0.70000017), V(1.0500001, 1.7200003)]),
        ("c3L_s5_k6", [V(-0.67333573, -1.1144373), V(0.7689832, -1.0264488), V(-0.028376445, 0.17864142)], [V(-0.049999952, 0.52000004), V(2.45, 0.52000004), V(1.2, -0.5)]),
    ]

    func testTheThreeLoggedRingsAreRingsTodayAndNotWithTheFix() {
        for c in Self.cases {
            let today = DiningGroup.laneWaits(floors: c.floors, stands: c.stands, eligible: [0, 1, 2], breakRings: false)
            XCTAssertFalse(DiningGroup.lockedRing(today, floors: c.floors, stands: c.stands).isEmpty, "\(c.name): a ring today (\(today))")
            let fixed = DiningGroup.laneWaits(floors: c.floors, stands: c.stands, eligible: [0, 1, 2], breakRings: true)
            XCTAssertTrue(DiningGroup.lockedRing(fixed, floors: c.floors, stands: c.stands).isEmpty, "\(c.name): no ring with the fix (\(fixed))")
            // only one diner's list changed, and only by removing entries
            let changed = today.keys.filter { today[$0] != fixed[$0] }
            XCTAssertEqual(changed.count, 1, "\(c.name): one diner stops waiting (\(today) -> \(fixed))")
            for i in changed { XCTAssertTrue(Set(fixed[i] ?? []).isSubset(of: Set(today[i] ?? []))) }
            print("RING \(c.name) today \(today.sorted { $0.key < $1.key }) fixed \(fixed.sorted { $0.key < $1.key })")
        }
    }

    /// The ring diner sent first is the one with the clearest lane, not the shortest walk (the shortest walk alone sent a diner through a standing body).
    func testTheClearestLaneGoesFirst() {
        let c = Self.cases.first { $0.name.hasPrefix("hug_P_s3_k20") }!
        let today = DiningGroup.laneWaits(floors: c.floors, stands: c.stands, eligible: [0, 1, 2], breakRings: false)
        let fixed = DiningGroup.laneWaits(floors: c.floors, stands: c.stands, eligible: [0, 1, 2], breakRings: true)
        let freed = today.keys.filter { today[$0] != fixed[$0] }
        XCTAssertEqual(freed, [2], "diner 2 (walk 2.03, lane clearance 1.44) goes, not diner 0 (shortest walk 1.36, clearance 0.1): \(today) -> \(fixed)")
    }

    /// The predicted-clear release (Part 2b): a pure function of the positions.
    func testHoldClearAhead() {
        let d = DiningGroup.holdStartDelay
        // j walks straight away from i's lane: clear at once
        XCTAssertTrue(DiningGroup.holdClearAhead(iFloor: V(0, 3), iStand: V(0, 1), jFloor: V(1.6, 3), jStand: V(3, 1), jWalks: true, delay: d, margin: 0).clear)
        // j stands on i's lane (asleep / held): not clear
        XCTAssertFalse(DiningGroup.holdClearAhead(iFloor: V(0, 3), iStand: V(0, 1), jFloor: V(0.2, 2), jStand: V(3, 1), jWalks: false, delay: d, margin: 0).clear)
        // j crosses i's lane right in front of him: not clear
        XCTAssertFalse(DiningGroup.holdClearAhead(iFloor: V(0, 3), iStand: V(0, 1), jFloor: V(-3, 2), jStand: V(3, 2), jWalks: true, delay: d, margin: 0).clear)
        // j crossed long ago (nearly at his stand, far from i's lane)
        XCTAssertTrue(DiningGroup.holdClearAhead(iFloor: V(0, 3), iStand: V(0, 1), jFloor: V(2.9, 2), jStand: V(3, 2), jWalks: true, delay: d, margin: 0).clear)
        // a wider margin never turns a clear pair into a clearer one: monotone
        let a = DiningGroup.holdClearAhead(iFloor: V(0, 3), iStand: V(0, 1), jFloor: V(1.2, 2.5), jStand: V(3, 1), jWalks: true, delay: d, margin: 0)
        let b = DiningGroup.holdClearAhead(iFloor: V(0, 3), iStand: V(0, 1), jFloor: V(1.2, 2.5), jStand: V(3, 1), jWalks: true, delay: d, margin: 0.15)
        XCTAssertTrue(!b.clear || a.clear)
    }

    /// 10 000 seeded bunched triples: never a ring with the fix; identical to today whenever today has no ring.
    func testRandomTriples() {
        var g = SoakRNG(20261209)
        var rings = 0, same = 0
        let layouts: [[V]] = [[V(-1.6, 0.1), V(-2.85, 1.12), V(-0.35, 1.12)], [V(-1.2, 1.3), V(-2.45, 2.32), V(0.05, 2.32)], [V(1.2, -0.5), V(-0.05, 0.52), V(2.45, 0.52)]]
        for n in 0..<10_000 {
            let lay = layouts[n % layouts.count]
            var stands = lay; for i in 0..<3 { stands[i] += V(g.range(-0.15, 0.15), g.range(-0.15, 0.15)) }
            if g.chance(0.5) { stands.shuffle(using: &g.gen) }
            let centre = V(g.range(-2.5, 1.5), g.range(0.2, 4.0)), spread = g.range(0.4, 2.2)
            let floors = (0..<3).map { _ in centre + V(g.range(-spread, spread), g.range(-spread, spread)) }
            let eligible = g.chance(0.85) ? [0, 1, 2] : [0, 1, 2].filter { _ in g.chance(0.7) }
            let today = DiningGroup.laneWaits(floors: floors, stands: stands, eligible: eligible, breakRings: false)
            let fixed = DiningGroup.laneWaits(floors: floors, stands: stands, eligible: eligible, breakRings: true)
            XCTAssertTrue(DiningGroup.lockedRing(fixed, floors: floors, stands: stands).isEmpty, "triple \(n)")
            if DiningGroup.lockedRing(today, floors: floors, stands: stands).isEmpty { XCTAssertEqual(today, fixed, "triple \(n): no ring today, so identical"); same += 1 } else { rings += 1 }
        }
        print("RANDOM TRIPLES 10000: ring today \(rings), no ring (identical) \(same)")
        XCTAssertGreaterThan(rings, 50, "the generator must produce rings or the test proves nothing")
    }
}

/// A RandomNumberGenerator over `SoakRNG` for `shuffle`.
extension SoakRNG {
    var gen: SoakGen { get { SoakGen(rng: self) } set { self = newValue.rng } }
}
struct SoakGen: RandomNumberGenerator { var rng: SoakRNG; mutating func next() -> UInt64 { rng.next() } }
