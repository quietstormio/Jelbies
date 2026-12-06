//
//  ShoeFitCaptureTests.swift  (shoes-fit-r1; inert unless SHOEFIT_CAPDIR is set: TEST_RUNNER_SHOEFIT_CAPDIR=<dir>)
//  Real frames through the app's Metal path (MelonRenderer + RoomRenderer; the shoe mesh built exactly as GameCare.shoeFrame builds it, from the DRAWN skin buffer, gpuPaint on, with the
//  poof applied by GameCare.footBeans). Fixed-step: one sim step is 1/60 s whatever the host does, so a 30 fps row simply shows every second step.
//    testStrips   SHOEFIT_STRIPS="flip,faceplant,cork"  SHOEFIT_VARIANTS="today,eased,none"  -> <dir>/spin_<move>_<variants>.png  (rows: variant x {60,30} fps, 8 tiles each, starting two steps before the first tucked step)
//    testBoard    one tile per species 0..<27 (never a sale list), shoes large, one piece each (cycling the catalogue)
//    testLarge    SHOEFIT_LARGE="sneakerMint:walk:close,rainBoots:hop:close,..." -> <dir>/large_<look>_<move>_<cam>.png strips of 8 consecutive displayed frames at 60 fps
//

import XCTest
import Metal
import simd
import UIKit
@testable import BobV1

@MainActor
final class ShoeFitCaptureTests: XCTestCase {
    nonisolated(unsafe) static var keep: [AnyObject] = []
    nonisolated(unsafe) static var shared: [String: (MelonRenderer, MTLTexture)] = [:]
    static func env(_ k: String) -> String? { ProcessInfo.processInfo.environment[k].flatMap { $0.isEmpty ? nil : $0 } }

    func renderer(_ r: MotionRig, w: Int, h: Int) throws -> (MelonRenderer, MTLTexture) {
        let key = "\(w)x\(h)"
        if let s = Self.shared[key] { return s }
        guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("no Metal") }
        guard let ren = MelonRenderer(device: device, colorPixelFormat: .bgra8Unorm, mesh: MotionRig.renderMesh, simEdges: r.sim.edges, particleCount: r.sim.n, game: true), ren.room != nil else { throw XCTSkip("no renderer") }
        ren.resize(width: w, height: h)
        let td = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        td.usage = [.renderTarget, .shaderRead]; td.storageMode = .shared
        ren.roomCacheEnabled = false
        Self.shared[key] = (ren, device.makeTexture(descriptor: td)!)
        return Self.shared[key]!
    }

    func makeRig(move: String) -> (SocialTests.Lab, MotionRig) {
        let lab = SocialTests.Lab(n: 1, positions: [SIMD2(0.2, 0.6)], quiet: true, seed: 3)
        SocialTests.keep.append(lab)
        let r = lab.rigs[0]
        r.skinner.autoBlink = false; r.brain.feature = .none
        r.brain.autonomy = false; r.brain.expr.enabled = false
        r.brain.shoesWorn = true; r.skinner.legBlendShoes = true
        for _ in 0..<40 { lab.tick(watching: false); r.skinner.jelly.tick(brain: r.brain, sim: r.sim, dt: r.sim.stepDt) }
        switch move {
        case "walk": r.brain.request(.goTo(SIMD2(r.root.x + 4, r.root.y + 0.3)))
        case "run": r.brain.idleForced = true; _ = r.brain.idleStart(.run, r.sim)
        case "hop": r.brain.idleForced = true; _ = r.brain.idleStart(.bounce, r.sim)
        case "spin": r.brain.idleForced = true; _ = r.brain.idleStart(.tail, r.sim)
        case "sit": r.brain.idleForced = true; _ = r.brain.idleStart(.sit, r.sim)
        case "flip": r.brain.startFlip(sim: r.sim)
        case "faceplant": r.brain.startFlip(sim: r.sim, fail: true)
        case "cork": r.brain.idleForced = true; _ = r.brain.idleStart(.corkscrew, r.sim)
        default:
            if move.hasPrefix("idle:"), let k = IdleKind(rawValue: String(move.dropFirst(5))) { r.brain.idleForced = true; _ = r.brain.idleStart(k, r.sim) }
        }
        return (lab, r)
    }

    func facing(_ r: MotionRig) -> (c: SIMD3<Float>, fwd: SIMD3<Float>) {
        let pose = r.sim.bodyPose(iterations: 3)
        var fwd = pose.rotation.act(SIMD3<Float>(0, 0, 1)); fwd.y = 0
        if simd_length(fwd) < 0.2 { fwd = SIMD3(0, 0, 1) }
        return (pose.centroid, simd_normalize(fwd))
    }

    func camera(_ name: String, r: MotionRig, w: Int, h: Int, fixed: (c: SIMD3<Float>, fwd: SIMD3<Float>)? = nil) -> CameraState {
        let (c, fwd) = fixed ?? facing(r)
        let q = simd_normalize(SIMD3(fwd.x * 0.8 + fwd.z * 0.6, 0, fwd.z * 0.8 - fwd.x * 0.6))          // a quarter turn off the front
        let side = simd_normalize(SIMD3(fwd.z, 0, -fwd.x))
        switch name {
        case "room": return GameCamera.camera(aspect: Float(w) / Float(h))
        case "side": return WearSweepR1Tests.lookCamera(target: c, dir: side, dist: 2.7, aspect: 1, lift: 0.08)          // the flips: the whole body from the side, the soles in profile
        case "air": return WearSweepR1Tests.lookCamera(target: c, dir: q, dist: 2.7, aspect: 1, lift: 0.25)
        case "low": return WearSweepR1Tests.lookCamera(target: SIMD3(c.x, r.sim.floorY + 0.05, c.z), dir: fwd, dist: 1.9, aspect: 1, lift: 0.02)
        default: return WearSweepR1Tests.lookCamera(target: SIMD3(c.x, r.sim.floorY + 0.12, c.z), dir: q, dist: 1.9, aspect: 1, lift: 0.35)          // "close": the petting / close-up view
        }
    }

    /// One frame: body + shoes, as the player sees them.
    func frame(_ r: MotionRig, look: WearLook, palette: Palette, flesh: SIMD3<Float>, ren: MelonRenderer, target: MTLTexture, cam: CameraState, w: Int, h: Int, shoes: Bool = true) -> [UInt8] {
        ren.dayHourOverride = 12
        let light = GameCamera.light(centroids: [r.sim.centroid()])
        ren.beginFrame()
        r.skinner.update(x: r.sim.x, index: MotionRig.renderMesh.index, into: ren.dynPointer)
        ren.setHidden(false, body: 0)
        ren.room!.setWear(opaque: RoomMesh(), translucent: RoomMesh(), bounds: [])
        ren.room!.setMasks(opaque: RoomMesh(), translucent: RoomMesh())
        let sb = RoomMeshBuilder(); sb.material = .plain
        if shoes, let beans = GameCare.footBeans(brain: r.brain, sim: r.sim, skinner: r.skinner, drawn: UnsafePointer(ren.dynPointer)) {
            for s in 0..<2 { ShoeModel.buildShell(look, bean: beans[s], floorY: r.sim.floorY, body: flesh, time: 0.4, gpuPaint: true, side: s, into: sb) }
        }
        ren.room!.setShoes(sb.mesh)
        var fp = FrameParams()
        fp.shape = SIMD4<Float>(Shape.T, Shape.Ro, Shape.skin, Shape.pale)
        fp.exposure = 1; fp.meshAlpha = 0
        fp.bg = palette.matte ? melonCreamLinear : melonBackgroundLinear
        ren.setUniforms(camera: cam, light: light, palette: palette, params: fp, viewSize: SIMD2<Float>(Float(w), Float(h)))
        let cmd = ren.queue.makeCommandBuffer()!
        ren.draw(to: target, commandBuffer: cmd, showMesh: false)
        cmd.waitUntilCompleted()
        var px = [UInt8](repeating: 0, count: w * h * 4)
        px.withUnsafeMutableBytes { target.getBytes($0.baseAddress!, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0) }
        return px
    }

    static func image(_ px: [UInt8], w: Int, h: Int) -> UIImage? { LockImage(w: w, h: h, bgra: px).uiImage() }

    /// Tiles in rows -> one PNG (each tile scaled to `tile` px; a label per row on its left edge and a step number on each tile).
    static func sheet(rows: [(label: String, tiles: [(UIImage, String)])], tile: Int, to path: String) {
        let cols = rows.map { $0.tiles.count }.max() ?? 1
        let size = CGSize(width: tile * cols, height: tile * rows.count)
        let fmt = UIGraphicsImageRendererFormat(); fmt.scale = 1; fmt.opaque = true
        let img = UIGraphicsImageRenderer(size: size, format: fmt).image { ctx in
            UIColor(white: 0.1, alpha: 1).setFill(); ctx.fill(CGRect(origin: .zero, size: size))
            for (ri, row) in rows.enumerated() {
                for (ci, t) in row.tiles.enumerated() {
                    t.0.draw(in: CGRect(x: ci * tile, y: ri * tile, width: tile, height: tile))
                    (t.1 as NSString).draw(at: CGPoint(x: ci * tile + 4, y: ri * tile + tile - 16), withAttributes: [.font: UIFont.monospacedSystemFont(ofSize: 11, weight: .bold), .foregroundColor: UIColor.yellow])
                }
                (row.label as NSString).draw(at: CGPoint(x: 4, y: ri * tile + 3), withAttributes: [.font: UIFont.systemFont(ofSize: 13, weight: .heavy), .foregroundColor: UIColor.white, .backgroundColor: UIColor.black.withAlphaComponent(0.6)])
            }
        }
        try? img.pngData()?.write(to: URL(fileURLWithPath: path))
    }

    // MARK: spin strips

    static func apply(_ spec: String) {
        let parts = spec.split(separator: "@", maxSplits: 1).map(String.init)
        GameCare.shoeTuckMode = ShoeTuckMode(rawValue: parts[0]) ?? .eased
        let d = GameCare.ShoeTuckDefaults
        GameCare.shoeTuckSeconds = d.seconds; GameCare.shoeTuckArm = d.arm; GameCare.shoeTuckRate = d.rate; GameCare.shoeTuckHide = d.hide; GameCare.shoeTuckPivot = d.pivot; GameCare.shoeTuckPower = d.power; GameCare.shoeTuckHideMoving = d.hideMoving
        if parts.count == 2 {
            let v = parts[1].split(separator: "/").compactMap { Float($0) }
            if v.count > 0 { GameCare.shoeTuckSeconds = v[0] }
            if v.count > 1 { GameCare.shoeTuckArm = v[1] }
            if v.count > 2 { GameCare.shoeTuckRate = v[2] }
            if v.count > 3 { GameCare.shoeTuckHide = v[3] }
            if v.count > 4 { GameCare.shoeTuckPivot = v[4] }
            if v.count > 5 { GameCare.shoeTuckPower = v[5] }
            if v.count > 6 { GameCare.shoeTuckHideMoving = v[6] }
        }
    }

    /// Steps (1/60 s) of the move at which the shoe is tucked at all (min over both feet), as today's poofShoes sees the drawn legs. nil = never.
    func firstTuckStep(move: String, maxSteps: Int) -> Int? {
        let (lab, r) = makeRig(move: move)
        Self.keep.append(lab)
        for st in 0..<maxSteps {
            lab.tick(watching: false); r.skinner.jelly.tick(brain: r.brain, sim: r.sim, dt: r.sim.stepDt)
            r.render()
            guard let w = ShoeFitMeasureTests.drawnBeans(r), r.brain.gait.isSpinMove else { continue }
            for s in 0..<2 {
                let d = w[s][0] - w[s][FootBean.vertexCount - 1], l = max(simd_length(d), 1e-6)
                if smooth01((-d.y / l - 0.35) / 0.5) < 0.98 { return st }
            }
        }
        return nil
    }

    func testStrips() throws {
        guard let dir = Self.env("SHOEFIT_CAPDIR") else { throw XCTSkip("SHOEFIT_CAPDIR not set") }
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        GameCamera.configureRoom(count: 3, option: .A, wide: 2); _ = GameCamera.camera(aspect: 603.0 / 1311.0)
        defer { GameCamera.configureRoom(count: 1); _ = GameCamera.camera(aspect: 440.0 / 956.0); GameCare.shoeTuckMode = .eased }
        let moves = (Self.env("SHOEFIT_STRIPS") ?? "flip,faceplant,cork").split(separator: ",").map(String.init)
        let variants = (Self.env("SHOEFIT_VARIANTS") ?? "today,eased,none").split(separator: ",").map(String.init)          // "eased@seconds/arm/rate/hide/pivot/power/hideMoving" tunes the eased tuck
        let look = WearLook.shoes.first { $0.rawValue == (Self.env("SHOEFIT_LOOK") ?? "sneakerMint") } ?? .sneakerMint
        let cam = Self.env("SHOEFIT_CAM") ?? "side"
        let tiles = Int(Self.env("SHOEFIT_TILES") ?? "") ?? 8
        let pal = JellyRoster.palette(0) ?? PaletteKey.blue.palette
        let (w, h) = (400, 400)
        let before = Int(Self.env("SHOEFIT_BEFORE") ?? "") ?? 2
        for move in moves {
            GameCare.shoeTuckMode = .today
            guard let t0 = firstTuckStep(move: move, maxSteps: 60 * 4) else { print("SHOEFIT strip \(move): never tucked"); continue }
            print("SHOEFIT strip \(move): first tucked step \(t0)")
            var rows: [(label: String, tiles: [(UIImage, String)])] = []
            for mode in variants {
                for fps in [60, 30] {
                    Self.apply(mode)
                    let (lab, r) = makeRig(move: move)
                    Self.keep.append(lab)
                    let (ren, target) = try renderer(r, w: w, h: h)
                    var ts: [(UIImage, String)] = []
                    let start = Self.env("SHOEFIT_START").flatMap { Int($0) } ?? max(0, t0 - before)          // SHOEFIT_START: an absolute step (the landing / lying window)
                    let every = 60 / fps * (Self.env("SHOEFIT_SPACING").flatMap { Int($0) } ?? 1)          // SHOEFIT_SPACING: tile spacing in frames of that fps
                    var st = 0
                    while ts.count < tiles && st < 60 * 6 {
                        lab.tick(watching: false); r.skinner.jelly.tick(brain: r.brain, sim: r.sim, dt: r.sim.stepDt)
                        st += 1
                        // frame k of this fps shows the state after step (start + k * every); the first frame is at `start`
                        // (the frames BEFORE the window are drawn too and thrown away: the tuck is a state that has run since the move began, as in the game)
                        guard ((st - 1 - start) % every + every) % every == 0 else { continue }
                        let c = camera(cam, r: r, w: w, h: h)
                        let px = frame(r, look: look, palette: pal, flesh: pal.flesh, ren: ren, target: target, cam: c, w: w, h: h)
                        guard st - 1 >= start else { continue }
                        if let im = Self.image(px, w: w, h: h) { ts.append((im, "s\(st - 1)")) }
                        if Self.env("SHOEFIT_DEBUG") != nil, let ts2 = GameCare.shoeTucks.object(forKey: r.brain) { print("SHOEFIT DEBUG \(move) \(mode) \(fps) s\(st - 1) simTime \(r.sim.time) stateTime \(ts2.time) amount \(ts2.amount[0]) scale \(ts2.scale[0]) pitch \(r.brain.gait.flipPitch) spin \(r.brain.gait.isSpinMove)") }
                    }
                    rows.append(("\(mode)  \(fps) fps", ts))
                }
            }
            Self.sheet(rows: rows, tile: 1600 / tiles, to: "\(dir)/spin_\(move)\(Self.env("SHOEFIT_TAG").map { "_" + $0 } ?? "")_\(variants.map { $0.replacingOccurrences(of: "/", with: "_") }.joined(separator: "-"))_\(look.rawValue).png")
        }
        print("SHOEFIT STRIPS DONE")
    }

    // MARK: all 27 species

    func testBoard() throws {
        guard let dir = Self.env("SHOEFIT_CAPDIR"), Self.env("SHOEFIT_BOARD") != nil else { throw XCTSkip("SHOEFIT_BOARD not set") }
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        GameCamera.configureRoom(count: 3, option: .A, wide: 2); _ = GameCamera.camera(aspect: 603.0 / 1311.0)
        defer { GameCamera.configureRoom(count: 1); _ = GameCamera.camera(aspect: 440.0 / 956.0) }
        let (w, h) = (360, 360)
        let (lab, r) = makeRig(move: "stand")
        Self.keep.append(lab)
        for _ in 0..<60 { lab.tick(watching: false); r.skinner.jelly.tick(brain: r.brain, sim: r.sim, dt: r.sim.stepDt) }
        let (ren, target) = try renderer(r, w: w, h: h)
        let shoes = WearLook.shoes
        var tiles: [(UIImage, String)] = []
        for id in 0..<JellyRoster.knownCount {
            let pal = JellyRoster.palette(id) ?? PaletteKey.blue.palette
            let look = shoes[id % shoes.count]
            let c = camera("close", r: r, w: w, h: h)
            let px = frame(r, look: look, palette: pal, flesh: pal.flesh, ren: ren, target: target, cam: c, w: w, h: h)
            if let im = Self.image(px, w: w, h: h) { tiles.append((im, "\(id) \(look.rawValue)")) }
        }
        let cols = 6
        let rows = stride(from: 0, to: tiles.count, by: cols).map { i in (label: "", tiles: Array(tiles[i..<min(i + cols, tiles.count)])) }
        Self.sheet(rows: rows, tile: 260, to: "\(dir)/board_27_species.png")
        print("SHOEFIT BOARD DONE tiles \(tiles.count) of \(JellyRoster.knownCount)")
    }

    // MARK: large views

    func testLarge() throws {
        guard let dir = Self.env("SHOEFIT_CAPDIR"), let spec = Self.env("SHOEFIT_LARGE") else { throw XCTSkip("SHOEFIT_LARGE not set") }
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        GameCamera.configureRoom(count: 3, option: .A, wide: 2); _ = GameCamera.camera(aspect: 603.0 / 1311.0)
        defer { GameCamera.configureRoom(count: 1); _ = GameCamera.camera(aspect: 440.0 / 956.0) }
        let pal = JellyRoster.palette(0) ?? PaletteKey.blue.palette
        let (w, h) = (400, 400)
        let skip = Int(Self.env("SHOEFIT_SKIP") ?? "") ?? 0
        let stride = Int(Self.env("SHOEFIT_STRIDE") ?? "") ?? 1
        for cs in spec.split(separator: ",").map(String.init) {
            var p = cs.split(separator: ":").map(String.init)
            if p.count == 4 { p = [p[0], p[1] + ":" + p[2], p[3]] }          // (look:idle:<kind>:camera)
            guard p.count == 3, let look = WearLook.shoes.first(where: { $0.rawValue == p[0] }) else { continue }
            let (lab, r) = makeRig(move: p[1])
            Self.keep.append(lab)
            let (ren, target) = try renderer(r, w: w, h: h)
            for _ in 0..<skip { lab.tick(watching: false); r.skinner.jelly.tick(brain: r.brain, sim: r.sim, dt: r.sim.stepDt) }
            var ts: [(UIImage, String)] = []
            var n = 0
            while ts.count < 8 && n < 600 {
                lab.tick(watching: false); r.skinner.jelly.tick(brain: r.brain, sim: r.sim, dt: r.sim.stepDt)
                n += 1
                guard n % stride == 0 else { continue }
                let c = camera(p[2], r: r, w: w, h: h)
                if let im = Self.image(frame(r, look: look, palette: pal, flesh: pal.flesh, ren: ren, target: target, cam: c, w: w, h: h), w: w, h: h) { ts.append((im, "s\(skip + n)")) }
            }
            Self.sheet(rows: [(cs, Array(ts.prefix(4))), ("", Array(ts.dropFirst(4)))], tile: 400, to: "\(dir)/large_\(p[0])_\(p[1].replacingOccurrences(of: ":", with: "-"))_\(p[2]).png")
        }
        print("SHOEFIT LARGE DONE")
    }

    // MARK: shop thumbnails

    /// The 11 shoe pieces as the Shop (items for sale) and the pack page (clogsComfy, bootsFuzzy: unlisted) draw their thumbnails: StoreThumb.image, the same call.
    func testShopThumbs() throws {
        guard let dir = Self.env("SHOEFIT_CAPDIR"), Self.env("SHOEFIT_THUMBS") != nil else { throw XCTSkip("SHOEFIT_THUMBS not set") }
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        var tiles: [(UIImage, String)] = []
        for l in WearLook.shoes {
            let item = StoreCatalog.item(wearing: l)
            let img = item.flatMap { StoreThumb.image(for: $0) } ?? StoreThumb.image("shoefit-\(l.rawValue)", mesh: StoreThumb.shoeMesh(l), size: 300, yaw: 0.55, pitch: 0.36)
            if let img { tiles.append((img, l.rawValue + (item == nil ? " (unlisted)" : ""))) }
        }
        let cols = 6
        let rows = stride(from: 0, to: tiles.count, by: cols).map { i in (label: "", tiles: Array(tiles[i..<min(i + cols, tiles.count)])) }
        Self.sheet(rows: rows, tile: 260, to: "\(dir)/shop_thumbs_shoes.png")
        print("SHOEFIT THUMBS DONE \(tiles.count)")
    }

    // MARK: lifted feet, all shoes (shoes-look-r1)

    /// One contact sheet: every shoe piece (WearLook.shoes) on a planted foot (top row) and on the same foot at the top of a hop (bottom row), seen from the side at foot height.
    func testLiftedSheet() throws {
        guard let dir = Self.env("SHOEFIT_CAPDIR"), Self.env("SHOEFIT_LIFTED") != nil else { throw XCTSkip("SHOEFIT_LIFTED not set") }
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        GameCamera.configureRoom(count: 3, option: .A, wide: 2); _ = GameCamera.camera(aspect: 603.0 / 1311.0)
        defer { GameCamera.configureRoom(count: 1); _ = GameCamera.camera(aspect: 440.0 / 956.0) }
        let pal = JellyRoster.palette(0) ?? PaletteKey.blue.palette
        let (w, h) = (300, 300)
        let (labS, rs) = makeRig(move: "hop"); Self.keep.append(labS)          // (the same rig before its hop begins: planted)
        rs.render()
        let (ren, target) = try renderer(rs, w: w, h: h)
        let (labH, rh) = makeRig(move: "hop"); Self.keep.append(labH)
        var lift: Float = 0, best = 0
        for k in 0..<240 {
            labH.tick(watching: false); rh.skinner.jelly.tick(brain: rh.brain, sim: rh.sim, dt: rh.sim.stepDt)
            rh.render()
            if let b = ShoeFitMeasureTests.drawnBeans(rh) { let l = (b[0].map(\.y).min() ?? 0) - rh.sim.floorY; if l > lift { lift = l; best = k } }
        }
        // replay to the best step
        let (labH2, rh2) = makeRig(move: "hop"); Self.keep.append(labH2)
        for _ in 0...best { labH2.tick(watching: false); rh2.skinner.jelly.tick(brain: rh2.brain, sim: rh2.sim, dt: rh2.sim.stepDt) }
        rh2.render()
        print("SHOEFIT LIFTED top of hop at step \(best), foot lifted \(lift * 100) cm")
        func cam(_ r: MotionRig) -> CameraState {
            let b = ShoeFitMeasureTests.drawnBeans(r)!
            let c = b[0].reduce(SIMD3<Float>.zero, +) / Float(b[0].count)
            let (_, fwd) = facing(r)
            let side = simd_normalize(SIMD3(fwd.z, 0, -fwd.x))
            return WearSweepR1Tests.lookCamera(target: c, dir: side, dist: 1.05, aspect: 1, lift: 0.0)
        }
        var top: [(UIImage, String)] = [], bot: [(UIImage, String)] = []
        for l in WearLook.shoes {
            if let im = Self.image(frame(rs, look: l, palette: pal, flesh: pal.flesh, ren: ren, target: target, cam: cam(rs), w: w, h: h), w: w, h: h) { top.append((im, l.rawValue)) }
            if let im = Self.image(frame(rh2, look: l, palette: pal, flesh: pal.flesh, ren: ren, target: target, cam: cam(rh2), w: w, h: h), w: w, h: h) { bot.append((im, l.rawValue)) }
        }
        let cols = 6
        var rows: [(label: String, tiles: [(UIImage, String)])] = []
        for (name, set) in [("planted", top), ("top of a hop", bot)] {
            for i in stride(from: 0, to: set.count, by: cols) { rows.append((i == 0 ? name : "", Array(set[i..<min(i + cols, set.count)]))) }
        }
        Self.sheet(rows: rows, tile: 260, to: "\(dir)/lifted_all_shoes.png")
        print("SHOEFIT LIFTED DONE")
    }

    // MARK: before / after of -ShoeFoot (shoes-look-r1)

    /// SHOEFIT_BA = comma list of: lifted (side + from below, three moments of a hop), walk (8 frames of a step cycle), lying (sit + sleep), open (the three open shoes planted / lifted close).
    /// Each sheet has the `drawn` rows (today's shell) above the `boot` rows.
    func testBootBeforeAfter() throws {
        guard let dir = Self.env("SHOEFIT_CAPDIR"), let spec = Self.env("SHOEFIT_BA") else { throw XCTSkip("SHOEFIT_BA not set") }
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        GameCamera.configureRoom(count: 3, option: .A, wide: 2); _ = GameCamera.camera(aspect: 603.0 / 1311.0)
        let savedBoot = BlobBrain.shoeFootBoot
        defer { BlobBrain.shoeFootBoot = savedBoot; GameCamera.configureRoom(count: 1); _ = GameCamera.camera(aspect: 440.0 / 956.0) }
        let pal = JellyRoster.palette(0) ?? PaletteKey.blue.palette
        let look = WearLook.shoes.first { $0.rawValue == (Self.env("SHOEFIT_LOOK") ?? "glitterShoes") } ?? .glitterShoes
        let (w, h) = (420, 420)
        func footC(_ r: MotionRig, _ k: Int = 0) -> SIMD3<Float> { let b = ShoeFitMeasureTests.drawnBeans(r)![k]; return b.reduce(SIMD3<Float>.zero, +) / Float(b.count) }
        func shot(_ r: MotionRig, _ look: WearLook, _ cam: CameraState, _ ren: MelonRenderer, _ tex: MTLTexture) -> UIImage? {
            Self.image(frame(r, look: look, palette: pal, flesh: pal.flesh, ren: ren, target: tex, cam: cam, w: w, h: h), w: w, h: h)
        }
        func ticks(_ lab: SocialTests.Lab, _ r: MotionRig, _ n: Int) { for _ in 0..<n { lab.tick(watching: false); r.skinner.jelly.tick(brain: r.brain, sim: r.sim, dt: r.sim.stepDt) } }
        let want = Set(spec.split(separator: ",").map(String.init))
        for boot in [false, true] { _ = boot }
        // --- lifted
        if want.contains("lifted") {
            var rows: [(label: String, tiles: [(UIImage, String)])] = []
            var best = 44
            do { let (lab, r) = makeRig(move: "hop"); Self.keep.append(lab); var lift: Float = 0
                for k in 0..<120 { ticks(lab, r, 1); r.render(); if let b = ShoeFitMeasureTests.drawnBeans(r) { let l = (b[0].map(\.y).min() ?? 0) - r.sim.floorY; if l > lift { lift = l; best = k } } } }
            for cname in ["side", "below45"] {
                for boot in [false, true] {
                    BlobBrain.shoeFootBoot = boot
                    var tiles: [(UIImage, String)] = []
                    for off in [-10, 0, 10] {
                        let (lab, r) = makeRig(move: "hop"); Self.keep.append(lab)
                        let (ren, tex) = try renderer(r, w: w, h: h)
                        ticks(lab, r, best + off + 1); r.render()
                        let c = footC(r), (_, fwd) = facing(r)
                        let side = simd_normalize(SIMD3(fwd.z, 0, -fwd.x))
                        let cam: CameraState
                        if cname == "side" { cam = WearSweepR1Tests.lookCamera(target: c, dir: side, dist: 0.95, aspect: 1, lift: 0) }
                        else { cam = WearSweepR1Tests.lookCamera(target: c, dir: simd_normalize(side * 0.75 + fwd * 0.45), dist: 0.5, aspect: 1, lift: -0.8) }
                        if let im = shot(r, look, cam, ren, tex) { tiles.append((im, "s\(best + off)")) }
                    }
                    rows.append(("\(boot ? "boot" : "drawn")  \(cname)", tiles))
                }
            }
            Self.sheet(rows: rows, tile: 520, to: "\(dir)/ba_lifted_side.png")
        }
        // --- walk in the room, one step cycle
        if want.contains("walk") {
            var rows: [(label: String, tiles: [(UIImage, String)])] = []
            for boot in [false, true] {
                BlobBrain.shoeFootBoot = boot
                let (lab, r) = makeRig(move: "walk"); Self.keep.append(lab)
                let (ren, tex) = try renderer(r, w: w, h: h)
                ticks(lab, r, 90)
                var tiles: [(UIImage, String)] = []
                for k in 0..<8 {
                    ticks(lab, r, 7); r.render()
                    let c = footC(r), (_, fwd) = facing(r)
                    let q = simd_normalize(SIMD3(fwd.x * 0.8 + fwd.z * 0.6, 0, fwd.z * 0.8 - fwd.x * 0.6))
                    let cam = WearSweepR1Tests.lookCamera(target: SIMD3(c.x, r.sim.floorY + 0.1, c.z), dir: q, dist: 1.0, aspect: 1, lift: 0.3)
                    if let im = shot(r, look, cam, ren, tex) { tiles.append((im, "w\(k)")) }
                }
                rows.append((boot ? "boot" : "drawn", Array(tiles.prefix(4)))); rows.append(("", Array(tiles.dropFirst(4))))
            }
            Self.sheet(rows: rows, tile: 400, to: "\(dir)/ba_walk_room.png")
        }
        // --- sitting and lying asleep (the sole seen face-on)
        if want.contains("lying") {
            var rows: [(label: String, tiles: [(UIImage, String)])] = []
            for boot in [false, true] {
                BlobBrain.shoeFootBoot = boot
                var tiles: [(UIImage, String)] = []
                for (move, skip) in [("sit", 150), ("idle:sleep", 420)] {
                    let (lab, r) = makeRig(move: move); Self.keep.append(lab)
                    let (ren, tex) = try renderer(r, w: w, h: h)
                    ticks(lab, r, skip); r.render()
                    let c = footC(r), (_, fwd) = facing(r)
                    let front = WearSweepR1Tests.lookCamera(target: c, dir: fwd, dist: 1.0, aspect: 1, lift: 0.1)
                    let sideC = WearSweepR1Tests.lookCamera(target: c, dir: simd_normalize(SIMD3(fwd.z, 0, -fwd.x)), dist: 1.0, aspect: 1, lift: 0.2)
                    let up = WearSweepR1Tests.lookCamera(target: c, dir: simd_normalize(fwd * -0.5 + SIMD3(0, 0, 0)), dist: 1.0, aspect: 1, lift: 0.5)
                    for (cn, cam) in [("front", front), ("side", sideC), ("back-high", up)] { if let im = shot(r, look, cam, ren, tex) { tiles.append((im, "\(move) \(cn)")) } }
                }
                rows.append((boot ? "boot" : "drawn", Array(tiles.prefix(3)))); rows.append(("", Array(tiles.dropFirst(3))))
            }
            Self.sheet(rows: rows, tile: 420, to: "\(dir)/ba_lying_sitting.png")
        }
        // --- the three open shoes, planted and lifted, close (boot mode)
        if want.contains("open") {
            BlobBrain.shoeFootBoot = true
            var rows: [(label: String, tiles: [(UIImage, String)])] = []
            var planted: [(UIImage, String)] = [], lifted: [(UIImage, String)] = []
            for l in [WearLook.sneakerSun, .balletPink, .clogsComfy] {
                for moment in [0, 1] {
                    let (lab, r) = makeRig(move: "hop"); Self.keep.append(lab)
                    let (ren, tex) = try renderer(r, w: w, h: h)
                    if moment == 1 { ticks(lab, r, 45) }; r.render()
                    let c = footC(r), (_, fwd) = facing(r)
                    let q = simd_normalize(SIMD3(fwd.x * 0.7 + fwd.z * 0.7, 0, fwd.z * 0.7 - fwd.x * 0.7))
                    let cam = WearSweepR1Tests.lookCamera(target: c, dir: q, dist: 0.6, aspect: 1, lift: 0.55)
                    if let im = shot(r, l, cam, ren, tex) { (moment == 0 ? { planted.append((im, l.rawValue)) } : { lifted.append((im, l.rawValue)) })() }
                }
            }
            rows = [("planted", planted), ("lifted (boot)", lifted)]
            Self.sheet(rows: rows, tile: 520, to: "\(dir)/open_shoes_planted_lifted_after.png")
        }
        print("SHOEFIT BA DONE")
    }

    // MARK: spin moves, drawn vs boot (review pass)

    /// SHOEFIT_SPIN=1: for each spin move a strip with three rows (drawn / boot as shipped / boot with the tuck shrinking about the DRAWN foot's centre and hip), same frames, same camera.
    func testSpinBootStrips() throws {
        guard let dir = Self.env("SHOEFIT_CAPDIR"), Self.env("SHOEFIT_SPIN") != nil else { throw XCTSkip("SHOEFIT_SPIN not set") }
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        GameCamera.configureRoom(count: 3, option: .A, wide: 2); _ = GameCamera.camera(aspect: 603.0 / 1311.0)
        let savedBoot = BlobBrain.shoeFootBoot, savedPivot = GameCare.shoeTuckPivotDrawn
        defer { BlobBrain.shoeFootBoot = savedBoot; GameCare.shoeTuckPivotDrawn = savedPivot; GameCamera.configureRoom(count: 1); _ = GameCamera.camera(aspect: 440.0 / 956.0) }
        let pal = JellyRoster.palette(0) ?? PaletteKey.blue.palette
        let look = WearLook.glitterShoes
        let (w, h) = (400, 400)
        let windows: [(move: String, tag: String, start: Int?, spacing: Int)] = [("flip", "onset", nil, 1), ("flip", "landing", 34, 2), ("cork", "onset", nil, 1), ("faceplant", "onset", nil, 1), ("faceplant", "lying", 40, 7)]
        let configs: [(String, Bool, Bool)] = [("drawn", false, false), ("boot (shipped)", true, false), ("boot, tuck about the drawn centre", true, true)]
        for win in windows {
            GameCare.shoeTuckMode = .eased; BlobBrain.shoeFootBoot = false
            let t0 = firstTuckStep(move: win.move, maxSteps: 60 * 4) ?? 12
            var rows: [(label: String, tiles: [(UIImage, String)])] = []
            for (label, boot, pivot) in configs {
                BlobBrain.shoeFootBoot = boot; GameCare.shoeTuckPivotDrawn = pivot
                let (lab, r) = makeRig(move: win.move)
                Self.keep.append(lab)
                let (ren, target) = try renderer(r, w: w, h: h)
                let start = win.start ?? max(0, t0 - 2)
                var ts: [(UIImage, String)] = []
                var st = 0
                while ts.count < 8 && st < 60 * 6 {
                    lab.tick(watching: false); r.skinner.jelly.tick(brain: r.brain, sim: r.sim, dt: r.sim.stepDt)
                    st += 1
                    guard ((st - 1 - start) % win.spacing + win.spacing) % win.spacing == 0 else { continue }
                    let c = camera("side", r: r, w: w, h: h)
                    let px = frame(r, look: look, palette: pal, flesh: pal.flesh, ren: ren, target: target, cam: c, w: w, h: h)
                    guard st - 1 >= start else { continue }
                    if let im = Self.image(px, w: w, h: h) { ts.append((im, "s\(st - 1)")) }
                }
                rows.append((label, ts))
            }
            Self.sheet(rows: rows, tile: 200, to: "\(dir)/spin_\(win.move)_\(win.tag)_drawn_boot_centre.png")
        }
        print("SHOEFIT SPIN DONE")
    }

    // MARK: open shoes, drawn vs boot, same camera (review pass)

    func testOpenShoesDrawnVsBoot() throws {
        guard let dir = Self.env("SHOEFIT_CAPDIR"), Self.env("SHOEFIT_OPEN") != nil else { throw XCTSkip("SHOEFIT_OPEN not set") }
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        GameCamera.configureRoom(count: 3, option: .A, wide: 2); _ = GameCamera.camera(aspect: 603.0 / 1311.0)
        let savedBoot = BlobBrain.shoeFootBoot
        defer { BlobBrain.shoeFootBoot = savedBoot; GameCamera.configureRoom(count: 1); _ = GameCamera.camera(aspect: 440.0 / 956.0) }
        let pal = JellyRoster.palette(0) ?? PaletteKey.blue.palette
        let opens: [WearLook] = [.sneakerSun, .balletPink, .clogsComfy]
        func ticks(_ lab: SocialTests.Lab, _ r: MotionRig, _ n: Int) { for _ in 0..<n { lab.tick(watching: false); r.skinner.jelly.tick(brain: r.brain, sim: r.sim, dt: r.sim.stepDt) } }
        var rows: [(label: String, tiles: [(UIImage, String)])] = []
        for (camName, (w, h)) in [("close", (420, 420)), ("room camera", (360, 780))] {
            for boot in [false, true] {
                BlobBrain.shoeFootBoot = boot
                var tiles: [(UIImage, String)] = []
                for l in opens {
                    let (lab, r) = makeRig(move: "hop"); Self.keep.append(lab)
                    let (ren, tex) = try renderer(r, w: w, h: h)
                    ticks(lab, r, 45); r.render()
                    let b = ShoeFitMeasureTests.drawnBeans(r)!
                    let c = b[0].reduce(SIMD3<Float>.zero, +) / Float(b[0].count), (_, fwd) = facing(r)
                    let cam: CameraState
                    if camName == "close" { let q = simd_normalize(SIMD3(fwd.x * 0.7 + fwd.z * 0.7, 0, fwd.z * 0.7 - fwd.x * 0.7)); cam = WearSweepR1Tests.lookCamera(target: c, dir: q, dist: 0.6, aspect: 1, lift: 0.55) }
                    else { cam = GameCamera.camera(aspect: Float(w) / Float(h)) }
                    let px = frame(r, look: l, palette: pal, flesh: pal.flesh, ren: ren, target: tex, cam: cam, w: w, h: h)
                    guard var im = Self.image(px, w: w, h: h) else { continue }
                    if camName != "close" {          // (the phone size: a 150 x 150 pixel window on the lifted foot, shown 2x)
                        let p4 = cam.viewProj * SIMD4<Float>(c.x, c.y, c.z, 1)
                        let px0 = Int((p4.x / p4.w * 0.5 + 0.5) * Float(w)), py0 = Int((1 - (p4.y / p4.w * 0.5 + 0.5)) * Float(h))
                        let rect = CGRect(x: max(0, min(w - 150, px0 - 75)), y: max(0, min(h - 150, py0 - 75)), width: 150, height: 150)
                        if let cg = im.cgImage?.cropping(to: rect) { im = UIImage(cgImage: cg) }
                    }
                    tiles.append((im, l.rawValue))
                }
                rows.append(("\(camName)  \(boot ? "boot" : "drawn")", tiles))
            }
        }
        Self.sheet(rows: rows, tile: 400, to: "\(dir)/open_shoes_drawn_vs_boot.png")
        print("SHOEFIT OPEN DONE")
    }
}
