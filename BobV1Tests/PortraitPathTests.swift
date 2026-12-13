//
//  PortraitPathTests.swift
//  The widget portrait maker's new path (time-sliced walk, GPU wait without blocking main) writes the SAME bytes as the old path
//  (15-tick slices, blocking wait): pixel hashes and PNG-file hashes, for three palettes / looks. A second old-path run is the control (is the path deterministic at all).
//

import XCTest
import CryptoKit
@testable import BobV1

@MainActor
final class PortraitPathTests: XCTestCase {
    nonisolated(unsafe) static var keep: [AnyObject] = []

    private func hash(_ b: [UInt8]) -> String { SHA256.hash(data: Data(b)).map { String(format: "%02x", $0) }.joined() }
    private func pngHash(_ px: [UInt8], size: Int) throws -> String {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("portrait-\(UUID().uuidString).png")
        XCTAssertTrue(JellyPortraitRenderer.writePNG(bgra: px, size: size, to: u))
        defer { try? FileManager.default.removeItem(at: u) }
        return hash([UInt8](try Data(contentsOf: u)))
    }

    func testNewPathWritesTheSameBytesAsTheOldPath() async throws {
        let looks: [(Palette, Float, Float)] = [(WidgetBridge.palette(0), 0, 0), (WidgetBridge.palette(1), 0.5, 0), (WidgetBridge.palette(2), 0, 1)]
        let m1 = await JellyPortraitRenderer.make(legacy: true), m2 = await JellyPortraitRenderer.make(legacy: true)
        let old1 = try XCTUnwrap(m1, "Metal renderer"), old2 = try XCTUnwrap(m2)
        let t0 = Date()
        let m3 = await JellyPortraitRenderer.make(legacy: false)
        let new = try XCTUnwrap(m3)
        print("PORTRAITPATH new make \(String(format: "%.2f", Date().timeIntervalSince(t0))) s")
        Self.keep.append(contentsOf: [old1, old2, new])
        for (n, (pal, dirt, sparkle)) in looks.enumerated() {
            let lk = JellyPortraitRenderer.look(dirt: dirt, sparkle: sparkle)
            let a = try XCTUnwrap(old1.render(palette: pal, look: lk))
            let b = try XCTUnwrap(old2.render(palette: pal, look: lk))
            let cc = await new.renderAsync(palette: pal, look: lk)
            let c = try XCTUnwrap(cc)
            let d = try XCTUnwrap(old1.render(palette: pal, look: lk))          // (the same rig, the blocking path again)
            print("PORTRAITPATH look \(n): old \(hash(a).prefix(12)) old-again \(hash(b).prefix(12)) new \(hash(c).prefix(12))")
            XCTAssertEqual(hash(a), hash(b), "control: the old path is deterministic run to run (look \(n))")
            XCTAssertEqual(hash(a), hash(c), "new path pixels == old path pixels (look \(n))")
            XCTAssertEqual(hash(a), hash(d))
            XCTAssertEqual(try pngHash(a, size: old1.size), try pngHash(c, size: new.size), "PNG files identical (look \(n))")
        }
    }
}
