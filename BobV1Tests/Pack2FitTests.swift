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
    let cap = WearLook.capBaker, aviators = WearLook.aviatorsGold, watch = WearLook.watchSport, slides = WearLook.clogsComfy, hp = WearLook.headphonesStudio

    /// Batch B (wear-pack2-b1): glasses, Valentine's pieces.
    let batchB: [WearLook] = [.retroRound, .shieldShades, .catPastel, .pixelShades, .heartGloss, .heartBoppers, .heartBracelet]
    func testBatchBPilots() {
        let want: [(WearLook, WearSlot, [WearTag], Int)] = [(.retroRound, .face, [.cool, .cute], 55), (.shieldShades, .face, [.sporty, .cool], 70), (.catPastel, .face, [.cool, .cute], 65),
            (.pixelShades, .face, [.cool, .sporty], 50), (.heartGloss, .face, [.cute, .sweet], 55), (.heartBoppers, .head, [.cute, .sweet], 50), (.heartBracelet, .hands, [.sweet, .sparkly], 45)]
        for (l, slot, tags, price) in want {
            XCTAssertTrue(WearLook.unlisted.contains(l), "\(l) is capture-only")
            XCTAssertFalse(StoreCatalog.wearItems.contains { $0.wear == l }, "\(l) is not in the shop")
            XCTAssertNotNil(WearMeshes.prepare(l, body: WearBody.shared), "\(l) has art")
            XCTAssertLessThanOrEqual(l.row.triangles, 1500, "\(l) triangle budget")
            XCTAssertEqual(l.slot, slot); XCTAssertEqual(l.tags, tags); XCTAssertEqual(l.row.price, price)
        }
        XCTAssertTrue(WearLook.oneArm.contains(.heartBracelet))
    }

    /// Batch C (wear-pack2-b1): hats.
    func testBatchCHats() {
        let want: [(WearLook, [WearTag], Int)] = [(.bucketNavy, [.cool, .cute], 55), (.snapbackDc, [.cool, .sporty], 65), (.porkpieCamel, [.cool, .sweet], 70), (.beanieChunky, [.cute, .sweet], 55),
            (.boaterStraw, [.cool, .sweet], 60), (.bowlerHat, [.cool, .sweet], 70), (.laurelGold, [.sparkly, .cool], 60), (.beanieEarflap, [.cute, .sweet], 65)]
        for (l, tags, price) in want {
            XCTAssertTrue(WearLook.unlisted.contains(l), "\(l) is capture-only")
            XCTAssertFalse(StoreCatalog.wearItems.contains { $0.wear == l }, "\(l) is not in the shop")
            XCTAssertNotNil(WearMeshes.prepare(l, body: WearBody.shared), "\(l) has art")
            XCTAssertLessThanOrEqual(l.row.triangles, 1500, "\(l) triangle budget")
            XCTAssertEqual(l.slot, .head); XCTAssertEqual(l.tags, tags); XCTAssertEqual(l.row.price, price)
        }
    }

    /// Batch D (wear-pack2-b1): state caps.
    func testBatchDStateCaps() {
        for (l, price) in [(WearLook.mdCap, 65), (.vaCap, 65)] {
            XCTAssertTrue(WearLook.unlisted.contains(l), "\(l) is capture-only")
            XCTAssertFalse(StoreCatalog.wearItems.contains { $0.wear == l }, "\(l) is not in the shop")
            XCTAssertNotNil(WearMeshes.prepare(l, body: WearBody.shared), "\(l) has art")
            XCTAssertLessThanOrEqual(l.row.triangles, 1500, "\(l) triangle budget")
            XCTAssertEqual(l.slot, .head); XCTAssertEqual(l.tags, [.cool, .sporty]); XCTAssertEqual(l.row.price, price)
        }
    }

    func testPilotItemsAreUnlistedButReachable() {
        for l in [bangle, cap, aviators, watch, hp] {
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
        XCTAssertEqual(hp.slot, .head); XCTAssertEqual(hp.tags, [.cool, .sporty]); XCTAssertEqual(hp.row.price, 80)
        XCTAssertEqual(watch.slot, .hands); XCTAssertEqual(watch.tags, [.sporty, .cool]); XCTAssertEqual(watch.row.price, 45)
    }

    /// The Comfy clogs are a shoe: a modelled mesh bound to the foot bean (ShoeArt), unlisted, not sold and not in a rival's wardrobe, still a normal member of the shoe list.
    func testComfyClogsAreAnUnlistedBoundShoe() {
        XCTAssertTrue(WearLook.unlisted.contains(slides))
        XCTAssertFalse(StoreCatalog.wearItems.contains { $0.wear == slides }, "not in the shop")
        XCTAssertFalse(ShowRivalOutfit.pool(.feet).contains(slides), "not in a rival's wardrobe")
        XCTAssertTrue(WearLook.shoes.contains(slides))
        XCTAssertEqual(slides.slot, .feet); XCTAssertEqual(slides.tags, [.sporty, .cute]); XCTAssertEqual(slides.row.price, 45)
        guard let art = ShoeArt.art(slides) else { return XCTFail("no bound art") }
        XCTAssertGreaterThan(art.verts.count, 500)
        XCTAssertLessThanOrEqual(art.verts.reduce(Float(0)) { max($0, abs($1.d)) }, ShoeArt.maxReach, "within the bound reach")
    }

    /// Wings: measured against both wing sets at every vertical shift and flap (tools/make_wear4/work/wingmeasure.py, tau 2 cm): full range everywhere, so no table entry is needed. Pinned here.
    func testWingsAreUnrestrictedByThePilotItems() {
        for w in ["star_bangle", "cap_baker", "aviators_gold", "watch_sport", "headphones_studio"] {
            let f = FeatureCompat.solve(.wings, worn: [w])
            XCTAssertFalse(f.folded, w); XCTAssertEqual(f.flapMax, 75, w); XCTAssertEqual(f.flapMin, -40, w)
        }
    }

    /// The Star bangle and the Sport watch are ONE copy on the left (+x, index 1) arm; the Sky wristbands stay a pair. The arm follows through every pose because the copy is fitted to the same `armFrames` record as before.
    func testOneArmWristPiecesAreSingleAndOnTheLeftArm() {
        var slot = WornSet.Slot()
        var l = ArmFrameWorld(); l.a = SIMD3(0.6, 0.6, 0); l.b = SIMD3(0.9, 0.3, 0.1)
        var r = ArmFrameWorld(); r.a = SIMD3(-0.6, 0.6, 0); r.b = SIMD3(-0.9, 0.3, 0.1)
        slot.arms = [r, l]
        XCTAssertTrue(WearLook.oneArm.contains(bangle) && WearLook.oneArm.contains(watch))
        XCTAssertFalse(WearLook.oneArm.contains(.wristbandsSky), "the Sky wristbands stay a pair")
        for look in [bangle, watch] {
            guard let p = WearMeshes.prepare(look, body: WearBody.shared) else { return XCTFail("\(look)") }
            var m = RoomMesh()
            WornSet.emitArms(p, into: &m, slot: slot, scale: 1)
            XCTAssertEqual(m.vertices.count, p.rest.count, "\(look): one copy")
            XCTAssertTrue(m.vertices.allSatisfy { $0.pos.x > 0.3 }, "\(look): on the +x (left) arm, the other arm bare")
        }
        guard let band = WearMeshes.prepare(.wristbandsSky, body: WearBody.shared) else { return XCTFail("bands") }
        var m2 = RoomMesh()
        WornSet.emitArms(band, into: &m2, slot: slot, scale: 1)
        XCTAssertEqual(m2.vertices.count, 2 * band.rest.count, "the wristbands are still a pair")
    }
}
