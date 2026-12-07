//
//  ShoeGateAidsTests.swift
//  Measure-only aids for the packs-round-3 shoe gate (nothing asserted): the quantised colour count of every shoe, as ShoeTests counts it.
//

import XCTest
import simd
@testable import BobV1

final class ShoeGateAidsTests: XCTestCase {
    func testPrintShoeColourCounts() {
        for look in WearLook.shoes {
            guard let art = ShoeArt.art(look) else { print("SHOECOLOURS \(look.rawValue) no art"); continue }
            var hist: [String: Int] = [:]
            for v in art.verts { hist["\(Int(v.col.x * 30))-\(Int(v.col.y * 30))-\(Int(v.col.z * 30))", default: 0] += 1 }
            let top = hist.sorted { $0.value > $1.value }.prefix(8).map { "\($0.key):\($0.value)" }.joined(separator: " ")
            print("SHOECOLOURS \(look.rawValue) verts \(art.verts.count) quantised \(hist.count) top \(top)")
        }
    }

    // MARK: red 3 diagnosis (measure-only)

    static func closestDistance(_ p: SIMD3<Float>, _ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>) -> Float {
        // Ericson, Real-Time Collision Detection: closest point on triangle
        let ab = b - a, ac = c - a, ap = p - a
        let d1 = simd_dot(ab, ap), d2 = simd_dot(ac, ap)
        if d1 <= 0 && d2 <= 0 { return simd_distance(p, a) }
        let bp = p - b, d3 = simd_dot(ab, bp), d4 = simd_dot(ac, bp)
        if d3 >= 0 && d4 <= d3 { return simd_distance(p, b) }
        let vc = d1 * d4 - d3 * d2
        if vc <= 0 && d1 >= 0 && d3 <= 0 { return simd_distance(p, a + ab * (d1 / (d1 - d3))) }
        let cp = p - c, d5 = simd_dot(ab, cp), d6 = simd_dot(ac, cp)
        if d6 >= 0 && d5 <= d6 { return simd_distance(p, c) }
        let vb = d5 * d2 - d1 * d6
        if vb <= 0 && d2 >= 0 && d6 <= 0 { return simd_distance(p, a + ac * (d2 / (d2 - d6))) }
        let va = d3 * d6 - d5 * d4
        if va <= 0 && (d4 - d3) >= 0 && (d5 - d6) >= 0 { return simd_distance(p, b + (c - b) * ((d4 - d3) / ((d4 - d3) + (d5 - d6)))) }
        let den = 1 / (va + vb + vc)
        return simd_distance(p, a + ab * (vb * den) + ac * (vc * den))
    }

    /// For sneakerGold / City / Heart: the uncovered (ray-miss) ball vertices of ShoeFootBootTests.testTheBallOfTheFootStaysInsideTheBootShell, per pose, with the vertex's foot-local coordinates and its distance to the nearest shell triangle.
    @MainActor func testDiagnoseUncoveredBallVertices() {
        let helper = ShoeFootBootTests()
        let poses = helper.collect(boot: BlobBrain.shoeFootBoot)
        for l in [WearLook.sneakerGold, .sneakerCity, .sneakerHeart] {
            for p in poses where p.name != "standing idle" {
                let b = RoomMeshBuilder(); b.material = .plain
                ShoeModel.buildShell(l, bean: p.w[p.side], floorY: p.floorY, body: SIMD3(0.35, 0.5, 0.9), time: 0, gpuPaint: true, side: p.side, into: b)
                let v = b.mesh.vertices.map { SIMD3($0.pos.x, $0.pos.y, $0.pos.z) }
                let n = ShoeModel.normals(p.drawn[p.side])
                var line = [String]()
                for i in 0..<FootBean.vertexCount {
                    let st = FootBean.localF[i]
                    if ShoeTests.covered(p.drawn[p.side][i] - n[i] * 0.0005, n[i], v, b.mesh.indices) { continue }
                    if i >= FootBean.crownIndices.first! { continue }
                    var best = Float.infinity
                    var t = 0
                    while t + 2 < b.mesh.indices.count { best = min(best, Self.closestDistance(p.drawn[p.side][i], v[Int(b.mesh.indices[t])], v[Int(b.mesh.indices[t + 1])], v[Int(b.mesh.indices[t + 2])])); t += 3 }
                    let ring = (i - 1) / FootBean.around, k = (i - 1) % FootBean.around
                    line.append(String(format: "v%d(ring %d, k %d; local x %.1f y %.1f z %.1f cm; %.1f mm from shell)", i, ring, k, st.x * 100, st.y * 100, st.z * 100, best * 1000))
                }
                print("SHOEDIAG \(l.rawValue) \(p.name) side \(p.side): \(line.count) uncovered: " + line.joined(separator: "; "))
            }
        }
        var tops: [String] = []
        for l in [WearLook.sneakerMint, .sneakerGold, .sneakerCity, .sneakerHeart] {
            let b = RoomMeshBuilder(); b.material = .plain
            ShoeModel.build(l, bean: FootBean.localF, floorY: 0, time: 0, side: 0, into: b)
            tops.append("\(l.rawValue) shell top \(String(format: "%.2f", (b.mesh.vertices.map { $0.pos.y }.max() ?? 0) * 100)) cm")
        }
        print("SHOEDIAG " + tops.joined(separator: ", "))
    }
}
