//
//  PacksGateHeadsCaptureTests.swift
//  Packs round 3 head-piece gate (a measuring / capture aid, not a regression test). Skipped unless GATEHEADS_DIR is set (TEST_RUNNER_GATEHEADS_DIR).
//    testHeadsTable  GATEHEADS_SPECIES (comma ids, default all 27): for each species x the 12 new head pieces + their shipped siblings, at rest and over a 150-tick walk:
//                    finite vertices, the seat gap between the piece and the drawn skin, the species-extra result (FeatureFit). Writes table_<species>.csv.
//    testSheets      GATEHEADS_SPECIES (default 1,2,3,4,5,6): sheet_<species>.png: one row per new piece, sibling tiles left, new piece tiles right (front, back, mid-walk).
//  The stage code is a copy of PackFitCaptureTests' (its helpers are private).
//

import XCTest
import Metal
import simd
import UIKit
@testable import BobV1

@MainActor
final class PacksGateHeadsCaptureTests: XCTestCase {
    typealias Outfit = [WearSlot: WearLook]
    nonisolated(unsafe) static var keep: [AnyObject] = []
    nonisolated(unsafe) static var rend: [Int: (MelonRenderer, MTLTexture)] = [:]

    override func setUp() { GameCamera.configureRoom(count: 3, option: .A, wide: 2); _ = GameCamera.camera(aspect: 1) }
    override func tearDown() { GameCamera.configureRoom(count: 1); _ = GameCamera.camera(aspect: 440.0 / 956.0); DayClock.shared.forcedHour = 12 }

    private func env(_ k: String) -> String? { ProcessInfo.processInfo.environment[k].flatMap { $0.isEmpty ? nil : $0 } }

    static let pairs: [(WearLook, WearLook)] = [
        (.beanieStarsBars, .beanieChunky), (.beanieHeart, .beanieChunky), (.beanieStripeNavy, .beanieChunky), (.beanieStripeIce, .beanieChunky),
        (.beanieStripeForest, .beanieChunky), (.beanieStripeGold, .beanieChunky), (.beretHeart, .capBaker), (.fedoraGrey, .porkpieCamel),
        (.tophatSilk, .tophat), (.earmuffsFluffy, .headphonesStudio), (.headbandKnit, .sweatband), (.tiaraStar, .laurelGold)]
    static let sibRole: [WearLook: String] = [.beanieChunky: "beanieChunky", .capBaker: "capBaker", .porkpieCamel: "porkpieCamel", .tophat: "tophat", .headphonesStudio: "headphonesStudio", .sweatband: "sweatband", .laurelGold: "laurelGold", .beret: "beret"]
    var species: [Int] {
        if let s = env("GATEHEADS_SPECIES") { return s.split(separator: ",").compactMap { Int($0) } }
        return Array(0..<JellyRoster.knownCount)
    }

    // MARK: stage (copy of PackFitCaptureTests')

    @MainActor final class Stage {
        let id: Int, lab: SocialTests.Lab
        var worn = WornSet(), feat = FeatureSet(), mask = SleepMaskSet()
        var outfit: Outfit = [:]
        init(id: Int, lab: SocialTests.Lab) { self.id = id; self.lab = lab }
        var rig: MotionRig { lab.rigs[0] }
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
    /// Starts the walk (the same script PackFitCaptureTests.reach(.walk) uses) and returns; the caller steps.
    private func startWalk(_ st: Stage) {
        let r = st.rig
        let p = r.sim.bodyPose(iterations: 3).centroid
        r.brain.hurry = false
        r.brain.script = .walk(target: SIMD2(p.x - 3, p.z + 0.2), then: .none); r.brain.activity = .walking; r.brain.scriptT = 0
    }

    /// Runs the walk to its first foot-lift peak (the same stop PackFitCaptureTests.reach(.walk) uses), so the 150 measured ticks start inside the stride.
    private func reachWalk(_ st: Stage) {
        startWalk(st)
        let r = st.rig
        var lifts: [Float] = []
        for _ in 0..<260 {
            step(st)
            lifts.append(max(r.footBottom(0), r.footBottom(1)) - r.sim.floorY)
            let n = lifts.count
            if (n > 50 && lifts[n - 2] > 0.02 && lifts[n - 2] >= lifts[n - 3] && lifts[n - 2] > lifts[n - 1]) || n == 90 { return }
        }
    }

    // MARK: measuring

    typealias Tri = (SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)
    struct Seat { var finite = true, verts = 0, cols = 0, total = 0, gapMin: Float = .infinity, gapMax: Float = -.infinity, nearMin: Float = .infinity }

    func hatTris(_ st: Stage, sk: [Float]) -> (tris: [Tri], verts: [SIMD3<Float>], finite: Bool) {
        let f = sk.withUnsafeBufferPointer { p in st.worn.frame(theme: RoomTheme(), time: 0.4) { _ in p.baseAddress } }
        var tr: [Tri] = [], vs: [SIMD3<Float>] = [], fin = true
        for mesh in [f.opaque, f.translucent] {
            for v in mesh.vertices { let q = SIMD3(v.pos.x, v.pos.y, v.pos.z); if !(q.x.isFinite && q.y.isFinite && q.z.isFinite) { fin = false }; vs.append(q) }
            var k = 0
            while k + 2 < mesh.indices.count {
                let a = mesh.vertices[Int(mesh.indices[k])].pos, b = mesh.vertices[Int(mesh.indices[k + 1])].pos, c = mesh.vertices[Int(mesh.indices[k + 2])].pos
                tr.append((SIMD3(a.x, a.y, a.z), SIMD3(b.x, b.y, b.z), SIMD3(c.x, c.y, c.z))); k += 3
            }
        }
        return (tr, vs, fin)
    }

    /// Seat gap: for every 3rd head-cap skin vertex, the smallest vertical distance up to a hat triangle above it (the first surface over the skin); min / max over the covered columns.
    /// nearMin: the smallest straight distance from any piece vertex to those skin vertices (negative cannot be seen here: that is what the vertical gap's sign is for).
    func seat(_ st: Stage, sk: [Float], hat: (tris: [Tri], verts: [SIMD3<Float>], finite: Bool)) -> Seat {
        var s = Seat(); s.finite = hat.finite; s.verts = hat.verts.count
        let body = WearBody.shared
        var skinPts: [SIMD3<Float>] = []
        for (k, i) in body.capIndices.enumerated() where k % 3 == 0 { skinPts.append(SIMD3(sk[6 * i], sk[6 * i + 1], sk[6 * i + 2])) }
        s.total = skinPts.count
        for v in skinPts {
            var best: Float = .infinity
            for (a, b, c) in hat.tris {
                let d = (b.z - c.z) * (a.x - c.x) + (c.x - b.x) * (a.z - c.z)
                if abs(d) < 1e-9 { continue }
                let u = ((b.z - c.z) * (v.x - c.x) + (c.x - b.x) * (v.z - c.z)) / d
                let w = ((c.z - a.z) * (v.x - c.x) + (a.x - c.x) * (v.z - c.z)) / d
                if u < 0 || w < 0 || u + w > 1 { continue }
                let y = u * a.y + w * b.y + (1 - u - w) * c.y
                if y >= v.y - 0.02 && y - v.y < best { best = y - v.y }
            }
            if best < 0.25 { s.cols += 1; s.gapMin = min(s.gapMin, best); s.gapMax = max(s.gapMax, best) }
        }
        for (n, h) in hat.verts.enumerated() where n % 2 == 0 { for v in skinPts { s.nearMin = min(s.nearMin, simd_distance(h, v)) } }
        return s
    }

    struct AntM { var stalkCm: [Float]; var ballOut: [Bool]; var ballsOutCount: Int }
    func antennaMeasure(_ st: Stage, sk: [Float], tris tr: [Tri]) -> AntM {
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
        var stalk: [Float] = [], ball: [Bool] = []
        for part in AntennaBean.parts {
            func vp(_ r: Int, _ j: Int) -> SIMD3<Float> { let i = first + part.first + part.ringFirst + r * AntennaBean.around + j; return SIMD3(sk[6 * i], sk[6 * i + 1], sk[6 * i + 2]) }
            func centre(_ r: Int) -> SIMD3<Float> { var c = SIMD3<Float>(0, 0, 0); for j in 0..<AntennaBean.around { c += vp(r, j) }; return c / Float(AntennaBean.around) }
            var cm: Float = 0
            var prev: SIMD3<Float>? = nil
            var ballAll = true
            for r in 0..<part.rings {
                let s = part.s[r]
                let c = centre(r)
                if s >= 0 && s <= AntennaBean.length {
                    if let p = prev, !covered(p) { cm += simd_length(c - p) * 100 }
                    prev = c
                }
                if s >= AntennaBean.length - AntennaBean.ballR { for j in 0..<AntennaBean.around where covered(vp(r, j)) { ballAll = false } }
            }
            stalk.append(cm); ball.append(ballAll)
        }
        return AntM(stalkCm: stalk, ballOut: ball, ballsOutCount: ball.filter { $0 }.count)
    }

    func f2(_ v: Float) -> String { v.isFinite ? String(format: "%.2f", v) : "" }
    func mm(_ v: Float) -> String { v.isFinite ? String(format: "%.1f", v * 1000) : "" }

    static let header = "species,piece,role,sibling,crownEnclosing,triangles,finite,verts,restCols,restTotal,restGapMinMm,restGapMaxMm,restNearMinMm,walkCols,walkGapMinMm,walkGapMaxMm,walkNearMinMm,walkTicks,nonFiniteSamples,earClips,earMinDistMm,antennaLift,spineHat,spineBrimY,spineLayout,spikeOverlap,spikeMinGapMm,hatVariant,wingDY,flapMin,flapMax,spreadMax,folded,earSlide,earsHidden,pomHidden,matchaRestStalkR,matchaRestStalkL,matchaBallsOutRest,matchaWalkMinStalkR,matchaWalkMinStalkL,matchaBallHiddenTicks"

    func testHeadsTable() throws {
        guard let d = env("GATEHEADS_DIR") else { throw XCTSkip("GATEHEADS_DIR not set") }
        try FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true)
        let body = WearBody.shared
        let sibs = Array(Set(Self.pairs.map(\.1))) + [.beret]
        var looks: [(WearLook, String, String)] = []          // look, role, sibling
        for l in sibs.sorted(by: { $0.rawValue < $1.rawValue }) { looks.append((l, "sibling", "")) }
        for (n, s) in Self.pairs { looks.append((n, "new", s.rawValue)) }
        for sp in species {
            var rows: [String] = [Self.header]
            for (l, role, sib) in looks {
                let piece = WearMeshes.prepare(l, body: body)
                let crown = piece?.crownEnclosing ?? false
                let tris = WearGenerated.rows.first { $0.look == l }?.triangles ?? 0
                let st = makeStage(sp, [.head: l])
                let sk0 = skin(st.rig)
                let h0 = hatTris(st, sk: sk0)
                let s0 = seat(st, sk: sk0, hat: h0)
                var antR: AntM? = nil
                if sp == 2 { antR = antennaMeasure(st, sk: sk0, tris: h0.tris) }
                // walk 150 ticks (after the walk has started), sampled every 5th tick
                let sw = makeStage(sp, [.head: l]); reachWalk(sw)
                var gMin: Float = .infinity, gMax: Float = -.infinity, nMin: Float = .infinity, cols = 0, nonFin = 0
                var minStalk: [Float] = [1e9, 1e9], ballFail = 0
                for t in 0..<150 {
                    step(sw)
                    if t % 5 == 0 || sp == 2 {
                        let sk = skin(sw.rig)
                        let h = hatTris(sw, sk: sk)
                        let s: Seat = (t % 5 == 0) ? seat(sw, sk: sk, hat: h) : Seat()
                        if t % 5 == 0 {
                            if !s.finite { nonFin += 1 }
                            gMin = min(gMin, s.gapMin); gMax = max(gMax, s.gapMax); nMin = min(nMin, s.nearMin); cols = max(cols, s.cols)
                        }
                        if sp == 2 {
                            let m = antennaMeasure(sw, sk: sk, tris: h.tris)
                            for i in 0..<min(2, m.stalkCm.count) { minStalk[i] = min(minStalk[i], m.stalkCm[i]) }
                            if m.ballsOutCount < 2 { ballFail += 1 }
                        }
                    }
                }
                let fit = st.feat.slot(0)?.fit ?? FeatureFit()
                let fitW = sw.feat.slot(0)?.fit ?? FeatureFit()
                var overlap = "", minGap = ""
                if JellyRoster.feature(sp) == .spines {
                    // the layout is static (the back spikes are rigid on the skin): build it for this hat and read the cones
                    _ = PipSpikes.build(body: body, spec: FeatureSpec.shared, layout: fit.spineLayout)
                    let saved = PipSpikes.lastCones
                    let lay = PipSpikes.lastLayout
                    var w: Float = 0
                    let cones = saved
                    for i in cones.indices { for j in (i + 1)..<max(cones.count, i + 1) { w = max(w, PipSpikes.worstSilhouette(cones[i], cones[j])) } }
                    overlap = String(format: "%.4f", w); minGap = mm(lay.minGap)
                }
                var earClips = "", earDist = ""
                if JellyRoster.feature(sp) == .ears, let piece {
                    let pts = piece.rest.isEmpty ? [] : TeddyFit.surfacePoints(piece)
                    var all = pts
                    for (k, dy) in [(Float(1), TeddyFit.motionLift), (TeddyFit.motionWiden, Float(0)), (TeddyFit.motionWiden, TeddyFit.motionLift)] { all += pts.map { SIMD3($0.x * k, $0.y + dy, $0.z * k) } }
                    let ear = TeddyBean.earVisiblePoints()
                    earClips = TeddyFit.clips(ear, piece: piece, cloud: all, margin: piece.crownEnclosing ? TeddyFit.clearance : TeddyFit.bandClearance) ? "1" : "0"
                    var md: Float = .infinity
                    for e in ear { for q in pts { md = min(md, simd_distance(e, q)) } }
                    earDist = mm(md)
                }
                let hv = fit.hatVariant.isEmpty ? "" : fit.hatVariant.sorted { $0.key < $1.key }.map { "\($0.key)>\($0.value)" }.joined(separator: "+")
                let cells: [String] = [
                    "\(sp)", l.rawValue, role, sib, crown ? "1" : "0", "\(tris)", (s0.finite && nonFin == 0) ? "1" : "0", "\(s0.verts)",
                    "\(s0.cols)", "\(s0.total)", mm(s0.gapMin), mm(s0.gapMax), mm(s0.nearMin),
                    "\(cols)", mm(gMin), mm(gMax), mm(nMin), "150", "\(nonFin)",
                    earClips, earDist, f2(fit.antennaLift), fit.spineHat ?? "", fit.spineBrimY.map { String(format: "%.3f", $0) } ?? "", fit.spineLayout.key.replacingOccurrences(of: ",", with: "+"), overlap, minGap,
                    hv, f2(fitW.wingDY), f2(fitW.flapMin), f2(fitW.flapMax), f2(fitW.spreadMax), fitW.folded ? "1" : "0", f2(fit.earSlide), fit.earsHidden ? "1" : "0", fit.pomHidden ? "1" : "0",
                    antR.map { f2($0.stalkCm[0]) } ?? "", antR.map { f2($0.stalkCm.count > 1 ? $0.stalkCm[1] : -1) } ?? "", antR.map { "\($0.ballsOutCount)" } ?? "",
                    sp == 2 ? f2(minStalk[0]) : "", sp == 2 ? f2(minStalk[1]) : "", sp == 2 ? "\(ballFail)" : ""]
                rows.append(cells.joined(separator: ","))
            }
            try rows.joined(separator: "\n").write(toFile: "\(d)/table_\(sp).csv", atomically: true, encoding: .utf8)
            print("GATEHEADS table species \(sp) done, \(rows.count - 1) rows")
        }
    }

    // MARK: pictures

    struct View { var yaw: Float; var dist: Float; var elev: Float = 0; var target = SIMD3<Float>(0, 0.9, 0) }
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
        tgt += fwd * v.target.z
        let dir = SIMD3<Float>(fwd.x * cosf(v.yaw) + fwd.z * sinf(v.yaw), 0, -fwd.x * sinf(v.yaw) + fwd.z * cosf(v.yaw))
        let eye = tgt + dir * (v.dist * cosf(v.elev)) + SIMD3(0, v.dist * sinf(v.elev), 0)
        var cam = CameraState()
        cam.view = M4.lookAt(eye: eye, at: tgt, up: SIMD3(0, 1, 0))
        cam.viewProj = M4.mul(M4.perspective(fovy: GameCamera.fovY, aspect: 1, near: 0.1, far: 60), cam.view)
        cam.invViewProj = M4.invert(cam.viewProj)
        cam.pos = eye; cam.fwd = simd_normalize(tgt - eye)
        return cam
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
    func draw(_ st: Stage, _ v: View, size: Int) throws -> UIImage {
        let (ren, target) = try renderer(st.lab, size: size)
        let r = st.rig
        let cam = camera(st, v)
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
        ren.room!.setShoes(RoomMeshBuilder().mesh)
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
    func label(_ img: UIImage, _ text: String) -> UIImage {
        let fmt = UIGraphicsImageRendererFormat(); fmt.scale = 1
        let fs = max(16, img.size.width / 22)
        return UIGraphicsImageRenderer(size: img.size, format: fmt).image { _ in
            img.draw(at: .zero)
            let attrs: [NSAttributedString.Key: Any] = [.font: UIFont.boldSystemFont(ofSize: fs), .foregroundColor: UIColor.white, .backgroundColor: UIColor(white: 0, alpha: 0.65)]
            (" " + text + " " as NSString).draw(at: CGPoint(x: 6, y: 6), withAttributes: attrs)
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

    func camFor(_ sp: Int) -> (ty: Float, dist: Float) {
        switch JellyRoster.feature(sp) {
        case .daisy: return (1.15, 3.6)
        case .spines: return (0.95, 3.5)
        case .wings: return (1.05, 3.5)
        case .ears: return (1.1, 3.0)
        case .none: return (1.1, 2.9)
        }
    }

    func testSheets() throws {
        guard let d = env("GATEHEADS_DIR") else { throw XCTSkip("GATEHEADS_DIR not set") }
        try FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true)
        let T = Int(env("GATEHEADS_TILE") ?? "") ?? 480
        let sps = env("GATEHEADS_SPECIES").map { $0.split(separator: ",").compactMap { Int($0) } } ?? [1, 2, 3, 4, 5, 6, 8]
        for sp in sps {
            let (ty, dist) = camFor(sp)
            let tgt = SIMD3<Float>(0, ty, 0)
            var cache: [WearLook: [UIImage]] = [:]
            func tiles(_ l: WearLook) throws -> [UIImage] {
                if let c = cache[l] { return c }
                let st = makeStage(sp, [.head: l])
                let sw = makeStage(sp, [.head: l]); reachWalk(sw)
                for _ in 0..<25 { step(sw) }
                var t = [
                    try draw(st, View(yaw: 0, dist: dist, elev: 4 * .pi / 180, target: tgt), size: T),
                    try draw(st, View(yaw: 2.4, dist: dist, elev: 28 * .pi / 180, target: tgt), size: T),
                    try draw(sw, View(yaw: 0.52, dist: dist, elev: 8 * .pi / 180, target: tgt), size: T)]
                if sp == 1 { t.append(try draw(st, View(yaw: .pi / 2, dist: dist, elev: 6 * .pi / 180, target: tgt), size: T)) }
                cache[l] = t
                return t
            }
            let names = ["front", "back", "walk", "side"], per = sp == 1 ? 4 : 3
            var all: [UIImage] = []
            for (n, s) in Self.pairs {
                let ts = try tiles(s), tn = try tiles(n)
                for (i, t) in ts.enumerated() { all.append(label(t, "SIB \(s.rawValue) \(names[i])")) }
                for (i, t) in tn.enumerated() { all.append(label(t, "NEW \(n.rawValue) \(names[i])")) }
            }
            let nm = sp == 2 ? "matcha" : JellyRoster.baseNames[sp].lowercased().replacingOccurrences(of: " ", with: "")
            try write(sheet(all, cols: 2 * per, header: "species \(sp) \(JellyRoster.baseNames[sp]): left = shipped sibling, right = new piece; front | back 3/4 from above | mid-walk"), "\(d)/sheet_\(sp)_\(nm).png")
            // parts of two piece rows for reading
            let rowTiles = 2 * per
            for (k, start) in stride(from: 0, to: all.count, by: rowTiles * 2).enumerated() {
                try write(sheet(Array(all[start..<min(all.count, start + rowTiles * 2)]), cols: rowTiles, header: "\(nm) part \(k + 1)"), "\(d)/sheet_\(sp)_\(nm)_part\(k + 1).png")
            }
            print("GATEHEADS sheet \(nm) done")
        }
    }
}
