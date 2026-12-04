//
//  ToyPutAwayTests.swift (toy-sweep-r1)
//  "Let me double tap when they're on the ground to put back in inventory": a double tap on a placed floor TOY puts it back in the Bag (the arrange screen's own
//  `putAwayDecor`), with a poof; furniture keeps the pick-up-to-move; the Play-only goal is never touched; a Jelmiko using the toy is released first.
//

import XCTest
import simd
@testable import BobV1

@MainActor
final class ToyPutAwayTests: XCTestCase {
    nonisolated(unsafe) static var keep: [AnyObject] = []
    override func setUp() { DecorField.shared.clear(); GameCamera.configureRoom(count: 3, option: .A, wide: 2); _ = GameCamera.camera(aspect: 440.0 / 956.0) }
    override func tearDown() { DecorField.shared.clear(); GameCamera.configureRoom(count: 1); _ = GameCamera.camera(aspect: 440.0 / 956.0) }

    private func care(with kinds: [DecorKind]) -> GameCare {
        let c = GameCare(jellyCount: 3, persistent: false)
        Self.keep.append(c)
        for k in kinds { c.store.grant(k.storeID); XCTAssertNotNil(c.store.place(k.storeID), "\(k) fits") }
        c.syncDecor()
        return c
    }

    func testEveryFloorToyGoesBackToTheBagWithAPoof() {
        for k in ToyAuditTests.shopToys where GameCare.isFloorToy(k) && !k.isRetired {
            let c = care(with: [k])
            let uid = c.store.placedDecor.first!.uid
            let owned = c.store.count(k.storeID)
            XCTAssertTrue(c.putAwayToyByDoubleTap(uid), "\(k) is put away")
            XCTAssertTrue(c.store.placedDecor.isEmpty, "\(k) left the room")
            XCTAssertEqual(c.store.count(k.storeID), owned, "\(k) is still owned: it is in the Bag")
            c.syncDecor()
            XCTAssertTrue(DecorField.shared.feet.isEmpty, "\(k) is gone from the floor")
            XCTAssertEqual(DecorField.shared.poofs.count, 1, "\(k) poofs")
            DecorField.shared.tickPoofs(dt: 1)
            XCTAssertTrue(DecorField.shared.poofs.isEmpty, "the poof is over")
            XCTAssertFalse(c.arranging)
        }
    }

    func testFurnitureAndThePlayNetAreLeftAlone() {
        let c = care(with: [.aquarium, .bookshelf])
        for p in c.store.placedDecor { XCTAssertFalse(c.putAwayToyByDoubleTap(p.uid), "\(p.kind) is furniture: it keeps the pick-up-to-move") }
        XCTAssertEqual(c.store.placedDecor.count, 2)
        XCTAssertFalse(c.putAwayToyByDoubleTap(PlayNetTuning.uid))
        XCTAssertFalse(GameCare.isFloorToy(.minigoal), "the soccer net comes out in Play only")
    }

    func testNothingIsPutAwayWhileArrangingOrOnATrip() {
        let c = care(with: [.drum])
        let uid = c.store.placedDecor.first!.uid
        c.beginArrange(uid)
        XCTAssertFalse(c.putAwayToyByDoubleTap(uid), "the arrange screen has its own Put away")
        c.endArrange()
        XCTAssertTrue(c.putAwayToyByDoubleTap(uid))
    }

    func testAToyAJelmikoIsUsingIsReleasedAndPutAway() {
        let c = care(with: [.bouncymat])
        let uid = c.store.placedDecor.first!.uid
        DecorField.shared.occupant[uid] = 1          // somebody is on it
        XCTAssertTrue(c.putAwayToyByDoubleTap(uid), "put away at once, he is asked to step off")
        c.syncDecor()
        XCTAssertNil(DecorField.shared.occupant[uid], "nobody is left 'using' a toy that is gone")
        XCTAssertTrue(c.store.placedDecor.isEmpty)
    }

    func testTheYarnBallIsFoundWhereItRolledToAndPutAway() {
        let c = care(with: [.yarnball])
        let p = c.store.placedDecor.first!
        let f = DecorField.shared
        f.kickBall(p.uid, direction: SIMD2(1, 0.2), speed: 3)
        for _ in 0..<150 { f.tick(dt: 1.0 / 60) }
        let foot = f.foot(p.uid)!
        let now = f.position(foot)
        XCTAssertGreaterThan(simd_distance(now, p.at), 0.5, "it rolled away from where it started")
        let size = CGSize(width: 440, height: 956)
        let s = GameCamera.screenPoint(floor: now, y: foot.spec.height * 0.5, size: size)!
        guard let hit = c.decorHit(screen: s, size: size) else { return XCTFail("the finger finds the rolled yarn ball") }
        XCTAssertEqual(hit.piece.uid, p.uid)
        XCTAssertTrue(c.putAwayToyByDoubleTap(hit.piece.uid))
        XCTAssertTrue(c.store.placedDecor.isEmpty)
        XCTAssertFalse(c.arranging, "no arrange screen, no highlighted 'where it started'")
    }
}
