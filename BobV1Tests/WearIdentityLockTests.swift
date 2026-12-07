//
//  WearIdentityLockTests.swift
//  perf-a3-r1. A BEHAVIOUR LOCK for the per-frame clothing code (extends SweepLockTests, which hashes WornSet.frame / FeatureSet.frame separately and builds shoes by hand).
//  When A3_OUT is set (TEST_RUNNER_A3_OUT=<dir>) every test writes manifest text files (FNV-1a of raw bit patterns); without it every test is skipped.
//  Run on the base and on a candidate: the manifests must be identical byte for byte. Needs TEST_RUNNER_SWIFT_DETERMINISTIC_HASHING=1.
//
//    a3_carry.txt        HeadFit.carry called directly (stretch / non-stretch, in four call orders), over real skins and synthetic ones (non-finite vertex, collapsed head = polar failure,
//                        skin = carry = no miss, squash gate closed then stretch), after each call the returned carry bits and HeadFit.lastGate / lastMiss / lastWeight; per sequence maxMiss, lowestSquash
//    a3_emit_order.txt   WornSet.emit called PIECE BY PIECE in forward / reverse / rotated orders for the head + face + neck + body pieces of every outfit: hash of what each piece added + the last* globals
//    a3_setwear_<id>.txt the meshes the way GameCare.refreshWear hands them to room.setWear (a COPY of its merge loop, see `handed`): positions, normals, colours, indices and counts of opaque and
//                        translucent, the boxes; one body at a time (A3_BODIES=<id>), poses rest / walk / sit / spring (a jump) / sleep
//    a3_setwear3.txt     the same with THREE dressed bodies in one WornSet / FeatureSet (the shipping case: per-body state, per-body cache reset)
//    a3_shoes.txt        GameCare.shoeFrame (the real function, per-foot cache included) for every shoe look, three wearers, rest / walk / sit / spring / sleep: mesh bits, changed flag, rebuilt / reused
//    a3_timing.txt       NOT for byte compare: three dressed bodies, medians and malloc counts
//  Outfits: every WearLook of every slot (packed, as SweepLockTests) + every HeadFit.stretchFollow look paired with a crown-fit hat (face looks) or with a face look (head looks; two head pieces cannot be worn together).
//  NOT SEEN: the GPU side, RoomRenderer.setWear / upload, per-species body colour (the shoe wearers use the default appearance), fill orders the Dictionary hash seed does not produce (the emit-order manifest
//  replaces them with explicit orders), species 7..26 (the rig varies a species only through its feature), anything MelonStage does between refreshWear and the draw.
//

import XCTest
import simd
import Darwin
@testable import BobV1

@MainActor
final class WearIdentityLockTests: XCTestCase {
    typealias Outfit = [WearSlot: WearLook]
    nonisolated(unsafe) static var keep: [AnyObject] = []
    static let slotOrder: [WearSlot] = [.head, .face, .neck, .body, .hands, .feet]

    override func setUp() {
        super.setUp()
        GameCamera.configureRoom(count: 3, option: .A, wide: 2); _ = GameCamera.camera(aspect: 1)
        DayClock.shared.forcedHour = 12
        BlobBrain.pickBudgetSeconds = .infinity
        RoomLayout.dynamicBoxes = []; ContactField.reset()
        ShoeArt.forceProcedural = false
    }
    override func tearDown() {
        BlobBrain.pickBudgetSeconds = BlobBrain.defaultPickBudgetSeconds; AudioHub.requestTap = nil
        ContactField.reset(); RoomLayout.dynamicBoxes = []
        GameCamera.configureRoom(count: 1); _ = GameCamera.camera(aspect: 440.0 / 956.0); DayClock.shared.forcedHour = 12
        super.tearDown()
    }

    func env(_ k: String) -> String? { ProcessInfo.processInfo.environment[k].flatMap { $0.isEmpty ? nil : $0 } }
    func outDir() throws -> String {
        guard let d = env("A3_OUT") else { throw XCTSkip("A3_OUT not set") }
        try FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true)
        XCTAssertEqual(env("SWIFT_DETERMINISTIC_HASHING"), "1", "pass TEST_RUNNER_SWIFT_DETERMINISTIC_HASHING=1 (the piece order in a frame follows a Dictionary)")
        return d
    }
    func write(_ lines: [String], _ d: String, _ name: String) throws {
        try (lines.joined(separator: "\n") + "\n").write(toFile: d + "/" + name, atomically: true, encoding: .utf8)
        print("A3LOCK wrote \(lines.count) lines -> \(d)/\(name)")
    }
    func bodyName(_ id: Int) -> String { JellyRoster.baseNames[id] }

    // MARK: hashing (raw bit patterns)

    static let basis: UInt64 = 0xcbf29ce484222325
    static func fnv(_ h: inout UInt64, _ p: UnsafeRawBufferPointer) { for b in p { h = (h ^ UInt64(b)) &* 0x100000001b3 } }
    static func fnvInt(_ h: inout UInt64, _ v: Int) { var x = v; withUnsafeBytes(of: &x) { fnv(&h, $0) } }
    static func hex(_ h: UInt64) -> String { String(format: "%016llx", h) }
    static func hexF(_ f: Float) -> String { String(format: "%08x", f.bitPattern) }
    static func hashCarry(_ c: EyeMaskModel.Carry) -> String {
        var h = basis
        var a = [c.centroid.x, c.centroid.y, c.centroid.z, c.rotation.vector.x, c.rotation.vector.y, c.rotation.vector.z, c.rotation.vector.w, c.squash, c.restCentroid.x, c.restCentroid.y, c.restCentroid.z]
        a.withUnsafeBytes { fnv(&h, $0) }
        return hex(h)
    }
    static func globals() -> String { "g\(hexF(HeadFit.lastGate)) m\(hexF(HeadFit.lastMiss)) w\(hexF(HeadFit.lastWeight))" }
    /// Counts and the bits of every field of a mesh, separately (so a difference says which field).
    static func fields(_ m: RoomMesh) -> String {
        var p = basis, n = basis, c = basis, x = basis
        for v in m.vertices {
            var a = v.pos, b = v.normal, d = v.color
            withUnsafeBytes(of: &a) { fnv(&p, $0) }; withUnsafeBytes(of: &b) { fnv(&n, $0) }; withUnsafeBytes(of: &d) { fnv(&c, $0) }
        }
        m.indices.withUnsafeBytes { fnv(&x, $0) }
        return "v\(m.vertices.count) i\(m.indices.count) p\(hex(p)) n\(hex(n)) c\(hex(c)) x\(hex(x))"
    }
    static func hashBoxes(_ b: [(lo: SIMD3<Float>, hi: SIMD3<Float>)]) -> String {
        var h = basis
        fnvInt(&h, b.count)
        for e in b { var t = [e.lo.x, e.lo.y, e.lo.z, e.hi.x, e.hi.y, e.hi.z]; t.withUnsafeBytes { fnv(&h, $0) } }
        return "b\(b.count) \(hex(h))"
    }

    // MARK: stage (as SweepLockTests)

    @MainActor final class Stage {
        let id: Int, lab: SocialTests.Lab
        var worn = WornSet(), feat = FeatureSet(), mask = SleepMaskSet()
        var outfit: Outfit = [:]
        init(id: Int, lab: SocialTests.Lab) { self.id = id; self.lab = lab }
        var rig: MotionRig { lab.rigs[0] }
    }
    func installBody() { WearBody.install(MotionRig.renderMesh); SkinField.prepare(MotionRig.renderMesh) }
    func configure(_ r: MotionRig, _ id: Int) {
        r.skinner.autoBlink = false; r.brain.feature = JellyRoster.feature(id)
        r.skinner.configureTail(MotionRig.renderMesh); r.skinner.tailOn = r.brain.feature == .spines; r.brain.skinnerRef = r.skinner
        r.brain.autonomy = false; r.brain.expr.enabled = false
    }
    func makeStage(_ id: Int, _ outfit: Outfit, at: SIMD2<Float> = SIMD2(0.2, 0.6), warm: Int = 40) -> Stage {
        let lab = SocialTests.Lab(n: 1, positions: [at], quiet: true, seed: 3)
        SocialTests.keep.append(lab)
        let r = lab.rigs[0]
        configure(r, id)
        installBody()
        let st = Stage(id: id, lab: lab)
        st.outfit = outfit
        installSets(st)
        if outfit[.feet] != nil { r.brain.shoesWorn = true }
        for _ in 0..<warm { step(st) }
        for _ in 0..<30 { _ = skin(r) }
        return st
    }
    func installSets(_ st: Stage) {
        let w = WornSet(); w.body = WearBody.shared; w.soundOn = false
        let f = FeatureSet(); f.body = WearBody.shared
        let m = SleepMaskSet(); m.soundOn = false
        Self.keep.append(contentsOf: [w, f, m] as [AnyObject])
        st.worn = w; st.feat = f; st.mask = m
    }
    func tickWear(_ worn: WornSet, _ feat: FeatureSet, id: Int, featureID: Int, rig r: MotionRig, outfit: Outfit, dt: Float = 1.0 / 60) {
        worn.tick(id: id, brain: r.brain, sim: r.sim, outfit: outfit, role: .none, hideAll: false, instant: false, dt: dt)
        var art: [String] = []
        for s in WearSlot.allCases where s != .feet { if let l = worn.shown(id, s), !l.art.isEmpty { art.append(l.art) } }
        feat.tick(id: id, brain: r.brain, sim: r.sim, feature: JellyRoster.feature(featureID), worn: art, hideAll: false, instant: false, dt: dt)
        if let s = feat.slot(id) { worn.setArtOverride(id, s.fit.hatVariant); r.brain.wingsFolded = s.fit.folded; r.brain.wingFlapLimit = s.fit.flapMax }
    }
    func step(_ st: Stage) {
        let r = st.rig
        st.lab.tick(watching: false)
        r.skinner.jelly.tick(brain: r.brain, sim: r.sim, dt: r.sim.stepDt)
        st.mask.tick(id: 0, brain: r.brain, sim: r.sim, dt: r.sim.stepDt); st.mask.stepPuffs(dt: 1.0 / 60)
        tickWear(st.worn, st.feat, id: 0, featureID: st.id, rig: r, outfit: st.outfit)
        st.worn.stepPuffs(dt: 1.0 / 60)
    }
    func skin(_ r: MotionRig) -> [Float] {
        var d = [Float](repeating: 0, count: MotionRig.renderMesh.vertexCount * 6)
        r.skinner.update(x: r.sim.x, index: MotionRig.renderMesh.index, into: &d)
        return d
    }

    enum Pose: String, CaseIterable { case rest, walk, sit, spring, sleep
        var ticks: Int { switch self { case .rest: return 60; case .walk: return 150; case .sit: return 150; case .spring: return 220; case .sleep: return 200 } }
    }
    func start(_ m: Pose, _ r: MotionRig, _ what: String) {
        func idle(_ k: IdleKind) { r.brain.idleForced = true; XCTAssertTrue(r.brain.idleStart(k, r.sim), "\(what): idleStart(\(k)) was refused") }
        switch m {
        case .rest: break
        case .walk:
            let p = r.sim.bodyPose(iterations: 3).centroid
            r.brain.hurry = false
            r.brain.script = .walk(target: SIMD2(p.x - 3, p.z + 0.2), then: .none); r.brain.activity = .walking; r.brain.scriptT = 0
        case .spring: idle(.superSpring)
        case .sit: idle(.sit)
        case .sleep: idle(.sleep); r.brain.sleep.hold = 500
        }
    }
    func state(_ r: MotionRig) -> String { "\(r.brain.scriptKindName)/\(r.brain.idleState.kind?.rawValue ?? "-")" }

    func limbsFor(_ s: WornSet.Slot, _ sk: [Float]) -> WearLimbs? {
        let body = WearBody.shared; guard WearLimbs.enabled, !body.limbBlocks.isEmpty, s.items.values.contains(where: { $0.scale > 0.001 }) || s.bib != nil else { return nil }
        return WearLimbs.build(blocks: body.limbBlocks) { i in SIMD3(sk[6 * i], sk[6 * i + 1], sk[6 * i + 2]) }
    }

    // MARK: outfits

    static func slotLooks(_ s: WearSlot) -> [WearLook] { WearLook.allCases.filter { $0.slot == s } }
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

    /// Every stretchFollow look paired the only way the wardrobe allows: a face look with a crown-fit hat (a non-stretch hat with a stretch face piece), a head look with a face look.
    /// Neck / body / hands pieces rotate through the catalogue so the pairs also meet every kind of other piece. No shoes (those groups share a rig apart from these).
    func pairOutfits() -> [(String, Outfit)] {
        installBody()
        let stretch = WearLook.allCases.filter { HeadFit.stretchFollow.contains($0) }
        XCTAssertEqual(stretch.count, 32, "HeadFit.stretchFollow looks")
        let faceS = stretch.filter { $0.slot == .face }, headS = stretch.filter { $0.slot == .head }
        XCTAssertEqual(faceS.count + headS.count, 32, "stretch looks are head or face looks")
        let crown = WearLook.allCases.filter { $0.slot == .head && !HeadFit.stretchFollow.contains($0) && (WearMeshes.prepare($0, body: WearBody.shared)?.crownEnclosing ?? false) }
        XCTAssertFalse(crown.isEmpty, "crown-fit hats exist")
        let faceAll = Self.slotLooks(.face), necks = Self.slotLooks(.neck), bodies = Self.slotLooks(.body), hands = Self.slotLooks(.hands)
        var out: [(String, Outfit)] = []
        func extras(_ k: Int) -> Outfit {
            var o: Outfit = [:]
            if !necks.isEmpty { o[.neck] = necks[(k * 3 + 1) % necks.count] }
            if !bodies.isEmpty { o[.body] = bodies[(k * 5 + 2) % bodies.count] }
            if !hands.isEmpty { o[.hands] = hands[(k * 7 + 3) % hands.count] }
            return o
        }
        let nPair = max(faceS.count, crown.count)
        for k in 0..<nPair {                                     // every stretch face look with a crown-fit hat, every crown-fit hat with a stretch face look
            var o = extras(k); o[.head] = crown[k % crown.count]; o[.face] = faceS[k % faceS.count]
            out.append((String(format: "XF%02d", k), o))
        }
        for (k, h) in headS.enumerated() {                       // every stretch head look with a face look (a stretch one and a plain one in turn)
            var o = extras(k + 11); o[.head] = h; o[.face] = faceAll[(k * 3) % faceAll.count]
            out.append((String(format: "XH%02d", k), o))
        }
        return out
    }
    func assertCoverage(_ outs: [(String, Outfit)]) {
        var worn = Set<WearLook>()
        for (_, o) in outs { for l in o.values { worn.insert(l) } }
        for l in WearLook.oneArm { XCTAssertTrue(worn.contains(l), "oneArm \(l) is worn in some outfit") }
        XCTAssertTrue(worn.contains(.wristWarmers))
        for l in WearLook.allCases where l.slot != .feet { XCTAssertTrue(worn.contains(l), "\(l) is worn in some outfit") }
    }

    // MARK: groups (one rig, several outfits)

    func groups(_ id: Int, _ outs: [(String, Outfit)]) -> [[(String, Outfit)]] {
        if JellyRoster.feature(id) == .wings { return outs.map { [$0] } }
        return [outs.filter { $0.1[.feet] != nil }, outs.filter { $0.1[.feet] == nil }].filter { !$0.isEmpty }
    }
    /// One run for a group: a fresh stage, the pose, `sample(tick, skin, stages)` every `every` ticks.
    func drive(_ id: Int, _ group: [(String, Outfit)], _ pose: Pose, every: Int, sample: (Int, [Float], [Stage]) -> Void) {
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
                tickWear(s.worn, s.feat, id: 0, featureID: id, rig: r, outfit: s.outfit)
                s.worn.stepPuffs(dt: 1.0 / 60)
            }
        }
        for _ in 0..<40 { stepAll() }
        for _ in 0..<30 { _ = skin(r) }
        start(pose, r, "\(bodyName(id)) \(group[0].0)... \(pose.rawValue)")
        for t in 0..<pose.ticks {
            stepAll()
            guard t % every == every - 1 else { continue }
            sample(t, skin(r), stages)
        }
        SocialTests.keep.removeAll()
    }

    // MARK: 1. what refreshWear hands to room.setWear

    /// A COPY of the merge loop of GameCare.refreshWear (GameCare+Wear.swift): the wardrobe frame, the feature frame appended with its indices rebased, the boxes. (The real function needs a MelonRenderer.)
    func handed(_ worn: WornSet, _ feat: FeatureSet, ids: [Int], rigs: [MotionRig], skins: [[Float]], time: Float) -> (opaque: RoomMesh, translucent: RoomMesh, boxes: [(lo: SIMD3<Float>, hi: SIMD3<Float>)])? {
        for (k, id) in ids.enumerated() {
            let a = rigs[k]
            if let s = worn.slot(id), s.items.values.contains(where: { $0.scale > 0.001 }) || s.bib != nil { worn.syncCarry(id, sim: a.sim) }
            if worn.shown(id, .hands) != nil { worn.setArms(id, GameCare.armFrames(brain: a.brain, sim: a.sim)) }
        }
        let active = worn.isActive || feat.anyShown
        guard active else { return nil }
        var ptrs: [Int: UnsafePointer<Float>] = [:]
        let bufs: [UnsafeMutablePointer<Float>] = skins.map { s in let p = UnsafeMutablePointer<Float>.allocate(capacity: s.count); p.initialize(from: s, count: s.count); return p }
        defer { for p in bufs { p.deallocate() } }
        for (k, id) in ids.enumerated() { ptrs[id] = UnsafePointer(bufs[k]) }
        var f = worn.frame(theme: RoomTheme(), hidden: false, time: time) { ptrs[$0] }
        var boxes = f.opaque.vertices.isEmpty ? [] : worn.lastBounds
        if feat.anyShown { for (k, id) in ids.enumerated() { feat.syncCarry(id, sim: rigs[k].sim) } }
        let ff = feat.frame(hidden: false) { ptrs[$0] }
        if !ff.vertices.isEmpty {
            let base = UInt32(f.opaque.vertices.count)
            f.opaque.vertices += ff.vertices
            f.opaque.indices.reserveCapacity(f.opaque.indices.count + ff.indices.count)
            for i in ff.indices { f.opaque.indices.append(i + base) }
            boxes += feat.lastBounds
        }
        return (f.opaque, f.translucent, boxes)
    }
    func handedLine(_ h: (opaque: RoomMesh, translucent: RoomMesh, boxes: [(lo: SIMD3<Float>, hi: SIMD3<Float>)])?) -> String {
        guard let h else { return "none" }
        return "op \(Self.fields(h.opaque)) tr \(Self.fields(h.translucent)) \(Self.hashBoxes(h.boxes))"
    }

    func testSetWear() throws {
        let d = try outDir()
        let only = env("A3_BODIES")?.split(separator: ",").compactMap { Int($0) } ?? [0, 2, 4, 1, 3, 6]
        let poses = env("A3_POSES")?.split(separator: ",").compactMap { Pose(rawValue: String($0)) } ?? Pose.allCases
        let outs = Self.packedOutfits() + pairOutfits()
        assertCoverage(outs)
        for id in only {
            var lines: [String] = []
            var empty = 0
            for pose in poses {
                for g in groups(id, outs) {
                    drive(id, g, pose, every: 10) { t, sk, stages in
                        for (k, st) in stages.enumerated() {
                            let h = handed(st.worn, st.feat, ids: [0], rigs: [st.rig], skins: [sk], time: Float(t) / 60)
                            if h == nil || h!.opaque.vertices.isEmpty && h!.translucent.vertices.isEmpty { empty += 1 }
                            lines.append("\(bodyName(id)) \(g[k].0) \(pose.rawValue) t\(String(format: "%03d", t)) \(handedLine(h)) st \(state(st.rig))")
                        }
                    }
                }
            }
            let head = ["# a3_setwear \(bodyName(id)): poses \(poses.map(\.rawValue)) (ticks \(poses.map { "\($0.rawValue)=\($0.ticks)" })), a sample every 10 ticks, \(outs.count) outfits (packed P.. + stretch pairs XF.. / XH..), wings bodies one rig per outfit, others one rig per shoes-or-not group",
                        "# per line: the meshes as refreshWear hands them to room.setWear (a copy of its merge loop): opaque (wardrobe + features, indices rebased) and translucent: counts and the bits of positions / normals / colours / indices; the boxes",
                        "# samples with nothing worn visible (sleep hides hats and face pieces): \(empty)"]
                + outs.map { "# outfit \($0.0): " + Self.describe($0.1) }
            try write(head + lines, d, "a3_setwear_\(id).txt")
        }
    }

    /// Three dressed bodies in ONE WornSet / FeatureSet (what the game builds every frame).
    func testSetWearThreeBodies() throws {
        let d = try outDir()
        let triples = [[0, 2, 4], [3, 1, 6]]
        let outs = pairOutfits() + Self.packedOutfits().filter { $0.1[.feet] == nil }
        var lines: [String] = []
        for ids in triples {
            for pose in Pose.allCases {
                for round in 0..<3 {
                    let lab = SocialTests.Lab(n: 3, positions: [SIMD2(-0.7, 0.6), SIMD2(0.2, 0.6), SIMD2(1.0, 0.7)], quiet: true, seed: 3)
                    SocialTests.keep.append(lab)
                    installBody()
                    let worn = WornSet(); worn.body = WearBody.shared; worn.soundOn = false
                    let feat = FeatureSet(); feat.body = WearBody.shared
                    let masks = (0..<3).map { _ -> SleepMaskSet in let m = SleepMaskSet(); m.soundOn = false; return m }
                    Self.keep.append(contentsOf: [worn, feat] as [AnyObject]); Self.keep.append(contentsOf: masks as [AnyObject])
                    var outfits: [Outfit] = []
                    for (k, id) in ids.enumerated() { configure(lab.rigs[k], id); outfits.append(outs[(round * 17 + k * 5 + id * 3) % outs.count].1) }
                    func stepAll() {
                        lab.tick(watching: false)
                        for (k, id) in ids.enumerated() {
                            let r = lab.rigs[k]
                            r.skinner.jelly.tick(brain: r.brain, sim: r.sim, dt: r.sim.stepDt)
                            masks[k].tick(id: k, brain: r.brain, sim: r.sim, dt: r.sim.stepDt); masks[k].stepPuffs(dt: 1.0 / 60)
                            tickWear(worn, feat, id: k, featureID: id, rig: r, outfit: outfits[k])
                        }
                        worn.stepPuffs(dt: 1.0 / 60)
                    }
                    for _ in 0..<40 { stepAll() }
                    for r in lab.rigs { for _ in 0..<30 { _ = skin(r) } }
                    for r in lab.rigs { start(pose, r, "three \(pose.rawValue)") }
                    for t in 0..<pose.ticks {
                        stepAll()
                        guard t % 10 == 9 else { continue }
                        let sks = lab.rigs.map { skin($0) }
                        let h = handed(worn, feat, ids: [0, 1, 2], rigs: lab.rigs, skins: sks, time: Float(t) / 60)
                        lines.append("\(ids.map(bodyName)) r\(round) \(pose.rawValue) t\(String(format: "%03d", t)) \(handedLine(h)) st \(lab.rigs.map(state).joined(separator: ","))")
                    }
                    SocialTests.keep.removeAll()
                }
            }
        }
        let head = ["# a3_setwear3: three dressed bodies in one WornSet / FeatureSet (ids 0, 1, 2), body triples \(triples.map { $0.map(bodyName) }), poses \(Pose.allCases.map(\.rawValue)), 3 outfit rounds each, a sample every 10 ticks; the meshes as refreshWear hands them to room.setWear"]
        try write(head + lines, d, "a3_setwear3.txt")
    }

    // MARK: 2. HeadFit.carry direct

    /// Four call orders (stretch flag per call) over each case. `call` makes one HeadFit.carry call (uncached: the plain function); `begin` starts a sequence (a cached run resets its cache there, as `frame()` does per body).
    func carryLines(call: (EyeMaskModel.Carry, UnsafePointer<Float>, Bool) -> EyeMaskModel.Carry, begin: () -> Void) -> [String] {
        let orders: [[Bool]] = [[false, true], [true, false], [true, true, false, false], [false, false, true, true]]
        var lines: [String] = []
        let ids = [0, 2, 4, 3, 1, 6]
        for id in ids {
            for pose in Pose.allCases {
                let st = makeStage(id, [.head: .tophat, .face: .glassesRound], warm: 40)
                start(pose, st.rig, "carry")
                for t in 0..<pose.ticks {
                    step(st)
                    guard t % 15 == 14 else { continue }
                    let sk = skin(st.rig)
                    st.worn.syncCarry(0, sim: st.rig.sim)
                    let c0 = st.worn.slot(0)!.carry
                    let body = WearBody.shared
                    var cases: [(String, EyeMaskModel.Carry, [Float])] = []
                    func with(_ name: String, _ f: (inout EyeMaskModel.Carry) -> Void = { _ in }, skin g: ([Float]) -> [Float] = { $0 }) {
                        var c = c0; f(&c); cases.append((name, c, g(sk)))
                    }
                    with("nat")
                    with("up3") { $0.centroid.y += 0.03 }
                    with("up15") { $0.centroid.y += 0.15 }
                    with("sq85") { $0.squash = 0.85 }
                    with("sq120") { $0.squash = 1.2 }
                    with("sq100x") { $0.squash = 1.0; $0.centroid.x += 0.04 }
                    with("nan") { _ in } skin: { s in var s = s; s[6 * body.headIndices[body.headIndices.count / 2]] = .nan; return s }
                    with("collapsed") { _ in } skin: { s in var s = s; for i in body.headIndices { s[6 * i] = 0.1; s[6 * i + 1] = 0.2; s[6 * i + 2] = 0.3 }; return s }
                    with("exact") { _ in } skin: { s in var s = s; for i in body.headIndices { let w = c0.world(body.pos[i]); s[6 * i] = w.x; s[6 * i + 1] = w.y; s[6 * i + 2] = w.z }; return s }
                    for (name, c, s) in cases {
                        for order in orders {
                            HeadFit.maxMiss = 0; HeadFit.lowestSquash = 9
                            begin()
                            var parts: [String] = []
                            s.withUnsafeBufferPointer { p in
                                for stretch in order {
                                    let r = call(c, p.baseAddress!, stretch)
                                    parts.append("\(stretch ? "S" : "N")\(Self.hashCarry(r)) \(Self.globals())")
                                }
                            }
                            lines.append("\(bodyName(id)) \(pose.rawValue) t\(String(format: "%03d", t)) \(name) \(order.map { $0 ? "S" : "N" }.joined()): \(parts.joined(separator: " | ")) mx\(Self.hexF(HeadFit.maxMiss)) lo\(Self.hexF(HeadFit.lowestSquash))")
                        }
                    }
                }
                SocialTests.keep.removeAll()
            }
        }
        return lines
    }
    static let carryHeader = ["# a3_carry: HeadFit.carry called directly on the drawn skin of 6 bodies x 5 poses (a sample every 15 ticks) with 9 cases (natural; centroid up 3 / 15 cm; squash 0.85 / 1.2; squash 1 + 4 cm sideways; one non-finite head vertex; the head collapsed to one point (polar fails); the skin exactly on the carry (no miss))",
                              "# each case in four call orders of (S)tretch / (N)on-stretch calls; per call: the returned carry bits and HeadFit.lastGate / lastMiss / lastWeight; per sequence HeadFit.maxMiss / lowestSquash (reset before each sequence)"]
    func testCarryUncached() throws {
        let d = try outDir()
        let lines = carryLines(call: { c, p, stretch in HeadFit.carry(c, skin: p, body: WearBody.shared, stretch: stretch) }, begin: {})
        try write(Self.carryHeader + lines, d, "a3_carry.txt")
    }

    // MARK: 3. WornSet.emit piece by piece, explicit orders

    /// `emitOne(prepared, &mesh, slot, skin, limbs, scale, time)` is one WornSet.emit call (uncached: no head-fit cache); `begin` starts an order (a cached run resets its cache there, as `frame()` does per body).
    func emitOrderLines(emitOne: (WearPrepared, inout RoomMesh, WornSet.Slot, UnsafePointer<Float>?, WearLimbs?, Float, Float) -> Void, begin: () -> Void, only: [Int]? = nil) -> [String] {
        let pairs = pairOutfits()
        var outs: [(String, Outfit)] = pairs
        for (k, n) in Self.slotLooks(.neck).enumerated() {         // every neck look (levelled / part-follow pieces) with a hat, glasses and a body piece, in every order
            let hat = [WearLook.tophat, .capTeamPink, .crownGold, .beanieStripeNavy][k % 4], face = [WearLook.glassesRound, .gogglesAviator, .heartShades][k % 3]
            outs.append((String(format: "N%02d", k), [.head: hat, .face: face, .neck: n, .body: Self.slotLooks(.body)[k % Self.slotLooks(.body).count]]))
        }
        var lines: [String] = []
        for id in only ?? [0, 2, 4, 3, 1, 6] {
            for pose in [Pose.walk, .sit, .spring] {
                for g in groups(id, outs.filter { $0.1[.feet] == nil }) {
                    drive(id, g, pose, every: 37) { t, sk, stages in
                        for (k, st) in stages.enumerated() {
                            guard let s = st.worn.slot(0) else { continue }
                            st.worn.syncCarry(0, sim: st.rig.sim)
                            let s2 = st.worn.slot(0)!
                            _ = s
                            let looks = [WearSlot.head, .face, .neck, .body].compactMap { sl in s2.items[sl].flatMap { $0.scale > 0.001 ? $0.look : nil } }
                            guard looks.count >= 2 else { continue }
                            var seqs: [[WearLook]] = [looks, looks.reversed()]
                            if looks.count >= 3 { seqs.append(Array(looks[1...] + looks[..<1])); seqs.append(Array(looks[2...] + looks[..<2])) }
                            let limbs = limbsFor(s2, sk)
                            for (si, seq) in seqs.enumerated() {
                                begin()
                                var m = RoomMesh()
                                var parts: [String] = []
                                sk.withUnsafeBufferPointer { p in
                                    for look in seq {
                                        guard let pr = WearMeshes.prepare(look, body: WearBody.shared, art: s2.artOverride[look.art]) else { parts.append("\(look.rawValue):none"); continue }
                                        let first = m.vertices.count, firstI = m.indices.count
                                        emitOne(pr, &m, s2, p.baseAddress, pr.frontOnly ? nil : limbs, s2.items[look.slot]?.scale ?? 1, Float(t) / 60)
                                        var h = Self.basis
                                        m.vertices[first...].withUnsafeBytes { Self.fnv(&h, $0) }; m.indices[firstI...].withUnsafeBytes { Self.fnv(&h, $0) }
                                        parts.append("\(look.rawValue):\(Self.hex(h)) \(Self.globals())")
                                    }
                                }
                                lines.append("\(bodyName(id)) \(g[k].0) \(pose.rawValue) t\(String(format: "%03d", t)) o\(si): \(parts.joined(separator: " | ")) all \(Self.fields(m))")
                            }
                        }
                    }
                }
            }
        }
        return lines
    }
    static let emitHeader = ["# a3_emit_order: WornSet.emit called piece by piece (head, face, neck, body pieces; each outfit's pieces forward, reversed and rotated) after syncCarry, on 6 bodies x walk / sit / spring, a sample every 37 ticks;",
                             "# per piece: hash of the vertices and indices that piece added, the HeadFit last* globals after it; per order the hash fields of the whole mesh. Outfits: the stretch pairs XF / XH and every neck look N.."]
    func testEmitOrderUncached() throws {
        let d = try outDir()
        let lines = emitOrderLines(emitOne: { p, m, s, sk, limbs, scale, time in WornSet.emit(p, into: &m, slot: s, skin: sk, limbs: limbs, scale: scale, time: time) }, begin: {})
        try write(Self.emitHeader + lines, d, "a3_emit_order.txt")
    }

    // MARK: 4. GameCare.shoeFrame

    func shoeRoom() -> (GameCare, [JellyActor], [UnsafeMutablePointer<Float>]) {
        let sm = MotionRig.simMesh, rm = MotionRig.renderMesh
        let emb = embed(simRest: sm.rest, tets: sm.tets, verts: rm.rest)
        let care = GameCare(jellyCount: 3, persistent: false)
        let spots = JellyRoster.spawnSpots(count: 3)
        let actors: [JellyActor] = (0..<3).map {
            let a = JellyActor(id: $0, name: JellyRoster.names[$0], simMesh: sm, renderMesh: rm, embedding: emb, appearance: .berry, firmness: 0.95, damping: 0.45, spawn: spots[$0])
            a.profile = care.jelly($0); a.care = care
            a.sim.arenaCenter = GameCamera.arenaCenter; a.sim.arenaRadius = GameCamera.arenaRadius
            a.reset(drop: 0.35, shift: true)
            let b = BlobBrain.forGame()
            b.attach(renderMesh: rm, synchronous: true)
            b.autonomy = false; b.steerID = $0
            care.wireWorld(b, isBob: $0 == 0)
            a.brain = b
            for _ in 0..<200 { a.sim.step() }
            b.currentPose(a.sim)
            return a
        }
        let bufs = (0..<3).map { _ in UnsafeMutablePointer<Float>.allocate(capacity: rm.vertexCount * 6) }
        Self.keep += actors; Self.keep.append(care)
        return (care, actors, bufs)
    }
    func startShoePose(_ m: Pose, _ a: JellyActor) {
        let b = a.brain!
        switch m {
        case .rest: break
        case .walk: b.request(.goTo(SIMD2(1.4 - Float(a.id) * 1.2, 0.6)))
        case .sit: b.idleForced = true; XCTAssertTrue(b.idleStart(.sit, a.sim))
        case .spring: b.idleForced = true; XCTAssertTrue(b.idleStart(.superSpring, a.sim))
        case .sleep: b.idleForced = true; XCTAssertTrue(b.idleStart(.sleep, a.sim)); b.sleep.hold = 500
        }
    }

    func testShoeFrames() throws {
        let d = try outDir()
        let shoes = WearLook.shoes
        XCTAssertGreaterThanOrEqual(shoes.count, 5)
        var lines: [String] = []
        let rounds = env("A3_SHOE_ROUNDS").flatMap { Int($0) } ?? shoes.count
        for pose in Pose.allCases {
            for k in 0..<rounds {
                let (care, actors, bufs) = shoeRoom()
                defer { for p in bufs { p.deallocate() }; Self.keep.removeAll() }
                care.store.saved.wearables = shoes.map(\.rawValue)
                let wore = (0..<3).map { shoes[(k + $0) % shoes.count] }
                for (i, l) in wore.enumerated() { XCTAssertTrue(care.store.wear(l, on: i), "wear \(l)") }
                for a in actors { startShoePose(pose, a) }
                care.shoeCache = [:]; care.shoeSig = []; care.shoeStats = (0, 0)
                let rm = MotionRig.renderMesh
                for t in 0..<pose.ticks {
                    for a in actors {
                        a.brain!.tick(sim: a.sim, skinner: a.skinner, dt: a.sim.stepDt, touched: false); a.sim.step()
                        var buf = [Float](repeating: 0, count: rm.vertexCount * 6)
                        a.skinner.update(x: a.sim.x, index: rm.index, into: &buf)
                        bufs[a.id].update(from: buf, count: buf.count)
                    }
                    let tm = Float(t) / 60
                    let f = care.shoeFrame(actors, time: tm, drawn: { a in UnsafePointer(bufs[a.id]) })
                    guard t % 6 == 5 else { continue }
                    // the same frame again (nothing moved: reused shells, changed false unless animated), and once without the drawn skin (the rigid beans)
                    let again = care.shoeFrame(actors, time: tm, drawn: { a in UnsafePointer(bufs[a.id]) })
                    let rigid = care.shoeFrame(actors, time: tm)
                    lines.append("\(pose.rawValue) k\(k) \(wore.map(\.rawValue).joined(separator: "+")) t\(String(format: "%03d", t)) first \(Self.fields(f.mesh)) ch\(f.changed ? 1 : 0) again \(Self.fields(again.mesh)) ch\(again.changed ? 1 : 0) rigid \(Self.fields(rigid.mesh)) ch\(rigid.changed ? 1 : 0) stats r\(care.shoeStats.rebuilt) u\(care.shoeStats.reused)")
                }
            }
        }
        let head = ["# a3_shoes: GameCare.shoeFrame (real, per-foot cache included) with three wearers (shoe looks k, k+1, k+2 of WearLook.shoes = \(shoes.map(\.rawValue))), k = 0..<\(rounds), poses \(Pose.allCases.map(\.rawValue)) for every actor, shoeFrame EVERY tick, sampled every 6 ticks:",
                    "# the sampled call (drawn skin), the same call again at once (cache reuse), a call without the drawn skin (rigid beans); mesh counts + bits of positions / normals / colours / indices, the changed flag, the rebuilt / reused counters",
                    "# NOT SEEN: per-species body colour (appearance .berry), the GPU side"]
        try write(head + lines, d, "a3_shoes.txt")
    }

    // MARK: 5. timing (not for byte compare)

    private func nowNs() -> UInt64 { clock_gettime_nsec_np(CLOCK_UPTIME_RAW) }
    private func median(_ a: [Double]) -> Double { a.isEmpty ? 0 : a.sorted()[a.count / 2] }
    private func mean(_ a: [Int]) -> Double { a.isEmpty ? 0 : Double(a.reduce(0, +)) / Double(a.count) }
    func testTimingThreeBodies() throws {
        let d = try outDir()
        var out: [String] = []
        var la = [Double](repeating: 0, count: 3); getloadavg(&la, 3)
        out.append("# machine load avg (1/5/15 min) at start: \(String(format: "%.2f %.2f %.2f", la[0], la[1], la[2]))")
        out.append("malloc_logger installed=\(SweepAllocCounter.install())")
        let sets: [(String, [Int], [Outfit])] = [
            ("3 bodies x (tophat + round glasses + bandana + cape) = 12 pieces", [0, 2, 4], Array(repeating: [.head: .tophat, .face: .glassesRound, .neck: .bandanaCoral, .body: .capeHero], count: 3)),
            ("3 bodies x (hat + glasses + scarf + backpack + wrist) mixed = up to 15 pieces", [0, 2, 4], [[.head: .crownGold, .face: .heartShades, .neck: .scarfCosy, .body: .backpackSky, .hands: .wristbandsSky],
                                                                                               [.head: .hairBow, .face: .gogglesAviator, .neck: .medalGold, .body: .sashSky, .hands: .watchDress],
                                                                                               [.head: .catEars, .face: .monocleGold, .neck: .bowtiePink, .body: .bibPink, .hands: .starBangle]]),
            ("3 bodies x one hat (3 pieces)", [0, 2, 4], Array(repeating: [.head: .tophat], count: 3)),
            ("Pip + Lavender + Pip (spikes + wings features) x (tophat + round glasses + bandana + cape) = 12 pieces + 3 features", [1, 3, 1], Array(repeating: [.head: .tophat, .face: .glassesRound, .neck: .bandanaCoral, .body: .capeHero], count: 3)),
        ]
        for (name, ids, outfits) in sets {
            for pose in [Pose.walk, .spring] {
                let lab = SocialTests.Lab(n: 3, positions: [SIMD2(-0.7, 0.6), SIMD2(0.2, 0.6), SIMD2(1.0, 0.7)], quiet: true, seed: 3)
                SocialTests.keep.append(lab)
                installBody()
                let worn = WornSet(); worn.body = WearBody.shared; worn.soundOn = false
                let feat = FeatureSet(); feat.body = WearBody.shared
                Self.keep.append(contentsOf: [worn, feat] as [AnyObject])
                for (k, id) in ids.enumerated() { configure(lab.rigs[k], id) }
                func stepAll() {
                    lab.tick(watching: false)
                    for (k, id) in ids.enumerated() { let r = lab.rigs[k]; r.skinner.jelly.tick(brain: r.brain, sim: r.sim, dt: r.sim.stepDt); tickWear(worn, feat, id: k, featureID: id, rig: r, outfit: outfits[k]) }
                    worn.stepPuffs(dt: 1.0 / 60)
                }
                for _ in 0..<40 { stepAll() }
                for r in lab.rigs { for _ in 0..<30 { _ = skin(r) }; start(pose, r, "timing") }
                var ts: [Double] = [], allocs: [Int] = [], tf: [Double] = [], af: [Int] = []
                for t in 0..<200 {
                    stepAll()
                    guard t >= 10 else { continue }
                    let sks = lab.rigs.map { skin($0) }
                    for (k, r) in lab.rigs.enumerated() { worn.syncCarry(k, sim: r.sim); feat.syncCarry(k, sim: r.sim); if worn.shown(k, .hands) != nil { worn.setArms(k, GameCare.armFrames(brain: r.brain, sim: r.sim)) } }
                    let bufs: [UnsafeMutablePointer<Float>] = sks.map { s in let p = UnsafeMutablePointer<Float>.allocate(capacity: s.count); p.initialize(from: s, count: s.count); return p }
                    defer { for p in bufs { p.deallocate() } }
                    var best = Double.infinity
                    for rep in 0..<3 {
                        if rep == 0 { allocs.append(SweepAllocCounter.measure { _ = worn.frame(theme: RoomTheme(), time: 0.4) { id in UnsafePointer(bufs[id]) } }.count) }
                        let t0 = nowNs(); _ = worn.frame(theme: RoomTheme(), time: 0.4) { id in UnsafePointer(bufs[id]) }; best = min(best, Double(nowNs() - t0) / 1000)
                    }
                    ts.append(best)
                    var bestF = Double.infinity
                    for rep in 0..<3 {
                        if rep == 0 { af.append(SweepAllocCounter.measure { _ = feat.frame(hidden: false) { id in UnsafePointer(bufs[id]) } }.count) }
                        let t0 = nowNs(); _ = feat.frame(hidden: false) { id in UnsafePointer(bufs[id]) }; bestF = min(bestF, Double(nowNs() - t0) / 1000)
                    }
                    tf.append(bestF)
                }
                out.append(String(format: "%@ %@: WornSet.frame median %.1f us, allocs/frame %.1f; FeatureSet.frame median %.1f us, allocs/frame %.1f", name, pose.rawValue, median(ts), mean(allocs), median(tf), mean(af)))
                SocialTests.keep.removeAll()
            }
        }
        getloadavg(&la, 3)
        out.append("# machine load avg at end: \(String(format: "%.2f %.2f %.2f", la[0], la[1], la[2]))")
        try write(out, d, "a3_timing.txt")
    }
}
