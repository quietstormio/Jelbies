//
//  NeckFitCaptureTests.swift  (neck-fit-r1: capture only, inert unless NECKFIT_CAPDIR is set: TEST_RUNNER_NECKFIT_CAPDIR=<dir>)
//  Fixed-step Metal frames of neck / back pieces (the sim, the skin, the wear and the species features are stepped one tick at a time, so a frame is the same on every run and every host speed).
//  NECKFIT_CASES="<species>:<look>[+<look>]:<motion>:<yaw>:<firstTick>:<every>:<count>[:<size>[:<dist>[:<lookUp>]]];..."
//      motion = rest | walk | run | jacks | spring | wave | hop    yaw = camera yaw in rad from his facing (0 front, 0.65 three-quarter, 2.5 back)
//  Writes <dir>/<tag>_<n>_<species>_<looks>_<motion>_y<yaw>.png : the frames side by side, labelled with their tick.
//  NECKFIT_REPORT=1 also prints per-frame numbers (bandana loop's largest one-tick move in the body frame).
//

import XCTest
import Metal
import simd
import UIKit
@testable import BobV1

@MainActor
final class NeckFitCaptureTests: XCTestCase {
    nonisolated(unsafe) static var keep: [AnyObject] = []
    nonisolated(unsafe) static var shared: [Int: (MelonRenderer, MTLTexture)] = [:]
    typealias Outfit = [WearSlot: WearLook]
    private func env(_ k: String) -> String? { ProcessInfo.processInfo.environment[k].flatMap { $0.isEmpty ? nil : $0 } }

    override func setUp() { GameCamera.configureRoom(count: 3, option: .A, wide: 2); _ = GameCamera.camera(aspect: 1); DayClock.shared.forcedHour = 12 }
    override func tearDown() { GameCamera.configureRoom(count: 1); _ = GameCamera.camera(aspect: 440.0 / 956.0); DayClock.shared.forcedHour = 12 }

    @MainActor final class Stage { let id: Int; let lab: SocialTests.Lab; var worn = WornSet(), feat = FeatureSet(); var outfit: Outfit = [:]
        init(id: Int, lab: SocialTests.Lab) { self.id = id; self.lab = lab }
        var rig: MotionRig { lab.rigs[0] } }

    private func renderer(_ lab: SocialTests.Lab, size: Int) throws -> (MelonRenderer, MTLTexture) {
        if let s = Self.shared[size] { return s }
        guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("no Metal") }
        let r = lab.rigs[0]
        guard let ren = MelonRenderer(device: device, colorPixelFormat: .bgra8Unorm, mesh: MotionRig.renderMesh, simEdges: r.sim.edges, particleCount: r.sim.n, game: true), ren.room != nil else { throw XCTSkip("no renderer") }
        ren.resize(width: size, height: size)
        let td = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: size, height: size, mipmapped: false)
        td.usage = [.renderTarget, .shaderRead]; td.storageMode = .shared
        ren.roomCacheEnabled = false
        Self.shared[size] = (ren, device.makeTexture(descriptor: td)!)
        return Self.shared[size]!
    }

    private func makeStage(_ id: Int, _ outfit: Outfit) -> Stage {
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
        Self.keep.append(contentsOf: [w, f] as [AnyObject])
        st.worn = w; st.feat = f
        for _ in 0..<40 { step(st) }
        for _ in 0..<30 { _ = skin(r) }
        return st
    }
    private func step(_ st: Stage) {
        let r = st.rig
        st.lab.tick(watching: false)
        r.skinner.jelly.tick(brain: r.brain, sim: r.sim, dt: r.sim.stepDt)
        st.worn.tick(id: 0, brain: r.brain, sim: r.sim, outfit: st.outfit, role: .none, hideAll: false, dt: 1.0 / 60)
        var art: [String] = []
        for s in WearSlot.allCases where s != .feet { if let l = st.worn.shown(0, s), !l.art.isEmpty { art.append(l.art) } }
        st.feat.tick(id: 0, brain: r.brain, sim: r.sim, feature: JellyRoster.feature(st.id), worn: art, hideAll: false, dt: 1.0 / 60)
        if let s = st.feat.slot(0) { st.worn.setArtOverride(0, s.fit.hatVariant); r.brain.wingsFolded = s.fit.folded; r.brain.wingFlapLimit = s.fit.flapMax }
        st.worn.stepPuffs(dt: 1.0 / 60)
    }
    private func skin(_ r: MotionRig) -> [Float] {
        var d = [Float](repeating: 0, count: MotionRig.renderMesh.vertexCount * 6)
        r.skinner.update(x: r.sim.x, index: MotionRig.renderMesh.index, into: &d)
        return d
    }
    private func start(_ m: String, _ st: Stage) {
        let r = st.rig
        switch m {
        case "walk", "run":
            let p = r.sim.bodyPose(iterations: 3).centroid
            r.brain.hurry = m == "run"
            r.brain.script = .walk(target: SIMD2(p.x - (m == "run" ? 3.5 : 3), p.z + 0.2), then: .none); r.brain.activity = .walking; r.brain.scriptT = 0
        case "jacks": r.brain.idleForced = true; _ = r.brain.idleStart(.jacks, r.sim)
        case "spring": r.brain.idleForced = true; _ = r.brain.idleStart(.superSpring, r.sim)
        case "sit": r.brain.idleForced = true; _ = r.brain.idleStart(.sit, r.sim)
        case "cork": r.brain.idleForced = true; _ = r.brain.idleStart(.corkscrew, r.sim)
        case "hop": r.brain.idleForced = true; _ = r.brain.idleStart(.bounce, r.sim)
        case "wave": r.brain.request(.wave)
        default: break
        }
    }
    private func cam(target: SIMD3<Float>, dir: SIMD3<Float>, dist: Float, lift: Float) -> CameraState {
        let eye = target + dir * dist + SIMD3(0, dist * lift, 0)
        var c = CameraState()
        c.view = M4.lookAt(eye: eye, at: target, up: SIMD3(0, 1, 0))
        c.viewProj = M4.mul(M4.perspective(fovy: GameCamera.fovY, aspect: 1, near: 0.2, far: 60), c.view)
        c.invViewProj = M4.invert(c.viewProj)
        c.pos = eye; c.fwd = simd_normalize(target - eye)
        return c
    }
    private func draw(_ st: Stage, ren: MelonRenderer, target: MTLTexture, cam: CameraState, size: Int) -> UIImage {
        let r = st.rig
        ren.dayHourOverride = 12
        let light = GameCamera.light(centroids: [r.sim.centroid()])
        ren.beginFrame()
        r.skinner.update(x: r.sim.x, index: MotionRig.renderMesh.index, into: ren.dynPointer)
        let sk = skin(r)
        var f = sk.withUnsafeBufferPointer { p in st.worn.frame(theme: ren.room!.theme, time: 0.4) { _ in p.baseAddress } }
        let ff = sk.withUnsafeBufferPointer { p in st.feat.frame { _ in p.baseAddress } }
        let base = UInt32(f.opaque.vertices.count)
        f.opaque.vertices += ff.vertices; f.opaque.indices += ff.indices.map { $0 + base }
        ren.room!.setWear(opaque: f.opaque, translucent: f.translucent, bounds: [])
        ren.room!.setShoes(RoomMesh())
        ren.room!.setMasks(opaque: RoomMesh(), translucent: RoomMesh())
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

    func testCaptureCases() throws {
        guard let dir = env("NECKFIT_CAPDIR"), let cases = env("NECKFIT_CASES") else { throw XCTSkip("NECKFIT_CAPDIR / NECKFIT_CASES not set") }
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let tag = env("NECKFIT_TAG") ?? "run"
        for (n, cs) in cases.split(separator: ";").map(String.init).enumerated() {
            let p = cs.split(separator: ":").map(String.init)
            guard p.count >= 7, let id = Int(p[0]), let yaw = Float(p[3]), let t0 = Int(p[4]), let every = Int(p[5]), let count = Int(p[6]) else { print("NECKFIT bad case \(cs)"); continue }
            let size = p.count > 7 ? Int(p[7]) ?? 400 : 400
            let dist = p.count > 8 ? Float(p[8]) ?? 2.4 : 2.4
            let up = p.count > 9 ? Float(p[9]) ?? 0.2 : 0.2
            var outfit: Outfit = [:]
            for name in p[1].split(separator: "+").map(String.init) where name != "none" {
                guard let l = WearLook.allCases.first(where: { $0.rawValue == name }) else { print("NECKFIT no look \(name)"); continue }
                outfit[l.slot] = l
            }
            let st = makeStage(id, outfit)
            let (ren, target) = try renderer(st.lab, size: size)
            start(p[2], st)
            var frames: [(Int, UIImage)] = []
            let last = t0 + every * (count - 1)
            for t in 0...last {
                step(st)
                if t >= t0, (t - t0) % every == 0 {
                    let pose = st.rig.sim.bodyPose(iterations: 3)
                    var fwd = pose.rotation.act(SIMD3<Float>(0, 0, 1)); fwd.y = 0
                    fwd = simd_length(fwd) < 0.2 ? SIMD3(0, 0, 1) : simd_normalize(fwd)
                    let d = SIMD3<Float>(fwd.x * cosf(yaw) + fwd.z * sinf(yaw), 0, -fwd.x * sinf(yaw) + fwd.z * cosf(yaw))
                    let c = pose.centroid
                    let cm = cam(target: SIMD3(c.x, c.y + up, c.z), dir: d, dist: dist, lift: 0.1)
                    frames.append((t, draw(st, ren: ren, target: target, cam: cm, size: size)))
                }
            }
            let fmt = UIGraphicsImageRendererFormat(); fmt.scale = 1
            let strip = UIGraphicsImageRenderer(size: CGSize(width: size * frames.count, height: size), format: fmt).image { _ in
                for (i, f) in frames.enumerated() {
                    f.1.draw(at: CGPoint(x: i * size, y: 0))
                    ("t\(f.0)" as NSString).draw(at: CGPoint(x: i * size + 8, y: 6), withAttributes: [.font: UIFont.boldSystemFont(ofSize: 18), .foregroundColor: UIColor.black])
                }
            }
            let name = "\(tag)_\(n)_\(p[0])_\(p[1])_\(p[2])_y\(p[3])"
            try strip.pngData()!.write(to: URL(fileURLWithPath: "\(dir)/\(name).png"))
            print("NECKFIT wrote \(name)")
        }
        print("NECKFIT DONE")
    }

    /// NECKFIT_JUMPS="<species>:<look>:<motion>:<ticks>;..." prints, per case, the ticks where the arm-clearance bulge of the piece changes most between two consecutive ticks (and the largest per-tick move
    /// of any bulged vertex, in the body frame), to find the frame to capture.
    func testFindBulgeJumps() throws {
        guard let cases = env("NECKFIT_JUMPS") else { throw XCTSkip("NECKFIT_JUMPS not set") }
        for cs in cases.split(separator: ";").map(String.init) {
            let p = cs.split(separator: ":").map(String.init)
            guard p.count >= 4, let id = Int(p[0]), let n = Int(p[3]), let l = WearLook.allCases.first(where: { $0.rawValue == p[1] }) else { continue }
            let st = makeStage(id, [l.slot: l])
            start(p[2], st)
            WearLevel.record = true; defer { WearLevel.record = false }
            var prev: [Float] = [], prevRaw: [Float] = [], rows: [(Int, Float, Float)] = []
            for t in 0..<n {
                step(st)
                let sk = skin(st.rig)
                st.worn.syncCarry(0, sim: st.rig.sim)
                _ = sk.withUnsafeBufferPointer { q in st.worn.frame(theme: RoomTheme(), time: 0.4) { _ in q.baseAddress } }
                let b = WearLevel.recBulge
                if prev.count == b.count, !b.isEmpty {
                    var dmax: Float = 0
                    var wi = 0
                    for i in b.indices { let d = abs(b[i] - prev[i]); if d > dmax { dmax = d; wi = i } }
                    rows.append((t, dmax, b.max() ?? 0))
                    if dmax > 0.03, env("NECKFIT_JUMPDETAIL") != nil { print(String(format: "NECKFIT JUMP t%d v%d bulge %.3f -> %.3f  raw %.3f -> %.3f", t, wi, prev[wi], b[wi], prevRaw[wi], WearLevel.recRaw[wi])) }
                }
                prev = b; prevRaw = WearLevel.recRaw
            }
            let top = rows.sorted { $0.1 > $1.1 }.prefix(6).map { String(format: "t%d d=%.3f max=%.3f", $0.0, $0.1, $0.2) }
            print("NECKFIT JUMPS \(cs): \(top.joined(separator: " | "))")
        }
        print("NECKFIT JUMPS DONE")
    }

    /// NECKFIT_POM=1: per neck / body piece, the smallest distance from the Teddy's pom centre to the piece (authored rest points, as TeddyFit uses them, and the DRAWN points at rest mapped back to the rest frame) and the part it is on.
    func testPomDistances() throws {
        guard env("NECKFIT_POM") != nil else { throw XCTSkip("NECKFIT_POM not set") }
        WearBody.install(MotionRig.renderMesh)
        let (pp, pn) = TeddyMesh.pomSpot()
        let pc = pp + pn * (TeddyMesh.pomEmbed * TeddyMesh.pomRadius), reach = TeddyMesh.pomRadius + 0.03
        print("NECKFIT POM centre \(pc) radius \(TeddyMesh.pomRadius) reach \(reach)")
        for l in WearLook.pieces where (l.slot == .neck || l.slot == .body) && !WearLook.unlisted.contains(l) {
            guard let piece = WearMeshes.prepare(l, body: WearBody.shared) else { continue }
            var best: Float = .infinity, bestPart = ""
            for q in TeddyFit.surfacePoints(piece) { let d = simd_distance(q, pc); if d < best { best = d } }
            for (i, q) in piece.rest.enumerated() where simd_distance(q, pc) < best + 1e-6 { bestPart = piece.partNames[Int(piece.partOfVertex[i])] }
            let st = makeStage(4, [l.slot: l])
            for _ in 0..<30 { step(st) }
            st.worn.syncCarry(0, sim: st.rig.sim)
            let sk = skin(st.rig)
            let f = sk.withUnsafeBufferPointer { q in st.worn.frame(theme: RoomTheme(), time: 0.4) { _ in q.baseAddress } }
            var bestD: Float = .infinity, partD = ""
            if let c = st.worn.slot(0)?.carry {
                let sxz = 1 / c.squash.squareRoot()
                let Minv = simd_float3x3(diagonal: SIMD3(1 / sxz, 1 / c.squash, 1 / sxz)) * simd_float3x3(c.rotation).transpose
                for (i, v) in f.opaque.vertices.enumerated() {
                    let q = Minv * (SIMD3(v.pos.x, v.pos.y, v.pos.z) - c.centroid) + c.restCentroid
                    let d = simd_distance(q, pc)
                    if d < bestD, i < piece.partOfVertex.count { bestD = d; partD = piece.partNames[Int(piece.partOfVertex[i])] }
                }
            }
            print(String(format: "NECKFIT POM %@ (%@) authored min %.3f on '%@' | drawn-at-rest min %.3f on '%@' | reach %.3f | hidden now: %@", l.rawValue, l.slot.rawValue, best, bestPart, bestD, partD, reach, TeddyFit.solve(worn: [l.art]).pomHidden ? "YES" : "no"))
        }
        print("NECKFIT POM DONE")
    }
}
