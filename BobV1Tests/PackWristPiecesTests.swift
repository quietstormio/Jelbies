//
//  PackWristPiecesTests.swift
//  Packs round 3: the Link bracelet and the Dress watch are ONE copy on the left arm; the Wrist warmers are a pair (one on each arm).
//

import XCTest
import simd
@testable import BobV1

@MainActor
final class PackWristPiecesTests: XCTestCase {
    private func slot() -> WornSet.Slot {
        var s = WornSet.Slot()
        var l = ArmFrameWorld(); l.a = SIMD3(0.6, 0.6, 0); l.b = SIMD3(0.9, 0.3, 0.1)
        var r = ArmFrameWorld(); r.a = SIMD3(-0.6, 0.6, 0); r.b = SIMD3(-0.9, 0.3, 0.1)
        s.arms = [r, l]
        return s
    }
    func testRound3WristPiecesOneArmOrPair() {
        XCTAssertTrue(WearLook.oneArm.contains(.braceletLink) && WearLook.oneArm.contains(.watchDress))
        XCTAssertFalse(WearLook.oneArm.contains(.wristWarmers), "the wrist warmers are a pair")
        for look in [WearLook.braceletLink, .watchDress] {
            guard let p = WearMeshes.prepare(look, body: WearBody.shared) else { return XCTFail("\(look)") }
            var m = RoomMesh()
            WornSet.emitArms(p, into: &m, slot: slot(), scale: 1)
            XCTAssertEqual(m.vertices.count, p.rest.count, "\(look): one copy")
            XCTAssertTrue(m.vertices.allSatisfy { $0.pos.x > 0.3 }, "\(look): on the +x (left) arm, the other arm bare")
        }
        guard let w = WearMeshes.prepare(.wristWarmers, body: WearBody.shared) else { return XCTFail("warmers") }
        var m = RoomMesh()
        WornSet.emitArms(w, into: &m, slot: slot(), scale: 1)
        XCTAssertEqual(m.vertices.count, 2 * w.rest.count, "the wrist warmers are a pair")
        XCTAssertTrue(m.vertices.contains { $0.pos.x > 0.3 } && m.vertices.contains { $0.pos.x < -0.3 }, "one on each arm")
    }
}
