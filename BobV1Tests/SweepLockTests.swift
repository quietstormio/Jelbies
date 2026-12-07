//
//  SweepLockTests.swift
//  perf-lock-r1. A BEHAVIOUR LOCK, not a regression test: it proves a performance change changed nothing. When SWEEPLOCK_OUT is set (TEST_RUNNER_SWEEPLOCK_OUT=<dir>) every test writes one
//  manifest text file into that folder (one line per sample, FNV-1a of the raw bit patterns); without it every test is skipped. Run the same file on the base and on a candidate branch:
//  the manifests must be identical byte for byte (scripts/sweep-lock.sh runs it, scripts/sweep-lock-diff.sh compares). Needs TEST_RUNNER_SWIFT_DETERMINISTIC_HASHING=1.
//
//    wear_rest.txt     every WearLook on every species 0..<knownCount, at rest
//    wear_motion.txt   every WearLook (packed by slot) on six bodies in six motions
//    wear_outfits.txt  the old wide outfits + new pack outfits on 7 bodies in six poses (comparable with perf-wear-r1's manifest, plus a shoe hash)
//    walk.txt          the locked walk, 6 s, at walkPolish 0 and at the shipping value
//    body.txt          the bare body: sim, skinned vertices, feature meshes
//    room.txt, room_sounds.txt   three autonomous bodies for 90 simulated seconds, twice (two seeds / rosters)
//    timing.txt        NOT for byte compare
//  Uses only API that exists on 27a8b66e.
//

import XCTest
import simd
import Darwin
@testable import BobV1

nonisolated enum SweepAllocCounter {
    typealias Logger = @convention(c) (UInt32, UInt, UInt, UInt, UInt, UInt32) -> Void
    nonisolated(unsafe) static var count = 0
    nonisolated(unsafe) static var bytes = 0
    nonisolated(unsafe) static var armed = false
    nonisolated(unsafe) static var thread: UInt32 = 0
    static func install() -> Bool {
        guard let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "malloc_logger") else { return false }
        let p = sym.assumingMemoryBound(to: Logger?.self)
        p.pointee = { type, _, a2, _, _, _ in
            if SweepAllocCounter.armed, type & 2 != 0, pthread_mach_thread_np(pthread_self()) == SweepAllocCounter.thread { SweepAllocCounter.count += 1; SweepAllocCounter.bytes += Int(a2) }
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
final class SweepLockTests: XCTestCase {
    typealias Outfit = [WearSlot: WearLook]
    nonisolated(unsafe) static var keep: [AnyObject] = []
    nonisolated(unsafe) static var shipPolish: Int? = nil
    static let slotOrder: [WearSlot] = [.head, .face, .neck, .body, .hands, .feet]

    override func setUp() {
        super.setUp()
        GameCamera.configureRoom(count: 3, option: .A, wide: 2); _ = GameCamera.camera(aspect: 1)
        DayClock.shared.forcedHour = 12
        if Self.shipPolish == nil { Self.shipPolish = BlobBrain.walkPolish }
        BlobBrain.walkPolish = Self.shipPolish!
        BlobBrain.pickBudgetSeconds = .infinity          // (a wall-clock budget: a loaded machine would change the picks)
        RoomLayout.dynamicBoxes = []; ContactField.reset()
        ShoeArt.forceProcedural = false
    }
    override func tearDown() {
        BlobBrain.walkPolish = Self.shipPolish ?? BlobBrain.walkPolish
        BlobBrain.pickBudgetSeconds = BlobBrain.defaultPickBudgetSeconds; AudioHub.requestTap = nil
        ContactField.reset(); RoomLayout.dynamicBoxes = []
        GameCamera.configureRoom(count: 1); _ = GameCamera.camera(aspect: 440.0 / 956.0); DayClock.shared.forcedHour = 12
        super.tearDown()
    }

    private func env(_ k: String) -> String? { ProcessInfo.processInfo.environment[k].flatMap { $0.isEmpty ? nil : $0 } }
    private func outDir() throws -> String {
        guard let d = env("SWEEPLOCK_OUT") else { throw XCTSkip("SWEEPLOCK_OUT not set") }
        try FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true)
        XCTAssertEqual(env("SWIFT_DETERMINISTIC_HASHING"), "1", "pass TEST_RUNNER_SWIFT_DETERMINISTIC_HASHING=1 (the piece order in a frame follows a Dictionary)")
        return d
    }
    private func write(_ lines: [String], _ d: String, _ name: String) throws {
        try (lines.joined(separator: "\n") + "\n").write(toFile: d + "/" + name, atomically: true, encoding: .utf8)
        print("SWEEPLOCK wrote \(lines.count) lines -> \(d)/\(name)")
    }
    private func bodyName(_ id: Int) -> String { JellyRoster.baseNames[id] }

    // MARK: hashing (raw bit patterns)

    static func fnv(_ h: inout UInt64, _ p: UnsafeRawBufferPointer) { for b in p { h = (h ^ UInt64(b)) &* 0x100000001b3 } }
    static func fnvInt(_ h: inout UInt64, _ v: Int) { var x = v; withUnsafeBytes(of: &x) { fnv(&h, $0) } }
    static let basis: UInt64 = 0xcbf29ce484222325
    static func hashFloats(_ a: [Float]) -> UInt64 { var h = basis; fnvInt(&h, a.count); a.withUnsafeBytes { fnv(&h, $0) }; return h }
    static func fold(_ h: inout UInt64, _ v: SIMD3<Float>) { var t = [v.x, v.y, v.z]; t.withUnsafeBytes { fnv(&h, $0) } }
    static func hashMesh(_ h: inout UInt64, _ m: RoomMesh) {
        fnvInt(&h, m.vertices.count); fnvInt(&h, m.indices.count)
        m.vertices.withUnsafeBytes { fnv(&h, $0) }; m.indices.withUnsafeBytes { fnv(&h, $0) }
    }
    static func hashFrame(_ f: (opaque: RoomMesh, translucent: RoomMesh), bounds: [(lo: SIMD3<Float>, hi: SIMD3<Float>)]) -> UInt64 {
        var h = basis
        hashMesh(&h, f.opaque); hashMesh(&h, f.translucent)
        for b in bounds { fold(&h, b.lo); fold(&h, b.hi) }
        return h
    }
    static func hex(_ h: UInt64) -> String { String(format: "%016llx", h) }

    // MARK: stage (the sweep's set-up, as perf-wear-r1)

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
        installSets(st)
        if outfit[.feet] != nil { r.brain.shoesWorn = true }
        for _ in 0..<warm { step(st) }
        for _ in 0..<30 { _ = skin(r) }
        return st
    }
    private func installSets(_ st: Stage) {
        let w = WornSet(); w.body = WearBody.shared; w.soundOn = false
        let f = FeatureSet(); f.body = WearBody.shared
        let m = SleepMaskSet(); m.soundOn = false
        Self.keep.append(contentsOf: [w, f, m] as [AnyObject])
        st.worn = w; st.feat = f; st.mask = m
    }
    private func tickWear(_ st: Stage, instant: Bool = false, dt: Float = 1.0 / 60) {
        let r = st.rig
        st.worn.tick(id: 0, brain: r.brain, sim: r.sim, outfit: st.outfit, role: .none, hideAll: false, instant: instant, dt: dt)
        var art: [String] = []
        for s in WearSlot.allCases where s != .feet { if let l = st.worn.shown(0, s), !l.art.isEmpty { art.append(l.art) } }
        st.feat.tick(id: 0, brain: r.brain, sim: r.sim, feature: JellyRoster.feature(st.id), worn: art, hideAll: false, instant: instant, dt: dt)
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

    enum Pose: String, CaseIterable { case rest, walk, run, sit, spring, jacks, hop, sleep, wave, trick, idle
        var ticks: Int {
            switch self { case .rest: return 60; case .walk: return 150; case .run: return 150; case .sit: return 150; case .spring: return 220; case .jacks: return 150; case .hop: return 150
                          case .sleep: return 200; case .wave: return 150; case .trick: return 220; case .idle: return 150 }
        }
    }
    /// Starts a pose. A refused idle start would silently lock a standing body, so it is reported.
    private func start(_ m: Pose, _ st: Stage, _ what: String) {
        let r = st.rig
        func idle(_ k: IdleKind) { r.brain.idleForced = true; XCTAssertTrue(r.brain.idleStart(k, r.sim), "\(what): idleStart(\(k)) was refused") }
        switch m {
        case .rest: break
        case .walk, .run:
            let p = r.sim.bodyPose(iterations: 3).centroid
            r.brain.hurry = m == .run
            r.brain.script = .walk(target: SIMD2(p.x - 3, p.z + 0.2), then: .none); r.brain.activity = .walking; r.brain.scriptT = 0
        case .hop: idle(.bounce)
        case .spring, .trick: idle(.superSpring)
        case .jacks: idle(.jacks)
        case .sit: idle(.sit)
        case .idle: idle(.yawn)
        case .sleep: idle(.sleep); r.brain.sleep.hold = 500
        case .wave: r.brain.armSide = 1; r.brain.scriptT = 0; r.brain.script = .wave(t: 0, side: 1, then: .none)
        }
    }
    private func state(_ r: MotionRig) -> String { "\(r.brain.scriptKindName)/\(r.brain.idleState.kind?.rawValue ?? "-")" }

    /// One wear frame the way the game builds it: the same-frame pose synced, the arm frames set, the wardrobe emitted from the drawn skin.
    private func wearFrame(_ st: Stage, skin sk: [Float], time: Float) -> (opaque: RoomMesh, translucent: RoomMesh) {
        if st.worn.shown(0, .hands) != nil { st.worn.setArms(0, GameCare.armFrames(brain: st.rig.brain, sim: st.rig.sim)) }
        return sk.withUnsafeBufferPointer { p in st.worn.frame(theme: RoomTheme(), time: time) { _ in p.baseAddress } }
    }
    private func featureFrame(_ st: Stage, skin sk: [Float]) -> RoomMesh {
        st.feat.syncCarry(0, sim: st.rig.sim)
        return sk.withUnsafeBufferPointer { p in st.feat.frame(skin: { _ in p.baseAddress }) }
    }
    /// The shoes the way `GameCare.shoeFrame` builds them (feet from the drawn skin, the shell per foot, GPU paint); the per-foot cache of that function is NOT exercised.
    private func shoeHash(_ st: Stage, skin sk: [Float], time: Float) -> (hash: UInt64, verts: Int) {
        guard let look = st.outfit[.feet] else { return (0, 0) }
        let r = st.rig
        guard let beans = sk.withUnsafeBufferPointer({ p in GameCare.footBeans(brain: r.brain, sim: r.sim, skinner: r.skinner, drawn: p.baseAddress) }) else { return (1, 0) }
        let mb = RoomMeshBuilder(); mb.material = .plain
        for s in 0..<2 { ShoeModel.buildShell(look, bean: beans[s], floorY: r.sim.floorY, body: SIMD3(0.35, 0.5, 0.9), time: time, gpuPaint: true, side: s, into: mb) }
        var h = Self.basis
        Self.hashMesh(&h, mb.mesh)
        return (h, mb.mesh.vertices.count)
    }
    private func limbsOn(_ sk: [Float]) -> Bool {
        guard WearLimbs.enabled else { return false }
        let body = WearBody.shared
        return !body.limbBlocks.isEmpty && !WearLimbs.build(blocks: body.limbBlocks) { i in SIMD3(sk[6 * i], sk[6 * i + 1], sk[6 * i + 2]) }.isEmpty
    }

    // MARK: 1. wear_rest

    func testWearRest() throws {
        let d = try outDir()
        var lines: [String] = []
        var zero: [String] = []
        var perSpecies: [[UInt64]] = []
        var feats: [JellyFeature] = []
        let looks = WearLook.allCases
        for id in 0..<JellyRoster.knownCount {
            let st = makeStage(id, [:])
            var hs: [UInt64] = []
            for look in looks {
                st.outfit = [look.slot: look]
                st.rig.brain.shoesWorn = look.isShoe
                installSets(st)
                for _ in 0..<3 { tickWear(st, instant: true) }
                let sk = skin(st.rig)
                st.worn.syncCarry(0, sim: st.rig.sim)
                let f = wearFrame(st, skin: sk, time: 0.4)
                let fh = Self.hashFrame(f, bounds: st.worn.lastBounds)
                let fm = featureFrame(st, skin: sk)
                var featH = Self.basis; Self.hashMesh(&featH, fm)
                let sh = shoeHash(st, skin: sk, time: 0.4)
                let shown = st.worn.shown(0, look.slot) != nil
                let nv = f.opaque.vertices.count + f.translucent.vertices.count
                if !look.isShoe, nv == 0 { zero.append("\(bodyName(id)):\(look.rawValue)") }
                if look.isShoe, sh.verts == 0 { zero.append("\(bodyName(id)):\(look.rawValue)(shoe)") }
                var h = fh; Self.fnvInt(&h, Int(sh.hash & 0xffff_ffff)); hs.append(h ^ sh.hash ^ featH)
                lines.append(String(format: "s%02d %@ %@ %@ shown%d frame %@ v%d i%d tv%d shoe %@ sv%d feat %@ fv%d w%.4f g%.3f limbs%d", id, bodyName(id), look.slot.rawValue, look.rawValue, shown ? 1 : 0, Self.hex(fh),
                                    f.opaque.vertices.count, f.opaque.indices.count, f.translucent.vertices.count, Self.hex(sh.hash), sh.verts, Self.hex(featH), fm.vertices.count,
                                    HeadFit.lastWeight, HeadFit.lastGate, limbsOn(sk) ? 1 : 0))
            }
            perSpecies.append(hs); feats.append(JellyRoster.feature(id))
            SocialTests.keep.removeAll()
        }
        var head = ["# wear_rest: \(looks.count) looks (every WearLook case, incl. retired / unlisted / pack3) x \(JellyRoster.knownCount) species (0..<knownCount), one look worn at a time, instant, at rest (sim not stepped), time 0.4",
                    "# per line: frame hash = wear mesh (opaque + translucent vertices, indices, bounds); shoe hash = ShoeModel.buildShell on the drawn feet (GameCare.footBeans), feat = FeatureSet.frame; w/g = HeadFit weight / gate of the frame",
                    "# NOT SEEN: per-species body colour in shoe vertices (a fixed default colour is passed), the GameCare.shoeFrame per-foot cache"]
        var same: [String] = []
        for id in 1..<JellyRoster.knownCount { if let ref = feats.firstIndex(of: feats[id]), ref < id, perSpecies[ref] == perSpecies[id] { same.append("\(id)=\(ref)") } }
        head.append("# species whose every line hash equals an earlier species of the same feature (the test rig varies a species only through its feature): " + same.joined(separator: " "))
        head.append("# looks with zero emitted vertices (body:look): " + (zero.isEmpty ? "none" : zero.joined(separator: " ")))
        try write(head + lines, d, "wear_rest.txt")
    }

    // MARK: outfits

    static func slotLooks(_ s: WearSlot) -> [WearLook] { WearLook.allCases.filter { $0.slot == s } }
    /// Outfit k takes the (k mod n)th look of every slot (catalogue order): across `count` outfits every look is worn at least once.
    static func packedOutfits() -> [(String, Outfit)] {
        let by = Dictionary(uniqueKeysWithValues: slotOrder.map { ($0, slotLooks($0)) })
        let n = slotOrder.map { by[$0]!.count }.max() ?? 0
        return (0..<n).map { k in
            var o: Outfit = [:]
            for s in slotOrder { let l = by[s]!; if !l.isEmpty { o[s] = l[k % l.count] } }
            return (String(format: "P%02d", k), o)
        }
    }
    static func describe(_ o: Outfit) -> String { slotOrder.compactMap { s in o[s].map { "\(s.rawValue)=\($0.rawValue)" } }.joined(separator: ",") }

    var zeroTally: [String: Int] = [:]
    /// One run for a GROUP of outfits that share one rig (one body, one pose; every outfit of a group has shoes or none of them): a fresh stage, the pose, a sample every `every` ticks, each outfit
    /// with its own WornSet / FeatureSet / SleepMaskSet driven by the same brain, sim and skin. (The wing species' feature fit writes back into the brain, so those bodies use groups of one.)
    private func runGroup(_ id: Int, _ group: [(String, Outfit)], _ pose: Pose, every: Int, into lines: inout [String]) {
        let base = makeStage(id, group[0].1, warm: 0)
        let stages: [Stage] = group.map { g in
            let s = Stage(id: id, lab: base.lab); s.outfit = g.1; installSets(s); return s
        }
        let r = base.rig
        func stepAll() {
            base.lab.tick(watching: false)
            r.skinner.jelly.tick(brain: r.brain, sim: r.sim, dt: r.sim.stepDt)
            for s in stages {
                s.mask.tick(id: 0, brain: r.brain, sim: r.sim, dt: r.sim.stepDt); s.mask.stepPuffs(dt: 1.0 / 60)
                tickWear(s)
                s.worn.stepPuffs(dt: 1.0 / 60)
            }
        }
        for _ in 0..<40 { stepAll() }
        for _ in 0..<30 { _ = skin(r) }
        start(pose, base, "\(bodyName(id)) \(group[0].0)... \(pose.rawValue)")
        for t in 0..<pose.ticks {
            stepAll()
            guard t % every == every - 1 else { continue }
            let sk = skin(r)
            let limbs = limbsOn(sk)
            for (k, st) in stages.enumerated() {
                let oname = group[k].0, outfit = st.outfit
                st.worn.syncCarry(0, sim: r.sim)
                let f = wearFrame(st, skin: sk, time: Float(t) / 60)
                let hv = Self.hashFrame(f, bounds: st.worn.lastBounds)
                let sh = shoeHash(st, skin: sk, time: Float(t) / 60)
                let nv = f.opaque.vertices.count + f.translucent.vertices.count
                if nv == 0 && outfit.contains(where: { $0.key != .feet }) { zeroTally["\(pose.rawValue)", default: 0] += 1 }
                lines.append(String(format: "%@ %@ %@ t%03d %@ v%d i%d tv%d w%.4f g%.3f sq%.4f limbs%d sh %@ sv%d st %@", bodyName(id), oname, pose.rawValue, t, Self.hex(hv), f.opaque.vertices.count, f.opaque.indices.count, f.translucent.vertices.count,
                                    HeadFit.lastWeight, HeadFit.lastGate, st.worn.slot(0)?.carry.squash ?? 0, limbs ? 1 : 0, Self.hex(sh.hash), sh.verts, state(r)))
            }
        }
        SocialTests.keep.removeAll()
    }
    /// Groups of outfits that may share a rig (same shoes-or-not); a wing species gets groups of one.
    private func groups(_ id: Int, _ outs: [(String, Outfit)]) -> [[(String, Outfit)]] {
        if JellyRoster.feature(id) == .wings { return outs.map { [$0] } }
        return [outs.filter { $0.1[.feet] != nil }, outs.filter { $0.1[.feet] == nil }].filter { !$0.isEmpty }
    }

    // MARK: 2. wear_motion

    static let motionBodies = [0, 2, 4, 3, 1, 6]
    static let motionPoses: [Pose] = [.walk, .run, .sit, .jacks, .sleep, .wave]

    func testWearMotion() throws {
        let d = try outDir()
        let only = env("SWEEPLOCK_BODIES")?.split(separator: ",").compactMap { Int($0) }
        let outs = Self.packedOutfits()
        var lines: [String] = []
        for id in only ?? Self.motionBodies {
            for pose in Self.motionPoses {
                for g in groups(id, outs) { runGroup(id, g, pose, every: 5, into: &lines) }
            }
        }
        var head = ["# wear_motion: bodies \(Self.motionBodies.map(bodyName)) x poses \(Self.motionPoses.map(\.rawValue)) x \(outs.count) packed outfits (outfit k = the (k mod n)th look of each slot; every WearLook appears in every run set), a sample every 5 ticks of \(Self.motionPoses.map { "\($0.rawValue)=\($0.ticks)" }) ticks",
                    "# walk / run start at (0.2, 0.6) toward x-3 (run = brain.hurry); sleep = idleStart(.sleep) with hold 500 (hats and face pieces hide asleep: those samples have zero vertices); wave = script .wave",
                    "# NOT SEEN: the GameCare.shoeFrame cache, per-species colour; species other than these six bodies"]
        head.append("# zero-vertex samples (any non-shoe piece worn) by pose: " + zeroTally.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: " "))
        for (n, o) in outs { head.append("# outfit \(n): " + Self.describe(o)) }
        try write(head + lines, d, "wear_motion.txt")
    }

    // MARK: 3. wear_outfits

    static let oldOutfits: [(String, Outfit)] = [
        ("A_tophat_round_bandana_shoes", [.head: .tophat, .face: .glassesRound, .neck: .bandanaCoral, .feet: .sneakerMint, .body: .capeHero, .hands: .wristbandsSky]),
        ("B_cap_aviator_diamondJ_pack", [.head: .capTeamPink, .face: .gogglesAviator, .neck: .diamondJ, .body: .backpackSky, .feet: .rainBoots]),
        ("C_ears_shades_scarf_bib", [.head: .catEars, .face: .sunglassesStar, .neck: .scarfCosy, .body: .bibPink]),
        ("D_bow_monocle_medal_sash", [.head: .hairBow, .face: .monocleGold, .neck: .medalGold, .body: .sashSky, .hands: .wristbandsSky]),
        ("E_crown_heart_bandana_bag", [.head: .crownGold, .face: .heartShades, .neck: .bandanaMint, .body: .bagCrossbody]),
        ("F_visor_cateye_bowtie_patch", [.head: .visorTennis, .face: .catEyeShades, .neck: .bowtiePink, .body: .heroPatch]),
        ("G_pirate_aviator_silk_cape", [.head: .pirateHat, .face: .gogglesAviator, .neck: .scarfSilk, .body: .capeHero]),
    ]
    static let newOutfits: [(String, Outfit)] = [
        ("H_starsbars_browline_satin_dresswatch_city", [.head: .beanieStarsBars, .face: .browlineShades, .neck: .bowtieSatin, .hands: .watchDress, .feet: .sneakerCity]),
        ("I_tiara_ovalslim_dots_warmers_gold", [.head: .tiaraStar, .face: .ovalSlim, .neck: .bowtieDots, .hands: .wristWarmers, .feet: .sneakerGold, .body: .backpackSky]),
        ("J_earmuffs_rimless_silk_link_heart", [.head: .earmuffsFluffy, .face: .rimlessSunset, .neck: .scarfSilk, .hands: .braceletLink, .feet: .sneakerHeart, .body: .bibMint]),
        ("K_fedora_starstud_sunband_sport_clogs", [.head: .fedoraGrey, .face: .shadesStarstud, .neck: .bandanaSun, .hands: .watchSport, .feet: .clogsComfy, .body: .capeHero]),
        ("L_silktop_monocle_diamondJ_bangle_fuzzy", [.head: .tophatSilk, .face: .monocleGold, .neck: .diamondJ, .hands: .starBangle, .feet: .bootsFuzzy, .body: .sashPink]),
        ("M_beretheart_nerd_cosy_heartbracelet_rain", [.head: .beretHeart, .face: .nerdGlasses, .neck: .scarfCosy, .hands: .heartBracelet, .feet: .rainBoots, .body: .heroPatch]),
        ("N_navystripe_aviators_medal_bands_mint", [.head: .beanieStripeNavy, .face: .aviatorsGold, .neck: .medalGold, .hands: .wristbandsSky, .feet: .sneakerMint, .body: .bagCrossbody]),
        ("O_headbandknit_pixel_dots_bangle_light", [.head: .headbandKnit, .face: .pixelShades, .neck: .bowtieDots, .hands: .starBangle, .feet: .sneakerLightup, .body: .backpackSky]),
    ]
    static let outfitPoses: [Pose] = [.rest, .walk, .sit, .spring, .jacks, .hop]

    func testWearOutfits() throws {
        let d = try outDir()
        let only = env("SWEEPLOCK_BODIES")?.split(separator: ",").compactMap { Int($0) }
        var lines: [String] = []
        for id in only ?? Array(0..<7) {
            for pose in Self.outfitPoses { for g in groups(id, Self.oldOutfits + Self.newOutfits) { runGroup(id, g, pose, every: 6, into: &lines) } }
        }
        var head = ["# wear_outfits: 7 bodies (ids 0..6) x (7 old wide outfits + \(Self.newOutfits.count) new pack outfits) x poses \(Self.outfitPoses.map(\.rawValue)), a sample every 6 ticks (ticks \(Self.outfitPoses.map { "\($0.rawValue)=\($0.ticks)" }))",
                    "# bodies that are not winged share one rig per pose between the outfits that have shoes (and between those that have none), so the lines are NOT comparable with perf-wear-r1's manifest; the wing species (Lavender, Pearl) run one rig per outfit. The tail adds the shoe hash and the brain state"]
        for (n, o) in Self.oldOutfits + Self.newOutfits { head.append("# outfit \(n): " + Self.describe(o)) }
        try write(head + lines, d, "wear_outfits.txt")
    }

    // MARK: 4. walk

    private func walkDigest(seconds: Float) -> [String] {
        let r = MotionRig(game: true)
        r.brain.request(.goTo(SIMD2(1.6, 0.4)))
        var out: [String] = [], n = 0
        r.run(seconds, each: {
            n += 1
            guard n % 6 == 0 else { return }
            var h = Self.basis
            r.sim.x.withUnsafeBytes { Self.fnv(&h, $0) }
            for t in r.sim.targets { Self.fold(&h, t.pos) }
            Self.fnvInt(&h, r.sim.targets.count)
            for s in 0..<2 { Self.fnvInt(&h, r.skinner.beanPos[s].count); for p in r.skinner.beanPos[s] { Self.fold(&h, p) } }
            var bb = [r.skinner.beanBlend]; bb.withUnsafeBytes { Self.fnv(&h, $0) }
            out.append("n\(n) \(Self.hex(h))")
        })
        return out
    }
    func testWalk() throws {
        let d = try outDir()
        var lines = ["# walk: MotionRig(game: true) + request(.goTo(1.6, 0.4)) for 6 s, a sample every 6 ticks: hash of sim.x bits, sole targets, both foot bean arrays, beanBlend (the rig of WalkGoldenTests.digest)"]
        let ship = BlobBrain.walkPolish
        lines.append("# shipping walkPolish = \(ship)")
        for level in [0, ship] {
            BlobBrain.walkPolish = level
            lines.append("== walkPolish \(level == ship && level != 0 ? "default(\(ship))" : "\(level)")")
            lines += walkDigest(seconds: 6)
        }
        BlobBrain.walkPolish = ship
        try write(lines, d, "walk.txt")
    }

    // MARK: 5. body

    static let bodyIDs = [0, 1, 2, 3, 4, 5, 6]
    static let bodyPoses: [Pose] = [.walk, .run, .sit, .sleep, .trick, .idle]
    func testBody() throws {
        let d = try outDir()
        var lines: [String] = []
        var featureSeen: [String: Int] = [:]
        for id in Self.bodyIDs {
            for pose in Self.bodyPoses {
                let st = makeStage(id, [:], warm: 40)
                start(pose, st, "body \(bodyName(id)) \(pose.rawValue)")
                for t in 0..<pose.ticks {
                    step(st)
                    guard t % 3 == 2 else { continue }
                    let r = st.rig
                    let sk = skin(r)
                    let fm = featureFrame(st, skin: sk)
                    var fh = Self.basis; Self.hashMesh(&fh, fm)
                    var sh = Self.basis
                    r.sim.x.withUnsafeBytes { Self.fnv(&sh, $0) }
                    for tg in r.sim.targets { Self.fold(&sh, tg.pos) }
                    if fm.vertices.count > 0 { featureSeen[JellyRoster.feature(id).rawValue, default: 0] += 1 }
                    lines.append(String(format: "%@ %@ t%03d sim %@ skin %@ feat %@ fv%d st %@", bodyName(id), pose.rawValue, t, Self.hex(sh), Self.hex(Self.hashFloats(sk)), Self.hex(fh), fm.vertices.count, state(r)))
                }
                SocialTests.keep.removeAll()
            }
        }
        let head = ["# body: no clothes, bodies \(Self.bodyIDs.map(bodyName)) x poses \(Self.bodyPoses.map(\.rawValue)) (trick = superSpring, idle = yawn, ticks \(Self.bodyPoses.map { "\($0.rawValue)=\($0.ticks)" })), a sample every 3 ticks: sim.x + sole targets, the skinned vertex array (Skinner.update output, 6 floats / vertex), FeatureSet.frame",
                    "# samples with a non-empty feature mesh by feature: " + featureSeen.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: " "),
                    "# NOT SEEN: species 7..26 (the rig varies a species only through its feature, so they equal Bob), wing / spike TINT, the GPU side"]
        try write(head + lines, d, "body.txt")
    }

    // MARK: 6. room

    private func roomSession(seed: UInt64, chars: [Int], seconds: Int, lines: inout [String], sounds: inout [String]) {
        var cueTick = 0
        var local: [String] = []
        AudioHub.requestTap = { local.append("\(cueTick) \($0.hasPrefix("voice:") ? "voice:*" : $0)") }          // (the voice VARIANT is drawn from an unseeded random source in the app: two runs of one build differed "voice:eep" / "voice:huh"; the request and its tick are kept, the variant name is not)
        let cueSink = RecordingHapticSink(); let cueDriver = HapticDriver(sinks: [cueSink])
        HapticDriver.room = cueDriver; HapticDriver.roomBusy = nil; HapticDriver.jitter = { 1 }
        var simNow = 0.0; HapticDriver.clock = { simNow }; HapticDriver.after = { _, f in f() }
        defer { HapticDriver.room = nil; HapticDriver.clock = { CACurrentMediaTime() }; HapticDriver.after = { d, f in DispatchQueue.main.asyncAfter(deadline: .now() + d) { MainActor.assumeIsolated { f() } } }; HapticDriver.jitter = { 1 + Float.random(in: -0.15...0.15) }; AudioHub.requestTap = nil }
        let lab = SocialTests.Lab(n: 3, quiet: false, seed: seed)
        for (i, r) in lab.rigs.enumerated() {
            r.brain.anticsEnabled = true; r.brain.sleepEnabled = true; r.brain.idleMood = .happy; r.brain.restTimer = 0.5 + Float(i); r.brain.feature = JellyRoster.feature(chars[i])
        }
        local = []          // (the Lab's own warm-up ticks are before the session)
        for tick in 0..<(seconds * 60) {
            cueTick = tick; simNow = Double(tick) / 60
            lab.tick(watching: false)
            guard tick % 30 == 29 else { continue }
            for (i, r) in lab.rigs.enumerated() {
                var h = Self.basis
                r.sim.x.withUnsafeBytes { Self.fnv(&h, $0) }
                lines.append("seed\(seed) t\(tick) \(bodyName(chars[i])) \(Self.hex(h)) act \(r.brain.activity) \(state(r)) social \(r.brain.socialKind.map { "\($0)" } ?? "-") events \(lab.events[i].count)")
            }
        }
        sounds.append("== seed \(seed) chars \(chars.map(bodyName)): \(local.count) sound requests, hapticSink transients \(cueSink.events.filter { $0.kind == .transient }.count)")
        sounds += local.map { "seed\(seed) " + $0 }
    }
    func testRoom() throws {
        let d = try outDir()
        var lines = ["# room: SocialTests.Lab(n: 3, quiet: false) with autonomy, antics and sleep on, idleMood happy, restTimer 0.5 + i, forced hour 12, pickBudget infinite, sim seconds 90 per session, a sample every 30 ticks of every body: sim.x hash, activity, script/idle name, social kind, event count"]
        var sounds = ["# room_sounds: AudioHub.requestTap, in order: <session tick> <sound name>"]
        roomSession(seed: 11, chars: [0, 1, 3], seconds: 90, lines: &lines, sounds: &sounds)
        roomSession(seed: 23, chars: [4, 2, 6], seconds: 90, lines: &lines, sounds: &sounds)
        try write(lines, d, "room.txt")
        try write(sounds, d, "room_sounds.txt")
    }

    // MARK: 7. timing (not for byte compare)

    private func nowNs() -> UInt64 { clock_gettime_nsec_np(CLOCK_UPTIME_RAW) }
    private func median(_ a: [Double]) -> Double { a.isEmpty ? 0 : a.sorted()[a.count / 2] }
    private func mean(_ a: [Int]) -> Double { a.isEmpty ? 0 : Double(a.reduce(0, +)) / Double(a.count) }

    func testTiming() throws {
        let d = try outDir()
        var out: [String] = []
        var la = [Double](repeating: 0, count: 3); getloadavg(&la, 3)
        out.append("# machine load avg (1/5/15 min) at start: \(String(format: "%.2f %.2f %.2f", la[0], la[1], la[2]))")
        let ok = SweepAllocCounter.install()
        out.append("malloc_logger installed=\(ok)")
        let outfit: Outfit = [.head: .tophat, .face: .glassesRound, .neck: .bandanaCoral, .feet: .sneakerMint]
        for id in [0, 2, 4] {
            for pose in [Pose.walk, .spring] {
                let st = makeStage(id, outfit)
                start(pose, st, "timing")
                var ts: [Double] = [], allocs: [Int] = []
                for t in 0..<200 {
                    step(st)
                    guard t >= 10 else { continue }
                    let sk = skin(st.rig)
                    st.worn.syncCarry(0, sim: st.rig.sim)
                    if st.worn.shown(0, .hands) != nil { st.worn.setArms(0, GameCare.armFrames(brain: st.rig.brain, sim: st.rig.sim)) }
                    sk.withUnsafeBufferPointer { p in
                        var best = Double.infinity
                        for rep in 0..<3 {
                            if rep == 0 { allocs.append(SweepAllocCounter.measure { _ = st.worn.frame(theme: RoomTheme(), time: 0.4) { _ in p.baseAddress } }.count) }
                            let t0 = nowNs(); _ = st.worn.frame(theme: RoomTheme(), time: 0.4) { _ in p.baseAddress }; best = min(best, Double(nowNs() - t0) / 1000)
                        }
                        ts.append(best)
                    }
                }
                out.append(String(format: "wear frame %@ %@ (tophat+round glasses+bandana+shoes): median %.1f us, allocs/frame %.1f", bodyName(id), pose.rawValue, median(ts), mean(allocs)))
                SocialTests.keep.removeAll()
            }
        }
        // a 3-body room: the lab tick (brains + sim steps) and the skin per body
        let lab = SocialTests.Lab(n: 3, quiet: false, seed: 11)
        for (i, r) in lab.rigs.enumerated() { r.brain.anticsEnabled = true; r.brain.sleepEnabled = true; r.brain.idleMood = .happy; r.brain.restTimer = 0.5 + Float(i) }
        var stepMs: [Double] = [], skinMs: [Double] = []
        for t in 0..<900 {
            let t0 = nowNs(); lab.tick(watching: false); let t1 = nowNs()
            if t >= 60 { stepMs.append(Double(t1 - t0) / 1e6) }
            for r in lab.rigs { let a = nowNs(); _ = skin(r); if t >= 60 { skinMs.append(Double(nowNs() - a) / 1e6) } }
        }
        out.append(String(format: "3-body room: median ms per Lab.tick (3 brains + 3 sim steps) %.3f, median ms per body skin (Skinner.update) %.3f", median(stepMs), median(skinMs)))
        getloadavg(&la, 3)
        out.append("# machine load avg at end: \(String(format: "%.2f %.2f %.2f", la[0], la[1], la[2]))")
        try write(out, d, "timing.txt")
    }
}
