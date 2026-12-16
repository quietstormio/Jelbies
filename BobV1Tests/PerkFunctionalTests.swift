//
//  PerkFunctionalTests.swift
//  Do the power-ups really work end to end? Bought food -> fed through the real meal flow (group tray, three Jelmiko together) -> the perk on THAT Jelmiko ->
//  the effect (Full Belly: hunger falls about half as fast; Bouncy: clearly more antics), per Jelmiko, surviving a relaunch. Berries (Tidy) and Pizza (Bouncy) too.
//

import XCTest
import simd
@testable import BobV1

@MainActor
final class PerkFunctionalTests: XCTestCase {
    nonisolated(unsafe) static var keep: [AnyObject] = []
    // (Bob's perks live in UserDefaults.standard, key JellyKeys.perks(0): every Room here would leave 4-6 h perks behind for later suites)
    override func setUp() { UserDefaults.standard.removeObject(forKey: JellyKeys.perks(0)) }
    override func tearDown() { UserDefaults.standard.removeObject(forKey: JellyKeys.perks(0)) }

    private func room(count: Int = 3) -> DiningJellyTests.Room {
        let r = DiningJellyTests.Room(count: count)
        Self.keep.append(r.care); Self.keep.append(contentsOf: r.actors)
        for a in r.actors { a.profile?.perks.clear(.fullBelly); a.profile?.perks.clear(.bouncy); a.profile?.perks.clear(.tidy) }
        return r
    }
    /// Feeds `id` from the bag to everyone through the real flow and runs until the tray is gone.
    private func feedAll(_ r: DiningJellyTests.Room, _ id: String) {
        for i in 0..<r.actors.count { r.care.needs(for: i).set(.hunger, 0.1) }
        r.run(1)
        let bag = r.care.store.count(id)
        r.care.feedSnack(id)
        let t0 = r.t
        r.run(180) { r.t > t0 + 3 && !r.care.trayOut }
        XCTAssertFalse(r.care.trayOut, "\(id): the meal ended")
        XCTAssertEqual(r.care.store.count(id), bag - 1, "\(id): a real meal happened (one serving used)")
    }

    // MARK: Full Belly

    func testAllThreeEatingNuggetsEachGetFullBellyAndItHalvesTheirHungerDrain() {
        let r = room()
        for i in 0..<3 { r.care.needs(for: i).set(.hunger, 0.1) }
        let bag0 = r.care.store.count("nuggets")
        feedAll(r, "nuggets")
        XCTAssertEqual(r.care.store.count("nuggets"), bag0 - 1, "one serving used")
        for i in 0..<3 { XCTAssertTrue(r.care.jelly(i)!.perks.isActive(.fullBelly), "Jelmiko \(i) has Full Belly") }
        // jelmiko 2 is the control: his perk is taken off again, 0 and 1 keep theirs
        r.care.jelly(2)!.perks.clear(.fullBelly)
        for i in 0..<3 { r.care.needs(for: i).set(.hunger, 1) }
        let t0 = r.t
        r.run(240)
        let secs = Double(r.t - t0)
        let drop = (0..<3).map { Double(1 - r.level($0)) }
        let expectedPlain = secs / (NeedsTuning.hoursToEmpty(.hunger) * 3600)
        print("[perkfunc] hunger drop over \(Int(secs)) s: with Full Belly \(drop[0]) / \(drop[1]), without \(drop[2]); plain model \(expectedPlain)")
        XCTAssertEqual(drop[2], expectedPlain, accuracy: expectedPlain * 0.15, "the control drains at the plain rate")
        for i in 0..<2 { XCTAssertEqual(drop[i] / drop[2], 0.5, accuracy: 0.08, "Jelmiko \(i): about half the hunger drop") }
    }

    func testFullBellyHalvesHungerInTheModel() {
        // (needs run in real time: 5 real minutes is the span)
        var out: [String: Float] = [:]
        for (name, drain) in [("plain", [1.0, 1, 1]), ("belly", [PerkTuning.fullBellyHunger, 1, 1])] {
            let n = BlobNeeds(persists: false)
            n.set(.hunger, 1)
            for _ in 0..<(5 * 60) { n.step(dt: 1, perkDrain: drain) }          // 5 real minutes
            out[name] = 1 - n.level(.hunger)
        }
        print("[perkfunc] 5 real minutes: plain drop \(out["plain"]!), full belly \(out["belly"]!)")
        XCTAssertEqual(out["belly"]! / out["plain"]!, 0.5, accuracy: 0.02)
    }

    func testFullBellyIsPerJelmikoAndSurvivesARelaunch() {
        let suite = UserDefaults(suiteName: "PerkFunc.\(UUID().uuidString)")!
        let a = GameCare(jellyCount: 3, persistent: true, defaults: suite)
        Self.keep.append(a)
        a.store.grant("nuggets", 3)
        a.servingCharged = false
        a.ate(jelly: 1, Consumables.nuggets, pieces: 3)
        XCTAssertTrue(a.jelly(1)!.perks.isActive(.fullBelly))
        XCTAssertFalse(a.jelly(0)!.perks.isActive(.fullBelly), "only the one who ate")
        XCTAssertFalse(a.jelly(2)!.perks.isActive(.fullBelly))
        let b = GameCare(jellyCount: 3, persistent: true, defaults: suite)          // the relaunch
        Self.keep.append(b)
        XCTAssertTrue(b.jelly(1)!.perks.isActive(.fullBelly), "still on after the relaunch")
        XCTAssertGreaterThan(b.jelly(1)!.perks.remaining(.fullBelly), PerkKind.fullBelly.duration - 60)
        XCTAssertFalse(b.jelly(0)!.perks.isActive(.fullBelly)); XCTAssertFalse(b.jelly(2)!.perks.isActive(.fullBelly))
        let c = PerkStore.load(defaults: suite, key: JellyKeys.perks(b.jelly(1)!.character))
        XCTAssertNotNil(c[.fullBelly])
        // slot 0 (Bob) keeps its perks under the un-suffixed key: the same model, loaded again
        let clock = PerkTests.Clock()
        let bob = JellyPerks(persists: true, defaults: suite, key: JellyKeys.perks(0), now: { clock.t })
        Self.keep.append(bob)
        bob.grant(.fullBelly)
        clock.advance(3600)
        let bob2 = JellyPerks(persists: true, defaults: suite, key: JellyKeys.perks(0), now: { clock.t })
        Self.keep.append(bob2)
        XCTAssertTrue(bob2.isActive(.fullBelly)); XCTAssertEqual(bob2.remaining(.fullBelly), PerkKind.fullBelly.duration - 3600, accuracy: 1)
        clock.advance(4 * 3600)
        XCTAssertFalse(JellyPerks(persists: true, defaults: suite, key: JellyKeys.perks(0), now: { clock.t }).isActive(.fullBelly), "and it ends on time")
    }

    // MARK: Bouncy

    func testAllThreeEatingFriesEachGetBouncyAndItReachesTheirBrains() {
        let r = room()
        feedAll(r, "fries")
        for (i, a) in r.actors.enumerated() {
            XCTAssertTrue(r.care.jelly(i)!.perks.isActive(.bouncy), "Jelmiko \(i) has Bouncy")
            XCTAssertTrue(a.brain!.perkFlags.bouncy, "the room's own tick already put it on his brain: \(i)")
            r.care.syncPerks(id: i, brain: a.brain!)
            XCTAssertTrue(a.brain!.perkFlags.bouncy, "his brain bounces: \(i)")
        }
        r.care.jelly(1)!.perks.clear(.bouncy)
        r.care.syncPerks(id: 1, brain: r.actors[1].brain!)
        XCTAssertFalse(r.actors[1].brain!.perkFlags.bouncy, "per Jelmiko: cleared on one only")
        XCTAssertTrue(r.actors[0].brain!.perkFlags.bouncy)
    }

    /// The shuffle-bag that decides which family of behaviour comes next: with Bouncy the bounce / hop / flourish family ("spot") is dealt far more often.
    func testBouncyDealsTheAnticFamilyMoreOftenFromTheBag() {
        let rig = MotionRig(game: true)
        Self.keep.append(rig)
        let b = rig.brain
        b.anticsEnabled = true
        func share(_ bouncy: Bool) -> Double {
            b.perkFlags = PerkFlags(bouncy: bouncy); b.variety.bag = []
            var spot = 0; let n = 2000
            for _ in 0..<n { if b.varietyDrawFamily(decorOffered: false) == .spot { spot += 1 } }
            return Double(spot) / Double(n)
        }
        let plain = share(false), bouncy = share(true)
        print("[perkfunc] bag share of the antic family: plain \(plain), bouncy \(bouncy)")
        XCTAssertGreaterThan(bouncy, plain * 1.5)
    }

    /// Antic starts (the bounce / hop / tail / chirp / flop ... family of `IdleTable.anticWeights`) in 10 sim minutes by the three Jelmiko as the room runs them (antics on,
    /// player watching), with and without the Bouncy flag. Total activity is cooldown-limited and stays about the same; the MIX shifts toward the antics.
    func testBouncyGivesClearlyMoreAnticsPer10Minutes() {
        let anticKinds = Set(IdleTable.anticWeights(.happy, base: [], music: false).map { "idle:\($0.kind.rawValue)" })
        func count(_ b: Bool) -> (antic: Int, all: Int) {
            let rep = AnticsLabTests.measure(seconds: 600, seed: 23, mood: .happy) { br in
                AnticsLabTests.lively(br)
                br.perkFlags = PerkFlags(bouncy: b)
            }
            let idle = rep.behaviours.filter { $0.key.hasPrefix("idle:") && $0.key != "idle:wander" }
            print("[perkfunc] bouncy=\(b) kinds: \(idle.sorted { $0.key < $1.key }.map { "\($0.key.dropFirst(5))=\($0.value)" }.joined(separator: " "))")
            return (idle.filter { anticKinds.contains($0.key) }.values.reduce(0, +), idle.values.reduce(0, +))
        }
        let p = count(false), q = count(true)
        print("[perkfunc] antics per 10 min (3 Jelmiko): plain \(p.antic) of \(p.all) specials, bouncy \(q.antic) of \(q.all) specials, ratio \(Double(q.antic) / Double(max(p.antic, 1)))")
        XCTAssertGreaterThan(Double(q.antic), Double(p.antic) * 1.2, "clearly more antics with Bouncy (the lab is noisy: 1.35x and 1.21x seen; the bag test above is the strict one)")
    }

    // MARK: Berries and Pizza

    func testBerriesAndPizzaNowHavePerksAndConditionGains() {
        XCTAssertEqual(Consumables.berries.perk, .tidy); XCTAssertEqual(Consumables.pizza.perk, .bouncy)
        XCTAssertEqual(StoreCatalog.item("berries")?.perk, .tidy); XCTAssertEqual(StoreCatalog.item("pizza")?.perk, .bouncy)
        XCTAssertEqual(StoreCatalog.item("berries")?.price, 4); XCTAssertEqual(StoreCatalog.item("pizza")?.price, 8)
        for id in ["berries", "pizza"] {
            let it = StoreCatalog.item(id)!
            XCTAssertEqual(SK.foodGains(it).count, 2, "\(id): two gains for the Shop tile chips")
            let cheapest = StoreCatalog.items.filter { $0.food != nil && $0.kind == .food && $0.id != id }.compactMap { Consumables.with(id: $0.food!)?.condition.values.max() }.min() ?? 1
            XCTAssertLessThanOrEqual(Consumables.with(id: id)!.condition.values.max()!, cheapest + 0.0001, "\(id): cheap foods give no more than the dearer ones")
        }
        XCTAssertTrue(StoreCatalog.item("berries")!.description.contains("6 hours")); XCTAssertTrue(StoreCatalog.item("pizza")!.description.contains("an hour"))
    }

    func testEatingBerriesStartsTidyAndPizzaStartsBouncyOnTheOneWhoAte() {
        let r = room()
        feedAll(r, "berries")
        for i in 0..<3 { XCTAssertTrue(r.care.jelly(i)!.perks.isActive(.tidy), "Jelmiko \(i) Tidy") }
        r.run(2)
        feedAll(r, "pizza")
        for i in 0..<3 { XCTAssertTrue(r.care.jelly(i)!.perks.isActive(.bouncy), "Jelmiko \(i) Bouncy") }
    }
}
