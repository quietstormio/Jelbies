//
//  WearPerfIdentityTests.swift
//  perf-wear-r1. Not a regression test: when WEARPERF_OUT is set (TEST_RUNNER_WEARPERF_OUT=<dir>) it
//   - testDump: dresses all 7 bodies in four wide outfits, runs six poses (rest, walk, sit, spring, jacks, hop), and writes one line per sampled tick to <dir>/manifest_<tag>.txt with the
//     FNV-1a hash of the emitted wear mesh (opaque + translucent vertices and indices + bounds, i.e. BYTE identity) and which paths the frame took. Two manifests (base / branch) must be
//     identical line for line. Run with TEST_RUNNER_SWIFT_DETERMINISTIC_HASHING=1 (the piece order in a frame follows a Dictionary).
//   - testTimings: median time per WornSet.frame per body, HeadFit.carry and WearLevel.skinRadii alone, and the malloc counts around each, written to <dir>/timing_<tag>.txt.
//  It touches only API that exists on base and on the branch, so the same file runs on both.
//

import XCTest
import simd
import Darwin
@testable import BobV1

nonisolated enum PerfAllocCounter {
    typealias Logger = @convention(c) (UInt32, UInt, UInt, UInt, UInt, UInt32) -> Void
    nonisolated(unsafe) static var count = 0
    nonisolated(unsafe) static var bytes = 0
    nonisolated(unsafe) static var armed = false
    nonisolated(unsafe) static var thread: UInt32 = 0
    static func install() -> Bool {
        guard let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "malloc_logger") else { return false }
        let p = sym.assumingMemoryBound(to: Logger?.self)
        p.pointee = { type, _, a2, _, _, _ in
            if PerfAllocCounter.armed, type & 2 != 0, pthread_mach_thread_np(pthread_self()) == PerfAllocCounter.thread { PerfAllocCounter.count += 1; PerfAllocCounter.bytes += Int(a2) }
        }
        return true
    }
    static func measure(_ body: () -> Void) -> (count: Int, bytes: Int) {
        thread = pthread_mach_thread_np(pthread_self()); count = 0; bytes = 0; armed = true
        body()
        armed = false
        return (count, bytes)
    }
}

@MainActor
final class WearPerfIdentityTests: XCTestCase {
    typealias Outfit = [WearSlot: WearLook]
    static let bodyNames = ["Bob", "Pip", "Moss", "Lavender", "Teddy", "Pearl", "Panda"]
    nonisolated(unsafe) static var keep: [AnyObject] = []
    /// Wide mixes: a stretch-follow hat + plain glasses + levelled bandana + shoes (+ cape, wristbands); a crown-fit cap + aviator goggles (seated over the cap) + the tilted Diamond J + backpack;
    /// ears + shades + scarf + bib; a bow + monocle + medal + sash; a crown + heart shades + mint bandana + bag; a visor + cat-eye + bow tie + patch.
    static let outfits: [(String, Outfit)] = [
        ("A_tophat_round_bandana_shoes", [.head: .tophat, .face: .glassesRound, .neck: .bandanaCoral, .feet: .sneakerMint, .body: .capeHero, .hands: .wristbandsSky]),
        ("B_cap_aviator_diamondJ_pack", [.head: .capTeamPink, .face: .gogglesAviator, .neck: .diamondJ, .body: .backpackSky, .feet: .rainBoots]),
        ("C_ears_shades_scarf_bib", [.head: .catEars, .face: .sunglassesStar, .neck: .scarfCosy, .body: .bibPink]),
        ("D_bow_monocle_medal_sash", [.head: .hairBow, .face: .monocleGold, .neck: .medalGold, .body: .sashSky, .hands: .wristbandsSky]),
        ("E_crown_heart_bandana_bag", [.head: .crownGold, .face: .heartShades, .neck: .bandanaMint, .body: .bagCrossbody]),
        ("F_visor_cateye_bowtie_patch", [.head: .visorTennis, .face: .catEyeShades, .neck: .bowtiePink, .body: .heroPatch]),
        ("G_pirate_aviator_silk_cape", [.head: .pirateHat, .face: .gogglesAviator, .neck: .scarfSilk, .body: .capeHero]),
    ]

    override func setUp() { GameCamera.configureRoom(count: 3, option: .A, wide: 2); _ = GameCamera.camera(aspect: 1) }
    override func tearDown() { GameCamera.configureRoom(count: 1); _ = GameCamera.camera(aspect: 440.0 / 956.0); DayClock.shared.forcedHour = 12 }

    private func env(_ k: String) -> String? { ProcessInfo.processInfo.environment[k].flatMap { $0.isEmpty ? nil : $0 } }
    private func outDir() throws -> String {
        guard let d = env("WEARPERF_OUT") else { throw XCTSkip("WEARPERF_OUT not set") }
        try FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true)
        return d
    }

    // MARK: stage (the same set-up as the sweep's)

    @MainActor final class Stage {
        let id: Int, lab: SocialTests.Lab
        var worn = WornSet(), feat = FeatureSet(), mask = SleepMaskSet()
        var outfit: Outfit = [:]
        init(id: Int, lab: SocialTests.Lab) { self.id = id; self.lab = lab }
        var rig: MotionRig { lab.rigs[0] }
    }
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

    enum Pose: String, CaseIterable { case rest, walk, sit, spring, jacks, hop
        var ticks: Int { switch self { case .rest: return 60; case .walk: return 150; case .sit: return 150; case .spring: return 220; case .jacks: return 150; case .hop: return 150 } }
    }
    private func start(_ m: Pose, _ st: Stage) {
        let r = st.rig
        switch m {
        case .rest: break
        case .walk:
            let p = r.sim.bodyPose(iterations: 3).centroid
            r.brain.hurry = false
            r.brain.script = .walk(target: SIMD2(p.x - 3, p.z + 0.2), then: .none); r.brain.activity = .walking; r.brain.scriptT = 0
        case .hop: r.brain.idleForced = true; _ = r.brain.idleStart(.bounce, r.sim)
        case .spring: r.brain.idleForced = true; _ = r.brain.idleStart(.superSpring, r.sim)
        case .jacks: r.brain.idleForced = true; _ = r.brain.idleStart(.jacks, r.sim)
        case .sit: r.brain.idleForced = true; _ = r.brain.idleStart(.sit, r.sim)
        }
    }

    /// One wear frame the way the game builds it: the same-frame pose synced, the arm frames set, the wardrobe emitted from the drawn skin.
    private func wearFrame(_ st: Stage, skin sk: [Float], time: Float) -> (opaque: RoomMesh, translucent: RoomMesh) {
        if st.worn.shown(0, .hands) != nil { st.worn.setArms(0, GameCare.armFrames(brain: st.rig.brain, sim: st.rig.sim)) }
        return sk.withUnsafeBufferPointer { p in st.worn.frame(theme: RoomTheme(), time: time) { _ in p.baseAddress } }
    }

    static func fnv(_ h: inout UInt64, _ p: UnsafeRawBufferPointer) { for b in p { h = (h ^ UInt64(b)) &* 0x100000001b3 } }
    static func hash(_ f: (opaque: RoomMesh, translucent: RoomMesh), bounds: [(SIMD3<Float>, SIMD3<Float>)]) -> UInt64 {
        var h: UInt64 = 0xcbf29ce484222325
        f.opaque.vertices.withUnsafeBytes { fnv(&h, $0) }; f.opaque.indices.withUnsafeBytes { fnv(&h, $0) }
        f.translucent.vertices.withUnsafeBytes { fnv(&h, $0) }; f.translucent.indices.withUnsafeBytes { fnv(&h, $0) }
        for (a, b) in bounds { var t = [a, b]; t.withUnsafeBytes { fnv(&h, $0) } }
        return h
    }

    // MARK: dump

    func testDump() throws {
        let d = try outDir()
        let tag = env("WEARPERF_TAG") ?? "run"
        let only = env("WEARPERF_BODIES")?.split(separator: ",").compactMap { Int($0) }
        let onlyOutfits = env("WEARPERF_OUTFITS")?.split(separator: ",").compactMap { Int($0) }
        var lines: [String] = []
        var frames = 0, headW = 0, headWmax: Float = 0, limbFrames = 0, levelled = 0, followNeck = 0
        for id in only ?? Array(0..<7) {
            for (oi, (oname, outfit)) in Self.outfits.enumerated() where onlyOutfits == nil || onlyOutfits!.contains(oi) {
                for pose in Pose.allCases {
                    let st = makeStage(id, outfit)
                    start(pose, st)
                    for t in 0..<pose.ticks {
                        step(st)
                        guard t % 6 == 5 else { continue }
                        let sk = skin(st.rig)
                        st.worn.syncCarry(0, sim: st.rig.sim)
                        let f = wearFrame(st, skin: sk, time: Float(t) / 60)
                        let hv = Self.hash(f, bounds: st.worn.lastBounds)
                        var limbs = false
                        if WearLimbs.enabled, let body = WearBody.shared as WearBody?, !body.limbBlocks.isEmpty { limbs = !WearLimbs.build(blocks: body.limbBlocks) { i in SIMD3(sk[6 * i], sk[6 * i + 1], sk[6 * i + 2]) }.isEmpty }
                        frames += 1; if HeadFit.lastWeight > 0 { headW += 1; headWmax = max(headWmax, HeadFit.lastWeight) }; if limbs { limbFrames += 1 }
                        for l in outfit.values where !l.isShoe { if let p = WearMeshes.prepare(l, body: WearBody.shared) { if p.levelPiece { levelled += 1 }; if !p.partFollow.isEmpty { followNeck += 1 } } }
                        lines.append(String(format: "%@ %@ %@ t%03d %016llx v%d i%d tv%d w%.4f g%.3f sq%.4f limbs%d", Self.bodyNames[id], oname, pose.rawValue, t, hv, f.opaque.vertices.count, f.opaque.indices.count, f.translucent.vertices.count, HeadFit.lastWeight, HeadFit.lastGate, st.worn.slot(0)?.carry.squash ?? 0, limbs ? 1 : 0))
                    }
                    SocialTests.keep.removeAll()
                }
            }
        }
        lines.append("SUMMARY frames=\(frames) headFitWeightPositive=\(headW) maxWeight=\(headWmax) limbFrames=\(limbFrames) levelledPieceFrames=\(levelled) partFollowPieceFrames=\(followNeck) lowestSquash=\(HeadFit.lowestSquash) maxMiss=\(HeadFit.maxMiss)")
        try lines.joined(separator: "\n").write(toFile: d + "/manifest_\(tag).txt", atomically: true, encoding: .utf8)
        print("WEARPERF dump \(frames) frames -> \(d)/manifest_\(tag).txt")
    }

    // MARK: timings

    private func nowNs() -> UInt64 { clock_gettime_nsec_np(CLOCK_UPTIME_RAW) }
    private func median(_ a: [Double]) -> Double { a.isEmpty ? 0 : a.sorted()[a.count / 2] }
    private func mean(_ a: [Int]) -> Double { a.isEmpty ? 0 : Double(a.reduce(0, +)) / Double(a.count) }

    func testTimings() throws {
        let d = try outDir()
        let tag = env("WEARPERF_TAG") ?? "run"
        var out: [String] = []
        let ok = PerfAllocCounter.install()
        var probe = 0; let sanity = PerfAllocCounter.measure { for i in 0..<10 { probe += [Int](repeating: i, count: 64).count } }
        out.append("malloc_logger installed=\(ok) sanity allocs(expect >= 10)=\(sanity.count) probe=\(probe)")
        XCTAssertTrue(ok && sanity.count >= 10, "malloc counting does not work here")
        // (1) a body wearing hat + glasses + bandana + shoes; and three dressed bodies in the room
        let single: [(String, [(Int, Outfit)])] = [
            ("one body (tophat+round glasses+bandana+shoes)", [(0, [.head: .tophat, .face: .glassesRound, .neck: .bandanaCoral, .feet: .sneakerMint])]),
            ("three dressed bodies", [(0, Self.outfits[0].1), (1, Self.outfits[1].1), (2, Self.outfits[2].1)]),
        ]
        for pose in [Pose.rest, .walk, .spring, .hop] {
            for (label, members) in single {
                let stages = members.map { makeStage($0.0, $0.1) }
                for s in stages { start(pose, s) }
                var perBody = [[Double]](repeating: [], count: stages.count), perBodyAlloc = [[Int]](repeating: [], count: stages.count), perBodyBytes = [[Int]](repeating: [], count: stages.count)
                var sums: [Double] = []
                let ticks = pose == .rest ? 60 : 200
                for t in 0..<ticks {
                    var sum = 0.0
                    for (k, s) in stages.enumerated() {
                        step(s)
                        guard t >= 10 else { continue }
                        let sk = skin(s.rig)
                        s.worn.syncCarry(0, sim: s.rig.sim)
                        if s.worn.shown(0, .hands) != nil { s.worn.setArms(0, GameCare.armFrames(brain: s.rig.brain, sim: s.rig.sim)) }
                        var best = Double.infinity
                        sk.withUnsafeBufferPointer { p in
                            for rep in 0..<4 {
                                if rep == 0 {
                                    let a = PerfAllocCounter.measure { _ = s.worn.frame(theme: RoomTheme(), time: 0.4) { _ in p.baseAddress } }
                                    perBodyAlloc[k].append(a.count); perBodyBytes[k].append(a.bytes)
                                }
                                let t0 = nowNs(); _ = s.worn.frame(theme: RoomTheme(), time: 0.4) { _ in p.baseAddress }; let t1 = nowNs()
                                best = min(best, Double(t1 - t0) / 1000)
                            }
                        }
                        perBody[k].append(best); sum += best
                    }
                    if t >= 10 { sums.append(sum) }
                }
                var line = "\(pose.rawValue) | \(label) | per-frame us (best of 4, median over ticks):"
                for k in stages.indices { line += String(format: " body%d=%.1f allocs/frame=%.1f bytes/frame=%.0f", members[k].0, median(perBody[k]), mean(perBodyAlloc[k]), mean(perBodyBytes[k])) }
                line += String(format: " | room total median=%.1f us", median(sums))
                out.append(line)
                SocialTests.keep.removeAll()
            }
        }
        // (2) HeadFit.carry and skinRadii alone, on a squashed (spring) body
        do {
            let st = makeStage(0, [.head: .tophat, .face: .glassesRound, .neck: .bandanaCoral, .feet: .sneakerMint])
            start(.spring, st)
            var carries: [(EyeMaskModel.Carry, [Float])] = []
            for t in 0..<220 { step(st); if t >= 20, t % 4 == 0 { st.worn.syncCarry(0, sim: st.rig.sim); carries.append((st.worn.slot(0)!.carry, skin(st.rig))) } }
            let iters = carries.count
            for (label, stretch) in [("HeadFit.carry stretch=false", false), ("HeadFit.carry stretch=true", true)] {
                var ts: [Double] = [], allocs: [Int] = []
                for (c, sk) in carries {
                    sk.withUnsafeBufferPointer { p in
                        var best = Double.infinity
                        for _ in 0..<5 { let t0 = nowNs(); _ = HeadFit.carry(c, skin: p.baseAddress, body: WearBody.shared, stretch: stretch); best = min(best, Double(nowNs() - t0) / 1000) }
                        ts.append(best)
                        allocs.append(PerfAllocCounter.measure { _ = HeadFit.carry(c, skin: p.baseAddress, body: WearBody.shared, stretch: stretch) }.count)
                    }
                }
                out.append(String(format: "%@ over %d spring ticks: median %.1f us, allocs/call %.1f", label, iters, median(ts), mean(allocs)))
            }
            for look in [WearLook.bandanaCoral, .diamondJ, .scarfCosy] {
                guard let p = WearMeshes.prepare(look, body: WearBody.shared) else { continue }
                var ts: [Double] = [], allocs: [Int] = []
                for (c, sk) in carries {
                    let R = simd_float3x3(c.rotation), sxz = 1 / c.squash.squareRoot()
                    let M = R * simd_float3x3(diagonal: SIMD3(sxz, c.squash, sxz)), Minv = simd_float3x3(diagonal: SIMD3(1 / sxz, 1 / c.squash, 1 / sxz)) * R.transpose
                    sk.withUnsafeBufferPointer { sp in
                        var best = Double.infinity
                        for _ in 0..<5 { let t0 = nowNs(); _ = WearLevel.skinRadii(p, skin: sp.baseAddress!, zc: WearBody.shared.axisZ, carry: c, M: M, Minv: Minv, follow: 1); best = min(best, Double(nowNs() - t0) / 1000) }
                        ts.append(best)
                        allocs.append(PerfAllocCounter.measure { _ = WearLevel.skinRadii(p, skin: sp.baseAddress!, zc: WearBody.shared.axisZ, carry: c, M: M, Minv: Minv, follow: 1) }.count)
                    }
                }
                out.append(String(format: "WearLevel.skinRadii %@ (nodes=%d, tilted=%d): median %.1f us, allocs/call %.1f", look.rawValue, p.nodeBind.count, p.tilted ? 1 : 0, median(ts), mean(allocs)))
            }
            SocialTests.keep.removeAll()
        }
        try out.joined(separator: "\n").write(toFile: d + "/timing_\(tag).txt", atomically: true, encoding: .utf8)
        print("WEARPERF timings -> \(d)/timing_\(tag).txt\n" + out.joined(separator: "\n"))
    }
}
