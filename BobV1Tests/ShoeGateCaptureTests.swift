//
//  ShoeGateCaptureTests.swift
//  Capture aid for the packs-round-3 shoe gate (not a regression test): SHOEGATE_DIR set -> for each look of SHOEGATE_LOOKS (comma list) four big tiles on Bob from the game's own renderer
//  (standing front, standing side, mid-stride with one foot lifted, lying down asleep), one labelled sheet sheet_shoes.png. Reuses the PackFitCaptureTests stage, motions and renderer.
//

import XCTest
import simd
import UIKit
@testable import BobV1

@MainActor
final class ShoeGateCaptureTests: XCTestCase {
    func testShoeGateSheet() throws {
        let env = ProcessInfo.processInfo.environment
        guard let d = env["SHOEGATE_DIR"] ?? env["TEST_RUNNER_SHOEGATE_DIR"], !d.isEmpty else { throw XCTSkip("SHOEGATE_DIR not set") }
        try FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true)
        let T = Int(env["SHOEGATE_TILE"] ?? env["TEST_RUNNER_SHOEGATE_TILE"] ?? "") ?? 640
        let names = (env["SHOEGATE_LOOKS"] ?? env["TEST_RUNNER_SHOEGATE_LOOKS"] ?? "sneakerMint,sneakerCity,sneakerGold,sneakerHeart").split(separator: ",").map(String.init)
        let h = PackFitCaptureTests()
        h.setUp(); defer { h.tearDown() }
        let ft = SIMD3<Float>(0, 0.16, 0)
        var tiles: [UIImage] = []
        for n in names {
            guard let l = WearGenerated.rows.map(\.look).first(where: { $0.rawValue == n }) else { XCTFail("no look \(n)"); continue }
            let st0 = h.makeStage(0, [.feet: l])
            tiles.append(h.label(try h.draw(st0, .init(yaw: 0, dist: 1.5, elev: 8 * .pi / 180, target: ft), size: T), "\(n): standing, front"))
            tiles.append(h.label(try h.draw(st0, .init(yaw: .pi / 2, dist: 1.5, elev: 6 * .pi / 180, target: ft), size: T), "\(n): standing, side"))
            let stw = h.makeStage(0, [.feet: l]); h.reach(.walk, stw); stw.rig.brain.shoesWorn = true
            tiles.append(h.label(try h.draw(stw, .init(yaw: 0.9, dist: 1.4, elev: 4 * .pi / 180, target: SIMD3(0, 0.12, 0)), size: T), "\(n): mid-stride, one foot lifted"))
            let sts = h.makeStage(0, [.feet: l]); h.reach(.sleep, sts); sts.rig.brain.shoesWorn = true
            tiles.append(h.label(try h.draw(sts, .init(yaw: 0.6, dist: 2.1, elev: 12 * .pi / 180, target: SIMD3(0, 0.2, 0)), size: T, masks: true), "\(n): lying down asleep"))
        }
        try h.write(h.sheet(tiles, cols: 4, header: "Shoes on Bob, the game's renderer (tiles \(T) px)"), "\(d)/sheet_shoes.png")
        print("SHOEGATE sheet ok \(tiles.count) tiles")
    }
}
