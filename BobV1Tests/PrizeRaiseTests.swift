//
//  PrizeRaiseTests.swift
//  Every competition prize is 15% higher (owner 2026-12-01), rounded to the nearest 5: a few known values from each game.
//

import XCTest
@testable import BobV1

final class PrizeRaiseTests: XCTestCase {
    func testKnownPrizes() {
        XCTAssertEqual(RaceTuning.drops(place: 1, tier: .puddle), 305)       // was 265
        XCTAssertEqual(RaceTuning.drops(place: 3, tier: .tsunami), 270)      // was 235
        XCTAssertEqual([1, 2, 3].map { RaceTuning.drops(place: $0, tier: .whirlpool) }, [1100, 610, 330])      // the sixth course (a chosen table, not 15% of an old one)
        XCTAssertEqual(ShowRank.puddle.drops(place: 1), 605)                 // was 525
        XCTAssertEqual(ShowRank.ocean.drops(place: 2), 760)                  // was 660
        XCTAssertEqual(VolleyTuning.drops(win: true, tier: VolleyTier.allCases[0]), 305)    // was 265
        XCTAssertEqual(VolleyTuning.drops(win: false, tier: VolleyTier.allCases[3]), 135)   // was 235, then 270; halved 12-19 so losing is not a coin farm
    }
    func testEveryPrizeIsFifteenPercentRoundedToFive() {
        func raised(_ v: Int) -> Int { Int((Double(v) * 1.15 / 5).rounded(.toNearestOrAwayFromZero)) * 5 }
        let old = ["race": [[265, 145, 80], [370, 200, 105], [525, 290, 160], [630, 345, 190], [790, 440, 235]]]
        for (t, row) in zip(CourseTier.allCases, old["race"]!) { for p in 1...3 { XCTAssertEqual(RaceTuning.drops(place: p, tier: t), raised(row[p - 1])) } }
        let showOld: [ShowRank: [Int]] = [.puddle: [525, 295, 160, 65], .pond: [840, 460, 250, 105], .lagoon: [1105, 605, 330, 140], .ocean: [1180, 660, 355, 140]]
        for (r, row) in showOld { for p in 1...4 { XCTAssertEqual(r.drops(place: p), raised(row[p - 1])) } }
        let w = [265, 420, 580, 790]
        for t in VolleyTier.allCases { XCTAssertEqual(VolleyTuning.drops(win: true, tier: t), raised(w[t.index])); XCTAssertEqual(VolleyTuning.drops(win: false, tier: t), [45, 70, 100, 135][t.index]) }      // losses halved 12-19 (was the 15% raise: 90 / 145 / 200 / 270)
    }
}
