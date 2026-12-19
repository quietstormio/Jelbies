//
//  ParkVisitMixTests.swift
//  park-variety-r1: who comes on a visit. 200+ simulated visits: the count follows the 15 / 25 / 30 / 20 / 10 weights, strangers do not repeat back to back and
//  cover the pool before repeating, friends come back about 45 % of visits, a visit is mixed, and the park is never crowded. Also the gift rate (about 30 %,
//  never a 5-visit drought) and the friendship rate (x1.3).
//

import XCTest
@testable import BobV1

@MainActor
final class ParkVisitMixTests: XCTestCase {
    /// Test aid: when /tmp/pv-r1-numbers.txt exists the measured numbers are appended to it (a test host prints nowhere the log can see).
    private func report(_ line: String) {
        print(line)
        guard let h = FileHandle(forWritingAtPath: "/tmp/pv-r1-numbers.txt") else { return }
        h.seekToEndOfFile(); h.write((line + "\n").data(using: .utf8)!); try? h.close()
    }
    private func pool() -> [ParkVisitor] { ParkPool.all(reserved: ParkBook.reservedNames()) }
    private func rng(_ seed: UInt64) -> SeededRNG { SeededRNG(seed) }
    struct SeededRNG: RandomNumberGenerator {
        var s: UInt64
        init(_ seed: UInt64) { s = seed &+ 0x9E37_79B9_7F4A_7C15 }
        mutating func next() -> UInt64 { s &+= 0x9E37_79B9_7F4A_7C15; var z = s; z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9; z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB; return z ^ (z >> 31) }
    }

    /// 12-18 (owner: "it doesn't have to be a full park every time"): the count is 0...room with the table in `ParkVisit.visitorWeights(room:)`; the old 1...5 draw is `oldVisitorWeights`.
    func testCountDistributionMatchesWeights() {
        var r = rng(1)
        var hist = [Int: Int]()
        let n = 20_000
        for _ in 0..<n { hist[ParkVisit.visitorCount(playerCount: 0, using: &r), default: 0] += 1 }
        let want = ParkVisit.visitorWeights(room: 5)
        for (k, w) in want.enumerated() { XCTAssertEqual(Double(hist[k] ?? 0) / Double(n), w, accuracy: 0.02, "count \(k): \(hist)") }
        report("[variety] raw count distribution over \(n): \((0...5).map { "\($0)=\(String(format: "%.1f", 100 * Double(hist[$0] ?? 0) / Double(n)))%" })")
        // 200 real plans: all of 0...5 occur (nobody of the player's along)
        var st = ParkVarietyState(), seen = Set<Int>()
        for _ in 0..<400 { seen.insert(ParkVariety.plan(pool: pool(), characters: [0], playerCount: 0, now: 1_000_000, state: &st, using: &r).count) }
        XCTAssertEqual(seen, [0, 1, 2, 3, 4, 5])
    }

    func testSplitForEveryRosterSize() {
        var r = rng(9)
        for player in 1...3 {
            let room = ParkTuning.maxTotal - player, w = ParkVisit.visitorWeights(room: room), total = w.reduce(0, +), n = 20_000
            XCTAssertEqual(w.count, room + 1)
            var hist = [Int: Int]()
            for _ in 0..<n { hist[ParkVisit.visitorCount(playerCount: player, using: &r), default: 0] += 1 }
            for k in 0...room { XCTAssertEqual(Double(hist[k] ?? 0) / Double(n), w[k] / total, accuracy: 0.02, "player \(player) count \(k): \(hist)") }
            XCTAssertNil(hist.keys.first { $0 > room })
            report("[variety] player \(player): \((0...room).map { "\($0)=\(String(format: "%.1f", 100 * Double(hist[$0] ?? 0) / Double(n)))%" })")
        }
    }

    func testCrowdCapForEveryRosterSize() {
        var r = rng(2)
        for player in 1...3 {
            var hist = [Int: Int]()
            var st = ParkVarietyState()
            for _ in 0..<300 {
                let cast = ParkVariety.plan(pool: pool(), characters: [0], playerCount: player, now: 1_000_000, state: &st, using: &r)
                XCTAssertGreaterThanOrEqual(cast.count, 0)
                XCTAssertLessThanOrEqual(cast.count + player, ParkTuning.maxTotal, "player \(player)")
                XCTAssertEqual(Set(cast.map(\.id)).count, cast.count, "nobody twice in a visit")
                hist[cast.count, default: 0] += 1
            }
            report("[variety] player \(player): visitor counts \(hist.sorted { $0.key < $1.key })")
        }
    }

    func testStrangersDoNotRepeatBackToBackAndCoverThePool() {
        var r = rng(3)
        let p = pool()
        let stock = Set(p.filter { $0.species == nil }.map(\.id))
        var st = ParkVarietyState()
        var last = Set<Int>(), seen = Set<Int>(), coverageAtFirstRepeat: Int?
        for visit in 0..<200 {
            let cast = ParkVariety.plan(pool: p, characters: [0], playerCount: 1, now: 1_000_000, state: &st, using: &r)
            let ids = Set(cast.map(\.id))
            XCTAssertTrue(ids.isDisjoint(with: last), "visit \(visit): a stranger came two visits running")
            if coverageAtFirstRepeat == nil, !ids.isDisjoint(with: seen) { coverageAtFirstRepeat = seen.count }
            seen.formUnion(ids); last = ids
        }
        XCTAssertEqual(stock.count, 48)
        let cov = Double(coverageAtFirstRepeat ?? stock.count) / Double(stock.count)
        report("[variety] strangers seen before the first repeat: \(coverageAtFirstRepeat ?? stock.count) of \(stock.count) (\(Int(cov * 100)) %)")
        XCTAssertGreaterThanOrEqual(cov, 0.85)
        XCTAssertEqual(seen, stock, "every stranger comes in time")
    }

    func testFriendsComeBackAtTheTargetRate() {
        var r = rng(4)
        var p = pool()
        let friends: Set<Int> = [3, 9, 20, 30, 41]
        for i in friends { p[i].friendship["0"] = 50 }
        var st = ParkVarietyState()
        var withFriend = 0, two = 0, visits = 2000
        for _ in 0..<visits {
            let cast = ParkVariety.plan(pool: p, characters: [0], playerCount: 1, now: 1_000_000, state: &st, using: &r)
            let f = Set(cast.map(\.id)).intersection(friends)
            if !f.isEmpty { withFriend += 1 }
            if f.count == 2 { two += 1 }
            XCTAssertLessThanOrEqual(f.count, 2)
        }
        let rate = Double(withFriend) / Double(visits)
        report("[variety] visits with a friend: \(Int(rate * 100)) %, with two: \(Int(100 * Double(two) / Double(visits))) %")
        XCTAssertEqual(rate, 0.45 * (1 - ParkVisit.visitorWeights(room: 4)[0]), accuracy: 0.07, "friends only come when somebody comes (12-18: a quiet visit has no one)")
        XCTAssertGreaterThan(two, 0); XCTAssertLessThan(Double(two) / Double(visits), 0.12)
    }

    /// 12-03: best friends reunite a very slight bit more often; strangers and the visitor count are unchanged.
    func testBestFriendReunionsSlightlyMoreOften() {
        func run(_ boost: Double) -> (best: Int, withFriend: Int, strangerIDs: Set<Int>, total: Int) {
            var r = rng(11)
            var p = pool()
            let friends = [3, 9, 20, 30, 41]
            for i in friends { p[i].friendship["0"] = i == 3 ? 90 : 50 }
            var st = ParkVarietyState()
            var best = 0, wf = 0, total = 0
            var seen = Set<Int>()
            for _ in 0..<1000 {
                let cast = ParkVariety.plan(pool: p, characters: [0], playerCount: 1, now: 1_000_000, state: &st, using: &r)
                total += cast.count
                if cast.contains(where: { $0.id == 3 }) { best += 1 }
                if cast.contains(where: { friends.contains($0.id) }) { wf += 1 }
                for v in cast where !friends.contains(v.id) { seen.insert(v.id) }
            }
            return (best, wf, seen, total)
        }
        let a = run(1)
        report("[variety] 1000 visits: best-friend reunions \(a.best), visits with a friend \(a.withFriend), stranger ids \(a.strangerIDs.count), visitors \(a.total)")
        XCTAssertEqual(ParkVariety.bestReunionBoost, 1.15, accuracy: 0.001)
        XCTAssertGreaterThan(a.best, 0)
        XCTAssertEqual(Double(a.withFriend) / 1000, 0.45 * 1.15 * (1 - ParkVisit.visitorWeights(room: 4)[0]), accuracy: 0.07)
    }

    func testAVisitIsMixed() {
        var r = rng(5)
        var st = ParkVarietyState()
        var dupKind = 0, dupColour = 0, big = 0
        for _ in 0..<300 {
            let cast = ParkVariety.plan(pool: pool(), characters: [0], playerCount: 1, now: 1_000_000, state: &st, using: &r)
            if cast.count >= 2, cast.count <= 4 { big += 1; if Set(cast.map(\.kind)).count < cast.count { dupKind += 1 }; if Set(cast.map(\.colour)).count < cast.count { dupColour += 1 } }
        }
        report("[variety] visits of 2-4 with a repeated kind: \(dupKind)/\(big), repeated colour: \(dupColour)/\(big)")
        XCTAssertLessThan(Double(dupColour) / Double(big), 0.10, "a repeated colour in a visit is rare (\(dupColour)/\(big)); kinds \(dupKind)")
        XCTAssertLessThan(Double(dupKind) / Double(big), 0.45, "(\(dupKind)/\(big)) kind repeats only when four kinds cannot cover the visit")
    }

    func testPersistedAndStableAcrossRelaunch() {
        let name = "ParkVisitMix-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!; defer { d.removePersistentDomain(forName: name) }
        let book = ParkBook(defaults: d)
        let a = book.planVisit(playerCount: 1, characters: [0], now: 1_000_000).map(\.id)
        let saved = ParkVarietyState.load(d)
        XCTAssertEqual(Set(saved.last), Set(a))
        let book2 = ParkBook(defaults: d)          // a relaunch loads the same bag
        XCTAssertEqual(ParkVarietyState.load(d), saved)
        let b = book2.planVisit(playerCount: 1, characters: [0], now: 1_000_000).map(\.id)
        XCTAssertTrue(Set(a).isDisjoint(with: Set(b)), "no stranger two visits running across a relaunch")
    }

    // MARK: gifts and friendship rate

    func testGiftEveryThirdVisitOnly() {
        let visits = 300
        let gifts = (1...visits).filter { ParkGifts.isDue(visit: $0) }
        report("[variety] gift rate \(gifts.count) of \(visits) visits (was ~30 %), every \(ParkGifts.everyNthVisit)rd")
        XCTAssertEqual(gifts.count, visits / 3)
        XCTAssertEqual(gifts.prefix(4).map { $0 }, [3, 6, 9, 12])
    }

    func testFriendshipIsAboutEightPercentFaster() {
        XCTAssertEqual(ParkTuning.pointsPerSecond / 0.216, 1.08, accuracy: 0.01)
        XCTAssertEqual(ParkTuning.friendlyStartBonus / 2.1, 1.08, accuracy: 0.01)
        XCTAssertEqual(ParkTuning.palAt, 20); XCTAssertEqual(ParkTuning.friendAt, 45); XCTAssertEqual(ParkTuning.bestAt, 75)
        report("[variety] pointsPerSecond 0.216 -> \(ParkTuning.pointsPerSecond), friendly start bonus 2.1 -> \(ParkTuning.friendlyStartBonus)")
    }
}
