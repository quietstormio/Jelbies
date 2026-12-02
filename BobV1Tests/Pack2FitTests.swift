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
    /// Batch 1 of the redesign (wear-pack2-b1): four new unlisted pilots, Bob only.
    let cap = WearLook.capBaker, aviators = WearLook.aviatorsGold, watch = WearLook.watchSport, boots = WearLook.bootsMoon

    func testPilotItemsAreUnlistedButReachable() {
        for l in [bangle, cap, aviators, watch] {
            XCTAssertTrue(WearLook.unlisted.contains(l), "\(l) is capture-only")
            XCTAssertFalse(StoreCatalog.wearItems.contains { $0.wear == l }, "\(l) is not in the shop")
            XCTAssertFalse(ShowRivalOutfit.pool(l.slot).contains(l), "\(l) is not in a rival's wardrobe")
            XCTAssertTrue(WearLook.pieces.contains(l), "\(l) is still reachable by the fit rules, the sweep and -WearForce")
            XCTAssertNotNil(WearMeshes.prepare(l, body: WearBody.shared), "\(l) has art")
            XCTAssertLessThanOrEqual(l.row.triangles, 1500, "\(l) triangle budget")
        }
        XCTAssertEqual(bangle.slot, .hands); XCTAssertEqual(bangle.tags, [.sparkly, .cool]); XCTAssertEqual(bangle.row.price, 45)
        XCTAssertEqual(cap.slot, .head); XCTAssertEqual(cap.tags, [.cool, .sweet]); XCTAssertEqual(cap.row.price, 55)
        XCTAssertEqual(aviators.slot, .face); XCTAssertEqual(aviators.tags, [.cool, .sporty]); XCTAssertEqual(aviators.row.price, 60)
        XCTAssertEqual(watch.slot, .hands); XCTAssertEqual(watch.tags, [.sporty, .cool]); XCTAssertEqual(watch.row.price, 45)
    }

    /// The Moon boots are a shoe: a modelled mesh bound to the foot bean (ShoeArt), unlisted, not sold and not in a rival's wardrobe, still a normal member of the shoe list.
    func testMoonBootsAreAnUnlistedBoundShoe() {
        XCTAssertTrue(WearLook.unlisted.contains(boots))
        XCTAssertFalse(StoreCatalog.wearItems.contains { $0.wear == boots }, "not in the shop")
        XCTAssertFalse(ShowRivalOutfit.pool(.feet).contains(boots), "not in a rival's wardrobe")
        XCTAssertTrue(WearLook.shoes.contains(boots))
        XCTAssertEqual(boots.slot, .feet); XCTAssertEqual(boots.tags, [.cool, .sweet]); XCTAssertEqual(boots.row.price, 65)
        guard let art = ShoeArt.art(boots) else { return XCTFail("no bound art") }
        XCTAssertGreaterThan(art.verts.count, 500)
        XCTAssertLessThanOrEqual(art.verts.reduce(Float(0)) { max($0, abs($1.d)) }, ShoeArt.maxReach, "within the bound reach")
    }

    /// Wings: measured against both wing sets at every vertical shift and flap (tools/make_wear4/work/wingmeasure.py, tau 2 cm): full range everywhere, so no table entry is needed. Pinned here.
    func testWingsAreUnrestrictedByThePilotItems() {
        for w in ["star_bangle", "cap_baker", "aviators_gold", "watch_sport"] {
            let f = FeatureCompat.solve(.wings, worn: [w])
            XCTAssertFalse(f.folded, w); XCTAssertEqual(f.flapMax, 75, w); XCTAssertEqual(f.flapMin, -40, w)
        }
    }
}
