//
//  PackFitCaptureTests.swift
//  Capture aid for the nine premium-pack pieces (pack-fit-r1), not a regression test: when PACKFIT_DIR is set (TEST_RUNNER_PACKFIT_DIR) it renders the pieces with the REAL renderer on the
//  species stages of the wear sweep (FeatureSet, wings, ears, tail ticked and drawn) and writes labelled, large contact sheets. PACKFIT_TAG = "before" / "after" is the file name suffix.
//    testPieces   piece-<look>-<tag>.png     the nine pieces on Bob: front at eye level | 3/4 from 20 degrees above | side | close-up
//    testCombos   combo-taro-<tag>.png, combo-hearts-<tag>.png, diag-*.png   (the outfits worn together)
//    testSweeps   sweep-<set>-<n>.png        every species 0..<knownCount: front at eye level and 3/4 from above, labelled
//    testPoses    poses-<look>.png           rest | walk | sit | asleep | hop, the pack piece next to a shipped reference
//

import XCTest
import Metal
import simd
import UIKit
import SwiftUI
@testable import BobV1

@MainActor
final class PackFitCaptureTests: XCTestCase {
    typealias Outfit = [WearSlot: WearLook]
    nonisolated(unsafe) static var keep: [AnyObject] = []
    nonisolated(unsafe) static var rend: [Int: (MelonRenderer, MTLTexture)] = [:]

    override func setUp() { GameCamera.configureRoom(count: 3, option: .A, wide: 2); _ = GameCamera.camera(aspect: 1) }
    override func tearDown() { GameCamera.configureRoom(count: 1); _ = GameCamera.camera(aspect: 440.0 / 956.0); DayClock.shared.forcedHour = 12 }

    private func env(_ k: String) -> String? { ProcessInfo.processInfo.environment[k].flatMap { $0.isEmpty ? nil : $0 } }
    private func dir() throws -> String {
        guard let d = env("PACKFIT_DIR") else { throw XCTSkip("PACKFIT_DIR not set") }
        try FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true)
        return d
    }
    private var tag: String { env("PACKFIT_TAG") ?? "after" }
    private var tile: Int { Int(env("PACKFIT_TILE") ?? "") ?? 640 }

    static let capital: [WearLook] = [.snapbackDc, .mdCap, .vaCap, .nerdGlasses, .watchSport]
    static let hearts: [WearLook] = [.heartGloss, .catPastel, .heartBoppers, .heartBracelet]
    static let nine: [WearLook] = capital + hearts
    /// The sixteen pieces added in commit 2 (the rest of WearLook.pack2Pilot but .bootsFuzzy and .skiGoggles).
    static let sixteen: [WearLook] = [.capBaker, .bucketNavy, .bucketCamo, .porkpieCamel, .boaterStraw, .bowlerHat, .beanieChunky, .beanieEarflap, .laurelGold,
                                      .aviatorsGold, .retroRound, .shieldShades, .pixelShades, .starBangle, .headphonesStudio, .clogsComfy]
    var pieceSet: [WearLook] { switch env("PACKFIT_SET") { case "sixteen": return Self.sixteen; case "r2": return [.shieldShades, .beanieEarflap]; default: return Self.nine } }
    /// Shipped reference pieces from the coin Shop (they sit well): a team cap, round glasses, the sky wristbands.
    static let refCap = WearLook.capTeamPink, refGlasses = WearLook.glassesRound, refWrist = WearLook.wristbandsSky

    // MARK: stage

    @MainActor final class Stage {
        let id: Int, lab: SocialTests.Lab
        var worn = WornSet(), feat = FeatureSet(), mask = SleepMaskSet()
        var outfit: Outfit = [:]
        init(id: Int, lab: SocialTests.Lab) { self.id = id; self.lab = lab }
        var rig: MotionRig { lab.rigs[0] }
    }

    private func renderer(_ lab: SocialTests.Lab, size: Int) throws -> (MelonRenderer, MTLTexture) {
        if let s = Self.rend[size] { return s }
        guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("no Metal") }
        let r = lab.rigs[0]
        guard let ren = MelonRenderer(device: device, colorPixelFormat: .bgra8Unorm, mesh: MotionRig.renderMesh, simEdges: r.sim.edges, particleCount: r.sim.n, game: true), ren.room != nil else { throw XCTSkip("no renderer") }
        ren.resize(width: size, height: size)
        let td = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: size, height: size, mipmapped: false)
        td.usage = [.renderTarget, .shaderRead]; td.storageMode = .shared
        ren.roomCacheEnabled = false
        Self.rend[size] = (ren, device.makeTexture(descriptor: td)!)
        return Self.rend[size]!
    }

    func makeStage(_ id: Int, _ outfit: Outfit, warm: Int = 40) -> Stage {
        DayClock.shared.forcedHour = 12
        let lab = SocialTests.Lab(n: 1, positions: [SIMD2(0.2, 0.6)], quiet: true, seed: 3)
        SocialTests.keep.append(lab)
        let r = lab.rigs[0]
        r.skinner.autoBlink = false; r.brain.feature = JellyRoster.feature(id)
        r.skinner.configureTail(MotionRig.renderMesh); r.skinner.tailOn = r.brain.feature == .spines; r.brain.skinnerRef = r.skinner
        r.brain.autonomy = false; r.brain.expr.enabled = false
        WearBody.install(MotionRig.renderMesh); SkinField.prepare(MotionRig.renderMesh)
        let st = Stage(id: id, lab: lab)
        st.outfit = outfit
        let w = WornSet(); w.body = WearBody.shared; w.soundOn = false
        let f = FeatureSet(); f.body = WearBody.shared
        let m = SleepMaskSet(); m.soundOn = false
        Self.keep.append(contentsOf: [w, f, m] as [AnyObject])
        st.worn = w; st.feat = f; st.mask = m
        if outfit[.feet] != nil { r.brain.shoesWorn = true; r.skinner.legBlendShoes = true }          // (the stage's own setting while shoes are worn)
        for _ in 0..<warm { step(st) }
        for _ in 0..<30 { _ = skin(r) }
        return st
    }

    private func tickWear(_ st: Stage, dt: Float = 1.0 / 60) {
        let r = st.rig
        st.worn.tick(id: 0, brain: r.brain, sim: r.sim, outfit: st.outfit, role: .none, hideAll: false, dt: dt)
        var art: [String] = []
        for s in WearSlot.allCases where s != .feet { if let l = st.worn.shown(0, s), !l.art.isEmpty { art.append(l.art) } }
        st.feat.tick(id: 0, brain: r.brain, sim: r.sim, feature: JellyRoster.feature(st.id), worn: art, hideAll: false, dt: dt)
        if let s = st.feat.slot(0) { st.worn.setArtOverride(0, s.fit.hatVariant); r.brain.wingsFolded = s.fit.folded; r.brain.wingFlapLimit = s.fit.flapMax }
    }
    private func step(_ st: Stage) {
        let r = st.rig
        st.lab.tick(watching: false)
        r.skinner.jelly.tick(brain: r.brain, sim: r.sim, dt: r.sim.stepDt)
        st.mask.tick(id: 0, brain: r.brain, sim: r.sim, dt: r.sim.stepDt); st.mask.stepPuffs(dt: 1.0 / 60)
        tickWear(st)
        st.worn.stepPuffs(dt: 1.0 / 60)
    }
    private func skin(_ r: MotionRig) -> [Float] {
        var d = [Float](repeating: 0, count: MotionRig.renderMesh.vertexCount * 6)
        r.skinner.update(x: r.sim.x, index: MotionRig.renderMesh.index, into: &d)
        return d
    }

    // MARK: poses

    enum Motion: String { case rest, walk, hop, sit, sleep }
    /// Runs the motion to its key frame (walk: first foot-lift peak; hop: first apex; sit: tick 150; sleep: 60 ticks into the nap).
    func reach(_ m: Motion, _ st: Stage) {
        let r = st.rig
        switch m {
        case .rest: return
        case .walk:
            let p = r.sim.bodyPose(iterations: 3).centroid
            r.brain.hurry = false
            r.brain.script = .walk(target: SIMD2(p.x - 3, p.z + 0.2), then: .none); r.brain.activity = .walking; r.brain.scriptT = 0
        case .hop: r.brain.idleForced = true; _ = r.brain.idleStart(.bounce, r.sim)
        case .sit: r.brain.idleForced = true; _ = r.brain.idleStart(.sit, r.sim)
        case .sleep: r.brain.sleepEnabled = false; r.brain.idleForced = true; if r.brain.idleStart(.sleep, r.sim) { r.brain.sleep.hold = 5000 }
        }
        let base = r.sim.centroid().y
        var ys: [Float] = [], lifts: [Float] = []
        var napTicks = 0
        let maxTicks = m == .sleep ? 60 * 45 : (m == .hop ? 420 : 260)
        for _ in 0..<maxTicks {
            step(st)
            ys.append(r.sim.centroid().y)
            lifts.append(max(r.footBottom(0), r.footBottom(1)) - r.sim.floorY)
            let n = ys.count
            switch m {
            case .walk: if (n > 50 && lifts[n - 2] > 0.02 && lifts[n - 2] >= lifts[n - 3] && lifts[n - 2] > lifts[n - 1]) || n == 90 { return }
            case .hop: if n > 6, ys[n - 2] > base + 0.07, ys[n - 2] >= ys[n - 3], ys[n - 2] > ys[n - 1] { return }
            case .sit: if n == 150 { return }
            case .sleep: if r.brain.isNapping { napTicks += 1 }; if napTicks == 60 { return }
            case .rest: return
            }
        }
    }

    // MARK: render

    /// Where to point the camera: `target` in rest space (y up, +z the face), `eyeLevel` puts the camera at the eyes' height (rest y 0.82), else `elev` degrees above the target.
    struct View { var yaw: Float; var dist: Float; var elev: Float = 0; var target = SIMD3<Float>(0, 0.9, 0); var eyeLevel = false; var arm = false; var label = "" }

    private func facing(_ r: MotionRig) -> (c: SIMD3<Float>, fwd: SIMD3<Float>) {
        let pose = r.sim.bodyPose(iterations: 3)
        var fwd = pose.rotation.act(SIMD3<Float>(0, 0, 1)); fwd.y = 0
        if simd_length(fwd) < 0.2 { fwd = SIMD3(0, 0, 1) }
        return (pose.centroid, simd_normalize(fwd))
    }

    func camera(_ st: Stage, _ v: View) -> CameraState {
        let r = st.rig
        let (c, fwd) = facing(r)
        let rc = r.sim.restCentroid
        let sq = r.sim.attractor.squash
        var tgt = SIMD3(c.x, c.y + (v.target.y - rc.y) * sq, c.z)
        tgt += fwd * v.target.z          // (the bow tie sits on the front of the belly, not on the centre line)
        let dir = SIMD3<Float>(fwd.x * cosf(v.yaw) + fwd.z * sinf(v.yaw), 0, -fwd.x * sinf(v.yaw) + fwd.z * cosf(v.yaw))
        if v.arm {
            let fr = GameCare.armFrames(brain: r.brain, sim: r.sim)
            tgt = fr[1].b + (fr[1].a - fr[1].b) * 0.35
        }
        var eye = tgt + dir * (v.dist * cosf(v.elev)) + SIMD3(0, v.dist * sinf(v.elev), 0)
        if v.eyeLevel { eye.y = c.y + (0.82 - rc.y) * sq }
        var cam = CameraState()
        cam.view = M4.lookAt(eye: eye, at: tgt, up: SIMD3(0, 1, 0))
        cam.viewProj = M4.mul(M4.perspective(fovy: GameCamera.fovY, aspect: 1, near: 0.1, far: 60), cam.view)
        cam.invViewProj = M4.invert(cam.viewProj)
        cam.pos = eye; cam.fwd = simd_normalize(tgt - eye)
        return cam
    }

    func draw(_ st: Stage, _ v: View, size: Int, masks: Bool = false) throws -> UIImage {
        let (ren, target) = try renderer(st.lab, size: size)
        let r = st.rig
        let cam = camera(st, v)
        ren.dayHourOverride = masks ? 15 : 12
        let light = GameCamera.light(centroids: [r.sim.centroid()])
        ren.beginFrame()
        r.skinner.update(x: r.sim.x, index: MotionRig.renderMesh.index, into: ren.dynPointer)
        let sk = skin(r)
        if st.worn.shown(0, .hands) != nil { st.worn.setArms(0, GameCare.armFrames(brain: r.brain, sim: r.sim)) }
        var f = sk.withUnsafeBufferPointer { p in st.worn.frame(theme: ren.room!.theme, time: 0.4) { _ in p.baseAddress } }
        let ff = sk.withUnsafeBufferPointer { p in st.feat.frame { _ in p.baseAddress } }
        let base = UInt32(f.opaque.vertices.count)
        f.opaque.vertices += ff.vertices; f.opaque.indices += ff.indices.map { $0 + base }
        ren.room!.setWear(opaque: f.opaque, translucent: f.translucent, bounds: [])
        let sb = RoomMeshBuilder(); sb.material = .plain
        if let look = st.outfit[.feet], let beans = GameCare.footBeans(brain: r.brain, sim: r.sim, skinner: r.skinner, drawn: UnsafePointer(ren.dynPointer)) {
            // the app's path since shoes-look-r1 (GameCare.shoeFrame): beans from the DRAWN skin, the shell built on the boot-shaped foot, gpuPaint
            let flesh = JellyRoster.palette(st.id)?.flesh ?? SIMD3(0.35, 0.5, 0.9)
            for sd in 0..<2 { ShoeModel.buildShell(look, bean: beans[sd], floorY: r.sim.floorY, body: flesh, time: 0.4, gpuPaint: true, side: sd, into: sb) }
        }
        ren.room!.setShoes(sb.mesh)
        if masks { let m = st.mask.frame(theme: ren.room!.theme); ren.room!.setMasks(opaque: m.opaque, translucent: m.translucent) }
        else { ren.room!.setMasks(opaque: RoomMesh(), translucent: RoomMesh()) }
        ren.setJersey(st.worn.jersey(0), body: 0)
        ren.setMouth(0, body: 0)
        var fp = FrameParams()
        fp.shape = SIMD4<Float>(Shape.T, Shape.Ro, Shape.skin, Shape.pale)
        fp.exposure = 1; fp.meshAlpha = 0
        let pal = JellyRoster.palette(st.id) ?? PaletteKey.blue.palette
        fp.bg = pal.matte ? melonCreamLinear : melonBackgroundLinear
        ren.setUniforms(camera: cam, light: light, palette: pal, params: fp, viewSize: SIMD2<Float>(Float(size), Float(size)))
        let cmd = ren.queue.makeCommandBuffer()!
        ren.draw(to: target, commandBuffer: cmd, showMesh: false)
        cmd.waitUntilCompleted()
        var px = [UInt8](repeating: 0, count: size * size * 4)
        px.withUnsafeMutableBytes { target.getBytes($0.baseAddress!, bytesPerRow: size * 4, from: MTLRegionMake2D(0, 0, size, size), mipmapLevel: 0) }
        return LockImage(w: size, h: size, bgra: px).uiImage()!
    }

    // MARK: sheets

    func label(_ img: UIImage, _ text: String) -> UIImage {
        let fmt = UIGraphicsImageRendererFormat(); fmt.scale = 1
        let fs = max(18, img.size.width / 26)
        return UIGraphicsImageRenderer(size: img.size, format: fmt).image { _ in
            img.draw(at: .zero)
            let attrs: [NSAttributedString.Key: Any] = [.font: UIFont.boldSystemFont(ofSize: fs), .foregroundColor: UIColor.white, .backgroundColor: UIColor(white: 0, alpha: 0.65)]
            (" " + text + " " as NSString).draw(at: CGPoint(x: 8, y: 8), withAttributes: attrs)
        }
    }
    func sheet(_ tiles: [UIImage], cols: Int, header: String) -> UIImage {
        guard let t0 = tiles.first else { return UIImage() }
        let w = t0.size.width, h = t0.size.height, hb: CGFloat = 46
        let rows = (tiles.count + cols - 1) / cols
        let fmt = UIGraphicsImageRendererFormat(); fmt.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: w * CGFloat(cols), height: h * CGFloat(rows) + hb), format: fmt).image { _ in
            UIColor(white: 0.12, alpha: 1).setFill(); UIRectFill(CGRect(x: 0, y: 0, width: w * CGFloat(cols), height: h * CGFloat(rows) + hb))
            (header as NSString).draw(at: CGPoint(x: 10, y: 8), withAttributes: [.font: UIFont.boldSystemFont(ofSize: 26), .foregroundColor: UIColor.white])
            for (i, t) in tiles.enumerated() { t.draw(in: CGRect(x: CGFloat(i % cols) * w, y: hb + CGFloat(i / cols) * h, width: w, height: h)) }
        }
    }
    func write(_ img: UIImage, _ path: String) throws { try XCTUnwrap(img.pngData()).write(to: URL(fileURLWithPath: path)) }

    // MARK: views

    /// The four judging views of the acceptance list: front at eye level, 3/4 from 20 degrees above, side, and a close-up that fits the piece.
    func judgeViews(for l: WearLook) -> [View] {
        let tgt = SIMD3<Float>(0, l.slot == .head ? 1.0 : (l.slot == .face ? 0.88 : (l.slot == .feet ? 0.2 : 0.8)), 0)
        let dist: Float = l.slot == .head ? 3.4 : (l.slot == .face ? 2.6 : (l.slot == .feet ? 2.4 : 3.4))
        var front = View(yaw: 0, dist: dist, target: tgt, eyeLevel: true); front.label = "front, eye level"
        var q = View(yaw: 0.65, dist: dist, elev: 20 * .pi / 180, target: tgt); q.label = "3/4 from 20 deg above"
        var side = View(yaw: .pi / 2, dist: l.slot == .face ? 2.2 : dist, target: tgt, eyeLevel: true); side.label = "side"
        if l.slot == .hands { side = View(yaw: .pi / 2, dist: 2.0, target: tgt, arm: true); side.label = "side" }
        if l.slot == .feet { side = View(yaw: .pi / 2, dist: 2.4, target: tgt, eyeLevel: false); side.label = "side" }
        var back = View(yaw: .pi, dist: dist, target: tgt, eyeLevel: true); back.label = "back"
        if l.slot == .hands { back = View(yaw: .pi - 0.6, dist: 2.0, target: tgt, arm: true); back.label = "back 3/4" }
        var close2: View
        switch l.slot {
        case .head: close2 = View(yaw: 0, dist: 1.9, target: SIMD3(0, 1.05, 0), eyeLevel: true)
        case .face: close2 = View(yaw: 0, dist: 1.4, target: SIMD3(0, 0.88, 0), eyeLevel: true)
        case .feet: close2 = View(yaw: 0, dist: 1.5, target: SIMD3(0, 0.12, 0))
        default: close2 = View(yaw: -0.5, dist: 0.9, elev: 8 * .pi / 180, arm: true)
        }
        close2.label = "close-up, front"
        return [front, q, side, back, closeView(l), close2]
    }
    func closeView(_ l: WearLook) -> View {
        var v: View
        switch l.slot {
        case .head: v = View(yaw: 0.55, dist: 1.9, elev: 12 * .pi / 180, target: SIMD3(0, 1.1, 0))
        case .face: v = View(yaw: 0.85, dist: 1.4, elev: 4 * .pi / 180, target: SIMD3(0, 0.88, 0))
        case .feet: v = View(yaw: 0.7, dist: 1.5, elev: 12 * .pi / 180, target: SIMD3(0, 0.12, 0))
        default: v = View(yaw: 0.9, dist: 0.9, elev: 8 * .pi / 180, arm: true)
        }
        v.label = "close-up"
        return v
    }

    // MARK: tests

    func testPieces() throws {
        let d = try dir()
        let T = tile
        let only = env("PACKFIT_PIECES")?.split(separator: ",").map(String.init)
        for l in pieceSet where only == nil || only!.contains(l.rawValue) {
            let st = makeStage(0, [l.slot: l])
            let tiles = try judgeViews(for: l).map { v in label(try draw(st, v, size: T), "\(l.rawValue)  \(v.label)") }
            try write(sheet(tiles, cols: 3, header: "\(l.title) on Blue (\(tag))"), "\(d)/piece-\(l.rawValue)-\(tag).png")
            print("PACKFIT piece \(l.rawValue) ok")
        }
    }

    /// The same Jelmiko in the same views wearing the shipped reference pieces (they define "sits properly").
    func testCombos() throws {
        let d = try dir()
        let T = tile
        func views(_ target: SIMD3<Float> = SIMD3(0, 0.8, 0), dist: Float = 3.4) -> [View] {
            let ys: [(Float, Bool, Float, String)] = [(0, true, 0, "front, eye level"), (.pi / 2, true, 0, "side"), (.pi, true, 0, "back")]
            return ys.map { var v = View(yaw: $0.0, dist: dist, elev: $0.2, target: target, eyeLevel: $0.1); v.label = $0.3; return v }
        }
        let capital: Outfit = [.head: .snapbackDc, .face: .nerdGlasses, .hands: .watchSport]
        let ref: Outfit = [.head: Self.refCap, .face: Self.refGlasses, .hands: Self.refWrist]
        for (name, outfit) in [("taro-pack", capital), ("taro-ref", ref)] {
            let st = makeStage(3, outfit)
            let tiles = try views().map { v in label(try draw(st, v, size: T), "\(JellyRoster.baseNames[3]) \(name)  \(v.label)") }
            try write(sheet(tiles, cols: 3, header: "\(JellyRoster.baseNames[3]) wearing \(outfit.values.map(\.rawValue).sorted().joined(separator: " + ")) (\(tag), normal wardrobe path)"), "\(d)/diag-lab-\(name)-\(tag).png")
        }
        let st = makeStage(3, capital)
        let tiles = try views().map { v in label(try draw(st, v, size: T), "\(JellyRoster.baseNames[3]) \(v.label)") }
        try write(sheet(tiles, cols: 3, header: "Capital pack on \(JellyRoster.baseNames[3]) (\(tag))"), "\(d)/combo-taro-\(tag).png")
        let hearts: Outfit = [.head: .heartBoppers, .face: .heartGloss, .hands: .heartBracelet]
        let sh = makeStage(0, hearts)
        var vs = views()
        var q = View(yaw: 0.65, dist: 3.4, elev: 20 * .pi / 180, target: SIMD3(0, 0.8, 0)); q.label = "3/4 from 20 deg above"
        vs.insert(q, at: 1)
        let ht = try vs.map { v in label(try draw(sh, v, size: T), "Blue hearts  \(v.label)") }
        try write(sheet(ht, cols: 2, header: "Heart pack on Blue (\(tag))"), "\(d)/combo-hearts-\(tag).png")
    }

    /// Every species, front at eye level + 3/4 from 20 degrees above, 3 species per row-pair; sheets of 6 species.
    func testSweeps() throws {
        let d = try dir()
        let only = env("PACKFIT_SETS")?.split(separator: ",").map(String.init)
        let sets: [(String, Outfit)] = [
            ("capital-snapback", [.head: .snapbackDc, .face: .nerdGlasses, .hands: .watchSport]),
            ("capital-md", [.head: .mdCap, .face: .nerdGlasses, .hands: .watchSport]),
            ("capital-va", [.head: .vaCap, .face: .nerdGlasses, .hands: .watchSport]),
            ("hearts-gloss", [.head: .heartBoppers, .face: .heartGloss, .hands: .heartBracelet]),
            ("hearts-cat", [.head: .heartBoppers, .face: .catPastel, .hands: .heartBracelet]),
            // commit 2: the sixteen (each head piece with a face piece; the wrist / ears / feet pieces ride along)
            ("s16-capBaker", [.head: .capBaker, .face: .aviatorsGold, .hands: .starBangle]),
            ("s16-bucketNavy", [.head: .bucketNavy, .face: .retroRound]),
            ("s16-bucketCamo", [.head: .bucketCamo, .face: .shieldShades]),
            ("s16-porkpie", [.head: .porkpieCamel, .face: .pixelShades]),
            ("s16-boater", [.head: .boaterStraw, .face: .nerdGlasses]),
            ("s16-bowler", [.head: .bowlerHat, .face: .nerdGlasses]),
            ("s16-beanieChunky", [.head: .beanieChunky, .face: .retroRound]),
            ("s16-earflap-clogs", [.head: .beanieEarflap, .feet: .clogsComfy]),
            ("s16-laurel-bangle", [.head: .laurelGold, .hands: .starBangle]),
            ("s16-headphones-bangle", [.head: .headphonesStudio, .hands: .starBangle]),
        ]
        let sweepTile = Int(env("PACKFIT_TILE") ?? "") ?? 480
        for (name, outfit) in sets where (only == nil && !name.hasPrefix("s16")) || (only?.contains(name) ?? false) {
            let T = sweepTile
            let compact = env("PACKFIT_COMPACT") != nil
            var tiles: [UIImage] = []
            var page = 0
            func flush() throws {
                guard !tiles.isEmpty else { return }
                try write(sheet(tiles, cols: compact ? 7 : 4, header: "\(name) (\(tag)) - per species: front at eye level | 3/4 from 20 deg above"), "\(d)/sweep-\(name)-\(page)-\(tag).png")
                tiles = []; page += 1
            }
            for id in 0..<JellyRoster.knownCount {
                let st = makeStage(id, outfit)
                var f = View(yaw: 0, dist: 3.1, target: SIMD3(0, 0.85, 0), eyeLevel: true); f.label = "front"
                var q = View(yaw: 0.65, dist: 3.1, elev: 20 * .pi / 180, target: SIMD3(0, 0.85, 0)); q.label = "3/4 above"
                for v in [f, q] { tiles.append(label(try draw(st, v, size: T), "\(id) \(JellyRoster.baseNames[id])  \(v.label)")) }
                if tiles.count == (compact ? 28 : (T <= 400 ? 16 : 8)) { try flush() }
            }
            try flush()
            print("PACKFIT sweep \(name) ok")
        }
    }

    /// Commit 2 pack combinations on Blue (0) and Lavender (3): front | side | back, one row per outfit.
    func testCombos2() throws {
        let d = try dir()
        let T = Int(env("PACKFIT_TILE") ?? "") ?? 420
        let groups: [(String, [(String, Outfit)])] = [
            ("shades", [.aviatorsGold, .retroRound, .shieldShades, .pixelShades].map { ($0.rawValue, [.face: $0]) }),
            ("dapper-alone", [.porkpieCamel, .boaterStraw, .bowlerHat, .bucketNavy, .bucketCamo, .capBaker].map { ($0.rawValue, [.head: $0]) }),
            ("dapper-nerd", [.porkpieCamel, .boaterStraw, .bowlerHat, .bucketNavy, .bucketCamo, .capBaker].map { ($0.rawValue + "+nerd", [.head: $0, .face: .nerdGlasses]) }),
            ("chill", [("earflap+clogs", [.head: .beanieEarflap, .feet: .clogsComfy])]),
            ("showtime", [("laurel+bangle", [.head: .laurelGold, .hands: .starBangle]), ("headphones+bangle", [.head: .headphonesStudio, .hands: .starBangle])]),
        ]
        for (gname, outfits) in groups {
            for sp in [0, 3] {
                var tiles: [UIImage] = []
                for (oname, outfit) in outfits {
                    let st = makeStage(sp, outfit)
                    for (yaw, vl) in [(Float(0), "front"), (Float.pi / 2, "side"), (Float.pi, "back")] {
                        let v = View(yaw: yaw, dist: 3.4, target: SIMD3(0, 0.8, 0), eyeLevel: true)
                        tiles.append(label(try draw(st, v, size: T), "\(JellyRoster.baseNames[sp]) \(oname) \(vl)"))
                    }
                }
                try write(sheet(tiles, cols: 3, header: "\(gname) on \(JellyRoster.baseNames[sp]) (\(tag))"), "\(d)/combo-\(gname)-\(sp == 0 ? "blue" : "taro")-\(tag).png")
            }
            print("PACKFIT combos2 \(gname) ok")
        }
    }

    /// Item 2: the shield shades on species 0 (six tiles) and front views on 3, 4 (Teddy), 2 (Matcha), 6 (Panda), at eye level, close.
    func testShieldSpecies() throws {
        let d = try dir()
        let T = Int(env("PACKFIT_TILE") ?? "") ?? 520
        var tiles: [UIImage] = []
        for sp in [3, 4, 2, 6] {
            let st = makeStage(sp, [.face: .shieldShades])
            var v = View(yaw: 0, dist: 2.6, target: SIMD3(0, 0.88, 0), eyeLevel: true); v.label = "front"
            tiles.append(label(try draw(st, v, size: T), "\(JellyRoster.baseNames[sp]) shieldShades front, eye level"))
            var q = View(yaw: 1.1, dist: 2.2, elev: 6 * .pi / 180, target: SIMD3(0, 0.88, 0)); q.label = "side-front"
            tiles.append(label(try draw(st, q, size: T), "\(JellyRoster.baseNames[sp]) side-front"))
        }
        try write(sheet(tiles, cols: 4, header: "shieldShades on Lavender, Teddy, Matcha, Panda (\(tag))"), "\(d)/shield-species-\(tag).png")
    }

    /// Item 4: heartBoppers next to the shipped catEars on Matcha (2): front, 3/4 above, side.
    func testBoppersMatcha() throws {
        let d = try dir()
        let T = Int(env("PACKFIT_TILE") ?? "") ?? 480
        var tiles: [UIImage] = []
        for (name, look) in [("heartBoppers", WearLook.heartBoppers), ("catEars (shipped)", WearLook.catEars)] {
            let st = makeStage(2, [.head: look])
            let views3: [(Float, String, Float)] = [(0, "front", 0), (0.65, "3/4 above", 0.349), (1.5708, "side", 0)]
            for (yaw, vl, el) in views3 {
                let v = View(yaw: yaw, dist: 2.8, elev: el, target: SIMD3(0, 1.1, 0), eyeLevel: el == 0)
                tiles.append(label(try draw(st, v, size: T), "Matcha \(name) \(vl)"))
            }
        }
        try write(sheet(tiles, cols: 3, header: "Matcha (2): heart boppers vs shipped cat ears (\(tag))"), "\(d)/boppers-matcha-\(tag).png")
    }

    /// Item 5: the wrist pieces at rest and at the top of the hello wave, close on the arm (two angles each).
    func testWave() throws {
        let d = try dir()
        let T = Int(env("PACKFIT_TILE") ?? "") ?? 520
        for l in [WearLook.watchSport, .heartBracelet, .starBangle] {
            var tiles: [UIImage] = []
            for phase in ["rest", "wave"] {
                let st = makeStage(0, [.hands: l])
                let r = st.rig
                if phase == "wave" {
                    r.brain.script = .wave(t: 0, side: 1, then: .none); r.brain.activity = .waving
                    var best: Float = -1e9, bestTick = 0, ticks = 0
                    for t in 0..<260 {
                        step(st)
                        let fr = GameCare.armFrames(brain: r.brain, sim: r.sim)
                        let h = max(fr[1].a.y, fr[1].b.y)
                        if h > best { best = h; bestTick = t }
                        ticks = t
                        if t > bestTick + 6 && t > 60 { break }
                    }
                    print("PACKFIT wave \(l.rawValue) top tick \(bestTick) of \(ticks), arm top y \(best)")
                }
                for (yaw, vl) in [(Float(0.9), "front-right"), (Float(-0.4), "front-left"), (Float(1.8), "from behind-right")] {
                    let v = View(yaw: yaw, dist: phase == "wave" ? 1.3 : 0.9, elev: 8 * .pi / 180, arm: true)
                    tiles.append(label(try draw(st, v, size: T), "\(l.rawValue) \(phase) \(vl)"))
                }
            }
            try write(sheet(tiles, cols: 3, header: "\(l.title): rest (top row) and top of the hello wave (bottom row) (\(tag))"), "\(d)/wave-\(l.rawValue)-\(tag).png")
        }
    }

    func testPoses() throws {
        let d = try dir()
        let T = Int(env("PACKFIT_TILE") ?? "") ?? 420
        let pairs: [(String, Outfit, Outfit)] = [
            ("snapbackDc", [.head: .snapbackDc], [.head: Self.refCap]),
            ("nerdGlasses", [.face: .nerdGlasses], [.face: Self.refGlasses]),
            ("watchSport", [.hands: .watchSport], [.hands: Self.refWrist]),
            ("heartBoppers", [.head: .heartBoppers], [.head: Self.refCap]),
            ("heartBracelet", [.hands: .heartBracelet], [.hands: Self.refWrist]),
            ("heartGloss", [.face: .heartGloss], [.face: Self.refGlasses]),
            ("bucketNavy", [.head: .bucketNavy], [.head: Self.refCap]),
            ("beanieEarflap", [.head: .beanieEarflap], [.head: WearLook.beanieHoney]),
            ("beanieChunky", [.head: .beanieChunky], [.head: WearLook.beanieHoney]),
            ("headphonesStudio", [.head: .headphonesStudio], [.head: WearLook.headphones]),
            ("clogsComfy", [.feet: .clogsComfy], [.feet: WearLook.sneakerMint]),
            ("starBangle", [.hands: .starBangle], [.hands: Self.refWrist]),
        ]
        let only = env("PACKFIT_ONLY")?.split(separator: ",").map(String.init)
        for (name, pack, ref) in pairs where only == nil || only!.contains(name) {
            var rows: [UIImage] = []
            for (who, outfit) in [("pack", pack), ("ref", ref)] {
                for m in [Motion.rest, .walk, .sit, .sleep, .hop] {
                    let st = makeStage(0, outfit)
                    reach(m, st)
                    let slot = outfit.keys.first!
                    if slot == .feet { st.rig.brain.shoesWorn = true }
                    var v = slot == .feet ? View(yaw: 0.6, dist: 2.2, elev: 12 * .pi / 180, target: SIMD3(0, 0.15, 0)) : slot == .hands ? View(yaw: 0.9, dist: 1.6, elev: 8 * .pi / 180, arm: true) : View(yaw: 0.45, dist: slot == .face ? 2.0 : 2.4, elev: 8 * .pi / 180, target: SIMD3(0, slot == .face ? 0.88 : 1.0, 0))
                    if slot == .hands && m == .walk { v.dist = 2.0 }
                    rows.append(label(try draw(st, v, size: T, masks: m == .sleep), "\(who) \(outfit.values.first!.rawValue)  \(m.rawValue)"))
                }
            }
            try write(sheet(rows, cols: 5, header: "\(name) vs shipped reference (\(tag)) - row 1 pack piece, row 2 reference; rest | walk | sit | asleep | hop"), "\(d)/poses-\(name)-\(tag).png")
            print("PACKFIT poses \(name) ok")
        }
    }

    // MARK: pack-goggles-boots-r1 (the ski goggles and the fuzzy boots, proved before they go in the Chill pack)

    /// Runs `kind` for `ticks` steps (a forced idle), for the poses that have no `Motion`.
    func runIdle(_ kind: IdleKind, _ st: Stage, ticks: Int) {
        let r = st.rig
        r.brain.idleForced = true; _ = r.brain.idleStart(kind, r.sim)
        for _ in 0..<ticks { step(st) }
    }

    /// Render-mesh vertices of the two eyes (material 1 = eye, 3 = pupil, in front): [left side indices, right side indices] by rest x sign.
    func eyeVertexSets() -> [[Int]] {
        let m = MotionRig.renderMesh
        var out: [[Int]] = [[], []]
        for i in 0..<m.vertexCount where (m.mat[i] == 1 || m.mat[i] == 3) && m.rest[3 * i + 2] > 0.15 && abs(m.rest[3 * i + 1] - 0.82) < 0.09 {
            out[m.rest[3 * i] > 0 ? 1 : 0].append(i)
        }
        return out
    }
    /// His real facing as the camera's yaw: the yaw at which the camera looks straight into the face (the mean eye normal), found by scanning (not assumed 0).
    func faceYaw(_ st: Stage) -> Float {
        let r = st.rig
        let sk = skin(r)
        var n = SIMD3<Float>(0, 0, 0)
        for set in eyeVertexSets() { for i in set { n += SIMD3(sk[6 * i + 3], sk[6 * i + 4], sk[6 * i + 5]) } }
        n.y = 0
        if simd_length(n) < 1e-4 { return 0 }
        n = simd_normalize(n)
        let (_, fwd) = facing(r)
        var best: Float = 0, bd: Float = -2
        for k in 0..<720 {
            let y = Float(k) / 720 * 2 * .pi
            let dir = SIMD3<Float>(fwd.x * cosf(y) + fwd.z * sinf(y), 0, -fwd.x * sinf(y) + fwd.z * cosf(y))
            let d = simd_dot(dir, n)
            if d > bd { bd = d; best = y }
        }
        return best > .pi ? best - 2 * .pi : best
    }

    /// PACKEXTRA_DIR + PACKEXTRA_LOOKS: for every look, a stage that walks for 150 ticks; every tick, from each eye vertex a ray along the face normal toward the camera hits the piece's own
    /// triangles: the first hit distance = the gap between the eye surface and the lens back (exposed = no hit). Also the coverage margin: rays from behind the eye plane at the eye's
    /// left / right / top / bottom extreme pushed outward by 0..24 mm; margin = how far out the lens still covers (mm). Writes eyegap_<look>.tsv (one row per tick) and prints the minima.
    func testExtraEyeGap() throws {
        guard let d = env("PACKEXTRA_DIR") else { throw XCTSkip("PACKEXTRA_DIR not set") }
        try FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true)
        let named = (env("PACKEXTRA_LOOKS") ?? "").split(separator: ",").compactMap { n in WearGenerated.rows.map(\.look).first { $0.rawValue == String(n) } }
        let sets = eyeVertexSets()
        XCTAssertGreaterThan(sets[0].count, 20); XCTAssertGreaterThan(sets[1].count, 20)
        for l in named {
            let st = makeStage(0, [l.slot: l])
            reach(.walk, st)
            var tsv = "tick\tgapL_mm\tgapR_mm\texposedL\texposedR\tmargin_in_mm\tmargin_out_mm\tmargin_up_mm\tmargin_down_mm\n"
            var minGap: Float = .infinity, exposed = 0
            var mIn: Float = .infinity, mOut: Float = .infinity, mUp: Float = .infinity, mDown: Float = .infinity
            for tick in 0..<150 {
                step(st)
                let sk = skin(st.rig)
                guard let w = st.worn.shown(0, l.slot) else { continue }
                _ = w
                let f = sk.withUnsafeBufferPointer { p in st.worn.frame(theme: RoomTheme(), time: 0.4) { _ in p.baseAddress } }
                var tris: [(SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)] = []
                for mesh in [f.opaque, f.translucent] {
                    var k = 0
                    while k + 2 < mesh.indices.count {
                        let a = mesh.vertices[Int(mesh.indices[k])].pos, b = mesh.vertices[Int(mesh.indices[k + 1])].pos, c = mesh.vertices[Int(mesh.indices[k + 2])].pos
                        tris.append((SIMD3(a.x, a.y, a.z), SIMD3(b.x, b.y, b.z), SIMD3(c.x, c.y, c.z))); k += 3
                    }
                }
                func hit(_ o: SIMD3<Float>, _ dir: SIMD3<Float>) -> Float? {
                    var best: Float? = nil
                    for (a, b, c) in tris {
                        let e1 = b - a, e2 = c - a, pv = simd_cross(dir, e2), det = simd_dot(e1, pv)
                        if abs(det) < 1e-9 { continue }
                        let inv = 1 / det, tv = o - a, u = simd_dot(tv, pv) * inv
                        if u < 0 || u > 1 { continue }
                        let qv = simd_cross(tv, e1), v = simd_dot(dir, qv) * inv
                        if v < 0 || u + v > 1 { continue }
                        let t = simd_dot(e2, qv) * inv
                        if t > 0, best == nil || t < best! { best = t }
                    }
                    return best
                }
                func P(_ i: Int) -> SIMD3<Float> { SIMD3(sk[6 * i], sk[6 * i + 1], sk[6 * i + 2]) }
                func N(_ i: Int) -> SIMD3<Float> { SIMD3(sk[6 * i + 3], sk[6 * i + 4], sk[6 * i + 5]) }
                var gaps: [Float] = [.infinity, .infinity], exp = [0, 0]
                // each eye has its own face normal (the eyes toe out ~20 deg): the lens above an eye is tilted the same way
                var nfe = [SIMD3<Float>(0, 0, 0), SIMD3<Float>(0, 0, 0)], cen = [SIMD3<Float>(0, 0, 0), SIMD3<Float>(0, 0, 0)]
                for e in 0..<2 { for i in sets[e] { nfe[e] += N(i); cen[e] += P(i) }; cen[e] /= Float(sets[e].count); nfe[e] = simd_normalize(nfe[e]) }
                let nfm = simd_normalize(nfe[0] + nfe[1])
                var xa = cen[1] - cen[0]; xa -= nfm * simd_dot(xa, nfm); xa = simd_normalize(xa)
                var xe = [SIMD3<Float>](repeating: xa, count: 2), ye = [SIMD3<Float>](repeating: xa, count: 2)
                for e in 0..<2 { var q = xa - nfe[e] * simd_dot(xa, nfe[e]); q = simd_normalize(q); xe[e] = q; ye[e] = simd_cross(nfe[e], q) }
                for e in 0..<2 {
                    var ts: [Float] = []
                    for i in sets[e] {
                        if let t = hit(P(i), nfe[e]) { gaps[e] = min(gaps[e], t); ts.append(t) } else { exp[e] += 1 }
                    }
                    if tick == 0 || tick == 40 { ts.sort(); if !ts.isEmpty { print("PACKEXTRA gapdist \(l.rawValue) tick \(tick) eye \(e): n \(ts.count)/\(sets[e].count) min \(ts[0] * 1000) p5 \(ts[ts.count / 20] * 1000) median \(ts[ts.count / 2] * 1000) max \(ts[ts.count - 1] * 1000) mm") } }
                }
                // margins: extent of the eye (rest ellipse + bead) in the face frame, then walk outward until a ray from behind no longer hits
                func margin(_ e: Int, _ dir: SIMD3<Float>) -> Float {
                    var ext: Float = 0
                    for i in sets[e] { ext = max(ext, simd_dot(P(i) - cen[e], dir)) }
                    var m: Float = -1
                    for mm in stride(from: 0, through: 24, by: 1) {
                        let pt = cen[e] + dir * (ext + Float(mm) * 0.001) - nfe[e] * 0.06
                        if hit(pt, nfe[e]) != nil { m = Float(mm) } else { break }
                    }
                    return m
                }
                let mi = min(margin(0, xe[0]), margin(1, -xe[1]))            // toward the nose (+x of the left eye, -x of the right)
                let mo = min(margin(0, -xe[0]), margin(1, xe[1]))
                let mu = min(margin(0, ye[0]), margin(1, ye[1]))
                let md = min(margin(0, -ye[0]), margin(1, -ye[1]))
                mIn = min(mIn, mi); mOut = min(mOut, mo); mUp = min(mUp, mu); mDown = min(mDown, md)
                minGap = min(minGap, gaps[0], gaps[1]); exposed += exp[0] + exp[1]
                tsv += String(format: "%d\t%.1f\t%.1f\t%d\t%d\t%.0f\t%.0f\t%.0f\t%.0f\n", tick, gaps[0] * 1000, gaps[1] * 1000, exp[0], exp[1], mi, mo, mu, md)
            }
            try tsv.write(toFile: "\(d)/eyegap_\(l.rawValue).tsv", atomically: true, encoding: .utf8)
            print("PACKEXTRA eyegap \(l.rawValue): min gap eye-to-lens-back \(minGap * 1000) mm, exposed eye vertex-frames \(exposed), min margin (mm) toward-nose \(mIn) outer \(mOut) up \(mUp) down \(mDown)")
        }
    }

    /// Per tick of a 150-tick walk: (smallest eye-surface-to-piece gap over both eyes in mm, number of eye vertices with no piece in front of them along their own face normal).
    /// Also leaves the stage stepped `stopAt + 1` times when stopAt is given (so a picture can be drawn at that exact tick).
    func eyeGapSeries(_ st: Stage, ticks: Int = 150, stopAt: Int? = nil) -> [(gap: Float, exposed: Int)] {
        let sets = eyeVertexSets()
        var out: [(gap: Float, exposed: Int)] = []
        for tick in 0..<ticks {
            step(st)
            let sk = skin(st.rig)
            let f = sk.withUnsafeBufferPointer { p in st.worn.frame(theme: RoomTheme(), time: 0.4) { _ in p.baseAddress } }
            var tris: [(SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)] = []
            for mesh in [f.opaque, f.translucent] {
                var k = 0
                while k + 2 < mesh.indices.count {
                    let a = mesh.vertices[Int(mesh.indices[k])].pos, b = mesh.vertices[Int(mesh.indices[k + 1])].pos, c = mesh.vertices[Int(mesh.indices[k + 2])].pos
                    tris.append((SIMD3(a.x, a.y, a.z), SIMD3(b.x, b.y, b.z), SIMD3(c.x, c.y, c.z))); k += 3
                }
            }
            func hit(_ o: SIMD3<Float>, _ dir: SIMD3<Float>) -> Float? {
                var best: Float? = nil
                for (a, b, c) in tris {
                    let e1 = b - a, e2 = c - a, pv = simd_cross(dir, e2), det = simd_dot(e1, pv)
                    if abs(det) < 1e-9 { continue }
                    let inv = 1 / det, tv = o - a, u = simd_dot(tv, pv) * inv
                    if u < 0 || u > 1 { continue }
                    let qv = simd_cross(tv, e1), v = simd_dot(dir, qv) * inv
                    if v < 0 || u + v > 1 { continue }
                    let t = simd_dot(e2, qv) * inv
                    if t > 0, best == nil || t < best! { best = t }
                }
                return best
            }
            var gap = Float.infinity, exposed = 0
            for e in 0..<2 {
                var ne = SIMD3<Float>(0, 0, 0)
                for i in sets[e] { ne += SIMD3(sk[6 * i + 3], sk[6 * i + 4], sk[6 * i + 5]) }
                ne = simd_normalize(ne)
                for i in sets[e] {
                    if let t = hit(SIMD3(sk[6 * i], sk[6 * i + 1], sk[6 * i + 2]), ne) { gap = min(gap, t) } else { exposed += 1 }
                }
            }
            out.append((gap * 1000, exposed))
            if let z = stopAt, tick == z { break }
        }
        return out
    }

    /// PACKEXTRA_DIR, PACKEXTRA_LOOKS, PACKEXTRA_SPECIES (default 0). Prints per look: min gap (mm) and its tick, max exposed eye vertices and its tick, number of frames with any exposed vertex.
    /// With PACKEXTRA_RENDER=1 and a look that has exposed vertices or a gap under 3 mm: eyecheck_<look>.png = the worst tick (front, three-quarter) over the same two views at rest.
    func testExtraEyeCheck() throws {
        guard let d = env("PACKEXTRA_DIR") else { throw XCTSkip("PACKEXTRA_DIR not set") }
        try FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true)
        let named = (env("PACKEXTRA_LOOKS") ?? "").split(separator: ",").compactMap { n in WearGenerated.rows.map(\.look).first { $0.rawValue == String(n) } }
        let sp = Int(env("PACKEXTRA_SPECIES") ?? "") ?? 0
        let T = Int(env("PACKEXTRA_TILE") ?? "") ?? 900
        let render = env("PACKEXTRA_RENDER") == "1"
        for l in named {
            let st = makeStage(sp, [l.slot: l]); reach(.walk, st)
            let ser = eyeGapSeries(st)
            let mg = ser.enumerated().min { $0.element.gap < $1.element.gap }!
            let mx = ser.enumerated().max { $0.element.exposed < $1.element.exposed }!
            let frames = ser.filter { $0.exposed > 0 }.count
            print("PACKEXTRA eyecheck species \(sp) \(l.rawValue): min gap \(mg.element.gap) mm at tick \(mg.offset); max exposed \(mx.element.exposed) at tick \(mx.offset); frames with exposed \(frames)/150")
            guard render, mx.element.exposed > 0 || mg.element.gap < 3 else { continue }
            let worst = mx.element.exposed > 0 ? mx.offset : mg.offset
            let stw = makeStage(sp, [l.slot: l]); reach(.walk, stw)
            _ = eyeGapSeries(stw, stopAt: worst)
            let str = makeStage(sp, [l.slot: l])
            let d0 = faceYaw(str)
            func fv(_ yaw: Float) -> View { View(yaw: d0 + yaw, dist: 2.7, elev: 3 * .pi / 180, target: SIMD3<Float>(0, 0.88, 0)) }
            let w = "walk tick \(worst), gap \(String(format: "%.1f", ser[worst].gap)) mm, exposed \(ser[worst].exposed)"
            let tiles = [label(try draw(stw, fv(0), size: T), "\(l.title): front, \(w)"), label(try draw(stw, fv(0.52), size: T), "\(l.title): three-quarter, \(w)"),
                         label(try draw(str, fv(0), size: T), "\(l.title): front, at rest"), label(try draw(str, fv(0.52), size: T), "\(l.title): three-quarter, at rest")]
            try write(sheet(tiles, cols: 2, header: "\(l.title) on \(JellyRoster.baseNames[sp]): the worst walk tick against rest, tiles \(T) px"), "\(d)/eyecheck_\(l.rawValue).png")
        }
    }

    /// bob_<look>.png: the standing views, then walk / hop / sit / asleep (and look / stretch for the head piece). PACKEXTRA_DIR, PACKEXTRA_TILE (default 800).
    func testExtraBob() throws {
        guard let d = env("PACKEXTRA_DIR") else { throw XCTSkip("PACKEXTRA_DIR not set") }
        try FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true)
        let T = Int(env("PACKEXTRA_TILE") ?? "") ?? 800
        // PACKEXTRA_LOOKS = comma list of look raw values (default: the ski goggles and fuzzy boots). PACKEXTRA_DESIGN=1: just four big tiles (three-quarter, side, back, walk) saved as design_<look>.png.
        let named = (env("PACKEXTRA_LOOKS") ?? "").split(separator: ",").compactMap { n in WearGenerated.rows.map(\.look).first { $0.rawValue == String(n) } }
        let design = env("PACKEXTRA_DESIGN") == "1"
        for l in (named.isEmpty ? [WearLook.skiGoggles, .bootsFuzzy] : named) {
            let head = l.slot == .head
            let face = l.slot == .face
            if design && l.slot == .feet {
                // yaw 0 = straight at his face; the feet are framed large (both shoes), the walking tiles show the first foot-lift peak (a lifted shoe)
                let ft = SIMD3<Float>(0, 0.16, 0)
                var tiles: [UIImage] = []
                let st0 = makeStage(0, [.feet: l])
                for (yaw, elev, dd, lb) in [(Float(0), Float(8), Float(1.5), "front"), (0.52, 12, 1.5, "three-quarter"), (.pi / 2, 6, 1.5, "side"), (2.6, 15, 1.7, "back")] {
                    tiles.append(label(try draw(st0, View(yaw: yaw, dist: dd, elev: elev * .pi / 180, target: ft), size: T), "\(l.title): \(lb)"))
                }
                let stw = makeStage(0, [.feet: l]); reach(.walk, stw); stw.rig.brain.shoesWorn = true
                tiles.append(label(try draw(stw, View(yaw: 0.52, dist: 1.7, elev: 10 * .pi / 180, target: ft), size: T), "\(l.title): walking, one foot lifted"))
                tiles.append(label(try draw(stw, View(yaw: 0.9, dist: 1.2, elev: 1 * .pi / 180, target: SIMD3(0, 0.1, 0)), size: T), "\(l.title): from low down, lifted foot"))
                let stq = makeStage(0, [.feet: l])
                tiles.append(label(try draw(stq, View(yaw: 0, dist: 4.2, elev: 10 * .pi / 180, target: SIMD3(0, 0.8, 0)), size: T), "\(l.title): whole Jelmiko, room distance"))
                // the same room-distance view rendered at 3x and cropped to the feet = the room-distance picture enlarged 3x
                let big = try draw(stq, View(yaw: 0, dist: 4.2, elev: 10 * .pi / 180, target: SIMD3(0, 0.8, 0)), size: T * 3)
                let cyf = CGFloat(Float(env("PACKEXTRA_FEETY") ?? "") ?? 0.74)
                let crop = CGRect(x: CGFloat(T), y: min(CGFloat(T * 2), max(0, cyf * CGFloat(T * 3) - CGFloat(T) / 2)), width: CGFloat(T), height: CGFloat(T))
                let fmtC = UIGraphicsImageRendererFormat(); fmtC.scale = 1
                let feetBig = UIGraphicsImageRenderer(size: CGSize(width: T, height: T), format: fmtC).image { _ in big.draw(at: CGPoint(x: -crop.minX, y: -crop.minY)) }
                tiles.append(label(feetBig, "\(l.title): feet at room distance, enlarged"))
                try write(sheet(tiles, cols: 2, header: "\(l.title) on Bob (\(tag)), tiles \(T) px"), "\(d)/design_\(l.rawValue).png")
                print("PACKEXTRA design \(l.rawValue) ok")
                continue
            }
            if design && face {
                // Five 900 px tiles the owner can judge (no back tile for glasses): FRONT = camera straight on his real face direction (found from the eye normals,
                // not assumed to be yaw 0), THREE-QUARTER 30 deg off it, SIDE, WALKING from the front three-quarter, WHOLE JELMIKO at the home room camera's distance
                // (rendered at phone height 2556 px, then the middle 900 px cut out so the piece is as big as on the phone).
                let st0 = makeStage(0, [l.slot: l])
                let d0 = faceYaw(st0)
                let tgtF = SIMD3<Float>(0, 0.88, 0), distF: Float = 2.7
                func fv(_ yaw: Float, _ lb: String) -> View { var x = View(yaw: d0 + yaw, dist: distF, elev: 3 * .pi / 180, target: tgtF); x.label = lb; return x }
                var tiles: [UIImage] = []
                tiles.append(label(try draw(st0, fv(0, "front"), size: T), "\(l.title): front"))
                tiles.append(label(try draw(st0, fv(0.52, "three-quarter"), size: T), "\(l.title): three-quarter"))
                tiles.append(label(try draw(st0, fv(.pi / 2, "side"), size: T), "\(l.title): side"))
                let st = makeStage(0, [l.slot: l]); reach(.walk, st)
                tiles.append(label(try draw(st, fv(0.52, "walking"), size: T), "\(l.title): walking"))
                let whole = View(yaw: faceYaw(st0), dist: 15.7, elev: 27 * .pi / 180, target: SIMD3(0, 0.55, 0))
                let big = try draw(st0, whole, size: 2556)
                let cx = (2556 - T) / 2
                let crop = UIGraphicsImageRenderer(size: CGSize(width: T, height: T), format: { let f = UIGraphicsImageRendererFormat(); f.scale = 1; return f }()).image { _ in
                    big.draw(at: CGPoint(x: -CGFloat(cx), y: -CGFloat(cx)))
                }
                tiles.append(label(crop, "\(l.title): whole Jelmiko, home camera distance"))
                try write(sheet(tiles, cols: 3, header: "\(l.title) on Bob, tiles \(T) px (face yaw offset \(d0) rad)"), "\(d)/design_\(l.rawValue).png")
                print("PACKEXTRA design \(l.rawValue) ok, face yaw \(d0)")
                continue
            }
            let neck = l.slot == .neck, hands = l.slot == .hands
            // yaw 0 = straight at his face (calibrated: testExtraCalib); the missing wall is behind him (yaw about 4 rad), so the back view is taken from 160 degrees, from above.
            let tgt = SIMD3<Float>(0, head ? 1.1 : (face ? 0.88 : (neck ? 0.5 : 0.2)), neck ? 0.45 : 0)
            let dist: Float = head ? 2.7 : (face ? 2.2 : (neck ? 1.7 : (hands ? 1.5 : 1.9)))
            if design {
                let handSide = Float(env("PACKEXTRA_HANDYAW") ?? "") ?? 1.5
                var spec: [(Float, Float, String)] = [(0, 4, "front"), (0.52, 8, "three-quarter")]
                if hands { spec = [(0, 6, "front"), (handSide, 6, "wrist side"), (0.52, 10, "three-quarter")] }
                else { spec.append((.pi / 2, 3, "side")) }
                if head { spec.append((Float(env("PACKEXTRA_BACKYAW") ?? "") ?? 2.4, Float(env("PACKEXTRA_BACKELEV") ?? "") ?? 28, "back")) }
                var tiles: [UIImage] = []
                let st0 = makeStage(0, [l.slot: l])
                for (yaw, elev, lb) in spec { tiles.append(label(try draw(st0, View(yaw: yaw, dist: dist, elev: elev * .pi / 180, target: tgt, arm: hands), size: T), "\(l.title): \(lb)")) }
                let st = makeStage(0, [l.slot: l]); reach(.walk, st)
                tiles.append(label(try draw(st, View(yaw: 0.52, dist: hands ? 2.0 : dist, elev: 8 * .pi / 180, target: tgt, arm: hands), size: T), "\(l.title): walking"))
                let stw = makeStage(0, [l.slot: l])
                tiles.append(label(try draw(stw, View(yaw: 0, dist: 4.2, elev: 10 * .pi / 180, target: SIMD3(0, 0.8, 0)), size: T), "\(l.title): whole Jelmiko, room distance"))
                try write(sheet(tiles, cols: 2, header: "\(l.title) on Bob (\(tag)), tiles \(T) px"), "\(d)/design_\(l.rawValue).png")
                print("PACKEXTRA design \(l.rawValue) ok")
                continue
            }
            func v(_ yaw: Float, _ elev: Float = 0, eye: Bool = false, _ label: String) -> (View, String) {
                var x = View(yaw: yaw, dist: dist, elev: elev * .pi / 180, target: tgt, eyeLevel: eye); x.label = label; return (x, label)
            }
            var stand = [v(0, 0, eye: head, "front"), v(0.65, 12, "three-quarter"), v(.pi / 2, 0, eye: head, "side"), v(.pi, 0, eye: head, "back")]
            if head { stand.append(v(0, 62, "from above")) }
            var tiles: [UIImage] = []
            let st0 = makeStage(0, [l.slot: l])
            for (vw, lb) in stand { tiles.append(label(try draw(st0, vw, size: T), "Bob \(l.rawValue) standing: \(lb)")) }
            let pv = View(yaw: 0.6, dist: dist, elev: 10 * .pi / 180, target: tgt)
            for m in [Motion.walk, .hop, .sit, .sleep] {
                let st = makeStage(0, [l.slot: l]); reach(m, st)
                if !head { st.rig.brain.shoesWorn = true }
                tiles.append(label(try draw(st, pv, size: T, masks: m == .sleep), "Bob \(l.rawValue): \(m.rawValue)"))
                if m == .walk {
                    var side = pv; side.yaw = .pi / 2
                    tiles.append(label(try draw(st, side, size: T), "Bob \(l.rawValue): walk, side"))
                }
            }
            if head {
                for k in [IdleKind.look, .stretch, .flop] {
                    let st = makeStage(0, [l.slot: l]); runIdle(k, st, ticks: 70)
                    tiles.append(label(try draw(st, pv, size: T), "Bob \(l.rawValue): \(k.rawValue) (t=70)"))
                    var up = pv; up.yaw = .pi / 2
                    tiles.append(label(try draw(st, up, size: T), "Bob \(l.rawValue): \(k.rawValue), side"))
                }
            }
            try write(sheet(tiles, cols: 3, header: "\(l.title) on Bob (\(tag)), tiles \(T) px"), "\(d)/bob_\(l.rawValue).png")
            print("PACKEXTRA bob \(l.rawValue) ok, \(tiles.count) tiles")
        }
    }

    // MARK: Matcha (species 2, the antenna Jelmiko): hats on antennas

    struct AntM { var stalkCm: [Float]; var ballOut: [Bool]; var lean: Float; var ballsOutCount: Int }

    /// Antenna numbers on the CURRENT drawn state: per antenna the cm of stalk (centre line, s in 0...length) with no hat surface straight above it, whether every ball vertex has no hat surface above it,
    /// and the lean (horizontal distance of the ball from its root, summed over both antennas, cm).
    func antennaMeasure(_ st: Stage, tris: [(SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)]? = nil) -> AntM {
        let sk = skin(st.rig)
        var tr = tris ?? []
        if tris == nil {
            let f = sk.withUnsafeBufferPointer { p in st.worn.frame(theme: RoomTheme(), time: 0.4) { _ in p.baseAddress } }
            for mesh in [f.opaque, f.translucent] {
                var k = 0
                while k + 2 < mesh.indices.count {
                    let a = mesh.vertices[Int(mesh.indices[k])].pos, b = mesh.vertices[Int(mesh.indices[k + 1])].pos, c = mesh.vertices[Int(mesh.indices[k + 2])].pos
                    tr.append((SIMD3(a.x, a.y, a.z), SIMD3(b.x, b.y, b.z), SIMD3(c.x, c.y, c.z))); k += 3
                }
            }
        }
        func covered(_ p: SIMD3<Float>) -> Bool {
            for (a, b, c) in tr {
                let d = (b.z - c.z) * (a.x - c.x) + (c.x - b.x) * (a.z - c.z)
                if abs(d) < 1e-9 { continue }
                let l1 = ((b.z - c.z) * (p.x - c.x) + (c.x - b.x) * (p.z - c.z)) / d
                let l2 = ((c.z - a.z) * (p.x - c.x) + (a.x - c.x) * (p.z - c.z)) / d
                let l3 = 1 - l1 - l2
                if l1 < 0 || l2 < 0 || l3 < 0 { continue }
                if l1 * a.y + l2 * b.y + l3 * c.y > p.y + 0.0005 { return true }
            }
            return false
        }
        let first = AntennaBean.builtFirst
        var stalk: [Float] = [], ball: [Bool] = [], lean: Float = 0
        for part in AntennaBean.parts {
            func vp(_ r: Int, _ j: Int) -> SIMD3<Float> { let i = first + part.first + part.ringFirst + r * AntennaBean.around + j; return SIMD3(sk[6 * i], sk[6 * i + 1], sk[6 * i + 2]) }
            func centre(_ r: Int) -> SIMD3<Float> { var c = SIMD3<Float>(0, 0, 0); for j in 0..<AntennaBean.around { c += vp(r, j) }; return c / Float(AntennaBean.around) }
            var cm: Float = 0
            var prev: SIMD3<Float>? = nil
            var tip = SIMD3<Float>(0, 0, 0), root = SIMD3<Float>(0, 0, 0)
            var ballAll = true
            for r in 0..<part.rings {
                let s = part.s[r]
                let c = centre(r)
                if s >= 0 && s <= AntennaBean.length {
                    if r == part.rootIndex { root = c }
                    if let p = prev, !covered(p) { cm += simd_length(c - p) * 100 }
                    prev = c
                }
                if s >= AntennaBean.length - AntennaBean.ballR {
                    tip = c
                    for j in 0..<AntennaBean.around where covered(vp(r, j)) { ballAll = false }
                }
            }
            stalk.append(cm); ball.append(ballAll)
            lean += simd_length(SIMD2(tip.x - root.x, tip.z - root.z)) * 100
        }
        return AntM(stalkCm: stalk, ballOut: ball, lean: lean, ballsOutCount: ball.filter { $0 }.count)
    }

    func matchaViews() -> [(Float, Float, String)] { [(0, 4, "front"), (0.52, 8, "three-quarter"), (.pi / 2, 3, "side"), (Float(env("PACKEXTRA_BACKYAW") ?? "") ?? 2.4, Float(env("PACKEXTRA_BACKELEV") ?? "") ?? 28, "back")] }

    /// matcha_<look>.png (and matcha_bare.png for no hat): PACKEXTRA_DIR, PACKEXTRA_LOOKS (raw values, "bare" = no hat), PACKEXTRA_SPECIES (default 2), PACKEXTRA_MTGT / PACKEXTRA_MDIST (camera), PACKEXTRA_TILE (800).
    func testExtraMatcha() throws {
        guard let d = env("PACKEXTRA_DIR") else { throw XCTSkip("PACKEXTRA_DIR not set") }
        try FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true)
        let T = Int(env("PACKEXTRA_TILE") ?? "") ?? 800
        let sp = Int(env("PACKEXTRA_SPECIES") ?? "") ?? 2
        let ty = Float(env("PACKEXTRA_MTGT") ?? "") ?? 1.15, dist = Float(env("PACKEXTRA_MDIST") ?? "") ?? 3.6
        for n in (env("PACKEXTRA_LOOKS") ?? "bare").split(separator: ",").map(String.init) {
            let l = WearGenerated.rows.map(\.look).first { $0.rawValue == n }
            if l == nil && n != "bare" { print("PACKEXTRA matcha unknown look \(n)"); continue }
            let outfit: Outfit = l.map { [$0.slot: $0] } ?? [:]
            let tgt = SIMD3<Float>(0, ty, 0)
            let st0 = makeStage(sp, outfit)
            let ab = st0.rig.brain.antennaBody
            print("PACKEXTRA matcha \(n): stage id \(st0.id) species \(JellyRoster.species(st0.id)) feature \(JellyRoster.feature(st0.id)) brain.feature \(st0.rig.brain.feature) antennaBody \(ab) antennaLift \(st0.rig.brain.antennaLift) builtFirst \(AntennaBean.builtFirst) parts \(AntennaBean.parts.count)")
            var crown = false, lift: Float = 0
            if let l { crown = WearMeshes.prepare(l, body: WearBody.shared)?.crownEnclosing ?? false; lift = AntennaFit.lift(worn: [l.art]) }
            let m0 = antennaMeasure(st0)
            var tiles: [UIImage] = []
            let title = l?.title ?? "no hat"
            for (yaw, elev, lb) in matchaViews() { tiles.append(label(try draw(st0, View(yaw: yaw, dist: dist, elev: elev * .pi / 180, target: tgt), size: T), "Matcha \(title): \(lb)")) }
            // walking: the tick (over 150 after the first foot-lift) where the antennas lean most; measures over all 150
            let sa = makeStage(sp, outfit); reach(.walk, sa)
            var minStalk: [Float] = [1e9, 1e9], ballFail = 0, worst = 0, bestLean: Float = -1
            for tick in 0..<150 {
                step(sa)
                let m = antennaMeasure(sa)
                for i in 0..<2 { minStalk[i] = min(minStalk[i], m.stalkCm[i]) }
                if m.ballsOutCount < 2 { ballFail += 1 }
                if m.lean > bestLean { bestLean = m.lean; worst = tick }
            }
            let sb = makeStage(sp, outfit); reach(.walk, sb)
            for _ in 0...worst { step(sb) }
            tiles.append(label(try draw(sb, View(yaw: 0.52, dist: dist, elev: 8 * .pi / 180, target: tgt), size: T), "Matcha \(title): walking, most lean (tick \(worst), \(String(format: "%.1f", bestLean)) cm)"))
            let stq = makeStage(sp, outfit)
            tiles.append(label(try draw(stq, View(yaw: 0, dist: 4.2, elev: 10 * .pi / 180, target: SIMD3(0, 0.8, 0)), size: T), "Matcha \(title): whole Jelmiko, room distance"))
            let hdr = "Matcha (species \(sp)) with \(title): crownEnclosing \(crown ? "yes" : "no"), AntennaFit.lift \(String(format: "%.3f", lift)); at rest stalk cm R \(String(format: "%.1f", m0.stalkCm[0])) L \(String(format: "%.1f", m0.stalkCm[1])), ball outside R \(m0.ballOut[0]) L \(m0.ballOut[1]); walk 150 ticks min stalk cm \(String(format: "%.1f", minStalk[0])) / \(String(format: "%.1f", minStalk[1])), ticks with a ball hidden \(ballFail)"
            print("PACKEXTRA matchameasure \(n): crown \(crown) lift \(lift) rest stalkcm \(m0.stalkCm) ballOut \(m0.ballOut) walkMinStalk \(minStalk) ballHiddenTicks \(ballFail)/150 worstTick \(worst)")
            try write(sheet(tiles, cols: 2, header: hdr), "\(d)/matcha_\(n).png")
        }
    }

    /// Every shipped head-slot look on Matcha: one three-quarter tile each (PACKEXTRA_TILE, 400), pages of PACKEXTRA_PAGE (45) tiles, 5 columns.
    func testExtraMatchaShipped() throws {
        guard let d = env("PACKEXTRA_DIR") else { throw XCTSkip("PACKEXTRA_DIR not set") }
        try FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true)
        let T = Int(env("PACKEXTRA_TILE") ?? "") ?? 400, page = Int(env("PACKEXTRA_PAGE") ?? "") ?? 45
        let ty = Float(env("PACKEXTRA_MTGT") ?? "") ?? 1.15, dist = Float(env("PACKEXTRA_MDIST") ?? "") ?? 3.6
        let heads = WearLook.pieces.filter { $0.slot == .head && !WearLook.pack3.contains($0) }
        print("PACKEXTRA matchaShipped head pieces: \(heads.count) (pieces total \(WearLook.pieces.count))")
        var tiles: [UIImage] = [], pg = 0
        func flush() throws { if tiles.isEmpty { return }; pg += 1; try write(sheet(tiles, cols: 5, header: "Matcha: shipped head pieces, page \(pg) (\(heads.count) in all)"), "\(d)/matcha_shipped_heads_\(pg).png"); tiles = [] }
        for l in heads {
            let st = makeStage(2, [.head: l])
            let m = antennaMeasure(st)
            let lift = AntennaFit.lift(worn: [l.art])
            print("PACKEXTRA matchaShipped \(l.rawValue): stalkcm \(m.stalkCm) ballOut \(m.ballOut) lift \(lift) antennaBody \(st.rig.brain.antennaBody)")
            tiles.append(label(try draw(st, View(yaw: 0.52, dist: dist, elev: 8 * .pi / 180, target: SIMD3(0, ty, 0)), size: T), "\(l.rawValue)\(m.ballsOutCount < 2 ? " BALL?" : "")"))
            if tiles.count == page { try flush() }
        }
        try flush()
    }

    /// design_beanie_colors_bob.png / design_beanie_colors_matcha.png: red stars and bars beanie + four colourways side by side, plus the numbers (vertex difference vs red at rest, AntennaFit.lift). PACKEXTRA_DIR.
    func testExtraBeanieColors() throws {
        guard let d = env("PACKEXTRA_DIR") else { throw XCTSkip("PACKEXTRA_DIR not set") }
        try FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true)
        let T = Int(env("PACKEXTRA_TILE") ?? "") ?? 500
        let looks: [WearLook] = [.beanieStarsBars, .beanieStripeNavy, .beanieStripeIce, .beanieStripeForest, .beanieStripeGold]
        func wornPos(_ st: Stage) -> [SIMD4<Float>] {
            let sk = skin(st.rig)
            let f = sk.withUnsafeBufferPointer { p in st.worn.frame(theme: RoomTheme(), time: 0.4) { _ in p.baseAddress } }
            return (f.opaque.vertices + f.translucent.vertices).map(\.pos)
        }
        // numbers
        var ref: [SIMD4<Float>] = []
        for l in looks {
            let st = makeStage(0, [.head: l])
            let pos = wornPos(st)
            if l == .beanieStarsBars { ref = pos }
            // the new pieces have fewer vertices than the red one: worst distance from a new vertex to the NEAREST red vertex (0 = every vertex sits on a red vertex)
            var worst: Float = 0
            for a in pos { var best = Float.infinity; for b in ref { best = min(best, simd_length(SIMD3(a.x - b.x, a.y - b.y, a.z - b.z))) }; worst = max(worst, best) }
            print("PACKEXTRA colors \(l.rawValue): title \(l.title) worn vertices \(pos.count) (red \(ref.count)) worst nearest-red-vertex distance \(worst) AntennaFit.lift \(AntennaFit.lift(worn: [l.art]))")
        }
        // Bob: front, three-quarter, back, whole room distance (rows), one column per colourway
        var rows: [[UIImage]] = [[], [], [], []]
        for l in looks {
            let st = makeStage(0, [.head: l])
            let tg = SIMD3<Float>(0, 1.1, 0)
            let vs: [(Float, Float, Float)] = [(0, 4, 2.7), (0.52, 8, 2.7), (2.4, 28, 2.7)]
            for (i, v) in vs.enumerated() { rows[i].append(label(try draw(st, View(yaw: v.0, dist: v.2, elev: v.1 * .pi / 180, target: tg), size: T), l.title)) }
            rows[3].append(label(try draw(st, View(yaw: 0, dist: 4.2, elev: 10 * .pi / 180, target: SIMD3(0, 0.8, 0)), size: T), l.title))
        }
        try write(sheet(rows.flatMap { $0 }, cols: 5, header: "Stars and bars beanie colourways on Bob: front, three-quarter, back, whole Jelmiko at room distance (tiles \(T) px)"), "\(d)/design_beanie_colors_bob.png")
        // Matcha (species 2): front, three-quarter, walking
        let sp = Int(env("PACKEXTRA_SPECIES") ?? "") ?? 2
        let ty = Float(env("PACKEXTRA_MTGT") ?? "") ?? 1.3, dist = Float(env("PACKEXTRA_MDIST") ?? "") ?? 4.0
        var mrows: [[UIImage]] = [[], [], []]
        for l in looks {
            let st = makeStage(sp, [.head: l])
            print("PACKEXTRA colors matcha \(l.rawValue): species \(JellyRoster.species(st.id)) antennaBody \(st.rig.brain.antennaBody)")
            let tg = SIMD3<Float>(0, ty, 0)
            mrows[0].append(label(try draw(st, View(yaw: 0, dist: dist, elev: 4 * .pi / 180, target: tg), size: T), l.title))
            mrows[1].append(label(try draw(st, View(yaw: 0.52, dist: dist, elev: 8 * .pi / 180, target: tg), size: T), l.title))
            let sw = makeStage(sp, [.head: l]); reach(.walk, sw)
            mrows[2].append(label(try draw(sw, View(yaw: 0.52, dist: dist, elev: 8 * .pi / 180, target: tg), size: T), "\(l.title): walking"))
        }
        try write(sheet(mrows.flatMap { $0 }, cols: 5, header: "Stars and bars beanie colourways on Matcha (species \(sp)): front, three-quarter, walking (tiles \(T) px)"), "\(d)/design_beanie_colors_matcha.png")
    }

    /// calib.png: Bob (nerd glasses) from eight camera yaws at 45 degree steps, to find which yaw is the front and which show the missing wall.
    func testExtraCalib() throws {
        guard let d = env("PACKEXTRA_DIR") else { throw XCTSkip("PACKEXTRA_DIR not set") }
        try FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true)
        let st = makeStage(0, [.face: .nerdGlasses])
        var tiles: [UIImage] = []
        for k in 0..<8 {
            let yaw = Float(k) * .pi / 4
            tiles.append(label(try draw(st, View(yaw: yaw, dist: 4.2, elev: 10 * .pi / 180, target: SIMD3(0, 0.8, 0)), size: 400), "yaw \(k) x 45deg"))
        }
        try write(sheet(tiles, cols: 4, header: "calibration"), "\(d)/calib.png")
    }

    /// bows_compare.png: the satin and the dotted bow tie side by side, at the room camera's distance (the whole Jelmiko) and from nearer.
    func testExtraBows() throws {
        guard let d = env("PACKEXTRA_DIR") else { throw XCTSkip("PACKEXTRA_DIR not set") }
        try FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true)
        var tiles: [UIImage] = []
        for (dist, ty, tz, lb) in [(Float(4.2), Float(0.8), Float(0), "room distance"), (Float(2.6), Float(0.6), Float(0.2), "nearer")] {
            for l in [WearLook.bowtieSatin, .bowtieDots] {
                let st = makeStage(0, [.neck: l])
                tiles.append(label(try draw(st, View(yaw: 0, dist: dist, elev: 10 * .pi / 180, target: SIMD3(0, ty, tz)), size: 800), "\(l.title): \(lb)"))
            }
        }
        try write(sheet(tiles, cols: 2, header: "bow ties side by side"), "\(d)/bows_compare.png")
    }

    /// Numbers for the new sneakers against the mint one: lowest shoe point against the floor (foot-local, floor = the bean's sole plane y = 0), foot vertices outside the shell.
    func testExtraShoeMeasure() throws {
        let bean = FootBean.localF
        let beanMin = bean.map(\.y).min()!
        let bn = ShoeModel.normals(bean)
        for look in [WearLook.sneakerMint, .sneakerCity, .sneakerGold, .sneakerHeart] {
            for side in 0..<2 {
                let b = RoomMeshBuilder(); b.material = .plain
                ShoeModel.build(look, bean: bean, floorY: 0, time: 0, side: side, into: b)
                let v = b.mesh.vertices.map { SIMD3($0.pos.x, $0.pos.y, $0.pos.z) }
                let lo = v.map(\.y).min()!, hi = v.map(\.y).max()!
                var outLow = 0, outAll = 0, n = 0
                for i in 0..<FootBean.vertexCount where FootBean.localF[i].y < 0.15 {
                    n += 1
                    if !ShoeTests.covered(bean[i] - bn[i] * 0.002, bn[i], v, b.mesh.indices) { outAll += 1; if FootBean.localF[i].y < 0.03 { outLow += 1 } }
                }
                print("SHOEMEASURE \(look.rawValue) side \(side) lowest shoe y \(String(format: "%.2f", lo * 100)) cm (bean bottom \(String(format: "%.2f", beanMin * 100)) cm), top \(String(format: "%.2f", hi * 100)) cm, foot verts under 15 cm \(n), outside shell: low (<3cm) \(outLow), all \(outAll)")
            }
        }
    }

    /// tile_<look>_x4.png: the pack tile's picture exactly as the pack page draws it (PackArt.image in a PackDiscArt, 200 pt disc at scale 4 = 800 px). PACKEXTRA_DIR, PACKEXTRA_LOOKS.
    func testExtraTiles() throws {
        guard let d = env("PACKEXTRA_DIR") else { throw XCTSkip("PACKEXTRA_DIR not set") }
        try FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true)
        for n in (env("PACKEXTRA_LOOKS") ?? "").split(separator: ",") {
            guard let l = WearGenerated.rows.map(\.look).first(where: { $0.rawValue == String(n) }) else { XCTFail("no look \(n)"); continue }
            let pic = PackArt.image(l)
            let r = ImageRenderer(content: PackDiscArt(picture: pic, size: 200).padding(10).background(Color(red: 0.17, green: 0.06, blue: 0.28))); r.scale = 4
            try write(try XCTUnwrap(r.uiImage), "\(d)/tile_\(l.rawValue)_x4.png")
            print("PACKEXTRA tile \(l.rawValue) ok \(pic.map { PackArtFill.describe($0) } ?? "nil")")
        }
    }

    /// species_skiGoggles.png (front + side, every species 0..<knownCount) and species_skiGoggles.tsv (the numbers). PACKEXTRA_LOOK overrides the look.
    func testExtraSpecies() throws {
        guard let d = env("PACKEXTRA_DIR") else { throw XCTSkip("PACKEXTRA_DIR not set") }
        try FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true)
        let T = Int(env("PACKEXTRA_STILE") ?? "") ?? 440
        let look = env("PACKEXTRA_LOOK").flatMap { s in WearGenerated.rows.map(\.look).first { $0.rawValue == s } } ?? .skiGoggles
        var tiles: [UIImage] = [], backs: [UIImage] = []
        var tsv = "id\tspecies\tclosestToSkin_cm\tdeepestInside_cm\tmeanOutside_cm\tbrowClear_cm\tcoversEyeL\tcoversEyeR\tcoversBrowL\tcoversBrowR\tcoversMouth\tminToExtras_cm\tverts\n"
        let body0 = { () -> WearBody in WearBody.install(MotionRig.renderMesh); return WearBody.shared }()
        _ = body0
        let feet = look.slot == .feet
        for id in 0..<JellyRoster.knownCount {
            let st = makeStage(id, [look.slot: look])
            for (yaw, lb) in [(Float(0), "front"), (Float.pi / 2, "side")] {
                let vw = feet ? View(yaw: yaw + (yaw == 0 ? 0.5 : 0), dist: 1.9, elev: 8 * .pi / 180, target: SIMD3(0, 0.22, 0)) : View(yaw: yaw, dist: 3.0, target: SIMD3(0, 0.95, 0), eyeLevel: true)
                tiles.append(label(try draw(st, vw, size: T), "\(id) \(JellyRoster.baseNames[id]) \(look.rawValue) \(lb)"))
            }
            let bv = feet ? View(yaw: 2.5, dist: 1.9, elev: 8 * .pi / 180, target: SIMD3(0, 0.22, 0)) : View(yaw: 2.5, dist: 3.0, elev: 14 * .pi / 180, target: SIMD3(0, 0.95, 0))
            backs.append(label(try draw(st, bv, size: T), "\(id) \(JellyRoster.baseNames[id]) back 3/4"))
            let tv = feet ? View(yaw: 0.65, dist: 1.9, elev: 25 * .pi / 180, target: SIMD3(0, 0.22, 0)) : View(yaw: 0.65, dist: 3.0, elev: 30 * .pi / 180, target: SIMD3(0, 0.95, 0))
            backs.append(label(try draw(st, tv, size: T), "\(id) \(JellyRoster.baseNames[id]) 3/4 above"))
            // numbers (rest, the drawn skin)
            let r = st.rig
            let sk = skin(r)
            if st.worn.shown(0, look.slot) == nil { tsv += "\(id)\t\(JellyRoster.baseNames[id])\tHIDDEN\n"; continue }
            let f = sk.withUnsafeBufferPointer { p in st.worn.frame(theme: RoomTheme(), time: 0.4) { _ in p.baseAddress } }
            let gv = (f.opaque.vertices + f.translucent.vertices).map { SIMD3<Float>($0.pos.x, $0.pos.y, $0.pos.z) }
            let ff = sk.withUnsafeBufferPointer { p in st.feat.frame { _ in p.baseAddress } }
            let ev = ff.vertices.map { SIMD3<Float>($0.pos.x, $0.pos.y, $0.pos.z) }
            let nSk = sk.count / 6
            let sp = (0..<nSk).map { SIMD3<Float>(sk[6 * $0], sk[6 * $0 + 1], sk[6 * $0 + 2]) }
            let sn = (0..<nSk).map { SIMD3<Float>(sk[6 * $0 + 3], sk[6 * $0 + 4], sk[6 * $0 + 5]) }
            // the fit audit's own yardstick: SkinField = signed distance to the DRAWN body (egg, arms, feet, tail), + outside / - inside (WearFitAuditTests)
            let field = SkinField(skin: sk)
            var minD = Float.infinity, deepest: Float = 0, meanN: Float = 0
            for v in gv { let dd = field.sd(v, limit: 0.3); minD = min(minD, dd); deepest = max(deepest, -dd); meanN += max(dd, 0) }
            meanN /= Float(max(gv.count, 1))
            var minExtra = Float.infinity
            for v in gv { for e in ev { minExtra = min(minExtra, simd_distance(v, e)) } }
            let pose = r.sim.bodyPose(iterations: 3)
            var fwd = pose.rotation.act(SIMD3<Float>(0, 0, 1)); fwd.y = 0; fwd = simd_normalize(fwd)
            let right = SIMD3<Float>(fwd.z, 0, -fwd.x)
            func landmark(_ x: Float, _ y: Float) -> SIMD3<Float>? {
                let body = WearBody.shared
                var zb: Float = 0, db = Float.infinity
                for q in body.pos where q.z > 0.15 { let dd = (q.x - x) * (q.x - x) + (q.y - y) * (q.y - y); if dd < db { db = dd; zb = q.z } }
                guard let b = body.bind(SIMD3(x, y, zb)) else { return nil }
                return sk.withUnsafeBufferPointer { WearBody.world(b, skin: $0.baseAddress!) }
            }
            func covers(_ x: Float, _ y: Float, rad: Float) -> String {
                guard let L = landmark(x, y) else { return "?" }
                let lc = simd_dot(L - pose.centroid, right), lf = simd_dot(L - pose.centroid, fwd)
                var hit = 0
                for v in gv { let dd = v - pose.centroid; if abs(simd_dot(dd, right) - lc) < rad && abs(v.y - L.y) < rad && simd_dot(dd, fwd) > lf - 0.01 { hit += 1 } }
                return hit == 0 ? "no" : "YES(\(hit))"
            }
            var lowFront = Float.infinity
            for v in gv { let dd = v - pose.centroid; if simd_dot(dd, fwd) > 0.15 && abs(simd_dot(dd, right)) < 0.30 { lowFront = min(lowFront, v.y) } }
            let browY = ((landmark(-0.215, 0.9455)?.y ?? 0) + (landmark(0.215, 0.9455)?.y ?? 0)) / 2
            func cm(_ x: Float) -> String { String(format: "%.2f", x * 100) }
            tsv += "\(id)\t\(JellyRoster.baseNames[id])\t\(cm(minD))\t\(cm(deepest))\t\(cm(meanN))\t\(cm(lowFront - browY))\t\(covers(-0.215, 0.82, rad: 0.05))\t\(covers(0.215, 0.82, rad: 0.05))\t\(covers(-0.215, 0.945, rad: 0.04))\t\(covers(0.215, 0.945, rad: 0.04))\t\(covers(0, 0.665, rad: 0.07))\t\(ev.isEmpty ? "-" : cm(minExtra))\t\(gv.count)\n"
        }
        try write(sheet(tiles, cols: 6, header: "\(look.title) on all \(JellyRoster.knownCount) species (\(tag)): front | side per species"), "\(d)/species_\(look.rawValue).png")
        try write(sheet(backs, cols: 6, header: "\(look.title): back 3/4 and 3/4 from above per species (\(tag))"), "\(d)/species_\(look.rawValue)_back.png")
        try tsv.write(toFile: "\(d)/species_\(look.rawValue).tsv", atomically: true, encoding: .utf8)
        print("PACKEXTRA species ok\n" + tsv)
    }

    /// boots_compare.png: the asleep tile of the fuzzy boots next to two shipped shoes (same camera), and the boots on a whole Jelmiko at the room camera's distance. PACKEXTRA_DIR.
    func testExtraBootsCompare() throws {
        guard let d = env("PACKEXTRA_DIR") else { throw XCTSkip("PACKEXTRA_DIR not set") }
        try FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true)
        let T = Int(env("PACKEXTRA_TILE") ?? "") ?? 800
        var tiles: [UIImage] = []
        let pv = View(yaw: 0.6, dist: 1.9, elev: 10 * .pi / 180, target: SIMD3(0, 0.2, 0))
        for l in [WearLook.bootsFuzzy, .clogsComfy, .rainBoots] {
            let st = makeStage(0, [.feet: l]); reach(.sleep, st); st.rig.brain.shoesWorn = true
            tiles.append(label(try draw(st, pv, size: T, masks: true), "\(l.rawValue): sleep"))
        }
        for l in [WearLook.bootsFuzzy, .clogsComfy] {
            let st = makeStage(0, [.feet: l])
            let w = View(yaw: 0.65, dist: 4.2, elev: 12 * .pi / 180, target: SIMD3(0, 0.8, 0))
            tiles.append(label(try draw(st, w, size: T), "\(l.rawValue): whole Jelmiko, standing 3/4, room distance"))
        }
        try write(sheet(tiles, cols: 3, header: "boots comparison (\(tag))"), "\(d)/boots_compare.png")
        print("PACKEXTRA boots compare ok")
    }
}
