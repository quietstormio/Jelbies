//
//  CafeLivelyTests.swift
//  cafe-lively-r1: one clean visit per guest. A guest's visit is ONE lifecycle: the table is set up, he arrives, sits, drinks, leaves, the table (cup and all) is cleared, and that body is not
//  seated again before every other body has had a visit. Plus the measure of where extra customer tables fit.
//

import XCTest
import simd
@testable import BobV1

@MainActor
final class CafeLivelyTests: XCTestCase {
    private var savedAspect: Float = 0
    override func setUp() { super.setUp(); savedAspect = GameCamera.aspect }
    override func tearDown() {
        GameCamera.aspect = savedAspect
        RoomLayout.apply(RoomCatalog.home)
        _ = GameCamera.refreshRoam(aspect: savedAspect)
        DecorField.shared.set([])
        DiningLayout.ends = false; DiningLayout.sideX = 1.11; DiningLayout.reachFood = false; DiningLayout.endsYaw = DiningLayout.homeEndsYaw
        super.tearDown()
    }

    /// Runs the schedule the way the runtime does (seated 5 s after an entrance, gone 4 s after a leave) and checks the lifecycle of every group and every body.
    func testEveryGuestHasOneCleanVisitAndNeverReturnsEarly() {
        for seed in 1...60 as ClosedRange<UInt64> {
            var c = CafeCrowd(slots: 3, seed: seed)
            var live: [Int: CafeCrowdGroup] = [:], state: [Int: String] = [:]
            var visitsOf: [Int: Int] = [:]
            var order: [Int] = []          // bodies in the order their visits started
            func start(_ g: CafeCrowdGroup) {
                XCTAssertNil(state[g.id], "seed \(seed): group \(g.id) enters once")
                state[g.id] = "in"; live[g.id] = g
                XCTAssertEqual(g.bodies.count, g.size, "seed \(seed): a group is its bodies")
                XCTAssertEqual(Set(g.bodies).count, g.bodies.count)
                for b in g.bodies {
                    XCTAssertFalse(live.filter { $0.key != g.id }.values.contains { $0.bodies.contains(b) }, "seed \(seed): body \(b) is never in two visits at once")
                    // not seated again before every other body has had a visit (the pool is six)
                    if visitsOf[b, default: 0] > 0 { XCTAssertEqual(Set(order).count, CafeCrowd.poolBodies, "seed \(seed): body \(b) returned before everybody else had a visit (\(order))") }
                    visitsOf[b, default: 0] += 1; order.append(b)
                }
            }
            for g in c.seatInitial() { start(g); state[g.id] = "seated" }
            var t: Float = 0
            var pending: [(due: Float, id: Int, kind: Int)] = []
            var maxGuests = 0
            while t < 1500 {
                t += 1.0 / 30
                for e in c.tick(dt: 1.0 / 30) {
                    switch e {
                    case .enter(let g): start(g); pending.append((t + 5, g.id, 0))
                    case .leave(let id): XCTAssertEqual(state[id], "seated", "seed \(seed): leaves only from seated"); state[id] = "out"; pending.append((t + 4, id, 1))
                    }
                }
                for p in pending where p.due <= t {
                    if p.kind == 0 { c.seated(p.id); state[p.id] = "seated" } else { c.gone(p.id); XCTAssertNotNil(live[p.id]); live[p.id] = nil; state[p.id] = "gone" }
                }
                pending.removeAll { $0.due <= t }
                maxGuests = max(maxGuests, c.usedBodies)
                XCTAssertLessThanOrEqual(c.usedBodies, CafeCrowd.maxGuests)
                XCTAssertLessThanOrEqual(c.groups.count, CafeCrowd.maxGroups)
                XCTAssertEqual(Set(c.groups.map(\.slot)).count, c.groups.count, "one table per group")
            }
            XCTAssertGreaterThan(Set(order).count, 3, "seed \(seed): different guests come")
        }
    }

    /// A table's lifecycle on its own: set up (grows in), cleared (shrinks away, absent), set up again fresh: the cup / food of a visit never outlives it.
    func testTableIsSetUpAndClearedPerVisit() {
        let t = DiningSet()
        t.registersCollider = false
        DiningLayout.ends = true; DiningLayout.sideX = GameCare.pairSideX; DiningLayout.reachFood = false
        t.timeScale = 0.25
        XCTAssertTrue(t.spawn(serving: CafePlate.emptyTable, n: 3, bobAt: SIMD2(99, 99), forcedOrigin: SIMD2(2.7, -3.3)))
        XCTAssertEqual(t.phase, .popping)
        var scales: [Float] = []
        for _ in 0..<90 { t.update(dt: 1.0 / 60); scales.append(t.scale) }
        XCTAssertEqual(t.phase, .present, "set up within a second")
        XCTAssertGreaterThan(scales.filter { $0 > 0 && $0 < 0.95 }.count, 14, "it grows in over many frames, not a one-frame pop")
        XCTAssertTrue(t.restock(serving: GameCare.guestSips([1: .cocoa], active: [])))
        t.timeScale = 0.5
        t.despawn()
        for _ in 0..<90 { t.update(dt: 1.0 / 60) }
        XCTAssertEqual(t.phase, .absent, "cleared")
        XCTAssertFalse(t.restock(serving: GameCare.guestSips([1: .cocoa], active: [])), "nothing can be put on a cleared table: no cup outlives the visit")
        t.timeScale = 1
        XCTAssertTrue(t.spawn(serving: CafePlate.emptyTable, n: 3, bobAt: SIMD2(99, 99), forcedOrigin: SIMD2(2.7, -3.3)), "the next visit sets it up again, empty")
        XCTAssertEqual(t.serving.id, CafePlate.emptyTable.id)
        DiningLayout.ends = false; DiningLayout.sideX = 1.11
    }

    /// MEASURE: which spots take a customer table with each player table, both aspects (prints a grid; capacity 0 = does not fit, 1 = one customer, 2 = a pair).
    func testMeasureWhereCustomerTablesFit() {
        for (name, aspect) in [("portrait", Float(440.0 / 956.0)), ("landscape", Float(956.0 / 440.0))] {
            GameCamera.aspect = aspect
            let landscape = aspect >= 1
            for (k, pt) in CafeTables.playerTables(landscape: landscape).enumerated() {
                let r = DiningJellyTests.Room(count: 3)
                DiningJellyTests.keep.append(r.care); DiningJellyTests.keep.append(contentsOf: r.actors)
                RoomLayout.apply(RoomCatalog.cafe)
                _ = GameCamera.refreshRoam(aspect: aspect)
                let book = r.care.cafeBook
                book.origin = pt.centre
                DiningLayout.ends = true; DiningLayout.sideX = 1.3; DiningLayout.reachFood = true; DiningLayout.endsYaw = DiningLayout.cafeEndsYaw
                let lay = DiningLayout.make(n: 3)
                book.stands = [0: pt.centre + lay.places[1].rel, 1: pt.centre + lay.places[0].rel, 2: pt.centre + lay.places[2].rel]
                DiningLayout.ends = false; DiningLayout.sideX = 1.11; DiningLayout.reachFood = false
                var rows: [String] = []
                for z in stride(from: Float(-3.4), through: 2.0, by: 0.4) {
                    var row = String(format: "z=%5.1f ", z)
                    for x in stride(from: Float(-3.6), through: 4.0, by: 0.4) {
                        book.extraTables = []; book.extraFrames = []
                        let ct = r.care.cafeMakeCustomerTable(slot: 0, at: SIMD2(x, z), landscape: landscape)
                        row += ct.map { String($0.capacity) } ?? "."
                    }
                    rows.append(row)
                }
                print("[cafelively-measure] \(name) playerTable \(k) at \(pt.centre): x from -3.6 step 0.4\n" + rows.joined(separator: "\n"))
            }
        }
    }
}

/// No customer may cover a player's Jelmiko from the camera (cafe-lively-r1): every customer table x every player table x both aspects, the customers' walk in, their seats and their walk out.
extension CafeLivelyTests {
    func testNoCustomerEverCoversAPlayerJelmikoFromTheCamera() {
        for (name, aspect) in [("portrait", Float(440.0 / 956.0)), ("landscape", Float(956.0 / 440.0))] {
            GameCamera.aspect = aspect
            RoomLayout.apply(RoomCatalog.cafe)
            _ = GameCamera.refreshRoam(aspect: aspect)
            let landscape = aspect >= 1
            let sz = CGSize(width: CGFloat(aspect) * 1000, height: 1000)
            /// A body as a screen circle: centre at chest height, radius from a point 0.55 to the side.
            func circle(_ p: SIMD2<Float>) -> (c: SIMD2<Float>, r: Float)? {
                guard let a = GameCamera.screenPoint(floor: p, y: 0.7, size: sz), let b = GameCamera.screenPoint(floor: p + SIMD2(0.55, 0), y: 0.7, size: sz) else { return nil }
                return (SIMD2(Float(a.x), Float(a.y)), abs(Float(b.x - a.x)))
            }
            func covers(_ cust: SIMD2<Float>, _ player: SIMD2<Float>) -> Bool {
                guard cust.y > player.y + 0.05, let c = circle(cust), let q = circle(player) else { return false }          // (only a body NEARER the camera can cover)
                return simd_distance(c.c, q.c) < (c.r + q.r) * 0.9
            }
            for (k, pt) in CafeTables.playerTables(landscape: landscape).enumerated() {
                DiningLayout.ends = true; DiningLayout.sideX = 1.3; DiningLayout.reachFood = true
                let lay = DiningLayout.make(n: 3)
                let players = [lay.places[1].rel, lay.places[0].rel, lay.places[2].rel].map { pt.centre + $0 }
                DiningLayout.ends = false; DiningLayout.sideX = 1.11; DiningLayout.reachFood = false
                for t in CafeTables.customerTables(landscape: landscape) {
                    let door = CafeTables.door(landscape: landscape, table: t)
                    let entry = GameCare.crowdEntry(for: door)
                    let side = GameCare.pairSideX
                    let stands = [SIMD2(t.x - side, t.y), SIMD2(t.x + side, t.y)]
                    var points = stands
                    for s in stands {
                        var discs = players.map { CafeRoute.Disc(c: $0, r: GameCare.crowdMinGap) }
                        discs.append(.init(c: pt.centre, r: 1.0))
                        for tb in CafeTables.customerTables(landscape: landscape) { discs.append(.init(c: tb, r: 0.6)) }
                        discs = discs.map { d in .init(c: d.c, r: min(d.r, min(simd_distance(d.c, entry), simd_distance(d.c, s)) - 0.02)) }
                        let path = CafeRoute.path(from: entry, to: s, discs: discs, inside: { $0.x >= -3.9 && $0.x <= 12 && $0.y > -3.8 && $0.y < 9 })
                        guard path.count >= 2 else { continue }          // (no route = the table cannot take that seat: the game's capacity check refuses it)
                        for (a, b) in zip(path, path.dropFirst()) {
                            let n = max(1, Int(simd_distance(a, b) / 0.1))
                            for i in 0...n { points.append(a + (b - a) * (Float(i) / Float(n))) }
                        }
                    }
                    for p in points { for q in players { XCTAssertFalse(covers(p, q), "\(name) player table \(k): a customer at \(p) (table \(t)) covers the player at \(q) from the camera") } }
                    for s in stands { for q in players { XCTAssertGreaterThanOrEqual(simd_distance(s, q), 0.9, "\(name): a customer seat \(s) is within 0.9 of a player seat \(q)") } }
                }
            }
        }
    }
}

extension CafeLivelyTests {
    /// The cup stands clear of the guest: from his sip stand to the cup centre is more than his body (stand radius) plus the cup's radius, for both seats, at the guests' table width.
    func testGuestCupStandsClearOfTheBody() {
        DiningLayout.ends = true; DiningLayout.sideX = GameCare.pairSideX; DiningLayout.reachFood = false; DiningLayout.endsYaw = DiningLayout.cafeEndsYaw
        defer { DiningLayout.ends = false; DiningLayout.sideX = 1.11; DiningLayout.endsYaw = DiningLayout.homeEndsYaw }
        let L = DiningLayout.make(n: 3)
        for i in [1, 2] {
            let p = L.places[i], f = SIMD2(sinf(p.yaw), cosf(p.yaw))
            let stand = p.rel + f * GameCare.sipCloser
            let cup = CafeFoodModels.cupCentre(L, place: i)
            let r = 0.0385 * CafeFoodModels.cupScale * L.scale
            XCTAssertGreaterThan(simd_distance(stand, cup), DiningDims.standRadius * 0.9 + r, "place \(i): the cup is clear of his body")
        }
    }
}
