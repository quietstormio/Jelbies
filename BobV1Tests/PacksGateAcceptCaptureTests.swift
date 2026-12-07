//
//  PacksGateAcceptCaptureTests.swift
//  Acceptance aid (test-only, packs round 3): redraws the OLD four-view design sheet for a face-slot look (the layout the owner was sent for the
//  Star-stud shades before the five-tile shades path existed). It copies the generic `design` branch of PackFitCaptureTests.testExtraBob.
//  PACKEXTRA_DIR, PACKEXTRA_LOOKS (face-slot look raw values). Writes design_<look>.png. Skipped unless PACKEXTRA_DIR is set.
//
import XCTest
import simd
import UIKit
@testable import BobV1

extension PackFitCaptureTests {
    func testAcceptOldFaceSheet() throws {
        guard let d = ProcessInfo.processInfo.environment["PACKEXTRA_DIR"], !d.isEmpty else { throw XCTSkip("PACKEXTRA_DIR not set") }
        try FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true)
        let T = 800
        let names = (ProcessInfo.processInfo.environment["PACKEXTRA_LOOKS"] ?? "").split(separator: ",").map(String.init)
        for n in names {
            guard let l = WearGenerated.rows.map(\.look).first(where: { $0.rawValue == n }) else { continue }
            let tgt = SIMD3<Float>(0, 0.88, 0), dist: Float = 2.2
            let spec: [(Float, Float, String)] = [(0, 4, "front"), (0.52, 8, "three-quarter"), (.pi / 2, 3, "side")]
            var tiles: [UIImage] = []
            let st0 = makeStage(0, [l.slot: l])
            for (yaw, elev, lb) in spec { tiles.append(label(try draw(st0, View(yaw: yaw, dist: dist, elev: elev * .pi / 180, target: tgt, arm: false), size: T), "\(l.title): \(lb)")) }
            let st = makeStage(0, [l.slot: l]); reach(.walk, st)
            tiles.append(label(try draw(st, View(yaw: 0.52, dist: dist, elev: 8 * .pi / 180, target: tgt, arm: false), size: T), "\(l.title): walking"))
            let stw = makeStage(0, [l.slot: l])
            tiles.append(label(try draw(stw, View(yaw: 0, dist: 4.2, elev: 10 * .pi / 180, target: SIMD3(0, 0.8, 0)), size: T), "\(l.title): whole Jelmiko, room distance"))
            try write(sheet(tiles, cols: 2, header: "\(l.title) on Bob (after), tiles \(T) px"), "\(d)/design_\(l.rawValue).png")
            print("PACKEXTRA oldface \(l.rawValue) ok")
        }
    }
}
