//
//  Pack2HeroTests.swift
//  Capture aid, not a regression test: when PACK2_HERO_DIR is set (TEST_RUNNER_PACK2_HERO_DIR) writes the shop-style picture (the piece worn on the rest Jelbie, StoreThumb's own render and framing)
//  of each clothing-pack-2 pilot piece at 1024 px, plus the same piece at card size (200) for a size check.
//

import XCTest
import UIKit
@testable import BobV1

@MainActor
final class Pack2HeroTests: XCTestCase {
    func testHeroRenders() throws {
        guard let dir = ProcessInfo.processInfo.environment["PACK2_HERO_DIR"], !dir.isEmpty else { throw XCTSkip("PACK2_HERO_DIR not set") }
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        for l in [WearLook.haloGold, .starBangle, .sailorCollar] {
            let r = l.row
            let item = StoreItem(id: r.storeID, name: r.title, kind: .wear, price: r.price, perk: nil, description: WearInfo.blurb(r), symbol: r.slot.symbol, wear: l, awarded: false)
            guard let m = StoreThumb.mesh(for: item) else { XCTFail("no mesh \(l)"); continue }
            let a = StoreThumb.angles(for: item)
            var focus = StoreThumb.wornFocus(l)
            if let s = ProcessInfo.processInfo.environment["PACK2_HERO_RADIUS_SCALE"].flatMap({ Float($0) }) { focus.1 *= s }
            for (name, yaw) in [("front", a.yaw), ("front0", Float(0.0)), ("q34", Float(0.9))] {
                let big = StoreThumb.image("pack2-\(l.rawValue)-\(name)-1024", mesh: m, size: 1024, yaw: yaw, pitch: a.pitch, focus: focus)
                try XCTUnwrap(big?.pngData()).write(to: URL(fileURLWithPath: "\(dir)/hero_\(l.rawValue)_\(name).png"))
            }
            if let small = StoreThumb.image(for: item) { try XCTUnwrap(small.pngData()).write(to: URL(fileURLWithPath: "\(dir)/card_\(l.rawValue).png")) }
            print("HERO \(l.rawValue) ok")
        }
    }
}
