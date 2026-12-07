//
//  WearPushShareNewTests.swift
//  perf-pushgrid-r1. `PushShare` (sorted-cell lookup, WornSet.swift) against the old dense-grid code (OldDense) and the oracle (see WearPushShareTests), bit for bit, on every case in PushCases.
//
import XCTest
import simd
@testable import BobV1

@MainActor
final class WearPushShareNewTests: XCTestCase {
    /// Both paths: the default (flat counting-sorted list for a box of up to PushShare.denseLimit cells, sorted list + binary search beyond) and the sorted-list path forced on EVERY case.
    func testNewEqualsOldAndOracle() {
        var queries = 0, dense = 0, hits = 0, denseMode = 0, sparseMode = 0
        for limit in [PushShare.denseLimit, 0] {
            for c in PushCases.all() {
                guard let g = PushShare(srcPos: c.src, denseLimit: limit) else { XCTFail("\(c.name): PushShare refused a finite case"); continue }
                let box = PushBox(c.src), cellOf = c.src.map { box.cell($0) }
                XCTAssertEqual(g.dim, box.dim, c.name); XCTAssertEqual(PushCases.bits(g.lo), PushCases.bits(box.lo), c.name); XCTAssertEqual(PushCases.bits(g.hi), PushCases.bits(box.hi), c.name)
                XCTAssertEqual(g.dense, Double(box.dim.x) * Double(box.dim.y) * Double(box.dim.z) <= Double(limit), c.name)
                if g.dense { denseMode += 1 } else { sparseMode += 1 }
                let old = OldDense(c.src, c.delta)
                if old != nil { dense += 1 }
                for q in c.queries {
                    let n = g.share(q, srcPos: c.src, srcDelta: c.delta)
                    let o = PushOracle.share(box, q, c.src, c.delta, cellOf: cellOf)
                    if PushCases.bits(n) != PushCases.bits(o) { XCTFail("\(c.name) (dense limit \(limit)): new \(n) != oracle \(o) at \(q)"); return }
                    if let old, PushCases.bits(old.share(q)) != PushCases.bits(n) { XCTFail("\(c.name) (dense limit \(limit)): new != old dense at \(q)"); return }
                    if n != .zero { hits += 1 }
                    queries += 1
                }
            }
        }
        print("PUSHSHARE new vs old/oracle: \(queries) queries (\(hits) with a non-zero share), \(dense) case runs also against the dense grid, \(denseMode) runs in flat mode, \(sparseMode) in sorted-list mode")
        XCTAssertGreaterThan(queries, 40000); XCTAssertGreaterThan(hits, 10000); XCTAssertGreaterThan(denseMode, 40); XCTAssertGreaterThan(sparseMode, 60)
    }
    /// A source that is not a finite point (or a box too big to be a grid at all) gets no spread: the old code trapped (Int(non-finite)) or tried to allocate for ever.
    func testNonFiniteSourcesGiveNoGrid() {
        let ok = SIMD3<Float>(0.1, 0.2, 0.3)
        for bad in [SIMD3<Float>(.nan, 0, 0), SIMD3(0, .infinity, 0), SIMD3(0, 0, -.infinity), SIMD3(.nan, .nan, .nan)] {
            XCTAssertNil(PushShare(srcPos: [ok, bad]), "\(bad)")
            XCTAssertNil(PushShare(srcPos: [bad, ok]), "\(bad)")
            XCTAssertNil(PushShare(srcPos: [bad]), "\(bad)")
        }
        // two finite sources so far apart that the box cannot be counted in cells: no grid either
        XCTAssertNil(PushShare(srcPos: [SIMD3(-3.0e38, 0, 0), SIMD3(3.0e38, 0, 0)]))
        XCTAssertNil(PushShare(srcPos: [SIMD3(0, 0, 0), SIMD3(1e30, 0, 0)]))
    }

    /// Measurement only (no assertion on speed): the cost of building the lookup and answering every query of a case, old dense grid against the new lookup (default mode, and the sorted-list mode
    /// forced): best of 20 runs in microseconds, and bytes allocated by one run (malloc logger). Every query here is inside the box (the worst case: the game's queries mostly fall outside it).
    func testBuildAndLookupCost() {
        XCTAssertTrue(PerfAllocCounter.install())
        var lines = ["case | sources | queries | cells (old grid) | old us | old bytes | new us | new bytes | new sorted-list-mode us | bytes"]
        var sink: Float = 0
        func now() -> UInt64 { clock_gettime_nsec_np(CLOCK_UPTIME_RAW) }
        for c in PushCases.all() where c.name.hasPrefix("real ") || c.name.hasPrefix("cloud 600") || c.name.hasPrefix("two clusters 8") || c.name.hasPrefix("two clusters 40") {
            let box = PushBox(c.src), cells = box.dim.x * box.dim.y * box.dim.z
            func runOld() { if let o = OldDense(c.src, c.delta) { for q in c.queries { sink += o.share(q).x } } }
            func run(_ limit: Int) { if let g = PushShare(srcPos: c.src, denseLimit: limit) { for q in c.queries { sink += g.share(q, srcPos: c.src, srcDelta: c.delta).x } } }
            var bo = Double.infinity, bn = Double.infinity, bs = Double.infinity
            for _ in 0..<20 { var t = now(); runOld(); bo = min(bo, Double(now() - t) / 1000); t = now(); run(PushShare.denseLimit); bn = min(bn, Double(now() - t) / 1000); t = now(); run(0); bs = min(bs, Double(now() - t) / 1000) }
            let ao = PerfAllocCounter.measure { runOld() }, an = PerfAllocCounter.measure { run(PushShare.denseLimit) }, asp = PerfAllocCounter.measure { run(0) }
            lines.append(String(format: "%@ | %d | %d | %d | %.1f | %d | %.1f | %d | %.1f | %d", c.name, c.src.count, c.queries.count, cells, bo, ao.bytes, bn, an.bytes, bs, asp.bytes))
        }
        print("PUSHSHARE cost (sink \(sink))\n" + lines.joined(separator: "\n"))
        if let d = ProcessInfo.processInfo.environment["PUSHPROBE_OUT"] { try? lines.joined(separator: "\n").write(toFile: d + "/share_cost_\(ProcessInfo.processInfo.environment["PUSHPROBE_TAG"] ?? "run").txt", atomically: true, encoding: .utf8) }
    }
}
