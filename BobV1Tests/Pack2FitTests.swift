//
//  Pack2FitTests.swift
//  Clothing pack 2 PILOT (wear-pack2-r1): the Star bangle (the Sparkly halo and the Sailor collar were rejected by the owner and removed). It is unlisted (capture-only) until the owner approves the renders.
//  Static fit proofs in the style of TeddySpeciesTests / WearFitAuditTests; the posed (walk / hop / landing / dance) clearances are measured by WearSweepR1Tests (extras_min, pen_abs).
//

import XCTest
import simd
@testable import BobV1

@MainActor
final class Pack2FitTests: XCTestCase {
    let bangle = WearLook.starBangle

    func testPilotItemsAreUnlistedButReachable() {
        for l in [bangle] {
            XCTAssertTrue(WearLook.unlisted.contains(l), "\(l) is capture-only")
            XCTAssertFalse(StoreCatalog.wearItems.contains { $0.wear == l }, "\(l) is not in the shop")
            XCTAssertFalse(ShowRivalOutfit.pool(l.slot).contains(l), "\(l) is not in a rival's wardrobe")
            XCTAssertTrue(WearLook.pieces.contains(l), "\(l) is still reachable by the fit rules, the sweep and -WearForce")
            XCTAssertNotNil(WearMeshes.prepare(l, body: WearBody.shared), "\(l) has art")
            XCTAssertLessThanOrEqual(l.row.triangles, 1500, "\(l) triangle budget")
        }
        XCTAssertEqual(bangle.slot, .hands)
        XCTAssertEqual(bangle.tags, [.sparkly, .cool])
        XCTAssertEqual(bangle.row.price, 45)
    }

    /// Wings: measured against both wing sets at every vertical shift and flap (tools/make_wear4/work/wingmeasure.py, tau 2 cm): full range everywhere, so no table entry is needed. Pinned here.
    func testWingsAreUnrestrictedByThePilotItems() {
        for w in ["star_bangle"] {
            let f = FeatureCompat.solve(.wings, worn: [w])
            XCTAssertFalse(f.folded, w); XCTAssertEqual(f.flapMax, 75, w); XCTAssertEqual(f.flapMin, -40, w)
        }
    }
}
