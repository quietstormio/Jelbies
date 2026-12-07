//
//  WearSplashReserveTests.swift
//  perf-pushgrid-r1. PuffEffect.append into a fresh builder (the translucent mesh of WornSet.frame) with 9 / 18 / 27 / 54 live instances (a rain-boot landing spawns 9; 27 = three wearers),
//  as built and with one capacity reserve first (what WornSet.frame does now): the appended mesh must be byte-identical; the cost is printed (and written to PUSHPROBE_OUT when set).
//
import XCTest
import simd
@testable import BobV1

@MainActor
final class WearSplashReserveTests: XCTestCase {
    func testReserveKeepsTheMeshAndCutsTheCopying() {
        XCTAssertTrue(PerfAllocCounter.install())
        let sphere = DiningModels.puffSphere(theme: RoomTheme())
        var out = ["sphere: \(sphere.vertices.count) vertices, \(sphere.indices.count) indices, RoomVertex stride \(MemoryLayout<RoomVertex>.stride) B; 6 spheres per instance"]
        func hash(_ m: RoomMesh) -> UInt64 { var h: UInt64 = 0xcbf29ce484222325; m.vertices.withUnsafeBytes { WearPerfIdentityTests.fnv(&h, $0) }; m.indices.withUnsafeBytes { WearPerfIdentityTests.fnv(&h, $0) }; return h }
        for n in [9, 18, 27, 54] {
            let pe = PuffEffect()
            for k in 0..<n { pe.spawn(at: SIMD3(Float(k) * 0.07, 0.01, Float(k % 3) * 0.05), radius: k % 9 < 3 ? 0.046 : 0.022) }
            pe.update(dt: 0.1)
            var hashes: [UInt64] = [], bytesOf: [Int] = [], line = "instances \(n):"
            for reserve in [false, true] {
                var best = Double.infinity, bytes = 0, allocs = 0, h: UInt64 = 0, finalVerts = 0
                for rep in 0..<5 {
                    let b = RoomMeshBuilder(); b.material = .plain
                    let t0 = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
                    if reserve { b.mesh.vertices.reserveCapacity(n * 6 * sphere.vertices.count); b.mesh.indices.reserveCapacity(n * 6 * sphere.indices.count) }
                    pe.append(to: b, sphere: sphere)
                    best = min(best, Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - t0) / 1000)
                    if rep == 0 {
                        h = hash(b.mesh); finalVerts = b.mesh.vertices.count
                        let b2 = RoomMeshBuilder(); b2.material = .plain
                        let a = PerfAllocCounter.measure { if reserve { b2.mesh.vertices.reserveCapacity(n * 6 * sphere.vertices.count); b2.mesh.indices.reserveCapacity(n * 6 * sphere.indices.count) }; pe.append(to: b2, sphere: sphere) }
                        bytes = a.bytes; allocs = a.count
                    }
                }
                hashes.append(h); bytesOf.append(bytes)
                line += String(format: " | %@: %d vertices, %.0f us, %d allocs, %d bytes (final mesh %d B)", reserve ? "reserved once" : "as built", finalVerts, best, allocs, bytes, finalVerts * MemoryLayout<RoomVertex>.stride)
            }
            line += " | mesh hash identical: \(hashes[0] == hashes[1])"
            out.append(line)
            XCTAssertEqual(hashes[0], hashes[1])
            XCTAssertLessThan(bytesOf[1], bytesOf[0] / 4)
        }
        print("PUSHPROBE splash\n" + out.joined(separator: "\n"))
        if let d = ProcessInfo.processInfo.environment["PUSHPROBE_OUT"] { try? out.joined(separator: "\n").write(toFile: d + "/splash_reserve_\(ProcessInfo.processInfo.environment["PUSHPROBE_TAG"] ?? "run").txt", atomically: true, encoding: .utf8) }
    }
}
