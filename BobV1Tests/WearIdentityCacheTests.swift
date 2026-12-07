//
//  WearIdentityCacheTests.swift
//  perf-a3-r1. The second half of WearIdentityLockTests, for code that exists only with perf-wear-r1 (HeadFit.Cache, WornSet.emit(headFit:)): the SAME sequences as the manifests of
//  WearIdentityLockTests (a3_carry.txt, a3_emit_order.txt) replayed with ONE shared cache, reset at the start of each sequence as WornSet.frame() resets it per body.
//  Each test (1) runs the uncached sequence and the cached one in the same process and asserts every line equal (bitwise: the lines hold hashes of the raw bits), and (2) writes the cached lines to
//  a3_carry_cached.txt / a3_emit_order_cached.txt, which must equal the base's a3_carry.txt / a3_emit_order.txt byte for byte.
//

import XCTest
import simd
@testable import BobV1

extension WearIdentityLockTests {
    func testCarryCachedMatchesUncached() throws {
        let d = try outDir()
        let plain = carryLines(call: { c, p, stretch in HeadFit.carry(c, skin: p, body: WearBody.shared, stretch: stretch) }, begin: {})
        let cache = HeadFit.Cache()
        let cached = carryLines(call: { c, p, stretch in HeadFit.carry(c, skin: p, body: WearBody.shared, stretch: stretch, cache: cache) }, begin: { cache.reset() })
        XCTAssertEqual(plain.count, cached.count)
        var bad = 0
        for (a, b) in zip(plain, cached) where a != b { bad += 1; if bad <= 5 { XCTFail("carry differs:\n\(a)\n\(b)") } }
        XCTAssertEqual(bad, 0, "lines that differ between cache: nil and a shared cache")
        try write(Self.carryHeader + cached, d, "a3_carry_cached.txt")
    }

    func testEmitOrderCached() throws {
        let d = try outDir()
        let plain = emitOrderLines(emitOne: { p, m, s, sk, limbs, scale, time in WornSet.emit(p, into: &m, slot: s, skin: sk, limbs: limbs, scale: scale, time: time) }, begin: {})
        let cache = HeadFit.Cache()
        let cached = emitOrderLines(emitOne: { p, m, s, sk, limbs, scale, time in WornSet.emit(p, into: &m, slot: s, skin: sk, limbs: limbs, scale: scale, time: time, headFit: cache) }, begin: { cache.reset() })
        XCTAssertEqual(plain.count, cached.count)
        var bad = 0
        for (a, b) in zip(plain, cached) where a != b { bad += 1; if bad <= 5 { XCTFail("emit order differs:\n\(a)\n\(b)") } }
        XCTAssertEqual(bad, 0, "lines that differ between headFit: nil and a shared cache")
        try write(Self.emitHeader + cached, d, "a3_emit_order_cached.txt")
    }
}
