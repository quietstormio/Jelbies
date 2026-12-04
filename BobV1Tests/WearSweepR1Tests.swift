//
//  WearSweepR1Tests.swift
//  wear-sweep-r1 (the pre-release clothing sweep, AUDIT PHASE). Not a regression test: when WEARSWEEP_DIR is set (TEST_RUNNER_WEARSWEEP_DIR) it renders EVERY reachable wearable on
//  EVERY body class with the real renderer (the species extras ticked and drawn: Pip's spikes + tail, Moss's daisy + antennas, Lavender's / Pearl's wings, Teddy's / Panda's ears + pom)
//  in ten poses (rest front, 3/4, side, back; mid-walk stride, sit, sleep, hop apex, super-spring apex with the arms up, jumping-jacks apex with the arms out) and measures each frame.
//  Writes <dir>/frames/<look>/<body>_<pose>.png and appends <dir>/checks_<shard>.csv. tools/wear_sweep_boards.py turns them into the boards and the verdict table.
//
//  WEARSWEEP_ONLY=looks,slots   limits the items (default: every reachable piece incl. the medal, every shoe)
//  WEARSWEEP_BODIES=0,1,2       body (species) ids; default 0...6 (Bob Pip Moss Lavender Teddy Pearl Panda)
//  WEARSWEEP_POSES=rest,walk    pose groups: rest walk hop spring jacks sit sleep (default all)
//  WEARSWEEP_SHARD=name         csv suffix
//  Tests: testSweepItems (the matrix), testSweepCombos (cross-slot outfits), testSweepGameCamera (portrait room frames + a landscape sample), testBodyClasses (what the palette-only bodies are).
//  Thresholds are applied by the board script, not here: this file only measures.
//

import XCTest
import Metal
import simd
import UIKit
@testable import BobV1

@MainActor
final class WearSweepR1Tests: XCTestCase {
    typealias Outfit = [WearSlot: WearLook]
    static let bodyNames = JellyRoster.baseNames          // (every species id: Tiger 7, Berry 8 ... WEARSWEEP_BODIES=8 for Berry)
    nonisolated(unsafe) static var keep: [AnyObject] = []
    nonisolated(unsafe) static var shared: (MelonRenderer, MTLTexture)?
    lazy var S: Int = Int(ProcessInfo.processInfo.environment["WEARSWEEP_SIZE"] ?? "") ?? 384          // (wear-fit-neck-r1: WEARSWEEP_SIZE=1024 for the large views)

    override func setUp() { GameCamera.configureRoom(count: 3, option: .A, wide: 2); _ = GameCamera.camera(aspect: 1) }
    override func tearDown() { GameCamera.configureRoom(count: 1); _ = GameCamera.camera(aspect: 440.0 / 956.0); DayClock.shared.forcedHour = 12 }

    // MARK: env

    private func env(_ k: String) -> String? { ProcessInfo.processInfo.environment[k].flatMap { $0.isEmpty ? nil : $0 } }
    private func dir() throws -> String {
        guard let d = env("WEARSWEEP_DIR") else { throw XCTSkip("WEARSWEEP_DIR not set") }
        try FileManager.default.createDirectory(atPath: d + "/frames", withIntermediateDirectories: true)
        return d
    }
    private var bodies: [Int] { env("WEARSWEEP_BODIES")?.split(separator: ",").compactMap { Int($0) } ?? Array(0..<7) }
    private var poseGroups: Set<String> { Set(env("WEARSWEEP_POSES")?.split(separator: ",").map(String.init) ?? ["rest", "walk", "hop", "spring", "jacks", "sit", "sleep", "land", "hula"]) }
    /// Every piece a player can reach: the shop's pieces + the Winner medal (WearLook.pieces) and every shoe, in catalogue order.
    static var reachable: [WearLook] { WearGenerated.rows.map(\.look).filter { $0.isShoe || WearLook.pieces.contains($0) } }
    private func items() -> [WearLook] {
        var all = Self.reachable
        if let only = env("WEARSWEEP_ONLY")?.split(separator: ",").map(String.init) { all = all.filter { only.contains($0.rawValue) || only.contains($0.slot.rawValue) } }
        return all
    }

    // MARK: stage

    @MainActor final class Stage {
        let id: Int, lab: SocialTests.Lab
        var worn = WornSet(), feat = FeatureSet(), mask = SleepMaskSet()
        var outfit: Outfit = [:]
        init(id: Int, lab: SocialTests.Lab) { self.id = id; self.lab = lab }
        var rig: MotionRig { lab.rigs[0] }
    }

    private func renderer(for lab: SocialTests.Lab) throws -> (MelonRenderer, MTLTexture) {
        if let s = Self.shared { return s }
        guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("no Metal") }
        let r = lab.rigs[0]
        guard let ren = MelonRenderer(device: device, colorPixelFormat: .bgra8Unorm, mesh: MotionRig.renderMesh, simEdges: r.sim.edges, particleCount: r.sim.n, game: true), ren.room != nil else { throw XCTSkip("no renderer") }
        ren.resize(width: S, height: S)
        let td = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: S, height: S, mipmapped: false)
        td.usage = [.renderTarget, .shaderRead]; td.storageMode = .shared
        ren.roomCacheEnabled = false
        Self.shared = (ren, device.makeTexture(descriptor: td)!)
        return Self.shared!
    }

    /// A fresh lab (one rig, quiet) of body `id`, dressed in `outfit` and settled (`warm` ticks).
    private func makeStage(_ id: Int, _ outfit: Outfit, at: SIMD2<Float> = SIMD2(0.2, 0.6), warm: Int = 40) -> Stage {
        let lab = SocialTests.Lab(n: 1, positions: [at], quiet: true, seed: 3)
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
        if outfit[.feet] != nil { r.brain.shoesWorn = true }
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
    /// One fixed step of the sim, the jelly, the wear and the features (and the eye mask).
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

    // MARK: render

    static func lookCamera(target: SIMD3<Float>, dir: SIMD3<Float>, dist: Float, aspect: Float = 1, lift: Float = 0.1) -> CameraState {
        let eye = target + dir * dist + SIMD3(0, dist * lift, 0)
        var cam = CameraState()
        cam.view = M4.lookAt(eye: eye, at: target, up: SIMD3(0, 1, 0))
        cam.viewProj = M4.mul(M4.perspective(fovy: GameCamera.fovY, aspect: aspect, near: 0.2, far: 60), cam.view)
        cam.invViewProj = M4.invert(cam.viewProj)
        cam.pos = eye; cam.fwd = simd_normalize(target - eye)
        return cam
    }

    /// (look height above the centroid, distance) by what the outfit's main piece is.
    private func framing(_ outfit: Outfit) -> (Float, Float) {
        if outfit.count > 2 { return (0.2, 3.8) }
        switch outfit.keys.first ?? .head {
        case .head: return (0.35, 3.2)
        case .face: return (0.30, 2.6)
        case .neck: return (0.10, 3.4)
        case .body: return (0.05, 3.6)
        case .hands: return (0.10, 3.4)
        case .feet: return (-0.25, 3.0)
        }
    }

    private func facing(_ r: MotionRig) -> (c: SIMD3<Float>, fwd: SIMD3<Float>) {
        let pose = r.sim.bodyPose(iterations: 3)
        var fwd = pose.rotation.act(SIMD3<Float>(0, 0, 1)); fwd.y = 0
        if simd_length(fwd) < 0.2 { fwd = SIMD3(0, 0, 1) }
        return (pose.centroid, simd_normalize(fwd))
    }

    /// Fills the renderer with this stage's wear / features / shoes / mask and draws it with `cam`; returns the pixels.
    private func draw(_ st: Stage, ren: MelonRenderer, target: MTLTexture, cam: CameraState, w: Int, h: Int, masks: Bool, time: Float = 0.4) -> LockImage {
        let r = st.rig
        ren.dayHourOverride = masks ? 15 : 12
        let light = GameCamera.light(centroids: [r.sim.centroid()])
        ren.beginFrame()
        r.skinner.update(x: r.sim.x, index: MotionRig.renderMesh.index, into: ren.dynPointer)
        let sk = skin(r)
        if st.worn.shown(0, .hands) != nil { st.worn.setArms(0, GameCare.armFrames(brain: r.brain, sim: r.sim)) }
        var f = sk.withUnsafeBufferPointer { p in st.worn.frame(theme: ren.room!.theme, time: time) { _ in p.baseAddress } }
        let ff = sk.withUnsafeBufferPointer { p in st.feat.frame { _ in p.baseAddress } }
        let base = UInt32(f.opaque.vertices.count)
        f.opaque.vertices += ff.vertices; f.opaque.indices += ff.indices.map { $0 + base }
        ren.room!.setWear(opaque: f.opaque, translucent: f.translucent, bounds: [])
        let sb = RoomMeshBuilder(); sb.material = .plain
        if let look = st.outfit[.feet], let beans = GameCare.footBeans(brain: r.brain, sim: r.sim, skinner: r.skinner) {
            let flesh = JellyRoster.palette(st.id)?.flesh ?? SIMD3(0.35, 0.5, 0.9)
            for s in 0..<2 { ShoeModel.build(look, bean: beans[s], floorY: r.sim.floorY, time: time, side: s, body: flesh, gpuPaint: false, into: sb) }
        }
        ren.room!.setShoes(sb.mesh)
        if masks { let m = st.mask.frame(theme: ren.room!.theme); ren.room!.setMasks(opaque: m.opaque, translucent: m.translucent) }
        else { ren.room!.setMasks(opaque: RoomMesh(), translucent: RoomMesh()) }
        ren.setJersey(st.worn.jersey(0), body: 0)
        ren.setMouth(Float(env("WEARSWEEP_MOUTHOPEN") ?? "") ?? 0, body: 0)          // (wear-fit-neck-r1: WEARSWEEP_MOUTHOPEN=1 draws the mouth open, to judge the keep-out)
        var fp = FrameParams()
        fp.shape = SIMD4<Float>(Shape.T, Shape.Ro, Shape.skin, Shape.pale)
        fp.exposure = 1; fp.meshAlpha = 0
        let pal = JellyRoster.palette(st.id) ?? PaletteKey.blue.palette
        fp.bg = pal.matte ? melonCreamLinear : melonBackgroundLinear
        ren.setUniforms(camera: cam, light: light, palette: pal, params: fp, viewSize: SIMD2<Float>(Float(w), Float(h)))
        let cmd = ren.queue.makeCommandBuffer()!
        ren.draw(to: target, commandBuffer: cmd, showMesh: false)
        cmd.waitUntilCompleted()
        var px = [UInt8](repeating: 0, count: w * h * 4)
        px.withUnsafeMutableBytes { target.getBytes($0.baseAddress!, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0) }
        return LockImage(w: w, h: h, bgra: px)
    }

    /// An orbit frame round the body: `yaw` radians from his facing.
    private func orbitShot(_ st: Stage, yaw: Float, extra: Float = 0, masks: Bool = false) throws -> UIImage {
        let (ren, target) = try renderer(for: st.lab)
        let (c, fwd) = facing(st.rig)
        let (ly, dist) = framing(st.outfit)
        let dir = SIMD3<Float>(fwd.x * cosf(yaw) + fwd.z * sinf(yaw), 0, -fwd.x * sinf(yaw) + fwd.z * cosf(yaw))
        let cam = Self.lookCamera(target: SIMD3(c.x, c.y + ly, c.z), dir: dir, dist: dist + extra, lift: 0.1)
        let img = draw(st, ren: ren, target: target, cam: cam, w: S, h: S, masks: masks).uiImage()!
        return env("WEARSWEEP_MOUTH") != nil ? mouthOverlay(img, st, cam: cam) : img
    }

    /// wear-fit-neck-r1: the mouth keep-out ellipse (rest space centre (0, .651), radii (.15, .10)) drawn as a dotted ring on the CURRENT skin (WEARSWEEP_MOUTH=1), so a neck piece's mouth flag can be judged by eye.
    private func mouthOverlay(_ img: UIImage, _ st: Stage, cam: CameraState) -> UIImage {
        let sk = skin(st.rig), body = WearBody.shared
        let fmt = UIGraphicsImageRendererFormat(); fmt.scale = 1
        return UIGraphicsImageRenderer(size: img.size, format: fmt).image { ctx in
            img.draw(at: .zero)
            for i in 0..<48 {
                let a = Float(i) / 48 * 2 * .pi
                let x0 = 0.15 * cosf(a), y0 = 0.651 + 0.10 * sinf(a)
                var zb: Float = 0, db = Float.infinity
                for q in body.pos where q.z > 0.15 { let d = (q.x - x0) * (q.x - x0) + (q.y - y0) * (q.y - y0); if d < db { db = d; zb = q.z } }
                let rp = SIMD3<Float>(x0, y0, zb)
                guard let b = body.bind(rp) else { continue }
                let w = sk.withUnsafeBufferPointer { WearBody.world(b, skin: $0.baseAddress!) }
                let k = cam.viewProj * SIMD4<Float>(w.x, w.y, w.z, 1)
                let x = CGFloat((k.x / k.w * 0.5 + 0.5) * Float(img.size.width)), y = CGFloat((1 - (k.y / k.w * 0.5 + 0.5)) * Float(img.size.height))
                UIColor.red.setFill(); ctx.cgContext.fillEllipse(in: CGRect(x: x - 2, y: y - 2, width: 4, height: 4))
            }
        }
    }

    // MARK: metrics

    struct Metric {
        var visible = true
        var verts = 0
        var mouthE: Float = 99          // smallest rest-space mouth-ellipse value of any worn vertex whose nearest skin point is on the mouth patch (< 1 covers the mouth)
        var penAbs: Float = 0           // deepest a worn vertex sits inside the DRAWN body (egg, arms, feet, tail), m
        var penOwner = ""
        var seatMaxSeen: Float = -.infinity
        var seatMin: Float = .infinity  // the smallest signed distance of a worn vertex to the drawn body: how close the piece gets (floats when large, buried when negative)
        var extrasMin: Float = .infinity  // the closest a worn vertex gets to a species extra (spike, wing, daisy, ear, pom), m
        var extrasN = 0                 // worn vertices within 3 mm of an extra
        var crossMin: Float = .infinity // combos: the closest vertex pair of two different slots, m
        var bare = 0                    // shoes: low foot vertices not covered by the shell (bare foot showing)
        var soleGap: Float = 0          // shoes: the shell's lowest point minus the bean's lowest point (both feet, the larger |.|)
        var trackOff = SIMD3<Float>.zero // shoes: mean(shell) - mean(bean), the foot that is further off
        var frameFile = ""
        var worstDbg = "", penPart = ""
        var ringClear: Float = .infinity          // wristbands: the smallest (distance from the DRAWN arm's axis - the drawn arm's skin radius there) of any band vertex; < 0 = inside the drawn arm
    }

    private lazy var patch: [Int] = {
        let body = WearBody.shared
        var out: [Int] = []
        for (ti, t) in body.tris.enumerated() {
            let q = [t.x, t.y, t.z].map { body.pos[Int($0)] }
            if q.contains(where: { $0.z > 0.15 && WearTests.ellipse($0) < 1.6 }) { out.append(ti) }
        }
        return out
    }()

    /// Distance from `p` to triangle (a, b, c) (Ericson, Real-Time Collision Detection 5.1.5).
    nonisolated static func triDist(_ p: SIMD3<Float>, _ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>) -> Float {
        let ab = b - a, ac = c - a, ap = p - a
        let d1 = simd_dot(ab, ap), d2 = simd_dot(ac, ap)
        if d1 <= 0 && d2 <= 0 { return simd_distance(p, a) }
        let bp = p - b, d3 = simd_dot(ab, bp), d4 = simd_dot(ac, bp)
        if d3 >= 0 && d4 <= d3 { return simd_distance(p, b) }
        let vc = d1 * d4 - d3 * d2
        if vc <= 0 && d1 >= 0 && d3 <= 0 { let v = d1 / (d1 - d3); return simd_distance(p, a + ab * v) }
        let cp = p - c, d5 = simd_dot(ab, cp), d6 = simd_dot(ac, cp)
        if d6 >= 0 && d5 <= d6 { return simd_distance(p, c) }
        let vb = d5 * d2 - d1 * d6
        if vb <= 0 && d2 >= 0 && d6 <= 0 { let w = d2 / (d2 - d6); return simd_distance(p, a + ac * w) }
        let va = d3 * d6 - d5 * d4
        if va <= 0 && (d4 - d3) >= 0 && (d5 - d6) >= 0 { let w = (d4 - d3) / ((d4 - d3) + (d5 - d6)); return simd_distance(p, b + (c - b) * w) }
        let den = 1 / (va + vb + vc), v = vb * den, w = vc * den
        return simd_distance(p, a + ab * v + ac * w)
    }

    /// A coarse grid of triangles for nearest-distance queries (cell 5 cm).
    nonisolated struct TriGrid {
        var tris: [(SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)] = []
        var cells: [SIMD3<Int32>: [Int32]] = [:]
        let cell: Float = 0.05
        init(_ v: [SIMD3<Float>], _ idx: [UInt32]) {
            var t = 0
            while t + 2 < idx.count {
                let a = v[Int(idx[t])], b = v[Int(idx[t + 1])], c = v[Int(idx[t + 2])]; t += 3
                let k = Int32(tris.count); tris.append((a, b, c))
                let lo = simd_min(a, simd_min(b, c)), hi = simd_max(a, simd_max(b, c))
                let l = cellOf(lo), h = cellOf(hi)
                if (h.x - l.x + 1) * (h.y - l.y + 1) * (h.z - l.z + 1) > 400 { continue }
                for x in l.x...h.x { for y in l.y...h.y { for z in l.z...h.z { cells[SIMD3(x, y, z), default: []].append(k) } } }
            }
        }
        func cellOf(_ p: SIMD3<Float>) -> SIMD3<Int32> { SIMD3(Int32(floorf(p.x / cell)), Int32(floorf(p.y / cell)), Int32(floorf(p.z / cell))) }
        func nearest(_ p: SIMD3<Float>, within: Float) -> Float {
            let c = cellOf(p)
            var best = Float.infinity
            for x in (c.x - 1)...(c.x + 1) { for y in (c.y - 1)...(c.y + 1) { for z in (c.z - 1)...(c.z + 1) {
                guard let l = cells[SIMD3(x, y, z)] else { continue }
                for k in l { let t = tris[Int(k)]; best = min(best, WearSweepR1Tests.triDist(p, t.0, t.1, t.2)) }
            } } }
            return best
        }
    }

    /// Measures one posed frame: what is worn, against the drawn body, the mouth and the species extras.
    private func measure(_ st: Stage, geometry: Bool = true) -> Metric {
        var m = Metric()
        let r = st.rig
        let sk = skin(r)
        // slots whose piece is drawn at full size (a poofing piece is scaled about its pivot: not a fit question; asleep = hidden by rule)
        let slots = st.outfit.keys.filter { $0 != .feet }
        var shownAny = false
        for s in slots { if let it = st.worn.item(0, s), it.scale == 1 { shownAny = true } }
        if !slots.isEmpty && !shownAny { m.visible = false }
        if st.worn.shown(0, .hands) != nil { st.worn.setArms(0, GameCare.armFrames(brain: r.brain, sim: r.sim)) }
        let f = sk.withUnsafeBufferPointer { p in st.worn.frame(theme: RoomTheme(), time: 0.4) { _ in p.baseAddress } }
        let verts = (f.opaque.vertices + f.translucent.vertices).map { SIMD3($0.pos.x, $0.pos.y, $0.pos.z) }
        m.verts = verts.count
        if m.visible && !verts.isEmpty {
            let stride = verts.count > 1500 ? 2 : 1
            if geometry && slots == [.hands] {
                // arm rings: against the drawn arm's round cone (a root sphere r1 at a, a tip sphere r2 at b), not the egg the resting arm hides in
                let arms = GameCare.armFrames(brain: r.brain, sim: r.sim)
                var i = 0
                while i < verts.count {
                    let p = verts[i]
                    var best = Float.infinity
                    for a in arms {
                        let ab = a.a - a.b, l2 = simd_dot(ab, ab)
                        let t = l2 > 1e-9 ? min(max(simd_dot(p - a.b, ab) / l2, 0), 1) : 0
                        best = min(best, simd_distance(p, a.b + ab * t) - (a.r2 + (a.r1 - a.r2) * t))
                    }
                    if -best > m.penAbs { m.penAbs = -best; m.penOwner = "arm" }
                    m.seatMin = min(m.seatMin, best)
                    i += stride
                }
                if let it = st.worn.item(0, .hands), it.scale == 1, let look = it.look, let pp = WearMeshes.prepare(look, body: WearBody.shared, art: nil), verts.count == 2 * pp.rest.count {
                    // wear-fit-neck-r1: the same vertices against the arm as the SKIN draws it (ArmRings, what the band is fitted to), not the model capsule above
                    for (side, a) in arms.enumerated() where a.first >= 0 {
                        guard let rg = sk.withUnsafeBufferPointer({ ArmRings.fit(skin: $0.baseAddress!, first: a.first, inflate: a.inflate, r1: a.r1, r2: a.r2, length: simd_length(a.a - a.b)) }) else { continue }
                        for v in verts[(side * pp.rest.count)..<((side + 1) * pp.rest.count)] {
                            let rel = v - rg.B, ax = simd_dot(rel, rg.U), perp = rel - rg.U * ax
                            let th = atan2(simd_dot(perp, rg.e2), simd_dot(perp, rg.e1))
                            m.ringClear = min(m.ringClear, simd_length(perp) - rg.radius(at: ax, theta: th))
                        }
                    }
                }
            } else if geometry {
                let field = SkinField(skin: sk)
                var i = 0
                while i < verts.count {
                    let (d, owner) = field.sdOwner(verts[i])
                    if -d > m.penAbs {
                        m.penAbs = -d; m.penOwner = owner
                        if env("WEARSWEEP_WORST") != nil, let l = st.outfit.values.first, let pp = WearMeshes.prepare(l, body: WearBody.shared, art: nil), i < pp.rest.count { m.penPart = "\(pp.partNames[Int(pp.partOfVertex[i])]) vtx#\(i) authored=(\(pp.rest[i].x),\(pp.rest[i].y),\(pp.rest[i].z)) w=\(pp.w[i])" }
                    }
                    m.seatMin = min(m.seatMin, d)
                    i += stride
                }
            }
            // mouth: the nearest point of the skin patch the mouth is drawn on, mapped back to rest space (WearTests.testNoWearableCoversTheMouthOnAPosedSquashedBody)
            let body = WearBody.shared
            func P(_ i: UInt32) -> SIMD3<Float> { SIMD3(sk[6 * Int(i)], sk[6 * Int(i) + 1], sk[6 * Int(i) + 2]) }
            var lo = SIMD3<Float>(repeating: .infinity), hi = SIMD3<Float>(repeating: -.infinity)
            for ti in patch { let t = body.tris[ti]; for v in [t.x, t.y, t.z] { lo = simd_min(lo, P(v)); hi = simd_max(hi, P(v)) } }
            lo -= 0.22; hi += 0.22
            for q in verts where all(q .>= lo) && all(q .<= hi) {
                var best: (d: Float, tri: Int, w: SIMD3<Float>) = (.infinity, -1, .zero)
                for ti in patch {
                    let t = body.tris[ti]
                    let bw = WearBody.closest(q, P(t.x), P(t.y), P(t.z))
                    let c = P(t.x) * bw.x + P(t.y) * bw.y + P(t.z) * bw.z
                    let d = simd_distance(q, c)
                    if d < best.d { best = (d, ti, bw) }
                }
                guard best.tri >= 0, best.d < 0.2 else { continue }
                let t = body.tris[best.tri]
                let rq = body.pos[Int(t.x)] * best.w.x + body.pos[Int(t.y)] * best.w.y + body.pos[Int(t.z)] * best.w.z
                if rq.z > 0.15 {
                    let e = WearTests.ellipse(rq)
                    if e < m.mouthE, env("WEARSWEEP_WORST") != nil, let qi = verts.firstIndex(of: q), let c = st.worn.slot(0)?.carry {
                        // the worst vertex: where the rigid carry says it is in the body frame, where it was authored, and the rest-space skin point it maps to
                        let R = simd_float3x3(c.rotation), sxz = 1 / c.squash.squareRoot()
                        let local = simd_float3x3(diagonal: SIMD3(1 / sxz, 1 / c.squash, 1 / sxz)) * R.transpose * (q - c.centroid) + c.restCentroid
                        var auth = SIMD3<Float>.zero, part = "?"
                        if let l = st.outfit.values.first, let pp = WearMeshes.prepare(l, body: body, art: nil), qi < pp.rest.count { auth = pp.rest[qi]; part = pp.partNames[Int(pp.partOfVertex[qi])] }
                        m.worstDbg = String(format: "vtx#%d part=%@ authored=(%.3f %.3f %.3f) local=(%.3f %.3f %.3f) skinRest=(%.3f %.3f %.3f)", qi, part, auth.x, auth.y, auth.z, local.x, local.y, local.z, rq.x, rq.y, rq.z)
                    }
                    m.mouthE = min(m.mouthE, e)
                }
            }
            // species extras
            let ff = sk.withUnsafeBufferPointer { p in st.feat.frame { _ in p.baseAddress } }
            if !ff.indices.isEmpty {
                let ev = ff.vertices.map { SIMD3($0.pos.x, $0.pos.y, $0.pos.z) }
                let grid = TriGrid(ev, ff.indices)
                var j = 0
                while j < verts.count {
                    let d = grid.nearest(verts[j], within: 0.05)
                    if d.isFinite { m.extrasMin = min(m.extrasMin, d); if d < 0.003 { m.extrasN += 1 } }
                    j += stride
                }
            }
        }
        if let look = st.outfit[.feet], let beans = GameCare.footBeans(brain: r.brain, sim: r.sim, skinner: r.skinner) {
            let flesh = JellyRoster.palette(st.id)?.flesh ?? SIMD3(0.35, 0.5, 0.9)
            var worstOff = SIMD3<Float>.zero
            for s in 0..<2 {
                let b = RoomMeshBuilder(); b.material = .plain
                ShoeModel.build(look, bean: beans[s], floorY: r.sim.floorY, time: 0.4, side: s, body: flesh, gpuPaint: false, into: b)
                let v = b.mesh.vertices.map { SIMD3($0.pos.x, $0.pos.y, $0.pos.z) }
                guard !v.isEmpty else { continue }
                let bn = ShoeModel.normals(beans[s])
                for i in stride(from: 0, to: FootBean.vertexCount, by: 3) where FootBean.localF[i].y < 0.03 {
                    if !ShoeTests.covered(beans[s][i] - bn[i] * 0.002, bn[i], v, b.mesh.indices) { m.bare += 1 }
                }
                let gap = (v.map(\.y).min() ?? 0) - (beans[s].map(\.y).min() ?? 0)
                if abs(gap) > abs(m.soleGap) { m.soleGap = gap }
                let off = v.reduce(SIMD3<Float>.zero, +) / Float(v.count) - beans[s].reduce(SIMD3<Float>.zero, +) / Float(beans[s].count)
                if simd_length(off) > simd_length(worstOff) { worstOff = off }
            }
            m.trackOff = worstOff
        }
        m.seatMaxSeen = m.seatMin
        return m
    }

    /// Folds a frame's measurement into a running worst-of for the pose.
    private func fold(_ a: inout Metric, _ b: Metric) {
        if !b.visible { if a.verts == 0 { a.visible = false }; return }
        a.visible = true; a.verts = max(a.verts, b.verts)
        a.mouthE = min(a.mouthE, b.mouthE); a.ringClear = min(a.ringClear, b.ringClear)
        if b.penAbs > a.penAbs { a.penAbs = b.penAbs; a.penOwner = b.penOwner; a.penPart = b.penPart }
        a.seatMin = min(a.seatMin, b.seatMin)
        if b.seatMin > a.seatMaxSeen { a.seatMaxSeen = b.seatMin }
        a.extrasMin = min(a.extrasMin, b.extrasMin); a.extrasN = max(a.extrasN, b.extrasN)
        a.crossMin = min(a.crossMin, b.crossMin)
        a.bare = max(a.bare, b.bare)
        if abs(b.soleGap) > abs(a.soleGap) { a.soleGap = b.soleGap }
        if simd_length(b.trackOff) > simd_length(a.trackOff) { a.trackOff = b.trackOff }
    }

    // MARK: csv

    private var csvHandle: FileHandle?
    private func csv(_ d: String, _ name: String) throws -> FileHandle {
        if let h = csvHandle { return h }
        let path = d + "/checks_\(name)_\(env("WEARSWEEP_SHARD") ?? "all").csv"
        let head = "item,slot,body,pose,visible,verts,mouth_e,pen_abs,pen_owner,seat_min,seat_max,extras_min,extras_n,cross_min,bare_low,sole_gap,track_x,track_y,track_z,frame\n"
        if !FileManager.default.fileExists(atPath: path) { try head.write(toFile: path, atomically: true, encoding: .utf8) }
        let h = try FileHandle(forWritingTo: URL(fileURLWithPath: path)); h.seekToEndOfFile()
        csvHandle = h
        return h
    }
    private func f3(_ x: Float) -> String { x.isFinite ? String(format: "%.4f", x) : "" }
    private func writeRow(_ h: FileHandle, item: String, slot: String, body: String, pose: String, _ m: Metric) {
        let line = "\(item),\(slot),\(body),\(pose),\(m.visible ? 1 : 0),\(m.verts),\(m.mouthE < 90 ? f3(m.mouthE) : ""),\(f3(m.penAbs)),\(m.penOwner),\(f3(m.seatMin)),\(f3(m.seatMaxSeen)),\(f3(m.extrasMin)),\(m.extrasN),\(f3(m.crossMin)),\(m.bare),\(f3(m.soleGap)),\(f3(m.trackOff.x)),\(f3(m.trackOff.y)),\(f3(m.trackOff.z)),\(m.frameFile)\n"
        h.write(line.data(using: .utf8)!)
    }

    // MARK: the pose drivers

    enum Motion: String, CaseIterable { case walk, hop, spring, jacks, sit, sleep, land, hula }          // land = the hop's landing squash (lowest point after the first apex); hula = the dance with the hips circling
    private func start(_ m: Motion, _ st: Stage) {
        let r = st.rig
        switch m {
        case .walk:
            let p = r.sim.bodyPose(iterations: 3).centroid
            r.brain.hurry = false
            r.brain.script = .walk(target: SIMD2(p.x - 3, p.z + 0.2), then: .none); r.brain.activity = .walking; r.brain.scriptT = 0
        case .hop, .land: r.brain.idleForced = true; _ = r.brain.idleStart(.bounce, r.sim)
        case .hula: r.brain.idleForced = true; _ = r.brain.idleStart(.hula, r.sim)
        case .spring: r.brain.idleForced = true; _ = r.brain.idleStart(.superSpring, r.sim)
        case .jacks: r.brain.idleForced = true; _ = r.brain.idleStart(.jacks, r.sim)
        case .sit: r.brain.idleForced = true; _ = r.brain.idleStart(.sit, r.sim)
        case .sleep: r.brain.sleepEnabled = false; r.brain.idleForced = true; if r.brain.idleStart(.sleep, r.sim) { r.brain.sleep.hold = 5000 }
        }
    }

    /// Runs one motion to its extreme and returns (the worst-of measurement over the whole motion, the image at the extreme). nil image when the motion never reached one.
    private func runMotion(_ m: Motion, _ st: Stage, backYaw: Bool) throws -> (Metric, [(String, UIImage)]) {
        let r = st.rig
        start(m, st)
        var worst = Metric(); worst.visible = false
        var imgs: [(String, UIImage)] = []
        let maxTicks: Int
        switch m { case .walk: maxTicks = 260; case .hop, .land: maxTicks = 420; case .hula: maxTicks = 420; case .spring: maxTicks = 520; case .jacks: maxTicks = 420; case .sit: maxTicks = 200; case .sleep: maxTicks = 60 * 45 }
        let base = r.sim.centroid().y
        var ys: [Float] = [], lifts: [Float] = []
        var shot = false, apexSeen = false
        var sleepTicksAfterNap = 0
        // wear-fit-neck-r1: WEARSWEEP_WORST=1 saves the frame at the WORST mouth tick and the WORST penetration tick of the whole motion (not only the apex), and prints them with the skin-vs-carry shift at the mouth
        let wantWorst = env("WEARSWEEP_WORST") != nil
        var bestMouth = Float.infinity, bestPen: Float = 0, mouthTick = -1, penTick = -1
        var mouthImgs: [(String, UIImage)] = [], penImgs: [(String, UIImage)] = []
        func probe(_ t: Int) {
            WearLevel.record = wantWorst
            let mm = measure(st)
            if wantWorst, !WearLevel.recDy.isEmpty, t % 12 == 0 || t == 150 { print("DY \(st.outfit.values.map(\.rawValue)) body=\(Self.bodyNames[st.id]) \(m.rawValue) tick=\(t) minDy=\(WearLevel.recDy.min() ?? 0) maxDy=\(WearLevel.recDy.max() ?? 0)") }
            if wantWorst && mm.visible {
                let ex = Float(env("WEARSWEEP_EXTRA") ?? "") ?? 0.7
                if mm.mouthE < bestMouth - 1e-4 {
                    bestMouth = mm.mouthE; mouthTick = t
                    mouthImgs = [("worstmouth_y0", (try? orbitShot(st, yaw: 0, extra: ex, masks: m == .sleep))!), ("worstmouth_y0.65", (try? orbitShot(st, yaw: 0.65, extra: ex, masks: m == .sleep))!)]
                    let sh = mouthShift(st)
                    print("WORSTMOUTH \(mm.worstDbg) \(st.outfit.values.map(\.rawValue)) body=\(Self.bodyNames[st.id]) \(m.rawValue) tick=\(t) mouthE=\(mm.mouthE) shiftY=\(sh.0) shiftZ=\(sh.1) squash=\(st.worn.slot(0)?.carry.squash ?? 0)")
                }
                if mm.penAbs > bestPen + 1e-4 {
                    bestPen = mm.penAbs; penTick = t
                    penImgs = [("worstpen_y0", (try? orbitShot(st, yaw: 0, extra: ex, masks: m == .sleep))!), ("worstpen_y0.65", (try? orbitShot(st, yaw: 0.65, extra: ex, masks: m == .sleep))!)]
                    print("WORSTPEN \(st.outfit.values.map(\.rawValue)) body=\(Self.bodyNames[st.id]) \(m.rawValue) tick=\(t) pen=\(mm.penAbs) owner=\(mm.penOwner) part=\(mm.penPart) ringClear=\(mm.ringClear)")
                }
            }
            fold(&worst, mm)
        }
        for t in 0..<maxTicks {
            step(st)
            let y = r.sim.centroid().y
            ys.append(y)
            lifts.append(max(r.footBottom(0), r.footBottom(1)) - r.sim.floorY)
            var key = false
            let n = ys.count
            switch m {
            case .walk: key = (n > 50 && n > 3 && lifts[n - 2] > 0.02 && lifts[n - 2] >= lifts[n - 3] && lifts[n - 2] > lifts[n - 1]) || n == 90          // (mid-stride: the first foot-lift peak; else tick 90 of the walk)
            case .hop, .spring, .jacks:
                let rise: Float = m == .spring ? 0.2 : 0.07
                if n > 6, ys[n - 2] > base + rise, ys[n - 2] >= ys[n - 3], ys[n - 2] > ys[n - 1] { key = true }
            case .land:
                // the first landing: after the first apex the body comes down and its centroid reaches a local minimum (the squash)
                if n > 12, ys[n - 2] <= ys[n - 3], ys[n - 2] < ys[n - 1], apexSeen { key = true }
                if n > 6, ys[n - 2] > base + 0.07, ys[n - 2] >= ys[n - 3], ys[n - 2] > ys[n - 1] { apexSeen = true }
            case .hula: key = n == 200
            case .sit: key = n == 150
            case .sleep: if r.brain.isNapping { sleepTicksAfterNap += 1 }; key = sleepTicksAfterNap == 60
            }
            if m == .sleep { if (sleepTicksAfterNap > 0 && t % 6 == 0) || key { probe(t) } }
            else if (t % 6 == 0 && n > 8) || key { probe(t) }
            if key && !shot {
                shot = true
                imgs.append(("3q", try orbitShot(st, yaw: 0.65, extra: 0.7, masks: m == .sleep)))
                if backYaw { imgs.append(("back", try orbitShot(st, yaw: 2.5, extra: 0.7, masks: m == .sleep))) }
                // wear-fit-neck-r1: WEARSWEEP_YAWS=0,0.65 adds extra views of the same extreme frame (named y<yaw>), WEARSWEEP_EXTRA = camera distance added (default 0.7)
                if let ys = env("WEARSWEEP_YAWS") { for y in ys.split(separator: ",").compactMap({ Float($0) }) { imgs.append(("y\(y)", try orbitShot(st, yaw: y, extra: Float(env("WEARSWEEP_EXTRA") ?? "") ?? 0.7, masks: m == .sleep))) } }
                // a few more frames of the same motion (the apex is the extreme; the window around it is measured too)
                for k in 0..<10 { step(st); probe(t + 1 + k) }
                break
            }
        }
        if !shot {          // the motion never produced its extreme: take what is there, and say so
            fold(&worst, measure(st))
            imgs.append(("3q_noextreme", try orbitShot(st, yaw: 0.65, extra: 0.7, masks: m == .sleep)))
        }
        imgs += mouthImgs + penImgs
        return (worst, imgs)
    }

    /// The skinned mouth centre's shift from where the rigid carry puts the rest mouth centre, in the body frame (y up; z forward): how far the face skin has slid against the rigid fit the levelled loops use.
    private func mouthShift(_ st: Stage) -> (Float, Float) {
        let sk = skin(st.rig), body = WearBody.shared
        var zb: Float = 0, db = Float.infinity
        for q in body.pos where q.z > 0.15 { let d = q.x * q.x + (q.y - 0.665) * (q.y - 0.665); if d < db { db = d; zb = q.z } }
        guard let b = body.bind(SIMD3(0, 0.665, zb)), let c = st.worn.slot(0)?.carry else { return (0, 0) }
        let w = sk.withUnsafeBufferPointer { WearBody.world(b, skin: $0.baseAddress!) }
        let R = simd_float3x3(c.rotation), sxz = 1 / c.squash.squareRoot()
        let Minv = simd_float3x3(diagonal: SIMD3(1 / sxz, 1 / c.squash, 1 / sxz)) * R.transpose
        let local = Minv * (w - c.centroid) + c.restCentroid
        let rest = body.restPoint(b)
        return (local.y - rest.y, local.z - rest.z)
    }

    private func save(_ img: UIImage, _ path: String) throws {
        try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try img.pngData()!.write(to: URL(fileURLWithPath: path))
    }

    // MARK: the matrix

    func testSweepItems() throws {
        let d = try dir()
        let h = try csv(d, "items")
        let groups = poseGroups
        for id in bodies {
            for look in items() {
                let outfit: Outfit = [look.slot: look]
                let tag = "\(look.rawValue)/\(Self.bodyNames[id])"
                // rest: front, 3/4, side, back (the baseline for every motion)
                if groups.contains("rest") {
                    let st = makeStage(id, outfit)
                    if env("WEARSWEEP_WORST") != nil, !look.isShoe, let pp = WearMeshes.prepare(look, body: WearBody.shared, art: nil) { print("PREP \(look.rawValue) \(Self.bodyNames[id]) levelPiece=\(pp.levelPiece) tilted=\(pp.tilted) parts=\(pp.partNames) w=\(Set(pp.w.map { String(format: "%.1f", $0) }).sorted())") }
                    var rest = measure(st)
                    for (pose, yaw) in [("rest_front", Float(0)), ("rest_34", 0.65), ("rest_side", 1.5), ("rest_back", Float.pi)] {
                        let file = "frames/\(look.rawValue)/\(Self.bodyNames[id])_\(pose).png"
                        try save(try orbitShot(st, yaw: yaw), d + "/" + file)
                        WearLevel.record = env("WEARSWEEP_WORST") != nil
                        var m = measure(st); m.frameFile = file
                        if env("WEARSWEEP_WORST") != nil, !WearLevel.recDy.isEmpty { print("DY \(look.rawValue) body=\(Self.bodyNames[id]) \(pose) minDy=\(WearLevel.recDy.min() ?? 0) maxDy=\(WearLevel.recDy.max() ?? 0)") }
                        if pose == "rest_front" { rest = m }
                        writeRow(h, item: look.rawValue, slot: look.slot.rawValue, body: Self.bodyNames[id], pose: pose, m)
                    }
                    _ = rest
                    SocialTests.keep.removeAll()
                }
                for m in Motion.allCases where groups.contains(m.rawValue) {
                    // asleep: hats and face pieces poof off by rule (the eye mask goes on): recorded as hidden, not as a pass
                    if m == .sleep, WearRules.hide(look).contains(.asleep) {
                        var hm = Metric(); hm.visible = false; hm.frameFile = "hidden-by-rule"
                        writeRow(h, item: look.rawValue, slot: look.slot.rawValue, body: Self.bodyNames[id], pose: "sleep", hm)
                        continue
                    }
                    let st = makeStage(id, outfit)
                    let back = look.anchor == .back
                    let (worst, imgs) = try runMotion(m, st, backYaw: back)
                    var first = true
                    for (v, img) in imgs {
                        let file = "frames/\(look.rawValue)/\(Self.bodyNames[id])_\(m.rawValue)\(v == "3q" ? "" : "_" + v).png"
                        try save(img, d + "/" + file)
                        if first { var w = worst; w.frameFile = file; writeRow(h, item: look.rawValue, slot: look.slot.rawValue, body: Self.bodyNames[id], pose: m.rawValue, w); first = false }
                    }
                    SocialTests.keep.removeAll()
                }
                print("SWEEPDONE \(tag)")
            }
        }
        try h.close()
    }


    // MARK: wear-fit-head-r1 probe (rigid carry vs the drawn skin at the head, per motion)
    func testHeadFrameProbe() throws {
        guard env("WEARFIT_PROBE") != nil else { throw XCTSkip("WEARFIT_PROBE not set") }
        let body = Int(env("WEARFIT_BODY") ?? "0") ?? 0
        for m in [Motion.sit, .spring] {
            let st = makeStage(body, [.face: .glassesRound])
            let r = st.rig
            start(m, st)
            let pts: [(String, SIMD3<Float>)] = [("face", SIMD3(0, 0.82, 0.5052)), ("faceL", SIMD3(-0.2, 0.82, 0.47)), ("crown", SIMD3(0, 1.30, 0.05))]
            for t in 0..<300 {
                step(st)
                if t % 25 != 0 { continue }
                let sk = skin(r)
                let pose = r.sim.bodyPose(iterations: 3)
                let c = EyeMaskModel.Carry(centroid: pose.centroid, rotation: pose.rotation, squash: r.sim.attractor.squash, restCentroid: r.sim.restCentroid)
                var line = "PROBE \(m) t=\(t) sq=\(c.squash) fwd=\(pose.rotation.act(SIMD3<Float>(0, 0, 1)))"
                for (n, q) in pts {
                    guard let b = WearBody.shared.bind(q) else { continue }
                    let sw = sk.withUnsafeBufferPointer { WearBody.world(b, skin: $0.baseAddress!) }
                    let cw = c.world(q)
                    let hc = sk.withUnsafeBufferPointer { HeadFit.carry(c, skin: $0.baseAddress!, body: WearBody.shared, stretch: true) }
                    line += " | \(n) d=\(cw - sw) head d=\(hc.world(q) - sw)"
                }
                print(line)
            }
            SocialTests.keep.removeAll()
        }
    }


    /// wear-fit-walk-r1: per-tick walk probe. WEARWALK_DIR, WEARWALK_ITEMS=a,b, WEARWALK_BODIES=0,2, WEARWALK_MOTIONS=walk,hop. Prints seat_min / pen / the head-top carry-vs-skin offset each tick, saves rest + worst-seat + key frames.
    func testWalkProbe() throws {
        guard let d = env("WEARWALK_DIR") else { throw XCTSkip("WEARWALK_DIR not set") }
        let looks = (env("WEARWALK_ITEMS") ?? "hairBow").split(separator: ",").compactMap { WearLook(rawValue: String($0)) }
        let bs = env("WEARWALK_BODIES")?.split(separator: ",").compactMap { Int($0) } ?? [0]
        let motions = (env("WEARWALK_MOTIONS") ?? "walk").split(separator: ",").compactMap { Motion(rawValue: String($0)) }
        let ex = Float(env("WEARSWEEP_EXTRA") ?? "") ?? 0
        for id in bs { for look in looks {
            let tag = "\(look.rawValue)_\(Self.bodyNames[id])"
            let st0 = makeStage(id, [look.slot: look])
            let m0 = measure(st0)
            print("WP \(tag) rest seatMin=\(m0.seatMin) pen=\(m0.penAbs) owner=\(m0.penOwner)")
            for (n, y) in [("front", Float(0)), ("34", 0.65)] { try save(try orbitShot(st0, yaw: y, extra: ex), "\(d)/\(tag)_rest_\(n).png") }
            SocialTests.keep.removeAll()
            for mo in motions {
                let st = makeStage(id, [look.slot: look]); let r = st.rig
                start(mo, st)
                var worst: Float = -1, worstT = -1, lifts: [Float] = [], bestKey = false, worstPen: Float = 0
                for t in 0..<(mo == .walk ? 260 : 420) {
                    step(st)
                    lifts.append(max(r.footBottom(0), r.footBottom(1)) - r.sim.floorY)
                    guard t > 8, t % (Int(env("WEARWALK_STEP") ?? "") ?? 1) == 0 else { continue }
                    let mm = measure(st)
                    let sk = skin(r); let pose = r.sim.bodyPose(iterations: 3)
                    let c = EyeMaskModel.Carry(centroid: pose.centroid, rotation: pose.rotation, squash: r.sim.attractor.squash, restCentroid: r.sim.restCentroid)
                    var dv = SIMD3<Float>.zero
                    if let b = WearBody.shared.bind(SIMD3(0, 1.30, 0.05)) { let sw = sk.withUnsafeBufferPointer { WearBody.world(b, skin: $0.baseAddress!) }; dv = c.world(SIMD3(0, 1.30, 0.05)) - sw }
                    let hc = sk.withUnsafeBufferPointer { HeadFit.carry(c, skin: $0.baseAddress!, body: WearBody.shared, stretch: true) }
                    _ = hc
                    print("WP \(tag) \(mo.rawValue) t=\(t) seatMin=\(mm.seatMin) pen=\(mm.penAbs)(\(mm.penOwner)) squash=\(c.squash) crownCarryMinusSkin=\(dv) miss=\(HeadFit.lastMiss) w=\(HeadFit.lastWeight) gate=\(HeadFit.lastGate)")
                    if mm.seatMin > worst { worst = mm.seatMin; worstT = t
                        try save(try orbitShot(st, yaw: 0, extra: ex), "\(d)/\(tag)_\(mo.rawValue)_worst_front.png")
                        try save(try orbitShot(st, yaw: 0.65, extra: ex), "\(d)/\(tag)_\(mo.rawValue)_worst_34.png") }
                    if mm.penAbs > worstPen + 1e-4 { worstPen = mm.penAbs
                        try save(try orbitShot(st, yaw: 0, extra: ex), "\(d)/\(tag)_\(mo.rawValue)_worstpen_front.png")
                        try save(try orbitShot(st, yaw: 0.65, extra: ex), "\(d)/\(tag)_\(mo.rawValue)_worstpen_34.png")
                        print("WP \(tag) \(mo.rawValue) WORSTPEN t=\(t) pen=\(mm.penAbs) owner=\(mm.penOwner)") }
                    _ = bestKey; bestKey = true
                }
                print("WP \(tag) \(mo.rawValue) WORST seatMin=\(worst) at t=\(worstT)")
                SocialTests.keep.removeAll()
            }
        } }
    }

    /// wear-fit-head-r1: the largest carry-vs-skin miss over a long rest soak (every body), and the miss / blend weight through a super spring and a hop.
    func testHeadMissProbe() throws {
        guard env("WEARFIT_PROBE") != nil else { throw XCTSkip("WEARFIT_PROBE not set") }
        for body in 0..<7 {
            let st = makeStage(body, [.face: .glassesRound])
            var mx: Float = 0
            for _ in 0..<600 {
                step(st)
                let sk = skin(st.rig); let pose = st.rig.sim.bodyPose(iterations: 3)
                let c = EyeMaskModel.Carry(centroid: pose.centroid, rotation: pose.rotation, squash: st.rig.sim.attractor.squash, restCentroid: st.rig.sim.restCentroid)
                _ = sk.withUnsafeBufferPointer { HeadFit.carry(c, skin: $0.baseAddress!, body: WearBody.shared, stretch: true) }
                mx = max(mx, HeadFit.lastMiss)
            }
            print("MISSPROBE rest body=\(body) maxMiss=\(mx)")
            SocialTests.keep.removeAll()
        }
        for m in [Motion.spring, .hop, .jacks, .walk] {
            let st = makeStage(0, [.face: .glassesRound])
            start(m, st)
            var line = "MISSPROBE \(m):"
            var mx: Float = 0, mw: Float = 0
            for t in 0..<420 {
                step(st)
                let sk = skin(st.rig); let pose = st.rig.sim.bodyPose(iterations: 3)
                let c = EyeMaskModel.Carry(centroid: pose.centroid, rotation: pose.rotation, squash: st.rig.sim.attractor.squash, restCentroid: st.rig.sim.restCentroid)
                _ = sk.withUnsafeBufferPointer { HeadFit.carry(c, skin: $0.baseAddress!, body: WearBody.shared, stretch: true) }
                mx = max(mx, HeadFit.lastMiss); mw = max(mw, HeadFit.lastWeight); if t == 0 { HeadFit.lowestSquash = 9 }
                if t % 10 == 0 && t < 200 { line += String(format: " [%d %.3f %.2f]", t, HeadFit.lastMiss, HeadFit.lastWeight) }
            }
            print(line + " MAX miss=\(mx) w=\(mw) minSquash=\(HeadFit.lowestSquash)")
            SocialTests.keep.removeAll()
        }
    }

    // MARK: cross-slot combos

    static let combos: [(String, Outfit)] = [
        ("hf_cowboy_star", [.head: .cowboyHat, .face: .sunglassesStar]), ("hf_beret_heart", [.head: .beret, .face: .heartShades]),
        ("hf_tophat_monocle", [.head: .tophat, .face: .monocleGold]), ("hf_pirate_aviator", [.head: .pirateHat, .face: .gogglesAviator]),
        ("hf_witch_wayfarer", [.head: .witchHat, .face: .wayfarerBlack]), ("hf_propeller_cateye", [.head: .propellerBeanie, .face: .catEyeShades]),
        ("hf_headphones_round", [.head: .headphones, .face: .glassesRound]), ("hf_viking_tortoise", [.head: .vikingHat, .face: .wayfarerTortoise]),
        ("hf_crown_heart", [.head: .crownGold, .face: .heartShades]), ("hf_flowercrown_round", [.head: .flowerCrown, .face: .glassesRound]),
        ("hf_cap_aviator", [.head: .capTeamSky, .face: .gogglesAviator]),
        ("hf_cowboy_aviator", [.head: .cowboyHat, .face: .gogglesAviator]), ("hf_bucket_aviator", [.head: .bucketHat, .face: .gogglesAviator]),
        ("hf_visor_aviator", [.head: .visorTennis, .face: .gogglesAviator]), ("hf_witch_aviator", [.head: .witchHat, .face: .gogglesAviator]),
        ("hf_sweat_aviator", [.head: .sweatband, .face: .gogglesAviator]), ("hf_viking_aviator", [.head: .vikingHat, .face: .gogglesAviator]),
        ("hf_beret_aviator", [.head: .beret, .face: .gogglesAviator]), ("hf_beanie_aviator", [.head: .beanieHoney, .face: .gogglesAviator]), ("hf_chef_star", [.head: .chefHat, .face: .sunglassesStar]),
        ("tn_bib_diamond", [.body: .bibPink, .neck: .diamondJ]), ("tn_cape_diamond", [.body: .capeHero, .neck: .diamondJ]),
        ("tn_backpack_scarf", [.body: .backpackSky, .neck: .scarfCosy]), ("tn_bag_bowtie", [.body: .bagCrossbody, .neck: .bowtieSky]),
        ("tn_sash_bandana", [.body: .sashSky, .neck: .bandanaCoral]), ("tn_patch_silk", [.body: .heroPatch, .neck: .scarfSilk]),
        ("tn_bib_medal", [.body: .bibSky, .neck: .medalGold]), ("tn_cape_scarf", [.body: .capeHero, .neck: .scarfSky]),
        ("tn_backpack_diamond", [.body: .backpackSky, .neck: .diamondJ]), ("tn_bag_diamond", [.body: .bagCrossbody, .neck: .diamondJ]),
        ("sr_rain_bands", [.feet: .rainBoots, .hands: .wristbandsSky]), ("sr_hightop_bands", [.feet: .hightopRed, .hands: .wristbandsSky]),
        ("sr_ballet_bands", [.feet: .balletPink, .hands: .wristbandsSky]), ("sr_frog_bands", [.feet: .frogBoots, .hands: .wristbandsSky]),
        ("sr_lightup_bands", [.feet: .sneakerLightup, .hands: .wristbandsSky]), ("sr_glitter_bands", [.feet: .glitterShoes, .hands: .wristbandsSky]),
        ("sr_mint_bands", [.feet: .sneakerMint, .hands: .wristbandsSky]),
        ("full_witch", [.head: .witchHat, .face: .gogglesAviator, .neck: .diamondJ, .body: .capeHero, .hands: .wristbandsSky, .feet: .rainBoots]),
        ("full_royal", [.head: .crownGold, .face: .heartShades, .neck: .scarfSilk, .body: .backpackSky, .hands: .wristbandsSky, .feet: .balletPink]),
        ("full_cowboy", [.head: .cowboyHat, .face: .wayfarerTortoise, .neck: .bowtieSky, .body: .sashSky, .hands: .wristbandsSky, .feet: .hightopRed]),
        ("full_flower", [.head: .flowerCrown, .face: .glassesRound, .neck: .diamondJ, .body: .bagCrossbody, .hands: .wristbandsSky, .feet: .sneakerLightup]),
    ]

    /// Two worn vertex sets of different slots: the closest pair (single-slot wardrobes ticked on the same body; the combo is what is drawn).
    private func crossMin(_ st: Stage, _ singles: [(WearSlot, WornSet)]) -> Float {
        let r = st.rig
        let sk = skin(r)
        var sets: [[SIMD3<Float>]] = []
        for (s, w) in singles where s != .feet {
            if s == .hands { w.setArms(0, GameCare.armFrames(brain: r.brain, sim: r.sim)) }
            let f = sk.withUnsafeBufferPointer { p in w.frame(theme: RoomTheme(), time: 0.4) { _ in p.baseAddress } }
            sets.append((f.opaque.vertices + f.translucent.vertices).map { SIMD3($0.pos.x, $0.pos.y, $0.pos.z) })
        }
        var best = Float.infinity
        for a in 0..<sets.count { for b in (a + 1)..<max(sets.count, a + 1) {
            var grid: [SIMD3<Int32>: [SIMD3<Float>]] = [:]
            let c: Float = 0.02
            func key(_ p: SIMD3<Float>) -> SIMD3<Int32> { SIMD3(Int32(floorf(p.x / c)), Int32(floorf(p.y / c)), Int32(floorf(p.z / c))) }
            for p in sets[b] { grid[key(p), default: []].append(p) }
            for p in sets[a] {
                let k = key(p)
                for x in (k.x - 1)...(k.x + 1) { for y in (k.y - 1)...(k.y + 1) { for z in (k.z - 1)...(k.z + 1) {
                    if let l = grid[SIMD3(x, y, z)] { for q in l { best = min(best, simd_distance(p, q)) } }
                } } }
            }
        } }
        return best
    }

    func testSweepCombos() throws {
        let d = try dir()
        let h = try csv(d, "combos")
        let only = env("WEARSWEEP_COMBOS")?.split(separator: ",").map(String.init)
        for id in bodies {
            for (name, outfit) in Self.combos where only == nil || only!.contains(where: { name.hasPrefix($0) }) {
                var singles: [(WearSlot, WornSet)] = []
                func tickAll(_ st: Stage) { for (s, w) in singles { w.tick(id: 0, brain: st.rig.brain, sim: st.rig.sim, outfit: [s: outfit[s]!], role: .none, hideAll: false, dt: 1.0 / 60) } }
                func make() -> Stage {
                    let st = makeStage(id, outfit)
                    singles = outfit.keys.map { s in let w = WornSet(); w.body = WearBody.shared; w.soundOn = false; Self.keep.append(w); return (s, w) }
                    for _ in 0..<3 { tickAll(st) }
                    return st
                }
                // rest: front, 3/4, back
                var st = make()
                for (pose, yaw) in [("rest_front", Float(0)), ("rest_34", 0.65), ("rest_back", Float.pi)] {
                    let file = "frames/combo_\(name)/\(Self.bodyNames[id])_\(pose).png"
                    try save(try orbitShot(st, yaw: yaw), d + "/" + file)
                    var m = measure(st, geometry: false); m.crossMin = crossMin(st, singles); m.frameFile = file
                    writeRow(h, item: "combo_" + name, slot: "combo", body: Self.bodyNames[id], pose: pose, m)
                }
                SocialTests.keep.removeAll()
                for mo in [Motion.walk, .hop] {
                    st = make()
                    // as runMotion, plus the single-slot sets ticking beside the full outfit
                    start(mo, st)
                    var worst = Metric(); worst.visible = false
                    var shotDone = false
                    var ys: [Float] = [], lifts: [Float] = []
                    let base = st.rig.sim.centroid().y
                    for t in 0..<(mo == .walk ? 260 : 420) {
                        step(st); tickAll(st)
                        ys.append(st.rig.sim.centroid().y); lifts.append(max(st.rig.footBottom(0), st.rig.footBottom(1)) - st.rig.sim.floorY)
                        let n = ys.count
                        let key = mo == .walk ? ((n > 50 && lifts[n - 2] > 0.02 && lifts[n - 2] >= lifts[n - 3] && lifts[n - 2] > lifts[n - 1]) || n == 90) : (n > 6 && ys[n - 2] > base + 0.07 && ys[n - 2] >= ys[n - 3] && ys[n - 2] > ys[n - 1])
                        if (t % 6 == 0 && n > 8) || key { var m = measure(st, geometry: false); m.crossMin = crossMin(st, singles); fold(&worst, m) }
                        if key { shotDone = true
                            let file = "frames/combo_\(name)/\(Self.bodyNames[id])_\(mo.rawValue).png"
                            try save(try orbitShot(st, yaw: 0.65, extra: 0.6), d + "/" + file)
                            worst.frameFile = file
                            break }
                    }
                    if !shotDone { fold(&worst, measure(st)); let file = "frames/combo_\(name)/\(Self.bodyNames[id])_\(mo.rawValue)_noextreme.png"; try save(try orbitShot(st, yaw: 0.65, extra: 0.6), d + "/" + file); worst.frameFile = file }
                    writeRow(h, item: "combo_" + name, slot: "combo", body: Self.bodyNames[id], pose: mo.rawValue, worst)
                    SocialTests.keep.removeAll()
                }
                print("COMBODONE \(name)/\(Self.bodyNames[id])")
            }
        }
        try h.close()
    }

    // MARK: the room camera (portrait set + a landscape sample)

    /// Every item on every body, the game camera in portrait (2x render, cropped round the body); WEARSWEEP_LAND=1 renders the landscape sample instead (one item per slot on Bob, Pip, Lavender, Teddy).
    func testSweepGameCamera() throws {
        let d = try dir()
        let land = env("WEARSWEEP_LAND") != nil
        let W = land ? 1311 * 2 : 603 * 2, H = land ? 603 * 2 : 1311 * 2
        GameCamera.configureRoom(count: 3, option: .A, wide: 2); _ = GameCamera.camera(aspect: Float(W) / Float(H))
        guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("no Metal") }
        var ren: MelonRenderer?, target: MTLTexture?
        let sample: [WearLook] = [.beanieHoney, .tophat, .heartShades, .diamondJ, .scarfCosy, .capeHero, .backpackSky, .sashSky, .wristbandsSky, .rainBoots, .sneakerLightup, .witchHat]
        let list = land ? sample : items()
        let ids = land ? [0, 1, 3, 4] : bodies
        let outDir = d + (land ? "/frames_land" : "/frames_room")
        try FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)
        DayClock.shared.forcedHour = 12
        for id in ids {
            for look in list {
                let st = makeStage(id, [look.slot: look], at: SIMD2(0.2, 0.6))
                if ren == nil {
                    let r = st.rig
                    guard let rr = MelonRenderer(device: device, colorPixelFormat: .bgra8Unorm, mesh: MotionRig.renderMesh, simEdges: r.sim.edges, particleCount: r.sim.n, game: true), rr.room != nil else { throw XCTSkip("no renderer") }
                    rr.resize(width: W, height: H)
                    let td = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: W, height: H, mipmapped: false)
                    td.usage = [.renderTarget, .shaderRead]; td.storageMode = .shared
                    rr.roomCacheEnabled = false
                    ren = rr; target = device.makeTexture(descriptor: td)!
                }
                let cam = GameCamera.camera(aspect: Float(W) / Float(H), focus: 0)
                let img = draw(st, ren: ren!, target: target!, cam: cam, w: W, h: H, masks: false)
                let c = st.rig.sim.centroid()
                let k = cam.viewProj * SIMD4<Float>(c.x, c.y, c.z, 1)
                let sx = (k.x / k.w * 0.5 + 0.5) * Float(W), sy = (1 - (k.y / k.w * 0.5 + 0.5)) * Float(H)
                let side = land ? 520 : 440
                if let cg = img.cgImage(), let part = cg.cropping(to: CGRect(x: max(0, Int(sx) - side / 2), y: max(0, Int(sy) - side / 2), width: side, height: side)) {
                    try UIImage(cgImage: part).pngData()!.write(to: URL(fileURLWithPath: "\(outDir)/\(look.rawValue)_\(Self.bodyNames[id]).png"))
                }
                SocialTests.keep.removeAll()
            }
            print("ROOMDONE \(Self.bodyNames[id]) land=\(land)")
        }
    }

    // MARK: the palette-only bodies

    /// What the bodies beyond the seven are: every species id 7...26 must carry no feature (so the plain body's geometry class is Bob's); prints the table. Renders a full outfit on a sample of them.
    func testBodyClasses() throws {
        let d = try dir()
        var lines = "id,name,feature,wingsLook\n"
        for id in 0..<JellyRoster.knownCount {
            lines += "\(id),\(JellyRoster.baseNames[id]),\(JellyRoster.feature(id).rawValue),\(WhiteWing.hasLook(id))\n"
        }
        try lines.write(toFile: d + "/body_classes.csv", atomically: true, encoding: .utf8)
        print(lines)
        for id in 7..<JellyRoster.knownCount where id != JellyRoster.pearlID { XCTAssertEqual(JellyRoster.feature(id), .none, "species \(id) \(JellyRoster.baseNames[id]) draws no extras") }
        guard let full = Self.combos.first(where: { $0.0 == "full_royal" })?.1 else { return }
        var cells: [UIImage] = []
        for id in [7, 8, 9, 12, 13, 16, 20, 26] {
            let st = makeStage(id, full)
            cells.append(try orbitShot(st, yaw: 0.65))
            SocialTests.keep.removeAll()
        }
        let fmt = UIGraphicsImageRendererFormat(); fmt.scale = 1
        let sheet = UIGraphicsImageRenderer(size: CGSize(width: S * 4, height: S * 2), format: fmt).image { _ in
            for (i, c) in cells.enumerated() { c.draw(at: CGPoint(x: (i % 4) * S, y: (i / 4) * S)) }
        }
        try sheet.pngData()!.write(to: URL(fileURLWithPath: d + "/body_classes_full_royal.png"))
    }
}
