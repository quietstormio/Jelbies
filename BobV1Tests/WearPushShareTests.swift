//
//  WearPushShareTests.swift
//  perf-pushgrid-r1. The cases and references for the spread of a limb push (the `share` of WornSet.emit):
//   - OldDense: a verbatim copy of the OLD code (a dense [[Int32]] grid over the whole padded box), the reference for every input it can allocate.
//   - Oracle: a slow reference that follows the old visit order (z, y, x, ascending source index) with no grid, so any box is fine (a source 100 km away too).
//   - Cases.all(): real source / delta / query sets captured from the rigs (WearPushFixture) and synthetic ones (random clouds, sources and queries exactly on cell borders, duplicates, ties, one source,
//     600 sources, huge boxes).
//  testOldDenseEqualsOracle proves the oracle IS the old code; WearPushShareNewTests compares the sorted-cell lookup against both.
//
import XCTest
import simd
@testable import BobV1

/// The old code's box: lo / hi / dim / cell verbatim.
struct PushBox {
    let lo: SIMD3<Float>, hi: SIMD3<Float>, dim: SIMD3<Int>, R: Float
    init(_ srcPos: [SIMD3<Float>]) {
        let R = WearLimbs.spread
        var lo = srcPos[0], hi = srcPos[0]
        for q in srcPos { lo = simd_min(lo, q); hi = simd_max(hi, q) }
        lo -= R; hi += R
        self.R = R; self.lo = lo; self.hi = hi
        dim = SIMD3<Int>(Int(((hi.x - lo.x) / R).rounded(.up)) + 1, Int(((hi.y - lo.y) / R).rounded(.up)) + 1, Int(((hi.z - lo.z) / R).rounded(.up)) + 1)
    }
    func cell(_ q: SIMD3<Float>) -> SIMD3<Int> { let f = ((q - lo) / R).rounded(.down); return SIMD3(min(max(Int(f.x), 0), dim.x - 1), min(max(Int(f.y), 0), dim.y - 1), min(max(Int(f.z), 0), dim.z - 1)) }
}

/// The old code, copied: the dense grid. nil when it would be unreasonably large for a test (more than 40 million cells).
struct OldDense {
    let box: PushBox
    var cells: [[Int32]]
    let srcPos: [SIMD3<Float>], srcDelta: [SIMD3<Float>]
    init?(_ srcPos: [SIMD3<Float>], _ srcDelta: [SIMD3<Float>]) {
        let box = PushBox(srcPos)
        guard Double(box.dim.x) * Double(box.dim.y) * Double(box.dim.z) < 40e6 else { return nil }
        self.box = box; self.srcPos = srcPos; self.srcDelta = srcDelta
        let dim = box.dim
        cells = [[Int32]](repeating: [], count: dim.x * dim.y * dim.z)
        for j in srcPos.indices { let c = box.cell(srcPos[j]); cells[(c.z * dim.y + c.y) * dim.x + c.x].append(Int32(j)) }
    }
    func share(_ q: SIMD3<Float>) -> SIMD3<Float> {
        let lo = box.lo, hi = box.hi, dim = box.dim, R = box.R
        guard all(q .>= lo) && all(q .<= hi) else { return .zero }
        let c0 = box.cell(q)
        var best = SIMD3<Float>.zero, bestL: Float = 0
        for z in max(c0.z - 1, 0)...min(c0.z + 1, dim.z - 1) { for y in max(c0.y - 1, 0)...min(c0.y + 1, dim.y - 1) { for x in max(c0.x - 1, 0)...min(c0.x + 1, dim.x - 1) {
            for j32 in cells[(z * dim.y + y) * dim.x + x] {
                let j = Int(j32), d = simd_distance(q, srcPos[j])
                if d >= R { continue }
                let f = (1 - d / R) * (1 - d / R)
                var v = srcDelta[j] * f
                let ln = simd_length(v)
                if ln > WearLimbs.spreadMax { v *= WearLimbs.spreadMax / ln }          // a neighbour never leaves the wall by more than this on a push that is not its own
                let l = simd_length_squared(v)
                if l > bestL { bestL = l; best = v }
            }
        } } }
        return best
    }
}

enum PushOracle {
    /// Same visit order as the old code, no grid: for each of the 27 cells in (z, y, x) order, every source whose cell is that one, in index order.
    /// `wrongOrder` visits z, y and x downwards and the sources of a cell last-first: used only to show that the cases can tell the visit order apart.
    static func share(_ box: PushBox, _ q: SIMD3<Float>, _ srcPos: [SIMD3<Float>], _ srcDelta: [SIMD3<Float>], cellOf: [SIMD3<Int>], wrongOrder: Bool = false) -> SIMD3<Float> {
        guard all(q .>= box.lo) && all(q .<= box.hi) else { return .zero }
        let c0 = box.cell(q), R = box.R, dim = box.dim
        var best = SIMD3<Float>.zero, bestL: Float = 0
        func span(_ c: Int, _ n: Int) -> [Int] { let a = Array(max(c - 1, 0)...min(c + 1, n - 1)); return wrongOrder ? a.reversed() : a }
        for z in span(c0.z, dim.z) { for y in span(c0.y, dim.y) { for x in span(c0.x, dim.x) {
            for j in (wrongOrder ? Array(srcPos.indices.reversed()) : Array(srcPos.indices)) where cellOf[j] == SIMD3(x, y, z) {
                let d = simd_distance(q, srcPos[j])
                if d >= R { continue }
                let f = (1 - d / R) * (1 - d / R)
                var v = srcDelta[j] * f
                let ln = simd_length(v)
                if ln > WearLimbs.spreadMax { v *= WearLimbs.spreadMax / ln }
                let l = simd_length_squared(v)
                if l > bestL { bestL = l; best = v }
            }
        } } }
        return best
    }
}

struct PushCase { var name: String, src: [SIMD3<Float>], delta: [SIMD3<Float>], queries: [SIMD3<Float>] }

enum PushCases {
    struct Lcg { var s: UInt64; mutating func next() -> Float { s = s &* 6364136223846793005 &+ 1442695040888963407; return Float(Double(s >> 40) / Double(1 << 24)) } }
    static func cloud(_ n: Int, seed: UInt64, spread: Float, deltaScale: Float = 0.06) -> ([SIMD3<Float>], [SIMD3<Float>]) {
        var r = Lcg(s: seed)
        var p: [SIMD3<Float>] = [], d: [SIMD3<Float>] = []
        for _ in 0..<n { p.append(SIMD3(r.next(), r.next(), r.next()) * spread); d.append((SIMD3(r.next(), r.next(), r.next()) - 0.5) * deltaScale) }
        return (p, d)
    }
    static func around(_ pts: [SIMD3<Float>], seed: UInt64, count: Int, jitter: Float) -> [SIMD3<Float>] {
        var r = Lcg(s: seed), q: [SIMD3<Float>] = []
        for k in 0..<count { let b = pts[k % pts.count]; q.append(b + (SIMD3(r.next(), r.next(), r.next()) - 0.5) * jitter) }
        return q
    }
    static func parse(_ s: String) -> [SIMD3<Float>] {
        s.split(separator: ";").map { t in let c = t.split(separator: ",").map { Float(bitPattern: UInt32($0, radix: 16)!) }; return SIMD3(c[0], c[1], c[2]) }
    }

    static func all() -> [PushCase] {
        var out: [PushCase] = []
        // real sets (the rigs, the base build): the queries are the exact points `share` was asked about
        for s in WearPushFixture.sets { let p = parse(s.src), d = parse(s.delta), q = parse(s.queries); if !p.isEmpty { out.append(PushCase(name: "real " + s.title, src: p, delta: d, queries: q + p + around(p, seed: 7, count: 300, jitter: 0.05))) } }
        // random clouds: 1 source ... 600 sources (the cap), tight and wide
        for (i, (n, spread)) in [(1, 0.2), (2, 0.1), (5, 0.3), (40, 0.5), (200, 0.8), (600, 1.2), (600, 0.1), (300, 6.0)].enumerated() {
            let (p, d) = cloud(n, seed: UInt64(11 + i), spread: Float(spread))
            out.append(PushCase(name: "cloud \(n) x \(spread)", src: p, delta: d, queries: around(p, seed: 99 + UInt64(i), count: 3000, jitter: 0.2) + p))
        }
        // a lattice exactly on the cell borders (multiples of R from the lowest source), duplicates (other deltas, equal deltas), and queries on / one ulp off every border
        let R = WearLimbs.spread
        var p: [SIMD3<Float>] = [], d: [SIMD3<Float>] = []
        for z in 0..<4 { for y in 0..<4 { for x in 0..<4 { p.append(SIMD3(Float(x), Float(y), Float(z)) * R); d.append(SIMD3(0.01 * Float(x + 1), 0.02, -0.01 * Float(z + 1))) } } }
        p += p.prefix(20); d += d.prefix(20).map { $0 * -1 }
        p += p.prefix(10); d += d.prefix(10)
        var q: [SIMD3<Float>] = p
        for s in p { for e in [SIMD3<Float>(1, 0, 0), SIMD3(0, 1, 0), SIMD3(0, 0, 1), SIMD3(1, 1, 1)] {
            q.append(s + e * R); q.append(s - e * R); q.append(s + e * R * 0.5)
            var u = s; u.x = u.x.nextUp; q.append(u); u = s; u.y = u.y.nextDown; q.append(u); u = s + e * R; u.z = u.z.nextUp; q.append(u) } }
        out.append(PushCase(name: "border lattice with duplicates", src: p, delta: d, queries: q))
        // TIES: two sources mirrored about the query (exactly equal distance), deltas d and -d (equal squared length): the one visited first wins, so the cell order decides
        for axis in 0..<3 {
            for scale in [Float(1), 0.5, 0.999, 1.001] {
                var e = SIMD3<Float>(0, 0, 0); e[axis] = 1
                let h = R * 0.5 * scale
                let a = e * -h, b = e * h
                let dd = SIMD3<Float>(0.004, -0.003, 0.002)
                out.append(PushCase(name: "tie axis \(axis) scale \(scale) d", src: [a, b], delta: [dd, -dd], queries: [.zero, e * 1e-4, e * -1e-4]))
                out.append(PushCase(name: "tie axis \(axis) scale \(scale) reversed", src: [b, a], delta: [-dd, dd], queries: [.zero]))
                out.append(PushCase(name: "tie axis \(axis) scale \(scale) three", src: [a, b, SIMD3(0, 0, 0) + e * 1e-3], delta: [dd, -dd, dd * 0.0001], queries: [.zero]))
            }
        }
        // one source, many at one point
        let one = [SIMD3<Float>(0.3, 0.2, 0.1)]
        out.append(PushCase(name: "one source", src: one, delta: [SIMD3(0.02, 0, 0)], queries: around(one, seed: 5, count: 400, jitter: 0.3) + one))
        out.append(PushCase(name: "50 sources at one point", src: Array(repeating: one[0], count: 50), delta: (0..<50).map { SIMD3(Float($0) * 0.001, 0, 0) }, queries: around(one, seed: 6, count: 400, jitter: 0.3) + one))
        // huge boxes: two clusters 8 m (dense grid still affordable), 40 m, 500 m and 100 km apart (oracle only)
        for (gap, seed) in [(Float(8), UInt64(21)), (Float(40), 22), (Float(500), 23), (Float(1e5), 24)] {
            var (p, d) = cloud(40, seed: seed, spread: 0.4)
            let (p2, d2) = cloud(40, seed: seed + 100, spread: 0.4)
            p += p2.map { $0 + SIMD3(gap, gap * 0.5, -gap) }; d += d2
            out.append(PushCase(name: "two clusters \(gap) m apart", src: p, delta: d, queries: around(p, seed: seed + 5, count: 800, jitter: 0.15)))
        }
        // non-finite deltas (positions finite): the old code does not trap on these
        var (pp, dd) = cloud(60, seed: 31, spread: 0.3)
        dd[3] = SIMD3(.nan, 0, 0); dd[10] = SIMD3(.infinity, 0, 0); dd[20] = SIMD3(0, -.infinity, 1)
        out.append(PushCase(name: "non-finite deltas", src: pp, delta: dd, queries: around(pp, seed: 32, count: 1500, jitter: 0.1)))
        // a single far source: the padded box is one cell wide however far it is (the old code survives it)
        for far in [SIMD3<Float>(1000, 0, 0), SIMD3(3.0e38, 0, 0), SIMD3(1e30, 1e30, 1e30)] { out.append(PushCase(name: "single source at \(far)", src: [far], delta: [SIMD3(0.02, 0, 0)], queries: [far, far + SIMD3(0.01, 0, 0), .zero])) }
        return out
    }
    static func bits(_ v: SIMD3<Float>) -> [UInt32] { [v.x.bitPattern, v.y.bitPattern, v.z.bitPattern] }
}

@MainActor
final class WearPushShareTests: XCTestCase {
    /// The dense old copy and the oracle agree bit for bit on every case whose dense grid fits in memory (so the oracle stands in for the old code on the rest).
    func testOldDenseEqualsOracle() {
        var queries = 0, dense = 0, oracleOnly = 0
        for c in PushCases.all() {
            let box = PushBox(c.src), cellOf = c.src.map { box.cell($0) }
            let old = OldDense(c.src, c.delta)
            if old == nil { oracleOnly += 1 } else { dense += 1 }
            for q in c.queries {
                let o = PushOracle.share(box, q, c.src, c.delta, cellOf: cellOf)
                if let old { let b = old.share(q); if PushCases.bits(b) != PushCases.bits(o) { XCTFail("\(c.name): old dense \(b) != oracle \(o) at \(q)"); return } }
                queries += 1
            }
        }
        print("PUSHSHARE old dense vs oracle: \(queries) queries, \(dense) cases with the dense grid, \(oracleOnly) oracle-only")
        XCTAssertGreaterThan(queries, 20000)
    }

    /// The cases are able to tell the visit order apart: visiting the 27 cells in a different order (x downwards, sources last-first) changes the chosen vector for some queries (ties), so the equality
    /// tests above would fail for a lookup that visited in another order.
    func testCasesDiscriminateVisitOrder() {
        var differ = 0, tieCasesDiffer = 0
        for c in PushCases.all() {
            let box = PushBox(c.src), cellOf = c.src.map { box.cell($0) }
            var d = 0
            for q in c.queries where PushCases.bits(PushOracle.share(box, q, c.src, c.delta, cellOf: cellOf)) != PushCases.bits(PushOracle.share(box, q, c.src, c.delta, cellOf: cellOf, wrongOrder: true)) { d += 1 }
            differ += d
            if c.name.hasPrefix("tie "), d > 0 { tieCasesDiffer += 1 }
        }
        print("PUSHSHARE a wrong visit order changes \(differ) answers, in \(tieCasesDiffer) tie cases")
        XCTAssertGreaterThan(tieCasesDiffer, 6)
        XCTAssertGreaterThan(differ, 20)
    }
}
