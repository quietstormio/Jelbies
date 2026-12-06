//
//  FaceFollowGuardTests.swift
//  glasses-walk-fit-r1: every piece worn in the face slot must ride the head frame in a stride (`HeadFit.stretchFollow`). On the rigid body carry a face piece drifts off the eyes with the stride
//  (real-app recordings of the shield shades and gold aviators); a pair of glasses added later and left out of the set would do the same.
//

import XCTest
@testable import BobV1

final class FaceFollowGuardTests: XCTestCase {
    func testEveryFaceSlotLookFollowsTheHeadFrame() {
        let face = WearLook.pieces.filter { $0.slot == .face }
        XCTAssertGreaterThanOrEqual(face.count, 15, "the 15 shipped face looks are found")
        let missing = face.filter { !HeadFit.stretchFollow.contains($0) }
        XCTAssertTrue(missing.isEmpty, "face-slot looks missing from HeadFit.stretchFollow: \(missing.map(\.rawValue).joined(separator: ", "))")
    }
}
