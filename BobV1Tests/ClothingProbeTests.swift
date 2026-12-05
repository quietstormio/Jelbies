//
//  ClothingProbeTests.swift  (clothing-probe-r1, MEASURE ONLY)
//  Shoes in motion, measured like the phone runs. Does nothing unless CLOTHPROBE_DIR is set (TEST_RUNNER_CLOTHPROBE_DIR=<dir> on xcodebuild), so it is inert in every normal run.
//
//  For every feet look (WearLook.shoes) x character x move (OnePieceInvariantTests.jobs() + race / show walk / hurdle) x pacing (fixed 60 fps, fixed 30 fps, uneven 1/20...1/45 s seeded) the
//  rig is ticked in the STAGE's own frame order (MelonController.pacedDt, SmoothDraw.maxSteps, at most that many 1/60 steps, refitBeans only when a step ran, skin every frame, the shoe mesh rebuilt
//  ONLY on a frame that ran a step: `if game, steppedThisFrame { refreshShoes }`), and per frame each displayed shoe is compared with the foot as DRAWN (the dyn buffer after that frame's skin pass):
//    off    shoe offset from its foot in the foot's own frame (3 landmark vertices), minus the same offset at rest (cm; 1 world unit = 1 m like the other wear tests)
//    pop    frame-to-frame change of that offset (cm)
//    rot    angle between the principal axes of shoe and foot, minus the rest angle (degrees)
//    solein how far the shoe's lowest vertex is under the floor (cm); soleup how far above the floor while the foot's own sole is planted (cm)
//    poke   bean vertices of the sole / closed toe the shoe does not cover (ray along the bean normal, every 6th frame)
//    shrunk frames where the shoe is drawn at under half the foot's size (the leg-fix poof of the spin moves) ; skipped frames with no beans / no shoe
//    stale  frames that ran no step in which the drawn foot moved (the shoe was not rebuilt)
//  and the bare foot's own numbers (foot jump per frame, how far its sole is under the floor) for the "is it the foot's own motion" comparison.
//
//  Env: CLOTHPROBE_DIR (required) CLOTHPROBE_CHARS="0,1,2,3,4" CLOTHPROBE_ONLY="walk,hop" (job name contains) CLOTHPROBE_PACINGS="60,30,uneven" CLOTHPROBE_LOOKS="all"|"sneakerMint,clogsComfy"
//       CLOTHPROBE_LOOKS_OTHER (looks for characters other than 0; default sneakerMint,rainBoots,clogsComfy) CLOTHPROBE_TAG (output suffix)
//

import XCTest
import simd
@testable import BobV1

@MainActor
final class ClothingProbeTests: XCTestCase {
    nonisolated(unsafe) static var keep: [AnyObject] = []
    static func env(_ k: String) -> String? { ProcessInfo.processInfo.environment[k].flatMap { $0.isEmpty ? nil : $0 } }

    enum Pace: String { case p60 = "60", p30 = "30", uneven = "uneven", p120 = "120" }          // (p120: the ProMotion rate; every other frame runs no step)

    struct SplitMix { var s: UInt64
        mutating func next() -> UInt64 { s &+= 0x9E3779B97F4A7C15; var z = s; z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; z = (z ^ (z >> 27)) &* 0x94D049BB133111EB; return z ^ (z >> 31) }
        mutating func unit() -> Float { Float(next() >> 40) / Float(1 << 24) }
    }

    // MARK: geometry helpers

    struct Frame3 { var o: SIMD3<Float>; var f: SIMD3<Float>; var u: SIMD3<Float>; var r: SIMD3<Float> }
    static let hipI = FootBean.vertexCount - 1
    static let toeI: Int = FootBean.localF.indices.max { FootBean.localF[$0].z < FootBean.localF[$1].z } ?? 0
    static func frameOf(_ w: [SIMD3<Float>]) -> Frame3 {
        let sole = w[0], hip = w[hipI], toe = w[toeI]
        let u = simd_normalize(hip - sole)
        var f = (toe - sole) - u * simd_dot(toe - sole, u)
        f = simd_length(f) > 1e-6 ? simd_normalize(f) : SIMD3(0, 0, 1)
        return Frame3(o: sole, f: f, u: u, r: simd_cross(u, f))
    }
    static func local(_ p: SIMD3<Float>, _ F: Frame3) -> SIMD3<Float> { let d = p - F.o; return SIMD3(simd_dot(d, F.f), simd_dot(d, F.u), simd_dot(d, F.r)) }
    static func centroid(_ v: [SIMD3<Float>]) -> SIMD3<Float> { v.reduce(.zero, +) / Float(max(v.count, 1)) }
    /// Principal axis of a point cloud (power iteration on the covariance).
    static func axis(_ v: [SIMD3<Float>], stride: Int = 1) -> SIMD3<Float> {
        var c = SIMD3<Float>.zero, n: Float = 0
        var i = 0; while i < v.count { c += v[i]; n += 1; i += stride }
        c /= max(n, 1)
        var m = simd_float3x3()
        i = 0; while i < v.count { let d = v[i] - c; m += simd_float3x3(columns: (d * d.x, d * d.y, d * d.z)); i += stride }
        var a = SIMD3<Float>(0.3, 0.2, 1)
        for _ in 0..<10 { a = m * a; let l = simd_length(a); if l < 1e-12 { break }; a /= l }
        return a
    }
    /// Rotation angle (deg) between the rest shoe (in the rest foot's frame) and the current shoe (in the current foot's frame), by vertex index (the builder's topology never changes): polar decomposition of the cross-covariance.
    static func relRotation(rest: Rest, now v: [SIMD3<Float>], frame F: Frame3) -> Float {
        guard v.count > (rest.idx.last ?? 0) else { return 0 }
        let cur = rest.idx.map { local(v[$0], F) }
        let c0 = centroid(rest.pts), c1 = centroid(cur)
        var H = simd_float3x3()
        for k in cur.indices { let a = rest.pts[k] - c0, b = cur[k] - c1; H += simd_float3x3(columns: (a * b.x, a * b.y, a * b.z)) }          // H = sum a b^T (columns: a * b_j)
        // R maximising sum b . (R a): polar factor of M = sum b a^T = H^T
        var R = H.transpose
        if abs(R.determinant) < 1e-12 { return 0 }
        for _ in 0..<12 { R = (R + R.inverse.transpose) * 0.5 }
        let tr = R[0][0] + R[1][1] + R[2][2]
        return acosf(min(1, max(-1, (tr - 1) / 2))) * 180 / .pi
    }
    static func angleDeg(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float { acosf(min(1, abs(simd_dot(a, b)))) * 180 / .pi }
    static func verts(_ m: RoomMesh) -> [SIMD3<Float>] { m.vertices.map { SIMD3($0.pos.x, $0.pos.y, $0.pos.z) } }

    /// The look's shoe built on `bean` exactly as GameCare.shoeFrame builds it (the same call, gpuPaint on).
    static func build(_ look: WearLook, bean: [SIMD3<Float>], floorY: Float, side: Int) -> RoomMesh {
        let sub = RoomMeshBuilder(); sub.material = .plain
        ShoeModel.buildShell(look, bean: bean, floorY: floorY, body: SIMD3(0.35, 0.5, 0.9), time: 0, gpuPaint: true, side: side, into: sub)
        return sub.mesh
    }
    static let open: Set<WearLook> = [.sneakerSun, .balletPink, .clogsComfy]

    struct Rest { var off: SIMD3<Float>; var pts: [SIMD3<Float>]; var idx: [Int]; var soleBelowBean: Float }
    nonisolated(unsafe) static var restCache: [String: Rest] = [:]
    static func rest(_ look: WearLook, side: Int) -> Rest {
        let key = "\(look.rawValue)\(side)"
        if let r = restCache[key] { return r }
        let bean = FootBean.localF
        let m = build(look, bean: bean, floorY: -10, side: side)
        let v = verts(m), F = frameOf(bean)
        let step = max(1, v.count / 300)
        let idx = Array(stride(from: 0, to: v.count, by: step))
        let pts = idx.map { local(v[$0], F) }
        let r = Rest(off: local(centroid(v), F) - local(centroid(bean), F), pts: pts, idx: idx, soleBelowBean: (bean.map(\.y).min()! - v.map(\.y).min()!) * 100)
        restCache[key] = r; return r
    }

    // MARK: aggregation

    struct Agg {
        var frames = 0, popFrames = 0, popWithFootJump = 0, offFrames = 0, rotFrames = 0, soleInFrames = 0, soleUpFrames = 0, pokeFrames = 0, shrunk = 0, skipped = 0, stale = 0, noStepFrames = 0
        var maxOff: Float = 0, maxPop: Float = 0, maxRot: Float = 0, maxSoleIn: Float = 0, maxSoleUp: Float = 0, maxPoke = 0, maxStale: Float = 0
        var atOff = -1, atPop = -1, atRot = -1, atIn = -1, atUp = -1, atPoke = -1, atShrunk = -1, atSkipped = -1, atStale = -1
        var footJumpMax: Float = 0, footInMax: Float = 0, minScale: Float = 9
    }

    // MARK: moves

    static func extraJobs() -> [OnePieceInvariantTests.Job] {
        typealias SC = LegsDrawnAuditTests.Scenario
        var out: [OnePieceInvariantTests.Job] = []
        let all = Array(0..<OnePieceInvariantTests.characters.count)
        var k = 0, vt: Float = 0
        out.append(.init(name: "race run + hurdle", sc: SC(name: "race run + hurdle", game: true, seconds: 8, setup: { r, _ in
            k = 0; vt = 0
            r.brain.startRace(sim: r.sim, skinner: r.skinner, heading: 0, laneX: r.root.x)
            return true
        }, each: { r in
            vt += r.sim.stepDt
            if r.brain.race.pendingFoot == nil, !r.brain.feet.active { r.brain.raceCommit(foot: k % 2, stride: 0.34, rate: 3.6); k += 1 }
            if abs(vt - 4.0) < 0.009 { r.brain.raceJump(r.sim) }
        }), chars: all))
        out.append(.init(name: "show stage walk", sc: SC(name: "show stage walk", game: true, seconds: 6, setup: { r, _ in r.brain.requestNow(.come(to: SIMD2(1.1, 0.75))); return true }), chars: all))
        out.append(.init(name: "turn in place 180", sc: SC(name: "turn in place 180", game: true, seconds: 3.5, setup: { r, _ in r.brain.startTurn(to: r.poseYaw + 3.0, sim: r.sim); return true }), chars: all))
        out.append(.init(name: "standing idle", sc: SC(name: "standing idle", game: true, seconds: 4, setup: { _, _ in true }), chars: all))
        return out
    }

    // MARK: the run

    static func run(job: OnePieceInvariantTests.Job, char: Int, shoes: Bool, looks: [WearLook], pace: Pace, seed: UInt64,
                    into agg: inout [String: Agg], trace: String?) -> Bool {
        _ = OnePieceInvariantTests.configured
        DecorField.shared.clear(); DecorField.shared.toys = ToyBook()
        let sc = job.sc
        let r = MotionRig(game: sc.game, settle: 0.5)
        keep.append(r); defer { keep.removeAll(); DecorField.shared.clear() }
        r.renderSamples = false
        let feature = OnePieceInvariantTests.characters[char].1
        r.brain.feature = feature
        r.brain.species = OnePieceInvariantTests.speciesIDs[char]
        r.skinner.configureTail(MotionRig.renderMesh); r.skinner.tailOn = feature == .spines; r.brain.skinnerRef = r.skinner
        r.brain.shoesWorn = shoes
        r.skinner.legBlendShoes = shoes
        r.brain.seed = 5 + seed
        guard sc.setup(r, seed) else { return false }
        let stepDt = r.sim.stepDt
        var rng = SplitMix(s: 0xC10741 &+ seed &* 7919 &+ UInt64(char) * 104729)
        var acc: Float = 0, t: Float = 0, frame = 0
        let fps = pace == .p30 ? 30 : pace == .p120 ? 120 : 60
        // displayed shoes: built on a stepped frame, kept on the others (as the room's uploaded shoe buffer is)
        var shown: [WearLook: [RoomMesh]] = [:]
        var prevOff: [String: SIMD3<Float>] = [:]
        var prevBeanC: [SIMD3<Float>] = [.zero, .zero], prevDrawn: [[SIMD3<Float>]] = [], builtFrom: [[SIMD3<Float>]] = []
        var traceLines: [String] = []
        let floor = r.sim.floorY
        while t < sc.seconds && frame < Int(sc.seconds * 130) + 600 {
            let raw: Float
            switch pace { case .p60: raw = 1.0 / 60; case .p30: raw = 1.0 / 30; case .p120: raw = 1.0 / 120; case .uneven: raw = 1.0 / 45 + (1.0 / 20 - 1.0 / 45) * rng.unit() }
            let dt = pace == .uneven ? min(raw, 0.1) : MelonController.pacedDt(Double(raw), fps: fps)
            acc += dt
            var steps = 0
            let maxSteps = SmoothDraw.maxSteps(base: 2, dt: dt, fps: fps, stepDt: stepDt, cpuMs: 0)
            while acc >= stepDt - 1e-6 && steps < maxSteps {
                r.brain.tick(sim: r.sim, skinner: r.skinner, dt: stepDt, touched: false)
                r.skinner.jelly.tick(brain: r.brain, sim: r.sim, dt: stepDt)
                sc.each?(r)
                if sc.decor { DecorField.shared.tick(dt: stepDt) }
                r.sim.step(); r.t += stepDt; t += stepDt
                acc -= stepDt; steps += 1
            }
            if steps == maxSteps { acc = min(acc, stepDt) }
            if steps > 0 { r.brain.refitBeans(r.sim, r.skinner) }
            r.skinner.tickBlink(dt: dt)
            r.render()
            frame += 1
            if sc.stopWhenDone, t > 0.5, r.brain.idleState.kind == nil { break }
            // the foot as drawn
            guard r.skinner.beansActive, r.skinner.beanFirst.count == 2 else {
                if shoes { for l in looks { agg[l.rawValue, default: Agg()].skipped += 1 } }
                continue
            }
            var drawn: [[SIMD3<Float>]] = [[], []]
            for s in 0..<2 { let f = r.skinner.beanFirst[s]; drawn[s] = (0..<FootBean.vertexCount).map { i in let o = 6 * (f + i); return SIMD3(r.dyn[o], r.dyn[o + 1], r.dyn[o + 2]) } }
            let footC = drawn.map(centroid)
            var footJump: Float = 0
            if prevDrawn.count == 2 { for s in 0..<2 { footJump = max(footJump, simd_distance(footC[s], prevBeanC[s])) } }
            let footIn = max(0, floor - (drawn.map { $0.map(\.y).min()! }.min()!))
            if !shoes {
                var a = agg["bare", default: Agg()]
                a.frames += 1; a.footJumpMax = max(a.footJumpMax, footJump * 100); a.footInMax = max(a.footInMax, footIn * 100)
                if footJump * 100 > a.footJumpMax - 1e-6 { a.atPop = frame }
                if footIn * 100 >= a.footInMax - 1e-6 { a.atIn = frame }
                agg["bare"] = a
                prevBeanC = footC; prevDrawn = drawn
                continue
            }
            // the shoe refresh runs only when a step ran (or the first time)
            let built = r.dyn.withUnsafeBufferPointer { q in GameCare.footBeans(brain: r.brain, sim: r.sim, skinner: r.skinner, drawn: q.baseAddress) }
            if steps > 0 || shown.isEmpty {
                guard let w = built else { for l in looks { agg[l.rawValue, default: Agg()].skipped += 1 }; continue }
                for l in looks { shown[l] = (0..<2).map { build(l, bean: w[$0], floorY: floor, side: $0) } }
                builtFrom = w
            }
            // how far the shoe on screen is from the foot on screen when no step ran (the shoe was not rebuilt this frame)
            var stale: Float = 0
            if builtFrom.count == 2 { for s in 0..<2 { for i in stride(from: 0, to: FootBean.vertexCount, by: 6) { stale = max(stale, simd_distance(builtFrom[s][i], drawn[s][i])) } } }
            // the size of the foot as drawn against the shoe's builder input (the leg-fix poof)
            var scale: Float = 1
            if let w = built { let a = (w[0].map(\.y).max()! - w[0].map(\.y).min()!), b = (drawn[0].map(\.y).max()! - drawn[0].map(\.y).min()!); scale = b > 1e-4 ? a / b : 1 }
            for l in looks {
                guard let pair = shown[l] else { continue }
                var a = agg[l.rawValue, default: Agg()]
                a.frames += 1
                if steps == 0 { a.noStepFrames += 1 }
                a.footJumpMax = max(a.footJumpMax, footJump * 100); a.footInMax = max(a.footInMax, footIn * 100)
                if steps == 0 && stale * 100 > 0.5 { a.stale += 1; if stale * 100 > a.maxStale { a.maxStale = stale * 100; a.atStale = frame } }
                if scale < 0.5 { a.shrunk += 1; if a.atShrunk < 0 { a.atShrunk = frame } }
                a.minScale = min(a.minScale, scale)
                for s in 0..<2 {
                    let v = verts(pair[s])
                    if v.isEmpty { a.skipped += 1; if a.atSkipped < 0 { a.atSkipped = frame }; continue }
                    let F = frameOf(drawn[s])
                    let rs = rest(l, side: s)
                    let off = (local(centroid(v), F) - local(footC[s], F)) - rs.off
                    let offCm = simd_length(off) * 100
                    let key = "\(l.rawValue)\(s)"
                    var popCm: Float = 0
                    if let p = prevOff[key] { popCm = simd_length(off - p) * 100 }
                    prevOff[key] = off
                    let rot = relRotation(rest: rs, now: v, frame: F)
                    let soleMin = v.map(\.y).min()!, footMin = drawn[s].map(\.y).min()!
                    let solein = max(0, floor - soleMin) * 100
                    let planted = footMin - floor < 0.004
                    let soleup = planted ? max(0, soleMin - floor) * 100 : 0
                    a.maxOff = max(a.maxOff, offCm); if offCm > 1 { a.offFrames += 1 }
                    if offCm >= a.maxOff - 1e-6 { a.atOff = frame }
                    if popCm > 0.5 { a.popFrames += 1; if footJump * 100 > 0.5 { a.popWithFootJump += 1 } }
                    if popCm > a.maxPop { a.maxPop = popCm; a.atPop = frame }
                    if rot > 10 { a.rotFrames += 1 }
                    if rot > a.maxRot { a.maxRot = rot; a.atRot = frame }
                    if solein > 0.5 { a.soleInFrames += 1 }
                    if solein > a.maxSoleIn { a.maxSoleIn = solein; a.atIn = frame }
                    if soleup > 1 { a.soleUpFrames += 1 }
                    if soleup > a.maxSoleUp { a.maxSoleUp = soleup; a.atUp = frame }
                    if frame % 6 == 0, scale > 0.9 {
                        let n = ShoeModel.normals(drawn[s]), isOpen = open.contains(l)
                        var bad = 0, checked = 0
                        for i in 0..<FootBean.vertexCount {
                            let st = FootBean.localF[i]
                            let sole = st.y < 0.03, toe = !isOpen && st.z > 0.07 && st.y < 0.10
                            guard (sole || toe), i % 3 == 0 else { continue }
                            checked += 1
                            if !ShoeTests.covered(drawn[s][i] - n[i] * 0.0005, n[i], v, pair[s].indices) { bad += 1 }
                            if checked > 60 { break }
                        }
                        if bad > 0 { a.pokeFrames += 1 }
                        if bad > a.maxPoke { a.maxPoke = bad; a.atPoke = frame }
                    }
                    if let tr = trace, tr == l.rawValue {
                        traceLines.append(String(format: "%d,%d,%d,%d,%.3f,%.3f,%.2f,%.3f,%.3f,%.3f,%.3f,%.3f", frame, s, steps, planted ? 1 : 0, offCm, popCm, rot, solein, soleup, footJump * 100, stale * 100, scale))
                    }
                }
                agg[l.rawValue] = a
            }
            prevBeanC = footC; prevDrawn = drawn
        }
        if let tr = trace, !traceLines.isEmpty, let d = env("CLOTHPROBE_DIR") {
            let name = "trace_\(tr)_c\(char)_\(job.name.replacingOccurrences(of: " ", with: "_"))_\(pace.rawValue).csv"
            try? ("frame,side,steps,planted,off_cm,pop_cm,rot_deg,solein_cm,soleup_cm,footjump_cm,stale_cm,scale\n" + traceLines.joined(separator: "\n")).write(toFile: d + "/" + name, atomically: true, encoding: .utf8)
        }
        return true
    }

    func testShoesInMotion() throws {
        guard let dir = Self.env("CLOTHPROBE_DIR") else { throw XCTSkip("CLOTHPROBE_DIR not set") }
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        _ = OnePieceInvariantTests.configured
        ToyTuning.settle = 0; defer { ToyTuning.settle = 5; DecorField.shared.clear() }
        GameCamera.configureRoom(count: 3, option: .A, wide: 2); _ = GameCamera.camera(aspect: 603.0 / 1311.0)
        defer { GameCamera.configureRoom(count: 1); _ = GameCamera.camera(aspect: 440.0 / 956.0) }
        let chars = Self.env("CLOTHPROBE_CHARS")?.split(separator: ",").compactMap { Int($0) } ?? [0, 1, 2, 3, 4]
        let paces: [Pace] = (Self.env("CLOTHPROBE_PACINGS") ?? "60,30,uneven").split(separator: ",").compactMap { Pace(rawValue: String($0)) }
        let only = (Self.env("CLOTHPROBE_ONLY") ?? "").split(separator: ",").map(String.init)
        let allLooks = WearLook.shoes
        func looks(_ spec: String?, fallback: [WearLook]) -> [WearLook] {
            guard let s = spec else { return fallback }
            if s == "all" { return allLooks }
            let names = s.split(separator: ",").map(String.init)
            return allLooks.filter { names.contains($0.rawValue) }
        }
        let looksMain = looks(Self.env("CLOTHPROBE_LOOKS"), fallback: allLooks)
        let looksOther = looks(Self.env("CLOTHPROBE_LOOKS_OTHER"), fallback: allLooks.filter { [.sneakerMint, .rainBoots, .clogsComfy].contains($0) })
        let trace = Self.env("CLOTHPROBE_TRACE")
        var jobs = OnePieceInvariantTests.jobs() + Self.extraJobs()
        if !only.isEmpty { jobs = jobs.filter { j in only.contains { j.name.contains($0) || j.sc.name.contains($0) } } }
        // CLOTHPROBE_SHARD="i/n": every n-th job from i (two processes split one sweep); CLOTHPROBE_PACINGS_OTHER: the pacings for characters other than 0 (default = CLOTHPROBE_PACINGS)
        if let sh = Self.env("CLOTHPROBE_SHARD")?.split(separator: "/").compactMap({ Int($0) }), sh.count == 2, sh[1] > 0 { jobs = jobs.enumerated().filter { $0.offset % sh[1] == sh[0] }.map { $0.element } }
        let pacesOther: [Pace] = Self.env("CLOTHPROBE_PACINGS_OTHER").map { $0.split(separator: ",").compactMap { Pace(rawValue: String($0)) } } ?? paces
        var rows = ["look,char,move,pacing,frames,noStepFrames,maxOff_cm,offFrames>1,maxPop_cm,popFrames>0.5,popFramesFootAlsoJumped,maxRot_deg,rotFrames>10,maxSoleIn_cm,soleInFrames>0.5,maxSoleUp_cm,soleUpFrames>1,pokeFramesSampled,maxPokeVerts,shrunkFrames,skipped,staleFrames,maxStale_cm,minScale,footJumpMax_cm,footInFloorMax_cm,at(off pop rot in up poke shrunk stale)"]
        let t0 = Date()
        var done = 0
        for (ji, job) in jobs.enumerated() {
            for c in chars where job.chars.contains(c) {
                for p in (c == 0 ? paces : pacesOther) {
                    var agg: [String: Agg] = [:]
                    let seed: UInt64 = 1
                    let ok = Self.run(job: job, char: c, shoes: true, looks: c == 0 ? looksMain : looksOther, pace: p, seed: seed, into: &agg, trace: trace)
                    if !ok { continue }
                    _ = Self.run(job: job, char: c, shoes: false, looks: [], pace: p, seed: seed, into: &agg, trace: nil)
                    let bare = agg["bare"] ?? Agg()
                    for (k, a) in agg.sorted(by: { $0.key < $1.key }) where k != "bare" {
                        rows.append(String(format: "%@,%d,%@,%@,%d,%d,%.2f,%d,%.2f,%d,%d,%.1f,%d,%.2f,%d,%.2f,%d,%d,%d,%d,%d,%d,%.2f,%.2f,%.2f,%.2f,%d %d %d %d %d %d %d %d",
                                          k, c, job.name.replacingOccurrences(of: ",", with: ";"), p.rawValue, a.frames, a.noStepFrames, a.maxOff, a.offFrames, a.maxPop, a.popFrames, a.popWithFootJump, a.maxRot, a.rotFrames,
                                          a.maxSoleIn, a.soleInFrames, a.maxSoleUp, a.soleUpFrames, a.pokeFrames, a.maxPoke, a.shrunk, a.skipped, a.stale, a.maxStale, a.minScale, bare.footJumpMax, bare.footInMax,
                                          a.atOff, a.atPop, a.atRot, a.atIn, a.atUp, a.atPoke, a.atShrunk, a.atStale))
                    }
                    done += 1
                }
            }
            print("CLOTHPROBE PROGRESS move \(ji + 1)/\(jobs.count) '\(job.name)' runs \(done) t=\(Int(Date().timeIntervalSince(t0))) s"); fflush(stdout)
        }
        let tag = Self.env("CLOTHPROBE_TAG") ?? "all"
        var restRows = ["look,side,rest_sole_below_bean_cm,verts"]
        for l in allLooks { for sd in 0..<2 { let rr = Self.rest(l, side: sd); restRows.append("\(l.rawValue),\(sd),\(String(format: "%.2f", rr.soleBelowBean)),\(Self.verts(Self.build(l, bean: FootBean.localF, floorY: -10, side: sd)).count)") } }
        try restRows.joined(separator: "\n").write(toFile: dir + "/shoes_rest.csv", atomically: true, encoding: .utf8)
        try rows.joined(separator: "\n").write(toFile: dir + "/shoes_\(tag).csv", atomically: true, encoding: .utf8)
        print("CLOTHPROBE DONE rows \(rows.count - 1)")
    }

    // MARK: Part A helpers: which piece fails HoldWear, and which neck / body pieces tuck Teddy's pom

    func testHoldWearPerPiece() throws {
        guard let dir = Self.env("CLOTHPROBE_DIR") else { throw XCTSkip("CLOTHPROBE_DIR not set") }
        GameCamera.configureRoom(count: 3, option: .A, wide: 2); _ = GameCamera.camera(aspect: 603.0 / 1311.0); DayClock.shared.forcedHour = 12
        defer { GameCamera.configureRoom(count: 1); _ = GameCamera.camera(aspect: 440.0 / 956.0) }
        var rows = ["species,trick,hat_partyHat_maxOff,hat_at_frame,chain_diamondJ_maxOff,chain_at_frame,feetLeftMax,frames"]
        for id in [0, 1] {
            for trick in [VoiceTrick.sit, .superSpring, .corkscrew, .jacks, .hop] {
                let sc = HoldWearTests.Scene(species: id)
                let brain = sc.r.rig.brain
                brain.idleForced = true; brain.commanded = true; brain.idleState.trickFailNext = false
                guard let k = VoiceCoordinator.idleKind(for: trick), brain.idleStart(k, sc.r.rig.sim) else { continue }
                sc.probe = TouchFeetTests.Probe(sc.r)
                var seen = false, n = 0, kk = 0
                var worst: [Float] = [0, 0], at = [0, 0], feet: Float = 0
                while kk < 60 * 14 {
                    sc.step(touched: false)
                    let active = brain.idleState.kind != nil
                    if active { seen = true }
                    if seen && !active && kk > 30 { break }
                    if kk % 4 == 0 && seen {
                        let smp = sc.sample("trick")
                        for i in 0..<2 where smp.drawn[i] && smp.offset[i] > worst[i] { worst[i] = smp.offset[i]; at[i] = kk }
                        feet = max(feet, smp.feetLeft); n += 1
                    }
                    kk += 1
                }
                rows.append("\(id),\(trick.title),\(String(format: "%.3f", worst[0])),\(at[0]),\(String(format: "%.3f", worst[1])),\(at[1]),\(String(format: "%.3f", feet)),\(n)")
            }
        }
        try rows.joined(separator: "\n").write(toFile: dir + "/holdwear_per_piece.csv", atomically: true, encoding: .utf8)
    }

    func testTeddyPomByPiece() throws {
        guard let dir = Self.env("CLOTHPROBE_DIR") else { throw XCTSkip("CLOTHPROBE_DIR not set") }
        TeddyFit.clearCache()
        var rows = ["look,slot,art,teddy_pom_hidden,ears_hidden"]
        for l in WearLook.pieces where !WearLook.unlisted.contains(l) {
            let r = TeddyFit.solve(worn: [l.art])
            rows.append("\(l.rawValue),\(l.slot.rawValue),\(l.art),\(r.pomHidden),\(r.earsHidden)")
        }
        try rows.joined(separator: "\n").write(toFile: dir + "/teddy_pom_by_piece.csv", atomically: true, encoding: .utf8)
    }

    /// Does the shoe on screen (`shoeLook(for:)`) agree with the flag that keeps the beans out for good (`syncPerks`'s `shod`) through a race's departure and track phases? A disagreement is a frame
    /// with a shoe and no beans (or beans and no shoe).
    func testShoePredicatesAgreeThroughTheRace() throws {
        guard let dir = Self.env("CLOTHPROBE_DIR") else { throw XCTSkip("CLOTHPROBE_DIR not set") }
        let sm = MotionRig.simMesh, rm = MotionRig.renderMesh
        let emb = embed(simRest: sm.rest, tets: sm.tets, verts: rm.rest)
        let care = GameCare(jellyCount: 3, persistent: false)
        let spots = JellyRoster.spawnSpots(count: 3)
        let actors: [JellyActor] = (0..<3).map {
            let a = JellyActor(id: $0, name: JellyRoster.names[$0], simMesh: sm, renderMesh: rm, embedding: emb, appearance: .berry, firmness: 0.95, damping: 0.45, spawn: spots[$0])
            a.profile = care.jelly($0); a.care = care
            let b = BlobBrain.forGame(); b.attach(renderMesh: rm, synchronous: true); b.autonomy = false; b.steerID = $0
            care.wireWorld(b, isBob: $0 == 0); a.brain = b
            return a
        }
        Self.keep += actors; Self.keep.append(care)
        care.store.grant("shoe-mint"); care.store.grant("shoe-glitter"); care.store.grant("shoe-sun")
        care.store.wear(.sneakerMint, on: 0); care.store.wear(.glitterShoes, on: 1); care.store.wear(.sneakerSun, on: 2)
        var rows = ["phase,actor,shoeLook,shod_flag_after_syncPerks,agree"]
        func snap(_ phase: String) {
            for a in actors {
                care.syncPerks(id: a.id, brain: a.brain!)
                let look = care.shoeLook(for: a) != nil, shod = a.brain!.shoesWorn
                rows.append("\(phase),\(a.id),\(look),\(shod),\(look == shod)")
            }
        }
        snap("idle in the room")
        care.race.begin(playerID: 0, name: "Bob", player: RacerStats(waddle: 0.5, focus: 0.5), playerTint: JellyRoster.tint(0), rivalCount: 2, seed: 3)
        snap("race.active, onTrack empty (before the swap)")
        care.raceBook.racers = [0, 1, 2]; care.raceBook.onTrack = Set([0, 1, 2])
        snap("race.active, racers on the track")
        care.raceBook.onTrack = []
        snap("race.active, track left, race not yet ended")
        care.race.abort(); care.raceBook.racers = []
        snap("race ended")
        try rows.joined(separator: "\n").write(toFile: dir + "/shoe_predicates.csv", atomically: true, encoding: .utf8)
    }
}
