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
                  "bucketNavy", "snapbackDc", "porkpieCamel", "beanieChunky", "boaterStraw", "bowlerHat", "laurelGold", "beanieEarflap", "mdCap", "vaCap", "capeMd", "bucketCamo", "skiGoggles", "nerdGlasses", "slippersFuzzy"] { if let l = WearLook(rawValue: n) { out.append(l) } }
        for n in (ProcessInfo.processInfo.environment["PACK2_EXTRA"] ?? "").split(separator: ",") { if let l = WearLook(rawValue: String(n)) { out.append(l) } }
        return out
    }()
    /// (full yaw, full dist, close yaw, close dist, close target in body rest coordinates, or nil for arm / feet)
    static func plan(_ l: WearLook) -> (fy: Float, fd: Float, cy: Float, cd: Float, target: SIMD3<Float>?) {
        switch l.rawValue {
        case "capBaker": return (0.6, 3.0, 0.55, 2.2, SIMD3(0, 1.2, 0.1))
        case "retroRound", "shieldShades", "catPastel", "pixelShades", "heartGloss": return (0.6, 3.0, 0.45, 2.0, SIMD3(0, 0.9, 0.3))
        case "bucketCamo": return (0.6, 3.4, 0.55, 2.7, SIMD3(0, 1.2, 0.05))
        case "skiGoggles": return (0.6, 3.2, 0.45, 2.1, SIMD3(0, 1.12, 0.25))
        case "nerdGlasses": return (0.6, 3.0, 0.45, 2.0, SIMD3(0, 0.9, 0.3))
        case "slippersFuzzy": return (0.6, 3.0, 0.95, 1.2, nil)
        case "capeMd": return (2.5, 3.2, 2.5, 2.4, SIMD3(0, 0.55, -0.35))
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

// MARK: the Maryland flag cape (DMV pack): captures on Bob, Lavender (wings) and Pip (tail), and a walking clip
extension WearCaptureTests {
    /// PACK2_HERO_DIR=<dir>: room_capeMd_rest / _walk (Bob), room_capeMd_taro (rig 3, the winged Lavender) and room_capeMd_lemon (rig 1, Pip with his tail), plus cape_md_walk.mp4 (Bob walking, 600 px).
    func testCapeMdShots() throws {
        guard let d = ProcessInfo.processInfo.environment["PACK2_HERO_DIR"], !d.isEmpty else { throw XCTSkip("PACK2_HERO_DIR not set") }
        try FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true)
        DayClock.shared.forcedHour = 12
        W = 900; H = 900
        let lab = setUpLab([SIMD2(-1.7, -0.3), SIMD2(1.7, -0.3), SIMD2(-0.9, 1.9), SIMD2(1.0, 1.9)], seed: 3)
        let (ren, target) = try renderer(lab)
        let outfit: Outfit = [.body: .capeMd]
        let outfits = [Outfit](repeating: outfit, count: 4)
        let sets = dress(lab, outfits)
        func step(_ n: Int) {
            for _ in 0..<n {
                lab.tick(watching: false)
                for (k, q) in lab.rigs.enumerated() {
                    q.skinner.jelly.tick(brain: q.brain, sim: q.sim, dt: q.sim.stepDt)
                    sets[k].tick(id: 0, brain: q.brain, sim: q.sim, outfit: outfit, role: .none, hideAll: false, dt: 1.0 / 60)
                }
            }
        }
        func cam(_ k: Int, yaw: Float, dist: Float, at tgtRest: SIMD3<Float>) -> CameraState {
            let r = lab.rigs[k]
            let pose = r.sim.bodyPose(iterations: 3)
            var fwd = pose.rotation.act(SIMD3<Float>(0, 0, 1)); fwd.y = 0; fwd = simd_normalize(fwd)
            let dir = SIMD3<Float>(fwd.x * cosf(yaw) + fwd.z * sinf(yaw), 0, -fwd.x * sinf(yaw) + fwd.z * cosf(yaw))
            let sq = r.sim.attractor.squash, sxz = 1 / sq.squareRoot()
            let M = simd_float3x3(pose.rotation) * simd_float3x3(diagonal: SIMD3(sxz, sq, sxz))
            let tgt = pose.centroid + M * (tgtRest - r.sim.restCentroid)
            return Self.lookCamera(target: tgt, dir: dir, dist: dist, aspect: Float(W) / Float(H), lift: 0.1)
        }
        func shot(_ k: Int, yaw: Float, dist: Float, at t: SIMD3<Float>, _ name: String) throws {
            let img = composite(lab, sets, outfits, ren, target, cam: cam(k, yaw: yaw, dist: dist, at: t), rigFilter: k)
            try XCTUnwrap(img.uiImage()?.pngData()).write(to: URL(fileURLWithPath: "\(d)/room_capeMd_\(name).png"))
        }
        step(60 * 2)
        let t = SIMD3<Float>(0, 0.50, -0.2)
        try shot(0, yaw: 2.5, dist: 3.5, at: t, "rest")
        // Bob walks: mid-stride frames from behind, and a 600 px clip
        let r0 = lab.rigs[0]
        let way: [SIMD2<Float>] = [SIMD2(-1.7, 1.4), SIMD2(0.2, 0.8), SIMD2(-1.7, -0.3), SIMD2(0.2, 0.4)]
        var wi = 0
        W = 600; H = 600
        let mp4 = MP4Out(url: URL(fileURLWithPath: "\(d)/cape_md_walk.mp4"), w: 600, h: 600, fps: 30)
        r0.brain.request(.goTo(way[0]))
        for f in 0..<(4 * 60) {
            step(1)
            if f % 100 == 99 { wi = (wi + 1) % way.count; r0.brain.request(.goTo(way[wi])) }
            if f % 2 == 1 {
                let img = composite(lab, sets, outfits, ren, target, cam: cam(0, yaw: 2.6, dist: 4.2, at: SIMD3(0, 0.42, -0.2)), rigFilter: 0)
                mp4?.add(img.bgra)
                if f == 119 || f == 149 { W = 900; H = 900; try shot(0, yaw: 2.5, dist: 3.5, at: t, f == 119 ? "walk" : "walk2"); W = 600; H = 600 }
            }
        }
        mp4?.finish()
    }
}


extension FeatureCaptureTests {
    /// PACK2_HERO_DIR=<dir>: the Maryland flag cape on the species with extras: Pip (id 1, tail and spines), Lavender (3, wings) and Pearl (5, white wings), at rest and mid-hop, from the back 3/4.
    func testCapeMdSpecies() throws {
        guard let d = ProcessInfo.processInfo.environment["PACK2_HERO_DIR"], !d.isEmpty else { throw XCTSkip("PACK2_HERO_DIR not set") }
        try FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true)
        DayClock.shared.forcedHour = 12
        let outfit: Outfit = [.body: .capeMd]
        for (name, id) in [("lemon", 1), ("taro", 3), ("pearl", 5)] {
            for (state, frames) in [("rest", 0), ("hop", 32)] {
                let ch = Char(id: id, outfit: outfit)
                let img = try closeup(ch, yaw: Float.pi * 1.2, label: "\(name) \(state)", dist: 4.4, lookY: 0.15, lookBack: 0.5, lift: 0.3) { lab, dr in
                    guard frames > 0 else { return }
                    let r = lab.rigs[0]
                    r.brain.idleForced = true; _ = r.brain.idleStart(.joy, r.sim)
                    for _ in 0..<frames { lab.tick(watching: false); self.tick(dr, 0, r, ch) }
                }
                try write(img, "\(d)/species_capeMd_\(name)_\(state).png")
            }
        }
    }
}


// MARK: the rain boots splash (batch D): a rare, quiet spray under a landing boot
extension WearCaptureTests {
    /// The splash fires only for the rain boots, on a fraction of the steps, never faster than WornSet.splashMinGap; sneakers and bare feet never splash.
    func testRainBootsSplashIsRareAndOnlyForRainBoots() throws {
        var counts: [String: Int] = [:]
        let way: [SIMD2<Float>] = [SIMD2(-1.7, 1.4), SIMD2(0.2, 0.8), SIMD2(-1.7, -0.3), SIMD2(0.2, 0.4)]
        for (name, feet) in [("rain", Optional(WearLook.rainBoots)), ("sneaker", Optional(WearLook.sneakerMint)), ("bare", nil)] {
            let lab = setUpLab([SIMD2(-1.7, -0.3)], seed: 3)
            let outfit: Outfit = feet.map { [.feet: $0] } ?? [:]
            let sets = dress(lab, [outfit])
            let r = lab.rigs[0]; r.brain.shoesWorn = feet != nil
            func step() {
                lab.tick(watching: false); r.skinner.jelly.tick(brain: r.brain, sim: r.sim, dt: r.sim.stepDt)
                sets[0].tick(id: 0, brain: r.brain, sim: r.sim, outfit: outfit, role: .none, hideAll: false, dt: 1.0 / 60)
            }
            for _ in 0..<120 { step() }
            for f in 0..<(60 * 8) { if f % 100 == 0 { r.brain.request(.goTo(way[(f / 100) % way.count])) }; step() }
            counts[name] = sets[0].splashEvents
            SocialTests.keep.removeAll()
        }
        XCTAssertGreaterThan(counts["rain"] ?? 0, 0, "walking in rain boots splashes now and then")
        XCTAssertLessThanOrEqual(counts["rain"] ?? 99, Int(8 / WornSet.splashMinGap) + 1, "never faster than the minimum gap")
        XCTAssertEqual(counts["sneaker"], 0); XCTAssertEqual(counts["bare"], 0)
    }

    /// PACK2_HERO_DIR=<dir>: rainboots_splash.mp4, Bob walking in the rain boots (4 s, 600 px, a low 3/4 camera that follows him).
    func testRainBootsSplashClip() throws {
        guard let d = ProcessInfo.processInfo.environment["PACK2_HERO_DIR"], !d.isEmpty else { throw XCTSkip("PACK2_HERO_DIR not set") }
        try FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true)
        DayClock.shared.forcedHour = 12
        W = 600; H = 600
        let lab = setUpLab([SIMD2(-1.7, -0.3)], seed: 3)
        let (ren, target) = try renderer(lab)
        let outfit: Outfit = [.feet: .rainBoots]
        let sets = dress(lab, [outfit])
        let r = lab.rigs[0]; r.brain.shoesWorn = true
        func step() {
            lab.tick(watching: false); r.skinner.jelly.tick(brain: r.brain, sim: r.sim, dt: r.sim.stepDt)
            sets[0].tick(id: 0, brain: r.brain, sim: r.sim, outfit: outfit, role: .none, hideAll: false, dt: 1.0 / 60)
        }
        for _ in 0..<120 { step() }
        let way: [SIMD2<Float>] = [SIMD2(-1.7, 1.4), SIMD2(0.2, 0.8), SIMD2(-1.7, -0.3), SIMD2(0.2, 0.4)]
        let mp4 = MP4Out(url: URL(fileURLWithPath: "\(d)/rainboots_splash.mp4"), w: 600, h: 600, fps: 30)
        r.brain.request(.goTo(way[0]))
        var shots = 0
        for f in 0..<(4 * 60) {
            step()
            if f % 100 == 99 { r.brain.request(.goTo(way[((f + 1) / 100) % way.count])) }
            if f % 2 == 1 {
                let c = r.sim.centroid()
                let cam = Self.lookCamera(target: SIMD3(c.x, 0.12, c.z), dir: simd_normalize(SIMD3(0.35, 0, 1)), dist: 2.3, aspect: 1, lift: 0.3)
                let img = composite(lab, sets, [outfit], ren, target, cam: cam, rigFilter: 0)
                mp4?.add(img.bgra)
                if sets[0].splashes.isActive, shots < 2, f > 30 { try XCTUnwrap(img.uiImage()?.pngData()).write(to: URL(fileURLWithPath: "\(d)/room_rainSplash\(shots).png")); shots += 1 }
            }
        }
        mp4?.finish()
    }
}
