//
//  PacksGateMotionTests.swift  (packs3-gate-motion, MEASURE + PICTURE ONLY, changes no app code)
//  Gate for the 21 packs-round-3 non-shoe pieces: how each behaves while the Jelmiko MOVES, against a shipped piece of the same kind. Lab-forced motions (the PackFit stage), not the live room.
//  Inert unless PGM_DIR is set (TEST_RUNNER_PGM_DIR). Lives in an extension of PackFitCaptureTests to reuse its stage / eye-gap aids (testExtraEyeGap itself is run separately via PACKEXTRA_*).
//
//    testGateMotionNumbers   PGM_GROUP=face|head|neck|wrist  [PGM_ONLY=look,look] [PGM_MOTIONS=walk,run,..]  -> rows_<group>.csv (one row per look x motion, every tick sampled, appended as it goes)
//    testGateMotionEyes      PGM_GROUP=face                                                                  -> eyes.csv (eye-to-lens gap / exposed eye vertices every tick, five motions)
//    testGateMotionPictures  PGM_GROUP=...                                                                   -> strip_<look>.png and sheet_<group>*.png from rows_<group>.csv
//    testGateMotionMeshes                                                                                    -> meshes.txt (stripe beanie shape check, one-arm / two-arm wrist pieces)
//
//  Definitions (mm; 1 world unit = 1 m). sd = signed distance of a piece vertex to the DRAWN skin (egg + arm capsules + foot beans + tail; negative = inside), SkinField from WearFitAuditTests, limit 120 mm.
//  base = the same vertex's sd on the freshly dressed standing stage (before the motion). sink_abs = min sd. sink_new = -(max over vertices of max(0,-sd) - max(0,-sd_base)), i.e. burial the motion ADDS (negative).
//  float_rel = max over vertices that stand within 20 mm of the skin at base of (sd - sd_base) (how far the piece lifts off where it was authored to sit). limb_new = burial added by an ARM / foot / tail (owner).
//  body_* (wrist pieces) = same against egg + feet + tail with the arms left out. arm_clear (bow ties) = min over vertices and both arms of (distance to the arm centre line - arm radius), a rough clearance.
//

import XCTest
import Metal
import simd
import UIKit
@testable import BobV1

extension PackFitCaptureTests {
    // MARK: plumbing (the PackFit helpers that are private, copied)

    nonisolated(unsafe) static var gmRend: [Int: (MelonRenderer, MTLTexture)] = [:]
    func gmEnv(_ k: String) -> String? { ProcessInfo.processInfo.environment[k].flatMap { $0.isEmpty ? nil : $0 } }
    func gmDir() throws -> String {
        guard let d = gmEnv("PGM_DIR") else { throw XCTSkip("PGM_DIR not set") }
        try FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true)
        return d
    }
    func gmStep(_ st: Stage) {
        let r = st.rig
        st.lab.tick(watching: false)
        r.skinner.jelly.tick(brain: r.brain, sim: r.sim, dt: r.sim.stepDt)
        st.mask.tick(id: 0, brain: r.brain, sim: r.sim, dt: r.sim.stepDt); st.mask.stepPuffs(dt: 1.0 / 60)
        st.worn.tick(id: 0, brain: r.brain, sim: r.sim, outfit: st.outfit, role: .none, hideAll: false, dt: 1.0 / 60)
        var art: [String] = []
        for s in WearSlot.allCases where s != .feet { if let l = st.worn.shown(0, s), !l.art.isEmpty { art.append(l.art) } }
        st.feat.tick(id: 0, brain: r.brain, sim: r.sim, feature: JellyRoster.feature(st.id), worn: art, hideAll: false, dt: 1.0 / 60)
        if let s = st.feat.slot(0) { st.worn.setArtOverride(0, s.fit.hatVariant); r.brain.wingsFolded = s.fit.folded; r.brain.wingFlapLimit = s.fit.flapMax }
        st.worn.stepPuffs(dt: 1.0 / 60)
    }
    func gmSkin(_ r: MotionRig) -> [Float] {
        var d = [Float](repeating: 0, count: MotionRig.renderMesh.vertexCount * 6)
        r.skinner.update(x: r.sim.x, index: MotionRig.renderMesh.index, into: &d)
        return d
    }
    func gmFacing(_ r: MotionRig) -> (c: SIMD3<Float>, fwd: SIMD3<Float>) {
        let pose = r.sim.bodyPose(iterations: 3)
        var fwd = pose.rotation.act(SIMD3<Float>(0, 0, 1)); fwd.y = 0
        if simd_length(fwd) < 0.2 { fwd = SIMD3(0, 0, 1) }
        return (pose.centroid, simd_normalize(fwd))
    }
    func gmCamera(_ st: Stage, target tgt: SIMD3<Float>, yaw: Float, dist: Float, elev: Float) -> CameraState {
        let (_, fwd) = gmFacing(st.rig)
        let dir = SIMD3<Float>(fwd.x * cosf(yaw) + fwd.z * sinf(yaw), 0, -fwd.x * sinf(yaw) + fwd.z * cosf(yaw))
        let eye = tgt + dir * (dist * cosf(elev)) + SIMD3(0, dist * sinf(elev), 0)
        var cam = CameraState()
        cam.view = M4.lookAt(eye: eye, at: tgt, up: SIMD3(0, 1, 0))
        cam.viewProj = M4.mul(M4.perspective(fovy: GameCamera.fovY, aspect: 1, near: 0.05, far: 60), cam.view)
        cam.invViewProj = M4.invert(cam.viewProj)
        cam.pos = eye; cam.fwd = simd_normalize(tgt - eye)
        return cam
    }
    func gmRenderer(_ st: Stage, size: Int) throws -> (MelonRenderer, MTLTexture) {
        if let s = Self.gmRend[size] { return s }
        guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("no Metal") }
        let r = st.lab.rigs[0]
        guard let ren = MelonRenderer(device: device, colorPixelFormat: .bgra8Unorm, mesh: MotionRig.renderMesh, simEdges: r.sim.edges, particleCount: r.sim.n, game: true), ren.room != nil else { throw XCTSkip("no renderer") }
        ren.resize(width: size, height: size)
        let td = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: size, height: size, mipmapped: false)
        td.usage = [.renderTarget, .shaderRead]; td.storageMode = .shared
        ren.roomCacheEnabled = false
        Self.gmRend[size] = (ren, device.makeTexture(descriptor: td)!)
        return Self.gmRend[size]!
    }
    /// The PackFit `draw` with an explicit camera.
    func gmDraw(_ st: Stage, cam: CameraState, size: Int, masks: Bool) throws -> UIImage {
        let (ren, target) = try gmRenderer(st, size: size)
        let r = st.rig
        ren.dayHourOverride = masks ? 15 : 12
        let light = GameCamera.light(centroids: [r.sim.centroid()])
        ren.beginFrame()
        r.skinner.update(x: r.sim.x, index: MotionRig.renderMesh.index, into: ren.dynPointer)
        let sk = gmSkin(r)
        if st.worn.shown(0, .hands) != nil { st.worn.setArms(0, GameCare.armFrames(brain: r.brain, sim: r.sim)) }
        var f = sk.withUnsafeBufferPointer { p in st.worn.frame(theme: ren.room!.theme, time: 0.4) { _ in p.baseAddress } }
        let ff = sk.withUnsafeBufferPointer { p in st.feat.frame { _ in p.baseAddress } }
        let base = UInt32(f.opaque.vertices.count)
        f.opaque.vertices += ff.vertices; f.opaque.indices += ff.indices.map { $0 + base }
        ren.room!.setWear(opaque: f.opaque, translucent: f.translucent, bounds: [])
        ren.room!.setShoes(RoomMeshBuilder().mesh)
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

    // MARK: motions

    enum GM: String, CaseIterable { case rest, walk, run, wave, waveB, sleep, hop }
    struct GMEnd { var ticks = 0; var travelCm: Float = 0; var endActivity = ""; var endIdle = ""; var napTick = -1 }

    /// Starts the motion on a warmed stage, then steps it; `each(tick)` runs after every step (tick 0 = first step) and returns false to stop. Every motion is forced the way the PackFit probes force it.
    @discardableResult
    func gmRun(_ m: GM, _ st: Stage, each: (Int) -> Bool) -> GMEnd {
        let r = st.rig
        let start = r.sim.bodyPose(iterations: 3).centroid
        var maxTicks = 200
        var minTicks = 0
        switch m {
        case .rest: maxTicks = 90
        case .walk:
            r.brain.hurry = false
            r.brain.script = .walk(target: SIMD2(start.x - 3, start.z + 0.2), then: .none); r.brain.activity = .walking; r.brain.scriptT = 0
            maxTicks = 220
        case .run:
            r.brain.hurry = true
            r.brain.script = .walk(target: SIMD2(start.x - 3.5, start.z + 0.2), then: .none); r.brain.activity = .walking; r.brain.scriptT = 0
            maxTicks = 200
        case .wave, .waveB:
            r.brain.script = .wave(t: 0, side: m == .wave ? 1 : -1, then: .none); r.brain.activity = .waving
            maxTicks = 260
        case .sleep:
            r.brain.sleepEnabled = false; r.brain.idleForced = true
            if r.brain.idleStart(.sleep, r.sim) { r.brain.sleep.hold = 5000 }
            maxTicks = 700
        case .hop:
            r.brain.idleForced = true; _ = r.brain.idleStart(.bounce, r.sim)
            maxTicks = 420; minTicks = 40
        }
        var end = GMEnd()
        var napAt = -1
        for t in 0..<maxTicks {
            gmStep(st)
            end.ticks = t + 1
            if m == .sleep, napAt < 0, r.brain.isNapping { napAt = t; end.napTick = t }
            if !each(t) { break }
            if m == .sleep, napAt >= 0, t >= napAt + 90 { break }
            if m == .hop, t >= minTicks, r.brain.idleState.kind == nil { break }
        }
        let p = r.sim.bodyPose(iterations: 3).centroid
        end.travelCm = simd_length(SIMD3(p.x - start.x, 0, p.z - start.z)) * 100
        end.endActivity = String(describing: r.brain.activity)
        end.endIdle = r.brain.idleState.kind.map { $0.rawValue } ?? "none"
        return end
    }

    // MARK: distance to the drawn skin

    struct GMBase { var sd: [Float]; var sdBody: [Float]; var n: Int }
    struct GMTick {
        var minSd: Float = .infinity, minOwner = ""
        var sinkNew: Float = 0, sinkOwner = ""           // positive = burial the motion adds
        var floatRel: Float = 0
        var limbNew: Float = 0, limbOwner = ""
        var bodyIn: Float = 0, bodyNew: Float = 0
        var armClear: Float = .infinity
        var sev: Float = 0, kind = ""
        var worstPos = SIMD3<Float>.zero, centroid = SIMD3<Float>.zero
        var n = 0, skipped = false
    }
    static let gmLimit: Float = 0.12

    func gmVerts(_ st: Stage, _ look: WearLook, sk: [Float]) -> [SIMD3<Float>] {
        let r = st.rig
        if look.slot == .hands { st.worn.setArms(0, GameCare.armFrames(brain: r.brain, sim: r.sim)) }
        let f = sk.withUnsafeBufferPointer { p in st.worn.frame(theme: RoomTheme(), time: 0.4) { _ in p.baseAddress } }
        var v: [SIMD3<Float>] = []
        for mesh in [f.opaque, f.translucent] { for x in mesh.vertices { v.append(SIMD3(x.pos.x, x.pos.y, x.pos.z)) } }
        return v
    }

    /// One tick. With `base == nil` it records the baseline (and returns nil).
    func gmMeasure(_ st: Stage, _ look: WearLook, base: inout GMBase?) -> GMTick? {
        let r = st.rig
        let sk = gmSkin(r)
        let v = gmVerts(st, look, sk: sk)
        let hands = look.slot == .hands
        let stride = max(1, v.count / 800)
        let idx = Array(Swift.stride(from: 0, to: v.count, by: stride))
        let field = SkinField(skin: sk)
        var sd = [Float](repeating: Self.gmLimit, count: idx.count), own = [String](repeating: "-", count: idx.count)
        if hands {
            // a wrist piece wraps the ARM skin: measure against the arm components only (the egg's volume swallows the hanging arm, so the union distance says nothing about the band)
            let saved = field.comps
            for k in field.comps.indices where !SkinField.compName[k].hasPrefix("arm") { field.comps[k].tris = [] }
            for (k, i) in idx.enumerated() { let q = field.sdOwner(v[i], limit: Self.gmLimit); sd[k] = q.d; own[k] = q.owner }
            field.comps = saved
        } else {
            for (k, i) in idx.enumerated() { let q = field.sdOwner(v[i], limit: Self.gmLimit); sd[k] = q.d; own[k] = q.owner }
        }
        var sdB = [Float](repeating: Self.gmLimit, count: hands ? idx.count : 0)
        if hands {
            field.skipArms = true
            for (k, i) in idx.enumerated() { sdB[k] = field.sdOwner(v[i], limit: Self.gmLimit).d }
            field.skipArms = false
        }
        guard let b = base else { base = GMBase(sd: sd, sdBody: sdB, n: v.count); return nil }
        var t = GMTick()
        t.n = v.count
        if v.count != b.n { t.skipped = true; return t }
        if let it = st.worn.item(0, look.slot), it.scale != 1 { t.skipped = true; return t }
        var cen = SIMD3<Float>.zero
        for i in idx { cen += v[i] }
        t.centroid = cen / Float(max(idx.count, 1))
        for (k, i) in idx.enumerated() {
            let d = sd[k], d0 = b.sd[k]
            if d < t.minSd { t.minSd = d; t.minOwner = own[k] }
            let newly = max(0, -d) - max(0, -d0)
            if newly > t.sinkNew { t.sinkNew = newly; t.sinkOwner = own[k]; if newly > t.sev - 1e-9 { t.worstPos = v[i] } }
            if own[k].hasPrefix("arm") || own[k].hasPrefix("foot") || own[k].hasPrefix("tail"), newly > t.limbNew { t.limbNew = newly; t.limbOwner = own[k] }
            if d0 <= 0.02 { let fl = min(d, Self.gmLimit) - d0; if fl > t.floatRel { t.floatRel = fl } }
            if hands {
                let db = sdB[k], db0 = b.sdBody[k]
                t.bodyIn = max(t.bodyIn, max(0, -db))
                t.bodyNew = max(t.bodyNew, max(0, -db) - max(0, -db0))
            }
        }
        if look.slot == .neck {
            let fr = GameCare.armFrames(brain: r.brain, sim: r.sim)
            for i in idx { for a in fr {
                let ab = a.b - a.a, tt = min(1, max(0, simd_dot(v[i] - a.a, ab) / max(simd_dot(ab, ab), 1e-9)))
                let c = a.a + ab * tt
                t.armClear = min(t.armClear, simd_distance(v[i], c) - (a.r1 + (a.r2 - a.r1) * tt))
            } }
        }
        // severity: the biggest of the burial the motion adds, the lift off the skin, the wrist piece's body overlap, an arm swallowing it
        // (a wrist piece's overlap with the egg is reported but is not the severity: the arm hangs and swings INSIDE the egg's volume by design, so it is 200+ mm at rest already)
        let cands: [(Float, String)] = [(t.sinkNew, "sink"), (t.floatRel, "float"), (t.limbNew, "limb")] + (hands ? [] : [(t.bodyNew, "body")])
        let best = cands.max { $0.0 < $1.0 }!
        t.sev = best.0; t.kind = best.1
        if best.1 != "sink" || t.sev <= 0 {
            // locate the vertex of the winning measure for the camera
            var bestV: Float = -1
            for (k, i) in idx.enumerated() {
                let d = sd[k], d0 = b.sd[k]
                let val: Float
                switch best.1 {
                case "float": val = d0 <= 0.02 ? min(d, Self.gmLimit) - d0 : -1
                case "body": val = hands ? max(0, -sdB[k]) - max(0, -b.sdBody[k]) : -1
                case "limb": val = (own[k].hasPrefix("arm") || own[k].hasPrefix("foot") || own[k].hasPrefix("tail")) ? max(0, -d) - max(0, -d0) : -1
                default: val = max(0, -d) - max(0, -d0)
                }
                if val > bestV { bestV = val; t.worstPos = v[i] }
            }
        }
        return t
    }

    func gmMM(_ x: Float) -> String { x.isFinite ? String(format: "%.1f", x * 1000) : "inf" }

    // MARK: groups

    struct GMGroup { var news: [WearLook]; var sib: [WearLook: [WearLook]]; var motions: [GM] }
    func gmGroup(_ g: String) -> GMGroup? {
        switch g {
        case "face": return GMGroup(news: [.browlineShades, .ovalSlim, .rimlessSunset, .shadesStarstud],
                                    sib: Dictionary(uniqueKeysWithValues: [WearLook.browlineShades, .ovalSlim, .rimlessSunset, .shadesStarstud].map { ($0, [WearLook.wayfarerBlack, .aviatorsGold]) }), motions: [.rest, .walk, .run, .wave, .sleep, .hop])
        case "head": return GMGroup(news: [.beanieStarsBars, .beanieHeart, .beanieStripeNavy, .beretHeart, .fedoraGrey, .tophatSilk, .earmuffsFluffy, .headbandKnit, .tiaraStar],
                                    sib: [.beanieStarsBars: [.beanieChunky], .beanieHeart: [.beanieChunky], .beanieStripeNavy: [.beanieChunky], .beretHeart: [.capBaker], .fedoraGrey: [.porkpieCamel], .tophatSilk: [.tophat],
                                          .earmuffsFluffy: [.headphonesStudio], .headbandKnit: [.sweatband], .tiaraStar: [.laurelGold]], motions: [.rest, .walk, .run, .wave, .sleep, .hop])
        case "neck": return GMGroup(news: [.bowtieSatin, .bowtieDots], sib: [.bowtieSatin: [.bowtiePink], .bowtieDots: [.bowtiePink]], motions: [.rest, .walk, .run, .wave, .sleep, .hop])
        case "wrist": return GMGroup(news: [.braceletLink, .watchDress, .wristWarmers], sib: [.braceletLink: [.watchSport], .watchDress: [.watchSport], .wristWarmers: [.wristbandsSky]], motions: [.rest, .walk, .run, .wave, .waveB, .sleep, .hop])
        default: return nil
        }
    }
    func gmLooks(_ g: GMGroup) -> [WearLook] {
        var out: [WearLook] = []
        for l in g.news { if !out.contains(l) { out.append(l) } }
        for l in g.news { for s in g.sib[l] ?? [] where !out.contains(s) { out.append(s) } }
        return out
    }

    static let gmHeader = "look,role,motion,ticks,skipped,travel_cm,end_activity,end_idle,nap_tick,verts,min_sd_mm,min_sd_tick,min_sd_owner,sink_new_mm,sink_new_tick,sink_owner,float_rel_mm,float_tick,limb_new_mm,limb_tick,limb_owner,body_in_mm,body_in_tick,body_new_mm,body_new_tick,arm_clear_mm,arm_clear_tick,sev_mm,sev_tick,sev_kind\n"

    // MARK: numbers

    func testGateMotionNumbers() throws {
        let d = try gmDir()
        let gname = gmEnv("PGM_GROUP") ?? "face"
        guard let g = gmGroup(gname) else { return XCTFail("group") }
        var looks = gmLooks(g)
        if let only = gmEnv("PGM_ONLY")?.split(separator: ",").map(String.init) { looks = looks.filter { only.contains($0.rawValue) } }
        var motions = g.motions
        if let mm = gmEnv("PGM_MOTIONS")?.split(separator: ",").map(String.init) { motions = motions.filter { mm.contains($0.rawValue) } }
        let path = "\(d)/rows_\(gname).csv"
        if !FileManager.default.fileExists(atPath: path) { try Self.gmHeader.write(toFile: path, atomically: true, encoding: .utf8) }
        let existing = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
        let h = FileHandle(forWritingAtPath: path)!
        h.seekToEndOfFile()
        let t0 = Date()
        for l in looks {
            for m in motions {
                if gmEnv("PGM_RESUME") == "1", existing.contains("\n\(l.rawValue),\(g.news.contains(l) ? "new" : "sibling"),\(m.rawValue),") { continue }
                let st = makeStage(0, [l.slot: l])
                var base: GMBase? = nil
                _ = gmMeasure(st, l, base: &base)
                var minSd = (Float.infinity, -1, ""), sink = (Float(0), -1, ""), flt = (Float(0), -1), limb = (Float(0), -1, ""), body = (Float(0), -1), bodyN = (Float(0), -1), arm = (Float.infinity, -1), sev = (Float(0), -1, "")
                var skipped = 0, verts = 0
                let end = gmRun(m, st) { tick in
                    guard let t = self.gmMeasure(st, l, base: &base) else { return true }
                    verts = t.n
                    if t.skipped { skipped += 1; return true }
                    if t.minSd < minSd.0 { minSd = (t.minSd, tick, t.minOwner) }
                    if t.sinkNew > sink.0 { sink = (t.sinkNew, tick, t.sinkOwner) }
                    if t.floatRel > flt.0 { flt = (t.floatRel, tick) }
                    if t.limbNew > limb.0 { limb = (t.limbNew, tick, t.limbOwner) }
                    if t.bodyIn > body.0 { body = (t.bodyIn, tick) }
                    if t.bodyNew > bodyN.0 { bodyN = (t.bodyNew, tick) }
                    if t.armClear < arm.0 { arm = (t.armClear, tick) }
                    if t.sev > sev.0 { sev = (t.sev, tick, t.kind) }
                    return true
                }
                let row = "\(l.rawValue),\(g.news.contains(l) ? "new" : "sibling"),\(m.rawValue),\(end.ticks),\(skipped),\(String(format: "%.0f", end.travelCm)),\(end.endActivity),\(end.endIdle),\(end.napTick),\(verts),"
                    + "\(gmMM(minSd.0)),\(minSd.1),\(minSd.2),\(gmMM(-sink.0)),\(sink.1),\(sink.2),\(gmMM(flt.0)),\(flt.1),\(gmMM(-limb.0)),\(limb.1),\(limb.2),"
                    + "\(l.slot == .hands ? gmMM(-body.0) : ""),\(body.1),\(l.slot == .hands ? gmMM(-bodyN.0) : ""),\(bodyN.1),\(l.slot == .neck ? gmMM(arm.0) : ""),\(arm.1),\(gmMM(sev.0)),\(sev.1),\(sev.2)\n"
                h.write(row.data(using: .utf8)!)
                print("PGM \(gname) \(l.rawValue) \(m.rawValue): ticks \(end.ticks) travel \(Int(end.travelCm)) cm minSd \(gmMM(minSd.0)) sinkNew \(gmMM(-sink.0)) float \(gmMM(flt.0)) sev \(gmMM(sev.0))@\(sev.1) \(sev.2)  [\(Int(Date().timeIntervalSince(t0))) s]")
                gmCleanup(st)
            }
        }
        h.closeFile()
    }
    func gmCleanup(_ st: Stage) { _ = st }          // (freeing a stage crashes the host: "pointer being freed was not allocated"; stages stay alive in the keep lists)

    // MARK: eyes (face group)

    func testGateMotionEyes() throws {
        let d = try gmDir()
        guard let g = gmGroup("face") else { return }
        var looks = gmLooks(g)
        if let only = gmEnv("PGM_ONLY")?.split(separator: ",").map(String.init) { looks = looks.filter { only.contains($0.rawValue) } }
        let path = "\(d)/eyes.csv"
        var out = "look,role,motion,ticks,min_gap_mm,min_gap_tick,max_exposed_vertices,max_exposed_tick,frames_with_exposed\n"
        for l in looks {
            for m in [GM.walk, .run, .wave, .sleep, .hop] {
                let st = makeStage(0, [l.slot: l])
                let r = st.rig
                let start = r.sim.bodyPose(iterations: 3).centroid
                var ticks = 150
                switch m {
                case .walk: r.brain.hurry = false; r.brain.script = .walk(target: SIMD2(start.x - 3, start.z + 0.2), then: .none); r.brain.activity = .walking; r.brain.scriptT = 0; ticks = 200
                case .run: r.brain.hurry = true; r.brain.script = .walk(target: SIMD2(start.x - 3.5, start.z + 0.2), then: .none); r.brain.activity = .walking; r.brain.scriptT = 0; ticks = 200
                case .wave: r.brain.script = .wave(t: 0, side: 1, then: .none); r.brain.activity = .waving; ticks = 260
                case .sleep:
                    r.brain.sleepEnabled = false; r.brain.idleForced = true
                    if r.brain.idleStart(.sleep, r.sim) { r.brain.sleep.hold = 5000 }
                    // let him lie down first (up to 45 s), then 120 measured ticks
                    for _ in 0..<(60 * 45) { gmStep(st); if r.brain.isNapping { break } }
                    ticks = 120
                case .hop: r.brain.idleForced = true; _ = r.brain.idleStart(.bounce, r.sim); ticks = 240
                default: break
                }
                let ser = eyeGapSeries(st, ticks: ticks)
                let mg = ser.enumerated().min { $0.element.gap < $1.element.gap }!
                let mx = ser.enumerated().max { $0.element.exposed < $1.element.exposed }!
                let fr = ser.filter { $0.exposed > 0 }.count
                out += "\(l.rawValue),\(g.news.contains(l) ? "new" : "sibling"),\(m.rawValue),\(ticks),\(String(format: "%.1f", mg.element.gap)),\(mg.offset),\(mx.element.exposed),\(mx.offset),\(fr)\n"
                print("PGM eyes \(l.rawValue) \(m.rawValue): min gap \(mg.element.gap) mm @\(mg.offset), max exposed \(mx.element.exposed) @\(mx.offset), frames exposed \(fr)/\(ticks)")
                try out.write(toFile: path, atomically: true, encoding: .utf8)
                gmCleanup(st)
            }
        }
    }

    // MARK: meshes (stripe beanies, one-arm / two-arm wrist pieces)

    func testGateMotionMeshes() throws {
        let d = try gmDir()
        var out = ""
        WearBody.install(MotionRig.renderMesh)
        let navy = WearMeshes.prepare(.beanieStripeNavy, body: WearBody.shared)
        for l in [WearLook.beanieStripeNavy, .beanieStripeIce, .beanieStripeForest, .beanieStripeGold] {
            guard let p = WearMeshes.prepare(l, body: WearBody.shared), let n = navy else { out += "\(l.rawValue): no mesh\n"; continue }
            var maxD: Float = 0
            if p.rest.count == n.rest.count { for i in p.rest.indices { maxD = max(maxD, simd_distance(p.rest[i], n.rest[i])) } }
            let row = WearGenerated.rows.first { $0.look == l }
            out += "\(l.rawValue): rest vertices \(p.rest.count) (navy \(n.rest.count)), same count \(p.rest.count == n.rest.count), max rest-position difference vs navy \(maxD * 1000) mm, row vertices \(row?.vertices ?? -1) triangles \(row?.triangles ?? -1)\n"
        }
        var slot = WornSet.Slot()
        var lA = ArmFrameWorld(); lA.a = SIMD3(0.6, 0.6, 0); lA.b = SIMD3(0.9, 0.3, 0.1)
        var rA = ArmFrameWorld(); rA.a = SIMD3(-0.6, 0.6, 0); rA.b = SIMD3(-0.9, 0.3, 0.1)
        slot.arms = [rA, lA]
        for l in [WearLook.braceletLink, .watchDress, .watchSport, .wristWarmers, .wristbandsSky] {
            guard let p = WearMeshes.prepare(l, body: WearBody.shared) else { out += "\(l.rawValue): no mesh\n"; continue }
            var m = RoomMesh()
            WornSet.emitArms(p, into: &m, slot: slot, scale: 1)
            let plus = m.vertices.filter { $0.pos.x > 0 }.count, minus = m.vertices.filter { $0.pos.x < 0 }.count
            out += "\(l.rawValue): oneArm set \(WearLook.oneArm.contains(l)), per-arm vertices \(p.rest.count), emitted \(m.vertices.count) (\(Float(m.vertices.count) / Float(p.rest.count))x), on +x / index 1 arm \(plus), on the other arm \(minus)\n"
        }
        try out.write(toFile: "\(d)/meshes.txt", atomically: true, encoding: .utf8)
        print("PGM meshes\n" + out)
    }

    // MARK: pictures

    struct GMRow { var look: String, role: String, motion: String, sevTick: Int, sevMM: Float, kind: String, f: [String: String] }
    func gmReadRows(_ d: String, _ group: String) -> [GMRow] {
        guard let s = try? String(contentsOfFile: "\(d)/rows_\(group).csv", encoding: .utf8) else { return [] }
        let lines = s.split(separator: "\n").map(String.init)
        guard let hd = lines.first?.split(separator: ",", omittingEmptySubsequences: false).map(String.init) else { return [] }
        var out: [GMRow] = []
        for ln in lines.dropFirst() {
            let c = ln.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
            guard c.count == hd.count else { continue }
            var f: [String: String] = [:]; for (k, h) in hd.enumerated() { f[h] = c[k] }
            out.append(GMRow(look: f["look"]!, role: f["role"]!, motion: f["motion"]!, sevTick: Int(f["sev_tick"]!) ?? -1, sevMM: Float(f["sev_mm"]!) ?? 0, kind: f["sev_kind"]!, f: f))
        }
        return out
    }

    func gmText(_ img: UIImage, _ lines: [String]) -> UIImage {
        let fmt = UIGraphicsImageRendererFormat(); fmt.scale = 1
        let fs = max(14, img.size.width / 38)
        return UIGraphicsImageRenderer(size: img.size, format: fmt).image { _ in
            img.draw(at: .zero)
            let attrs: [NSAttributedString.Key: Any] = [.font: UIFont.boldSystemFont(ofSize: fs), .foregroundColor: UIColor.white, .backgroundColor: UIColor(white: 0, alpha: 0.7)]
            for (i, ln) in lines.enumerated() { (" " + ln + " " as NSString).draw(at: CGPoint(x: 6, y: 6 + CGFloat(i) * (fs + 6)), withAttributes: attrs) }
        }
    }

    /// Camera target / yaw for a look at a moment; `m` = the measurement there (nil = rest).
    func gmView(_ st: Stage, _ look: WearLook, _ t: GMTick?, d0: Float, atRest: Bool = false) -> CameraState {
        let r = st.rig
        let (c, fwd) = gmFacing(r)
        let right = SIMD3<Float>(fwd.z, 0, -fwd.x)
        var yaw: Float = 0.5, dist: Float = 2.4, elev: Float = 10 * .pi / 180
        var tgt = t?.centroid ?? c
        switch look.slot {
        case .face: yaw = d0 + 0.45; dist = 1.9; elev = 4 * .pi / 180
        case .head: dist = 2.7
        case .neck: dist = 2.1; elev = 8 * .pi / 180; yaw = 0.35
        case .hands:
            let fr = GameCare.armFrames(brain: r.brain, sim: r.sim)
            tgt = fr[1].b + (fr[1].a - fr[1].b) * 0.35
            dist = 1.2; yaw = 0.9; elev = 8 * .pi / 180
            // look at the wrist from the side it is on (outward from the body), turned a quarter back toward the front, so the body is not in the way
            var h = tgt - c; h.y = 0
            if simd_length(h) > 0.05 { let hh = simd_normalize(h); yaw = 0.75 * atan2f(hh.x * fwd.z - hh.z * fwd.x, simd_dot(hh, fwd)) }
        default: break
        }
        if let t, !atRest, look.slot == .head {
            // turn toward the side the worst vertex is on
            var h = t.worstPos - t.centroid; h.y = 0
            if simd_length(h) > 0.05 { let hh = simd_normalize(h); yaw = max(-1.5, min(1.5, atan2f(hh.x * fwd.z - hh.z * fwd.x, simd_dot(hh, fwd)))); if abs(yaw) < 0.3 { yaw = yaw < 0 ? -0.3 : 0.3 } }
        }
        _ = right
        return gmCamera(st, target: tgt, yaw: yaw, dist: dist, elev: elev)
    }

    /// Replays (look, motion) to `tick`, measures there and draws. tick < 0 = the rest pose.
    func gmTile(_ look: WearLook, _ m: GM, tick: Int, size: Int, d0: Float, caption: [String]) throws -> (UIImage, GMTick?) {
        let st = makeStage(0, [look.slot: look])
        var base: GMBase? = nil
        _ = gmMeasure(st, look, base: &base)
        var meas: GMTick? = nil
        var restMeas: GMTick? = nil
        if tick < 0 { restMeas = gmMeasure(st, look, base: &base) }          // (only for the framing: the piece's centre at rest)
        if tick >= 0 {
            gmRun(m, st) { t in
                if t == tick { meas = self.gmMeasure(st, look, base: &base); return false }
                return true
            }
        }
        var lines = caption
        if let x = meas { lines.append("sink_new \(gmMM(-x.sinkNew)) mm  float \(gmMM(x.floatRel)) mm  min_sd \(gmMM(x.minSd))" + (look.slot == .hands ? "  body \(gmMM(-x.bodyNew))" : "") + (look.slot == .neck ? "  arm_clear \(gmMM(x.armClear))" : "")) }
        let cam = gmView(st, look, meas ?? restMeas, d0: d0, atRest: tick < 0)
        let img = try gmDraw(st, cam: cam, size: size, masks: m == .sleep)
        let out = gmText(img, lines)
        gmCleanup(st)
        return (out, meas)
    }

    func testGateMotionPictures() throws {
        let d = try gmDir()
        let gname = gmEnv("PGM_GROUP") ?? "face"
        guard let g = gmGroup(gname) else { return XCTFail("group") }
        let rows = gmReadRows(d, gname)
        guard !rows.isEmpty else { throw XCTSkip("no rows_\(gname).csv") }
        let T = Int(gmEnv("PGM_TILE") ?? "") ?? 700
        var news = g.news
        if let only = gmEnv("PGM_ONLY")?.split(separator: ",").map(String.init) { news = news.filter { only.contains($0.rawValue) } }
        try FileManager.default.createDirectory(atPath: "\(d)/strips", withIntermediateDirectories: true)
        let st0 = makeStage(0, [.face: .wayfarerBlack]); let d0 = faceYaw(st0); gmCleanup(st0)
        var strips: [UIImage] = []
        var log = ""
        for l in news {
            let mine = rows.filter { $0.look == l.rawValue && $0.motion != "rest" }
            guard let worst = mine.max(by: { $0.sevMM < $1.sevMM }) else { continue }
            guard let m = GM(rawValue: worst.motion) else { continue }
            var tiles: [UIImage] = []
            let (restImg, _) = try gmTile(l, .rest, tick: -1, size: T, d0: d0, caption: ["\(l.rawValue)  REST"])
            tiles.append(restImg)
            let (img, meas) = try gmTile(l, m, tick: worst.sevTick, size: T, d0: d0, caption: ["\(l.rawValue)  \(worst.motion) tick \(worst.sevTick)  worst: \(worst.kind) \(String(format: "%.1f", worst.sevMM)) mm"])
            tiles.append(img)
            if let x = meas, abs(x.sev * 1000 - worst.sevMM) > 0.6 { log += "MISMATCH \(l.rawValue) \(worst.motion) tick \(worst.sevTick): table \(worst.sevMM) mm, replay \(x.sev * 1000) mm\n" }
            for s in g.sib[l] ?? [] {
                guard let sr = rows.filter({ $0.look == s.rawValue && $0.motion == worst.motion }).first else { continue }
                let (si, sm) = try gmTile(s, m, tick: sr.sevTick, size: T, d0: d0, caption: ["SIBLING \(s.rawValue)  \(worst.motion) tick \(sr.sevTick)  worst: \(sr.kind) \(String(format: "%.1f", sr.sevMM)) mm"])
                tiles.append(si)
                if let x = sm, abs(x.sev * 1000 - sr.sevMM) > 0.6 { log += "MISMATCH sibling \(s.rawValue) \(worst.motion) tick \(sr.sevTick): table \(sr.sevMM) mm, replay \(x.sev * 1000) mm\n" }
            }
            let strip = sheet(tiles, cols: tiles.count, header: "\(l.title) (\(l.rawValue)): worst motion \(worst.motion), tick \(worst.sevTick), \(worst.kind) \(String(format: "%.1f", worst.sevMM)) mm - rest | piece worst | sibling worst (tile \(T) px)")
            try write(strip, "\(d)/strips/strip_\(l.rawValue).png")
            strips.append(strip)
            print("PGM picture \(l.rawValue) \(worst.motion) tick \(worst.sevTick)")
        }
        // contact sheets: strips stacked, each sheet at most ~3000 px on its longest side (strips scaled to fit)
        guard let first = strips.first else { return }
        let perSheet = max(1, Int(2900 / (first.size.height * 3000 / first.size.width)))
        var n = 0
        for chunk in stride(from: 0, to: strips.count, by: perSheet) {
            let part = Array(strips[chunk..<min(strips.count, chunk + perSheet)])
            let scale = min(1, 3000 / part.map(\.size.width).max()!)
            let W = part.map(\.size.width).max()! * scale
            let H = part.reduce(0) { $0 + $1.size.height } * scale
            let fmt = UIGraphicsImageRendererFormat(); fmt.scale = 1
            let img = UIGraphicsImageRenderer(size: CGSize(width: W, height: H), format: fmt).image { _ in
                var y: CGFloat = 0
                for s in part { s.draw(in: CGRect(x: 0, y: y, width: s.size.width * scale, height: s.size.height * scale)); y += s.size.height * scale }
            }
            try write(img, "\(d)/sheet_\(gname)\(n == 0 ? "" : "_\(n + 1)").png")
            n += 1
        }
        try log.write(toFile: "\(d)/replay_check_\(gname).txt", atomically: true, encoding: .utf8)
        print("PGM sheets \(n), replay log:\n\(log)")
    }
}
