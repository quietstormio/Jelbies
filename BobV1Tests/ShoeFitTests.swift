//
//  ShoeFitTests.swift
//  Does every shoe SIT on its foot (owner, 2026-12-02: "ensure the crocs sit right on their feet ... all shoes")? Measured on the foot that is drawn (the bean), at a real floor,
//  at rest and through walk / run / hop frames: no bare foot (sole, toe, sides) outside the shoe, the sole flat and close to the floor (never sunk in, never hovering),
//  the shoe centred on the foot and pointing where it points. SHOEFIT_PRINT=1 prints the table.
//

import XCTest
import simd
@testable import BobV1

@MainActor
final class ShoeFitTests: XCTestCase {
    /// Open shoes leave the toe / top of the foot bare by design.
    nonisolated(unsafe) static var debugPrint = false
    static let open: Set<WearLook> = Set([WearLook.sneakerSun, .balletPink] + [WearLook(rawValue: "clogsComfy")].compactMap { $0 })

    struct Frame { var soleAboveBean: Float; var uncovered: Int; var checked: Int; var centre: Float; var angle: Float; var lowestAboveFloor: Float; var planted: Bool; var bboxCentre: Float = 0 }

    /// Principal axis angle (radians, mod pi) of the xz spread of points.
    static func axis(_ p: [SIMD3<Float>]) -> Float {
        let m = p.reduce(SIMD2<Float>.zero) { $0 + SIMD2($1.x, $1.z) } / Float(p.count)
        var sxx: Float = 0, szz: Float = 0, sxz: Float = 0
        for q in p { let d = SIMD2(q.x, q.z) - m; sxx += d.x * d.x; szz += d.y * d.y; sxz += d.x * d.y }
        return 0.5 * atan2(2 * sxz, sxx - szz)
    }

    static func flatSole(_ bean: [SIMD3<Float>]) -> Bool {
        let low = bean.indices.filter { FootBean.localF[$0].y < 0.03 }.map { bean[$0].y }
        return (low.max() ?? 1) - (low.min() ?? 0) < 0.004
    }

    static func measure(_ look: WearLook, bean: [SIMD3<Float>], floorY: Float, side: Int) -> Frame {
        let b = RoomMeshBuilder(); b.material = .plain
        ShoeModel.build(look, bean: bean, floorY: floorY, time: 0, side: side, into: b)
        let v = ShoeTests.vertices(b.mesh), n = ShoeModel.normals(bean)
        let beanLow = bean.map(\.y).min()!, shoeLow = v.map(\.y).min()!
        var unc = 0, chk = 0
        for i in stride(from: 0, to: FootBean.vertexCount, by: 2) {
            let st = FootBean.localF[i]
            let sole = st.y < 0.03, toe = !open.contains(look) && st.z > 0.07 && st.y < 0.10, side = !open.contains(look) && st.y < 0.06
            guard sole || toe || side else { continue }
            chk += 1
            if !ShoeTests.covered(bean[i] - n[i] * 0.0005, n[i], v, b.mesh.indices) { unc += 1 }
        }
        // centre + heading of the shoe's footprint (its lowest 2 cm) against the foot's (the bean's lowest 2 cm)
        let sb = v.filter { $0.y < shoeLow + 0.02 }, bb = bean.filter { $0.y < beanLow + 0.02 }
        func ctr(_ p: [SIMD3<Float>]) -> SIMD2<Float> { p.reduce(SIMD2<Float>.zero) { $0 + SIMD2($1.x, $1.z) } / Float(p.count) }
        if debugPrint {
            let cols = b.mesh.vertices.map { simd_max(simd_max($0.color.x, $0.color.y), $0.color.z) }
            let dk = v.indices.filter { cols[$0] < 0.03 }.map { v[$0].y }
            let art = ShoeArt.art(look)
            let ds = art?.verts.map(\.d) ?? []
            print(String(format: "SHOEDBG2 %@ darkVerts %d y %.1f..%.1fmm  minD %.1fmm  vertsWithDBelow-2mm %d of %d", "\(look)", dk.count, (dk.min() ?? 0) * 1000, (dk.max() ?? 0) * 1000, (ds.min() ?? 0) * 1000, ds.filter { $0 < -0.002 }.count, ds.count))
        }
        func bbc(_ p: [SIMD3<Float>]) -> SIMD2<Float> { let lo = p.reduce(SIMD2<Float>(repeating: .infinity)) { simd_min($0, SIMD2($1.x, $1.z)) }, hi = p.reduce(SIMD2<Float>(repeating: -.infinity)) { simd_max($0, SIMD2($1.x, $1.z)) }; return (lo + hi) / 2 }
        if debugPrint { let a = bbc(v), c = bbc(bean); let e = bean.map(\.y).min()!; print(String(format: "SHOEDBG %@ side %d floor %.4f beanLow %.4f shoeLow %.4f bboxCentreShoeMinusBean dx %.1fmm dz %.1fmm shoeSize %.0fx%.0f beanSize %.0fx%.0f", "\(look)", side, floorY, e, shoeLow, (a.x - c.x) * 1000, (a.y - c.y) * 1000, (v.map(\.x).max()! - v.map(\.x).min()!) * 1000, (v.map(\.z).max()! - v.map(\.z).min()!) * 1000, (bean.map(\.x).max()! - bean.map(\.x).min()!) * 1000, (bean.map(\.z).max()! - bean.map(\.z).min()!) * 1000)) }
        var da = abs(axis(sb) - axis(bb)); if da > .pi / 2 { da = .pi - da }
        return Frame(soleAboveBean: beanLow - shoeLow, uncovered: unc, checked: chk, centre: simd_distance(ctr(sb), ctr(bb)), angle: da * 180 / .pi,
                     lowestAboveFloor: shoeLow - floorY, planted: beanLow - floorY < 0.008 && flatSole(bean), bboxCentre: simd_distance(bbc(v), bbc(bean)))
    }

    /// Sample frames: settle, walk, run, hop.
    func frames(_ body: @escaping (MotionRig, String) -> Void) {
        let r = MotionRig(game: true)
        r.brain.shoesWorn = true
        var phase = "rest", k = 0
        func tick() { r.skinner.jelly.tick(brain: r.brain, sim: r.sim, dt: r.sim.stepDt) }
        r.run(3, each: { tick() })
        r.render(); Self.debugPrint = true; body(r, "rest"); Self.debugPrint = false
        phase = "walk"; r.brain.request(.goTo(r.root + SIMD2(1.4, 1.6)))
        r.run(4, each: { tick(); k += 1; if k % 20 == 0 { r.render(); body(r, phase) } })
        r.run(3, each: { tick() }); k = 0
        phase = "run"; r.brain.idleForced = true; _ = r.brain.idleStart(.run, r.sim)
        r.run(3, each: { tick(); k += 1; if k % 12 == 0 { r.render(); body(r, phase) } })
        r.run(3, each: { tick() }); k = 0
        phase = "hop"; r.brain.startHopPlay(sim: r.sim)
        r.run(3, each: { tick(); k += 1; if k % 8 == 0 { r.render(); body(r, phase) } })
    }

    func testEveryShoeSitsOnItsFootAtRestAndInMotion() {
        var worst: [WearLook: [String: Frame]] = [:]       // per look, per phase: the worst frame of each measure (merged)
        let printIt = true
        var frameCount = 0
        frames { r, phase in
            guard r.skinner.beansActive, let beans = GameCare.footBeans(brain: r.brain, sim: r.sim, skinner: r.skinner) else { return }
            frameCount += 1
            for look in WearLook.shoes {
                for s in 0..<2 {
                    let f = Self.measure(look, bean: beans[s], floorY: r.sim.floorY, side: s)
                    var w = worst[look]?[phase] ?? Frame(soleAboveBean: 0, uncovered: 0, checked: 0, centre: 0, angle: 0, lowestAboveFloor: 0, planted: false)
                    w.soleAboveBean = max(w.soleAboveBean, f.soleAboveBean); w.uncovered = max(w.uncovered, f.uncovered); w.checked = max(w.checked, f.checked)
                    w.centre = max(w.centre, f.centre); w.bboxCentre = max(w.bboxCentre, f.bboxCentre); w.angle = max(w.angle, f.angle)
                    if f.planted { w.planted = true; w.lowestAboveFloor = abs(f.lowestAboveFloor) > abs(w.lowestAboveFloor) ? f.lowestAboveFloor : w.lowestAboveFloor }
                    worst[look, default: [:]][phase] = w
                }
            }
        }
        XCTAssertGreaterThan(frameCount, 20)
        for look in WearLook.shoes {
            for phase in ["rest", "walk", "run", "hop"] {
                guard let w = worst[look]?[phase] else { XCTFail("\(look) \(phase): no frames"); continue }
                if printIt { print(String(format: "SHOEFIT %@ %@ uncovered %d/%d soleBelowBean %.1fmm plantedSoleAboveFloor %.1fmm bboxCentre %.1fmm angle %.1fdeg", "\(look)", phase, w.uncovered, w.checked, w.soleAboveBean * 1000, w.lowestAboveFloor * 1000, w.bboxCentre * 1000, w.angle)) }
                XCTAssertEqual(w.uncovered, 0, "\(look) \(phase): bare foot outside the shoe")
                if phase == "rest" {
                    XCTAssertLessThanOrEqual(w.bboxCentre, 0.008, "\(look): shoe centred on the foot")
                    XCTAssertLessThanOrEqual(w.angle, 3, "\(look): shoe points where the foot points")
                }
                if w.planted {
                    // by design the sole's rim stands 5 mm under the bean and its dome 15 mm (tools/shoes/shoekit.py Sole.bottom): hidden by the floor, never hovering
                    XCTAssertGreaterThanOrEqual(w.lowestAboveFloor, -0.016, "\(look) \(phase): sole sunk deeper than its modelled dome")
                    XCTAssertLessThanOrEqual(w.lowestAboveFloor, 0.002, "\(look) \(phase): sole hovering")
                }
            }
        }
    }
}
