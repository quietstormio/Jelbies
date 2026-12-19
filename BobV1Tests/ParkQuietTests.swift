//
//  ParkQuietTests.swift
//  Owner 12-18 (third time asked): "it doesn't have to be a full park every time. Some time it can just be one other or two or none". Guards the visitor count: over 500 seeded
//  visits per roster size the park is sometimes quiet (nobody else), usually one or two, a full park only now and then, and the average stays low. Runs the real planner
//  (`ParkBook.planVisit`, which `startPark` calls) on a fresh save, so nothing downstream tops the count back up.
//

import XCTest
@testable import BobV1

@MainActor
final class ParkQuietTests: XCTestCase {
    private func freshBook() -> ParkBook {
        let name = "ParkQuietTests-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return ParkBook(defaults: d)
    }

    func testVisitorCountVariesForEveryRosterSize() {
        for player in 1...3 {
            let book = freshBook(), room = ParkTuning.maxTotal - player
            var hist = [Int: Int](), prevEqual = 0, prev = -1
            let n = 600
            for _ in 0..<n {
                let cast = book.planVisit(playerCount: player, characters: Array(0..<player), now: 1_000_000)
                hist[cast.count, default: 0] += 1
                XCTAssertLessThanOrEqual(cast.count, room, "never more than five bodies")
                XCTAssertEqual(Set(cast.map(\.id)).count, cast.count)
                if cast.count == prev { prevEqual += 1 }
                prev = cast.count
            }
            let mean = Double(hist.reduce(0) { $0 + $1.key * $1.value }) / Double(n)
            XCTAssertGreaterThan(hist[0] ?? 0, 0, "player \(player): a quiet park happens: \(hist)")
            XCTAssertLessThan(hist[room] ?? 0, n, "player \(player): not every visit is full: \(hist)")
            XCTAssertLessThan(Double(hist[room] ?? 0) / Double(n), 0.5, "a full park is only now and then: \(hist)")
            XCTAssertLessThanOrEqual(mean, 2.3, "player \(player): mean visitors \(mean): \(hist)")
            XCTAssertLessThan(prevEqual, n * 9 / 10, "no hidden pattern, but not a stuck count either")
            XCTAssertTrue(hist.keys.contains(1) && hist.keys.contains(room), "\(hist)")
        }
    }

    func testTheSeededDrawHitsTheOwnersTargetWithOneBrought() {
        var rng = ParkVisitMixSeed(7)
        var hist = [Int: Int](); let n = 20_000
        for _ in 0..<n { hist[ParkVisit.visitorCount(playerCount: 1, using: &rng), default: 0] += 1 }
        let want = [0.12, 0.28, 0.28, 0.18, 0.14]
        for (k, w) in want.enumerated() { XCTAssertEqual(Double(hist[k] ?? 0) / Double(n), w, accuracy: 0.015, "\(hist)") }
    }

    func testEveryRosterSizeSeededFiveHundredVisits() {
        for player in 1...3 {
            var rng = ParkVisitMixSeed(UInt64(100 + player))
            var full = 0, zero = 0, total = 0
            let room = ParkTuning.maxTotal - player
            for _ in 0..<500 { let c = ParkVisit.visitorCount(playerCount: player, using: &rng); total += c; if c == room { full += 1 }; if c == 0 { zero += 1 } }
            XCTAssertGreaterThan(zero, 0); XCTAssertLessThan(full, 500); XCTAssertLessThanOrEqual(Double(total) / 500, 2.3)
        }
    }

    func testAQuietVisitIsAPlainEmptyCast() {
        // with nobody else the plan is an empty list and the state is still saved (nothing crashes, nobody is made up)
        var st = ParkVarietyState()
        var rng = ParkVisitMixSeed(3)
        var sawEmpty = false
        for _ in 0..<200 { if ParkVariety.plan(pool: ParkPool.all(reserved: ParkBook.reservedNames()), characters: [0], playerCount: 3, now: 1, state: &st, using: &rng).isEmpty { sawEmpty = true; XCTAssertTrue(st.last.isEmpty) } }
        XCTAssertTrue(sawEmpty)
    }
}

struct ParkVisitMixSeed: RandomNumberGenerator {
    var s: UInt64
    init(_ seed: UInt64) { s = seed &+ 0x9E37_79B9_7F4A_7C15 }
    mutating func next() -> UInt64 { s &+= 0x9E37_79B9_7F4A_7C15; var z = s; z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9; z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB; return z ^ (z >> 31) }
}
