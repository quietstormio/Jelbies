//
//  Pack2HeroTests.swift
//  Capture aid, not a regression test: when PACK2_HERO_DIR is set (TEST_RUNNER_PACK2_HERO_DIR) writes the shop-style picture (the piece worn on the rest Jelbie, StoreThumb's own render and framing)
//  of each clothing-pack-2 pilot piece at 1024 px, plus the same piece at card size (200) for a size check.
//

import XCTest
import UIKit
import simd
@testable import BobV1

@MainActor
final class Pack2HeroTests: XCTestCase {
    func testHeroRenders() throws {
        guard let dir = ProcessInfo.processInfo.environment["PACK2_HERO_DIR"], !dir.isEmpty else { throw XCTSkip("PACK2_HERO_DIR not set") }
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        for l in Pack2Capture.looks {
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


/// The looks of the capture and, per look, where the close-up camera goes (body rest coordinates; nil = the arm's wrist / the foot beans).
enum Pack2Capture {
    static let looks: [WearLook] = {
        var out: [WearLook] = [.starBangle]
        for n in ["capBaker", "aviatorsGold", "watchSport", "clogsComfy", "headphonesStudio", "retroRound", "shieldShades", "catPastel", "pixelShades", "heartGloss", "heartBoppers", "heartBracelet",
                  "bucketNavy", "snapbackDc", "porkpieCamel", "beanieChunky", "boaterStraw", "bowlerHat", "laurelGold", "beanieEarflap", "mdCap", "vaCap"] { if let l = WearLook(rawValue: n) { out.append(l) } }
        for n in (ProcessInfo.processInfo.environment["PACK2_EXTRA"] ?? "").split(separator: ",") { if let l = WearLook(rawValue: String(n)) { out.append(l) } }
        return out
    }()
    /// (full yaw, full dist, close yaw, close dist, close target in body rest coordinates, or nil for arm / feet)
    static func plan(_ l: WearLook) -> (fy: Float, fd: Float, cy: Float, cd: Float, target: SIMD3<Float>?) {
        switch l.rawValue {
        case "capBaker": return (0.6, 3.0, 0.55, 2.2, SIMD3(0, 1.2, 0.1))
        case "retroRound", "shieldShades", "catPastel", "pixelShades", "heartGloss": return (0.6, 3.0, 0.45, 2.0, SIMD3(0, 0.9, 0.3))
        case "mdCap", "vaCap": return (0.65, 3.4, 0.65, 2.6, SIMD3(0, 1.2, 0.05))
        case "snapbackDc": return (-2.5, 3.4, -2.5, 2.7, SIMD3(0, 1.2, -0.05))
        case "bucketNavy", "porkpieCamel", "beanieChunky", "boaterStraw", "bowlerHat", "laurelGold", "beanieEarflap": return (0.6, 3.4, 0.55, 2.7, SIMD3(0, 1.2, 0.05))
        case "heartBoppers": return (0.6, 3.0, 0.55, 2.3, SIMD3(0, 1.35, 0.0))
        case "aviatorsGold", "wayfarerBlack": return (0.6, 3.0, 0.45, 2.0, SIMD3(0, 0.9, 0.3))
        case "headphonesStudio": return (1.0, 3.0, 0.95, 1.7, SIMD3(0.45, 1.05, 0.1))
        case "clogsComfy": return (0.6, 3.0, 0.95, 1.2, nil)
        default: return (0.9, 3.0, 0.8, 0.9, nil)
        }
    }
}

extension WearCaptureTests {
    /// Real-room shots of Bob (palette 0) wearing each pack-2 pilot piece: a large 3/4 full-body picture and a tight close-up of the piece.
    func testPack2RoomShots() throws {
        guard let d = ProcessInfo.processInfo.environment["PACK2_HERO_DIR"], !d.isEmpty else { throw XCTSkip("PACK2_HERO_DIR not set") }
        try FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true)
        let only = ProcessInfo.processInfo.environment["PACK2_ONLY"]?.split(separator: ",").map(String.init)
        let px = Int(ProcessInfo.processInfo.environment["PACK2_PX"] ?? "") ?? 1400
        W = px; H = px
        DayClock.shared.forcedHour = 12
        func env(_ k: String) -> [Float] { (ProcessInfo.processInfo.environment[k] ?? "").split(separator: ",").compactMap { Float($0) } }
        for l in Pack2Capture.looks where only == nil || only!.contains(l.rawValue) {
            var pl = Pack2Capture.plan(l)
            let o = env("PACK2_CAM_\(l.rawValue)")          // fy, fd, cy, cd, tx, ty, tz
            if o.count >= 4 { pl.fy = o[0]; pl.fd = o[1]; pl.cy = o[2]; pl.cd = o[3] }
            if o.count >= 7 { pl.target = SIMD3(o[4], o[5], o[6]) }
            let outfit: [WearSlot: WearLook] = [l.slot: l]
            for (kind, yaw, dist) in [("full", pl.fy, pl.fd), ("close", pl.cy, pl.cd)] {
                let lab = setUpLab([SIMD2(0.2, 0.6), SIMD2(30, 30), SIMD2(32, 30)], seed: 3)
                let (ren, target) = try renderer(lab)
                let sets = dress(lab, [outfit])
                let r = lab.rigs[0]
                let pose = r.sim.bodyPose(iterations: 3)
                var fwd = pose.rotation.act(SIMD3<Float>(0, 0, 1)); fwd.y = 0
                fwd = simd_normalize(fwd)
                let dir = SIMD3<Float>(fwd.x * cosf(yaw) + fwd.z * sinf(yaw), 0, -fwd.x * sinf(yaw) + fwd.z * cosf(yaw))
                let c = pose.centroid
                var tgt = SIMD3(c.x, c.y - 0.05, c.z)
                if kind == "close" {
                    let sq = r.sim.attractor.squash, sxz = 1 / sq.squareRoot()
                    let M = simd_float3x3(pose.rotation) * simd_float3x3(diagonal: SIMD3(sxz, sq, sxz))
                    if let t = pl.target { tgt = pose.centroid + M * (t - r.sim.restCentroid) }
                    else if l.slot == .hands {
                        let fr = GameCare.armFrames(brain: r.brain, sim: r.sim)
                        let side = env("PACK2_ARM").first.map { Int($0) } ?? 1
                        tgt = fr[side].b + (fr[side].a - fr[side].b) * 0.3
                    } else if let beans = GameCare.footBeans(brain: r.brain, sim: r.sim, skinner: r.skinner) {
                        var m = SIMD3<Float>.zero; for s in 0..<2 { for v in beans[s] { m += v } }
                        tgt = m / Float(beans[0].count * 2) + SIMD3(0, 0.02, 0)
                    }
                }
                print("PACK2 \(l.rawValue) \(kind) centroid \(c) target \(tgt) floor \(r.sim.floorY)")
                let cam = Self.lookCamera(target: tgt, dir: dir, dist: dist, aspect: 1, lift: kind == "close" && l.slot == .feet ? (l.rawValue == "clogsComfy" ? 0.3 : 0.0) : 0.1)
                let img = composite(lab, sets, [outfit], ren, target, cam: cam)
                try XCTUnwrap(img.uiImage()?.pngData()).write(to: URL(fileURLWithPath: "\(d)/room_\(l.rawValue)_\(kind).png"))
            }
            print("ROOM \(l.rawValue) ok")
        }
    }
}
