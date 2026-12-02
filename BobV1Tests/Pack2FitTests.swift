//
//  Pack2FitTests.swift
//  Clothing pack 2 PILOT (wear-pack2-r1): the Sparkly halo, the Star bangle and the Sailor collar. They are unlisted (capture-only) until the owner approves the renders.
//  Static fit proofs in the style of TeddySpeciesTests / WearFitAuditTests; the posed (walk / hop / landing / dance) clearances are measured by WearSweepR1Tests (extras_min, pen_abs).
//

import XCTest
import simd
@testable import BobV1

@MainActor
final class Pack2FitTests: XCTestCase {
    let halo = WearLook.haloGold, bangle = WearLook.starBangle, collar = WearLook.sailorCollar

    func testPilotItemsAreUnlistedButReachable() {
        for l in [halo, bangle, collar] {
            XCTAssertTrue(WearLook.unlisted.contains(l), "\(l) is capture-only")
            XCTAssertFalse(StoreCatalog.wearItems.contains { $0.wear == l }, "\(l) is not in the shop")
            XCTAssertFalse(ShowRivalOutfit.pool(l.slot).contains(l), "\(l) is not in a rival's wardrobe")
            XCTAssertTrue(WearLook.pieces.contains(l), "\(l) is still reachable by the fit rules, the sweep and -WearForce")
            XCTAssertNotNil(WearMeshes.prepare(l, body: WearBody.shared), "\(l) has art")
            XCTAssertLessThanOrEqual(l.row.triangles, 1500, "\(l) triangle budget")
        }
        XCTAssertEqual(halo.slot, .head); XCTAssertEqual(bangle.slot, .hands); XCTAssertEqual(collar.slot, .neck)
        XCTAssertEqual(halo.tags, [.sparkly, .sweet]); XCTAssertEqual(bangle.tags, [.sparkly, .cool]); XCTAssertEqual(collar.tags, [.cool, .cute])
        XCTAssertEqual([halo.row.price, bangle.row.price, collar.row.price], [65, 45, 50])
    }

    /// The halo is an open ring: it does not enclose the head cap, so the bear ears stay out, the antennas are not lifted, and it clears the ears by more than the open-piece margin.
    func testHaloLeavesEarsAndAntennasAlone() throws {
        let p = try XCTUnwrap(WearMeshes.prepare(halo, body: WearBody.shared))
        XCTAssertFalse(p.crownEnclosing, "an open ring, not a hat")
        XCTAssertTrue(TeddyFit.leaveEarsOut.contains("halo_gold"))
        TeddyFit.clearCache(); AntennaFit.clearCache()
        let r = TeddyFit.solve(worn: ["halo_gold"])
        XCTAssertFalse(r.earsHidden, "ears stay out under the halo"); XCTAssertFalse(r.pomHidden)
        XCTAssertEqual(AntennaFit.lift(worn: ["halo_gold"]), 0)
        let cloud = TeddyFit.surfacePoints(p)
        let ears = TeddyBean.earVisiblePoints()
        XCTAssertFalse(ears.isEmpty)
        var minEar = Float.infinity
        for q in ears { for c in cloud { minEar = min(minEar, simd_distance(q, c)) } }
        XCTAssertGreaterThan(minEar, TeddyFit.bandClearance, "the ears (rest) clear the halo by the open-piece margin; got \(minEar)")
        // Moss's antennas (rest, the whole stalk and both balls) pass through the middle of the ring
        var minAnt = Float.infinity
        for q in AntennaBean.localF { for c in cloud { minAnt = min(minAnt, simd_distance(q, c)) } }
        XCTAssertGreaterThan(minAnt, 0.05, "antennas clear the ring at rest; got \(minAnt)")
        // the ring floats: no vertex nearer than 6 cm to the bare head (the Sparkly halo never touches the skin), and none lower than the ears' tops
        var lowest = Float.infinity
        for q in p.rest { lowest = min(lowest, q.y) }
        XCTAssertGreaterThan(lowest, Float(BobForm.top) + 0.06)
    }

    /// The collar is front-only: nothing near the pom at the lower back, so the Teddy pom stays; nothing behind the body's side planes.
    func testCollarKeepsTheTeddyPomAndStaysInFront() throws {
        let p = try XCTUnwrap(WearMeshes.prepare(collar, body: WearBody.shared))
        TeddyFit.clearCache()
        XCTAssertFalse(TeddyFit.solve(worn: ["sailor_collar"]).pomHidden, "the pom is not hidden by the collar")
        XCTAssertFalse(TeddyFit.solve(worn: ["sailor_collar", "halo_gold"]).earsHidden)
        let (pp, pn) = TeddyMesh.pomSpot()
        let pc = pp + pn * (TeddyMesh.pomEmbed * TeddyMesh.pomRadius)
        let near = TeddyFit.surfacePoints(p).map { simd_distance($0, pc) }.min() ?? 9
        XCTAssertGreaterThan(near, TeddyMesh.pomRadius + 0.03 + 0.2, "far from the pom; got \(near)")
        XCTAssertGreaterThan(p.rest.map(\.z).min() ?? -1, -0.05, "front only")
        XCTAssertLessThan(p.rest.map(\.y).max() ?? 9, 0.62, "below the mouth keep-out line")
        // surface carried: it rides the skin when the body squashes (the bow tie's rule)
        XCTAssertTrue(WearRules.isSurface(collar))
        XCTAssertEqual(WearRules.rule(collar, part: "cloth+1"), PartRuleSurface.rule)
    }

    /// The halo and the bangle pieces never reach the mouth; the collar's own mouth check is the existing WearTests keep-out proof (it iterates every piece).
    func testCollarBowClearsTheMouthEllipseAtRest() throws {
        let p = try XCTUnwrap(WearMeshes.prepare(collar, body: WearBody.shared))
        for q in p.rest where q.z > 0.15 { XCTAssertGreaterThanOrEqual(WearTests.ellipse(q), 1.0, "collar vertex inside the mouth keep-out at \(q)") }
    }

    /// Wings: measured against both wing sets at every vertical shift and flap (tools/make_wear4/work/wingmeasure.py, tau 2 cm): full range everywhere, so no table entry is needed. Pinned here.
    func testWingsAreUnrestrictedByThePilotItems() {
        for w in ["halo_gold", "sailor_collar", "star_bangle"] {
            let f = FeatureCompat.solve(.wings, worn: [w])
            XCTAssertFalse(f.folded, w); XCTAssertEqual(f.flapMax, 75, w); XCTAssertEqual(f.flapMin, -40, w)
        }
        let all = FeatureCompat.solve(.wings, worn: ["halo_gold", "sailor_collar", "star_bangle"])
        XCTAssertFalse(all.folded); XCTAssertEqual(all.flapMax, 75)
    }

    /// Pip: the halo is open and far above the spines' tops (the spine row is carried through hats; the halo is a perch item): no spike hidden, no hat variant.
    func testPipKeepsEverySpikeUnderThePilotItems() {
        for w in ["halo_gold", "sailor_collar"] {
            let f = FeatureCompat.solve(.spines, worn: [w])
            XCTAssertNil(f.spineHat, w)
            if w == "halo_gold" { XCTAssertTrue(f.hiddenParts.isEmpty, "the halo hides no spike") }
        }
    }
}

/// (test helper) the surface PartRule as a comparable value.
private enum PartRuleSurface { static let rule = WearRules.PartRule(w0: 1, w1: 1) }
extension WearRules.PartRule: Equatable { public static func == (a: Self, b: Self) -> Bool { a.w0 == b.w0 && a.w1 == b.w1 && a.h0 == b.h0 && a.h1 == b.h1 && a.spin == b.spin } }
