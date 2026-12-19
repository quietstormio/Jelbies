//
//  ParkPropsTests.swift
//  park-props-r1 (owner phone shot: a visitor stands IN the lamp post beside the slide): every solid prop of the park (ParkProps.all) is kept out of by something real (a collider, a solid decor foot, or the
//  roaming floor's own edge), the lamp post's collider moves a body out of it and is not in the Camp yard, and the activity spots (hopscotch queue, slide step-off, arrival spots) are a body apart.
//

import XCTest
import simd
@testable import BobV1

final class ParkPropsTests: XCTestCase {
    override func tearDown() {
        DecorField.shared.clear()
        GameCamera.endPark(count: 3); _ = GameCamera.camera(aspect: 440.0 / 956.0)
        GameCamera.configureRoom(count: 1); GameCamera.clearRoam(); RoomLayout.apply(RoomCatalog.home)
    }

    private func park(aspect: Float) -> GameCamera.RoamFloor? {
        DecorField.shared.clear()
        RoomLayout.apply(RoomCatalog.park); GameCamera.configurePark()
        let rf = GameCamera.refreshRoam(aspect: aspect)
        DecorField.shared.set(ParkToys.placed)
        return rf
    }
    private let aspects: [(String, Float)] = [("portrait", 440.0 / 956.0), ("landscape", 852.0 / 393.0), ("ipad", 1024.0 / 1366.0)]
    /// A body's centre-to-centre distance below which two skins overlap (the walk keeps 1.4 apart; the footprint radius is 0.7).
    private let body: Float = 1.4

    func testEverySolidParkPropHasAnObstacle() throws {
        try XCTSkipIf(ParkOpen.old, "fdb1acd0's park")
        XCTAssertFalse(ParkProps.all.isEmpty)
        for (label, aspect) in aspects {
            guard let rf = park(aspect: aspect) else { XCTFail("\(label): no roam floor"); continue }
            for p in ParkProps.all {
                switch p.cover {
                case .collider:
                    let at = SIMD3<Float>(p.centre.x, 0, p.centre.y + 0.1)
                    let q = RoomLayout.resolve(position: at, radius: 0.55)
                    let d = simd_distance(SIMD2(q.x, q.z), p.centre)
                    XCTAssertGreaterThanOrEqual(d, 0.55 + p.half.x - 0.02, "\(label): \(p.name): a body standing on it is pushed out (moved to \(d))")
                    for s: Float in [-1, 1] { for t: Float in [-1, 1] {
                        let e = RoomLayout.resolve(position: SIMD3(p.centre.x + s * 0.5, 0, p.centre.y + t * 0.5), radius: 0.55)
                        XCTAssertGreaterThanOrEqual(simd_distance(SIMD2(e.x, e.z), p.centre), 0.55 + p.half.x - 0.02, "\(label): \(p.name): from the corner (\(s), \(t))")
                    } }
                case .decorFoot:
                    guard let f = DecorField.shared.foot(ParkToys.slideUID) else { XCTFail("\(label): \(p.name): not placed"); continue }
                    XCTAssertTrue(f.spec.solid, "\(label): \(p.name) has a solid foot")
                    XCTAssertEqual(f.centre.x, p.centre.x, accuracy: 0.05); XCTAssertEqual(f.centre.y, p.centre.y, accuracy: 0.05)
                    let q = RoomLayout.resolve(position: SIMD3(f.centre.x, 0, f.centre.y), radius: 0.55)
                    XCTAssertGreaterThan(simd_distance(SIMD2(q.x, q.z), f.centre), 0.55, "\(label): \(p.name): a body standing on it is pushed out")
                case .floorEdge:
                    // no free floor under the prop's core: for every roam row whose z the core spans, no free span meets its x range
                    for (i, z) in rf.zs.enumerated() where z >= p.centre.y - p.half.y - 0.5 && z <= p.centre.y + p.half.y + 0.5 {
                        for span in rf.free[i] {
                            XCTAssertFalse(span.upperBound > p.centre.x - p.half.x && span.lowerBound < p.centre.x + p.half.x, "\(label): \(p.name): free floor \(span) at z \(z) meets its core")
                        }
                    }
                }
            }
        }
    }

    /// The lamp post is a collider in the park and not in the Camp yard (which borrows the park's definition).
    func testTheLampPostCollidesInTheParkAndNotInTheCamp() throws {
        try XCTSkipIf(ParkOpen.old, "fdb1acd0's park")
        XCTAssertTrue(RoomCatalog.park.boxes.contains { simd_distance(SIMD2($0.centre.x, $0.centre.z), ParkProps.lampAt) < 0.01 }, "the park has the lamp post's collider")
        XCTAssertTrue(RoomCatalog.camp.boxes.isEmpty, "the Camp yard has no lamp post")
        XCTAssertTrue(RoomCatalog.park.cylinders.isEmpty, "the park's cylinders stay empty (ParkRoomFloorTests)")
    }

    /// The owner's shot: a body standing in the back right corner (the 10-visit run saw one at (3.38, -4.12), 0.74 from the post) is kept a body radius off it.
    func testNobodyStandsInTheLampPost() throws {
        try XCTSkipIf(ParkOpen.old, "fdb1acd0's park")
        for (label, aspect) in aspects {
            guard park(aspect: aspect) != nil else { XCTFail("\(label): no roam floor"); continue }
            for r: Float in [0.55, 0.7] {
                let q = GameCamera.constrain(SIMD3(3.38, 0, -4.12), radius: r)
                XCTAssertGreaterThanOrEqual(simd_distance(SIMD2(q.x, q.z), ParkProps.lampAt), r + ParkProps.lampHalf - 0.02, "\(label): radius \(r): the walk keeps a body off the lamp post (\(q.x), \(q.z))")
            }
        }
    }

    /// The hopscotch queue spots (the four slots, 1.7 apart in a fan), the slide's step-off spots and the five arrival spots are each at least a body apart, so waiters never stack.
    func testActivitySpotsAreABodyApart() throws {
        try XCTSkipIf(ParkOpen.old, "fdb1acd0's park")
        for (label, aspect) in aspects {
            guard park(aspect: aspect) != nil, let hop = DecorField.shared.foot(ParkToys.hopscotchUID), let sl = DecorField.shared.foot(ParkToys.slideUID) else { XCTFail("\(label): no park"); continue }
            let queue = (0..<HopscotchTuning.maxPlayers).map { hop.centre + hop.turned(HopscotchCourt.queueSpot(slot: $0)) }
            let out = BlobBrain.slideOutSpots.map { sl.centre + sl.turned($0) }
            let arrive = ParkLayout.spots(count: 5)
            for (name, spots) in [("hopscotch queue", queue), ("slide step-off", out), ("arrival", arrive), ("queue + step-off", queue + out)] {
                for a in 0..<spots.count { for b in (a + 1)..<max(spots.count, a + 1) {
                    XCTAssertGreaterThanOrEqual(simd_distance(spots[a], spots[b]), body, "\(label): \(name) spots \(a) and \(b) are a body apart")
                } }
            }
            for s in queue + out + arrive { for p in ParkProps.all where p.cover == .collider { XCTAssertGreaterThan(simd_distance(s, p.centre), 0.7 + p.half.x, "\(label): spot \(s) clear of \(p.name)") } }
        }
    }
}
