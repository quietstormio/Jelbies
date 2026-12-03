//
//  Skinning.swift
//  Every render vertex (body, seeds, bubbles) follows its embedding tetrahedron.
//  Output layout per vertex: pos xyz + normalized normal xyz (6 floats). Port of skin().
//  Also owns the eyes' blink: after skinning, each eye (and its glint) is flattened toward the eye's skinned centre
//  along the eye's current local up axis. `setEyeOpenness` is the hook for expressions (squints, sleepy, wide).
//

import Foundation
import simd

nonisolated final class Skinner {
    let vertexCount: Int
    private let skinIdx: [Int32]    // 4 sim particle indices per vertex
    private let skinW: [Float]      // 4 barycentric weights per vertex

    // eyes
    private let eyeIdx: [[Int32]]
    private let glintIdx: [[Int32]]
    private let browIdx: [[Int32]]
    private let anchorIdx: [Int32]  // 4 particles per virtual point: [centre0, up0, centre1, up1]
    private let anchorW: [Float]
    private let hasEyes: Bool

    /// Closed eyes are this fraction of full height: reads as a lid line.
    static let closedHeight: Float = 0.08
    /// Expression openness per eye, 0 (shut) ... 1 (open). Combined with the automatic blink.
    private(set) var openness: (left: Float, right: Float) = (1, 1)
    /// Automatic blinking (random 2-6 s apart, ~120 ms, sometimes a double blink). Turn off for scripted expressions.
    var autoBlink = true
    let jelly = JellyJiggle()
    /// The cuddle layer (CuddleJiggle.swift): a drawn skin offset while a finger pets him; a no-op unless active.
    let cuddle = CuddleJiggle()
    private var cuddleMask: [Bool] = [], cuddleMaskLimit = -2
    /// First vertex of the arm / foot / tail blocks (the end of the body egg), from the render mesh in `configureTail`; -1 = not configured (then `armFirst`, else all).
    var bodyVertexLimit = -1
    var dbgJellyOff = UserDefaults.standard.integer(forKey: "JellyOff") != 0
    /// Touch play: 0...1, blurs the skin normals over their neighbours while a finger dents him, so the dent reads as a soft dimple and the steep
    /// walls of the coarse sim mesh never shade as dark brown blotches. 0 = exactly the plain normals (the default, the cost is zero).
    var normalSmoothing: Float = 0
    /// Touch play: where the dent is (world) and how far it reaches. While `normalSmoothing` > 0 only the skin around this point is relaxed
    /// (positions: Taubin lambda|mu, so the folds the coarse sim mesh makes beside the sphere melt into a dimple; then the normals).
    var smoothCenter = SIMD3<Float>(0, 0, 0)
    static let dentInner: Float = 0.40, dentOuter: Float = 0.70
    static let normalPasses = 2, dentPasses = 4, eyeNormalPasses = 6
    private var eyeFixK: [Float] = [1, 1], eyeFixU: [SIMD3<Float>] = [.zero, .zero]
    private var eyeNbStart: [Int32] = [], eyeNb: [Int32] = [], eyeOwner: [Int8] = []
    static let normalInner: Float = 0.5, normalOuter: Float = 0.8
    private var bodyList: [Int32] = [], bodyW: [Float] = [], dentFrame = 0, dentBuiltAt = SIMD3<Float>(1e9, 0, 0)
    private var dentList: [Int32] = [], dentW: [Float] = [], dentTmp: [SIMD3<Float>] = []
    private var adjStart: [Int32] = [], adjList: [Int32] = [], smoothMask: [Bool] = [], smoothTmp: [Float] = []
    private var blinking = false
    private var blinkT: Float = 0             // seconds into the current blink
    private var gap: Float = 0                // pause between the two blinks of a double blink
    private var blinkWait: Float = 2.5
    private var doubleLeft = 0
    private var rng: UInt32 = 0x2F6E2B1
    /// Current eye height factors (closedHeight ... 1) after expression + blink (left, right).
    private(set) var eyeHeight: (left: Float, right: Float) = (1, 1)
    private var blinkOpen: Float = 1

    /// Animation hook (BlobBrain arm paths): additive world-space displacement of some render vertices, plus the AO value
    /// written to those vertices' mat channel (see `takeMatWrites`). Empty = off.
    var overrideVertices: [Int32] = []
    var overrideDelta: [SIMD3<Float>] = []
    var overrideMat: [Float] = []
    /// Touch play (cheek squeeze): additive world-space displacement of some render vertices, applied after skinning. Empty = off.
    var extraVertices: [Int32] = []
    var extraDelta: [SIMD3<Float>] = []
    /// Vertices of the eyes, glints and brows (a skin offset must not drag the face features around).
    var faceFeatureVertices: Set<Int32> { Set(eyeIdx.joined()).union(glintIdx.joined()).union(browIdx.joined()) }
    private var pendingRestore: [Int32] = []

    // MARK: foot beans
    // Each foot is a closed bean (FootBean) in the render mesh, hidden inside the belly at rest. While he moves his feet the brain hands over
    // the bean's world-space vertices (`beanPos`) and a blend 0...1: the bean grows from its hidden skinned shape to the working shape, and the
    // embedded foot's skin (`retractVertices`) is pushed (rest-space deltas, rotated by `retractMatrix`) onto the footless egg at the same time.
    // blend = 0: nothing is touched and the render is bit-identical to the plain skinning.
    var beanFirst: [Int] = []
    nonisolated(unsafe) static var dbgNoArmRetract = UserDefaults.standard.integer(forKey: "ArmNoRetract") != 0
    nonisolated(unsafe) static var dbgNoRetract = UserDefaults.standard.integer(forKey: "LegNoRetract") != 0
    var beanPos: [[SIMD3<Float>]] = [[], []]
    var beanStart: [[SIMD3<Float>]] = [[], []]         // the inset bean in the body-rigid foot pose: where each bean starts from at blend 0
    var beanBlend: Float = 0
    // Pip's tail (TailBean): a block of body vertices after the foot beans. Off (every Jelly but Pip), it is collapsed onto its base pole (zero-area, invisible).
    // On, it sways (walking), wags (happy) and bobs (vertical motion); `tailYaw` / `tailPitch` (deg) are read by the spike layer so the tail spikes ride it.
    var tailFirst = -1, tailOn = false, tailHappy = false
    // Teddy's ears + pom (TeddyBean.swift): a block of body vertices after the tail block. `teddyOn` (Teddy's feature layer sets it) carries the parts rigidly on
    // landmark frames; each part's scale (0 = tucked / collapsed onto its pole, 1 = out) comes from the hat rule and the pop; `teddySway` (deg) is the small follow-through.
    var teddyFirst = -1, teddyOn = false, teddyEarScale: Float = 1, teddyPomScale: Float = 1
    var teddySway = SIMD2<Float>.zero
    var teddyRig: TeddyBean.Rig? = nil
    // The green Jelmiko's two antennas (AntennaBean.swift): a block of body vertices after Teddy's. `antennaOn` (the character's feature) carries them on landmark frames with their own soft
    // lean springs; `antennaScale` (0 = collapsed onto the base poles, 1 = out) comes from the pop (never from a hat: the antennas poke through every hat); `antennaLift` raises the roots onto a tall hat (AntennaFit).
    var antennaDrive = [SIMD2<Float>](repeating: .zero, count: 2)          // (a signature move's antenna shake: AntennaMotion.drive)
    var antennaFirst = -1, antennaOn = false, antennaScale: Float = 1, antennaLift: Float = 0
    var antennaRig: AntennaBean.Rig? = nil
    var antennaMotion = AntennaMotion()
    private var tailLM: [Int] = [], tailLMRest: [SIMD3<Float>] = []
    /// Where Pip's tail block is and which three egg vertices carry it (see TailBean.landmarks).
    func configureTail(_ rm: RenderMesh) {
        bodyVertexLimit = rm.armCapsule?.firstVertex.min() ?? -1
        configureTeddy(rm)
        configureAntennas(rm)
        guard let cap = rm.armCapsule, cap.tailFirst >= 0 else { return }
        tailFirst = cap.tailFirst
        tailLM = TailBean.landmarks(rest: rm.rest, eggLimit: cap.firstVertex.min() ?? rm.vertexCount)
        tailLMRest = tailLM.map { SIMD3(rm.rest[3 * $0], rm.rest[3 * $0 + 1], rm.rest[3 * $0 + 2]) }
        // the swell: the egg's own lower-back vertices near the tail root are pushed out along the tail's start direction (Gaussian falloff, lower back only:
        // TailBean.swellWeight), so the back flows into the tail root as one surface instead of a tube meeting a wall
        let limit = cap.firstVertex.min() ?? rm.vertexCount
        // every Jelbie of a roster shares one render mesh: the swell is worked out once per mesh, not once per body
        var h = Hasher(); h.combine(limit); h.combine(rm.rest)
        let sig = h.finalize()
        Skinner.bumpLock.lock(); defer { Skinner.bumpLock.unlock() }
        if let c = Skinner.bumpCache, c.sig == sig { tailBump = c.bump; return }
        tailBump = []
        for v in 0..<min(limit, rm.rest.count / 3) {
            let d = TailBean.swellVector(SIMD3(rm.rest[3 * v], rm.rest[3 * v + 1], rm.rest[3 * v + 2]))
            if simd_length(d) > 0.003 { tailBump.append((v, d)) }
        }
        Skinner.bumpCache = (sig, tailBump)
    }
    private nonisolated(unsafe) static var bumpCache: (sig: Int, bump: [(Int, SIMD3<Float>)])?
    private static let bumpLock = NSLock()
    private var tailBump: [(Int, SIMD3<Float>)] = []
    private var tailRotLast = matrix_identity_float3x3
    /// After the normal pass: pull the root rings' normals toward the egg's own normal there, so the shading flows from the back into the tail with no tonal step.
    private func blendTailNormals(_ dyn: UnsafeMutablePointer<Float>) {
        let f = tailFirst >= 0 ? tailFirst : TailBean.builtFirst, n = TailBean.vertexCount
        guard tailScale > 0.001, tailLM.count == 3, f >= 0, f + n <= vertexCount else { return }
        for i in 0..<n {
            let w = TailBean.normalBlend[i]
            if w <= 0.001 { continue }
            let o = 6 * (f + i) + 3
            let cur = SIMD3(dyn[o], dyn[o + 1], dyn[o + 2]), ref = tailRotLast * TailBean.bodyNormals[i]
            let m = simd_normalize(cur + (ref - cur) * w)
            if m.x.isFinite { dyn[o] = m.x; dyn[o + 1] = m.y; dyn[o + 2] = m.z }
        }
    }
    private(set) var tailYaw: Float = 0, tailPitch: Float = 0
    /// The tail's motion (TailMotion.swift): what the brain asks (`tailDrive`), the filters / clocks, and each ring's world rotation for the spike layer.
    var tailDrive = TailDrive(), tailMotion = TailMotion()
    /// The seat he stands on (TailSeat in TailMotion.swift): the floor-lying part of the tail lies on it; `tailSeatW` eases 0...1 so hops on / off never pop.
    var tailSeat = TailSeat(), tailSeatW: Float = 0, tailSeatOn = false
    private(set) var tailRingQ: [simd_quatf] = []
    func setTailTip(yaw: Float, pitch: Float) { tailYaw = yaw; tailPitch = pitch }
    func setTailRings(_ q: [simd_quatf]) { tailRingQ = q }
    var tailScaleNow: Float { tailScale }
    private var tailScale: Float = 0, tailInit = false, tailClock: Float = 0, tailLastB = SIMD3<Float>.zero, tailPrimed = false
    var retractVertices: [Int32] = []
    var retractRest: [SIMD3<Float>] = []              // rest-space delta of each retracting vertex onto the footless egg (sunk a little)
    var retractWeight: [Float] = []
    var retractSide: [Int8] = []                      // 0 / 1 = skinned to that foot's sim slab, -1 = belly skin
    var retractMatrix = matrix_identity_float3x3      // body-rigid pose (rotation * squash) that carries a rest delta into the world
    var retractShift: [SIMD3<Float>] = [.zero, .zero]  // how far each sim foot slab sits from the body-rigid pose (world): removed from its vertices
    func clearBeans() { hipSeen = [false, false]; beanBlend = 0; beanPos = [[], []]; beanStart = [[], []] }
    var beansActive: Bool { beanBlend > 0 && beanPos[0].count == FootBean.vertexCount && beanStart[0].count == FootBean.vertexCount && beanFirst.count == 2 }

    // MARK: drawn-space bean guard
    // 2026-10-28 (legs come off): the brain buries the beans against the REST egg in the fitted rigid pose (BlobBrain.attachBean), but what is drawn is the skinned soft
    // body (squash, retract, jiggle, sit / slide deformation): in a drawn-space audit the bean crown was seen 9 mm OUTSIDE the drawn belly while the rest-egg check said
    // -3 cm. So the last step of the skin looks at the DRAWN triangles near each foot: if the deepest sampled crown vertex lies less than `guardTrigger` inside the drawn body,
    // the whole bean is moved along that triangle's inward normal to `guardBury`. Per foot a precomputed list of the egg's triangles around the foot's rest place (no
    // allocation per frame; ~50 us per Jelly).
    static let guardTrigger: Float = 0.010, guardBury: Float = 0.014, guardMaxShift: Float = 0.05, guardReach: Float = 0.55
    static let guardCrown: [Int] = { let c = FootBean.crownIndices; let pole = FootBean.vertexCount - 1; return [pole] + c.enumerated().filter { $0.offset % 3 == 0 && $0.element != pole }.map { $0.element } }()
    var guardEnabled = true
    /// Extra burial while shoes are worn (set by the brain): the shoe shell is a little thicker than the bean, and its own top must lie in the body too.
    var guardExtra: Float = 0
    private(set) var guardTris: [[Int32]] = [[], []]
    private var guardCand: [Int32] = []
    /// What the guard moved each bean by last frame (world), for tests and captures.
    private(set) var guardShift: [SIMD3<Float>] = [.zero, .zero]
    var guardReady: Bool { !guardTris[0].isEmpty && !guardTris[1].isEmpty }
    /// `limit` = index count of the egg proper (RenderMesh.armCapsule.indexFirst): the arm / bean / tail blocks and the decals are not body.
    func configureBeanGuard(rest: [Float], index: [UInt32], limit: Int) {
        for s in 0..<2 {
            let sx: Float = s == 0 ? -1 : 1
            let c = SIMD3<Float>(sx * Float(BobForm.footX), 0.12, Float(BobForm.footZ))
            var list: [Int32] = []
            var t = 0
            while t + 2 < limit {
                var near = false
                for k in 0..<3 {
                    let v = 3 * Int(index[t + k])
                    if simd_distance_squared(SIMD3(rest[v], rest[v + 1], rest[v + 2]), c) < Self.guardReach * Self.guardReach { near = true; break }
                }
                if near { list.append(Int32(index[t])); list.append(Int32(index[t + 1])); list.append(Int32(index[t + 2])) }
                t += 3
            }
            guardTris[s] = list
            // the collar set: egg skin vertices within reach of the foot's rest place (one-piece join, see applyBeanCollar)
            var ids = Set<Int32>()
            for v in list {
                let o = 3 * Int(v)
                if simd_distance(SIMD3(rest[o], rest[o + 1], rest[o + 2]), c) < Self.collarReach { ids.insert(v) }
            }
            collarIds[s] = ids.sorted()
            lbIds[s] = collarIds[s].filter { v in let o = 3 * Int(v); return simd_distance(SIMD3(rest[o], rest[o + 1], rest[o + 2]), c) < Self.lbReach }          // (legs blend: the skin that can meet the piece's wall)
        }
        guardCand = [Int32](repeating: 0, count: max(guardTris[0].count, guardTris[1].count) / 3 + 8)
    }

    private func applyBeanGuard(_ dyn: UnsafeMutablePointer<Float>) {
        guardShift[0] = .zero; guardShift[1] = .zero
        guard guardEnabled, guardReady, beansActive, beanBlend > 0.05 else { return }
        @inline(__always) func P(_ v: Int) -> SIMD3<Float> { SIMD3(dyn[6 * v], dyn[6 * v + 1], dyn[6 * v + 2]) }
        let crown = Self.guardCrown            // (the top pole first: nearly always the deepest vertex, so a buried bean costs one point against ~100 triangles)
        for s in 0..<2 {
            let f = beanFirst[s]
            guardTris[s].withUnsafeBufferPointer { tb in
                /// Triangles with a vertex within `r` of `c`.
                func gather(_ c: SIMD3<Float>, _ r: Float) -> Int {
                    var n = 0, t = 0
                    let R2 = r * r
                    while t < tb.count {
                        if simd_distance_squared(P(Int(tb[t])), c) < R2 { guardCand[n] = Int32(t); n += 1 }
                        t += 3
                    }
                    return n
                }
                /// Burial of `p` (+ inside) by its nearest candidate triangle and that triangle's inward normal.
                func burial(_ p: SIMD3<Float>, _ n: Int) -> (Float, SIMD3<Float>)? {
                    var bd = Float.infinity, sgn: Float = 1, nn = SIMD3<Float>(0, 1, 0)
                    for k in 0..<n {
                        let t = Int(guardCand[k])
                        let a = P(Int(tb[t])), b = P(Int(tb[t + 1])), cc = P(Int(tb[t + 2]))
                        let q = DrawnGeom.closest(p, a, b, cc).0
                        let dd = simd_distance_squared(p, q)
                        if dd < bd { bd = dd; let fn = simd_cross(b - a, cc - a); nn = fn; sgn = simd_dot(p - q, fn) >= 0 ? 1 : -1 }
                    }
                    guard bd.isFinite else { return nil }
                    let l = simd_length(nn)
                    return (-sgn * bd.squareRoot(), l > 1e-12 ? -nn / l : SIMD3(0, 1, 0))
                }
                // the pole: no triangle within 12 cm = buried by more than that
                let pole = P(f + crown[0])
                // (2026-10-31 one-piece: "no triangle within 12 cm" used to return = treated as buried; it can equally mean the bean is far OUTSIDE a squashed / flipped body: widen first)
                var n0 = gather(pole, 0.12)
                if n0 == 0 { n0 = gather(pole, 0.35) }
                if n0 == 0 { return }
                var deepest = -Float.infinity, inward = SIMD3<Float>(0, 1, 0)
                if let r = burial(pole, n0) { deepest = r.0; inward = r.1 }
                if deepest >= Self.guardTrigger + guardExtra { return }
                // not clearly buried: the other crown vertices decide
                var c = SIMD3<Float>.zero
                for i in crown { c += P(f + i) }
                c /= Float(crown.count)
                var rho: Float = 0
                for i in crown { rho = max(rho, simd_distance(P(f + i), c)) }
                let n = gather(c, rho + 0.07)
                for i in crown.dropFirst() {
                    if let r = burial(P(f + i), n), r.0 > deepest { deepest = r.0; inward = r.1 }
                    if deepest >= Self.guardTrigger + guardExtra { return }
                }
                guard deepest.isFinite else { return }
                let sh = inward * min(Self.guardBury + guardExtra - deepest, Self.guardMaxShift)
                guardShift[s] = sh
                for i in 0..<FootBean.vertexCount { let o = 6 * (f + i); dyn[o] += sh.x; dyn[o + 1] += sh.y; dyn[o + 2] += sh.z }
            }
        }
    }


    // MARK: one-piece foot join (2026-10-31)
    // The user's rule is "one solid piece": a foot piece pushed into the body met it at a hard line (a peg with a dark ring) whenever he tipped over. Three parts,
    // all on the DRAWN surface (after every other deformation), so every placement path of the brain (walk, spread, excited, flap-hop, flips, dives ...) is covered at once:
    //  1. applyBeanJoin   the NECK ring of each foot piece is measured against the drawn body triangles; a neck vertex less than `joinMinDepth` inside is pulled inward, the
    //                     rings below it follow with a falling weight: the foot bends at the neck instead of sliding off.
    //  2. applyBeanCollar the body skin around each foot rises along the foot's axis in a rounded fillet (the same first-order smooth-union bump as the arms' collar), so
    //                     the skin flows up into the foot instead of meeting it in a dent ring.
    //  3. (FootBean.mat) the baked crease dark fades out on the foot's top rings, so the visible top reads as the fur continuing from the body.
    /// The neck of the foot piece: its top rings (the two just under the crown pole). The guarantee is per MERIDIAN (a line of ring vertices from the sole to the top): the deepest of
    /// its neck vertices must lie `joinMinDepth` inside the body, so the closed curve where the piece enters the body goes all the way round it (no part of the piece's
    /// outline floats on the surface and slides). Measured against the body's fitted rigid egg (BobForm.bodySDF in the pose the brain fits each frame: smooth, analytic, with a
    /// gradient). The first version measured the DRAWN triangles; near the feet those are unusable (the embedded foot's retracted skin is a folded, inside-out sheet whose normals
    /// call a point 11 cm deep "outside": caught by OnePieceInvariantTests against this very SDF).
    static let joinNeckRings = [FootBean.rings - 2, FootBean.rings - 1]
    nonisolated(unsafe) static var collarRing = 9
    static let joinMinDepth: Float = 0.015, joinMaxPull: Float = 0.06
    static let collarReach: Float = 0.34
    /// Fillet height / reach of the collar (the skin rises along the foot axis by up to `r` around the foot's outline and meets the flat skin tangentially `r` outside it).
    nonisolated(unsafe) static var collarK: Float = 0.07
    /// How far inside the outline the fillet reaches its full height (m), and over how much further in it eases back to 0 (hidden inside the piece).
    nonisolated(unsafe) static var collarIn: Float = 0.03
    nonisolated(unsafe) static var collarInFade: Float = 0.07
    /// glitch-hunt-r2: the collar fades out over the last `collarEdgeFade` of its 0.22 reach along the foot axis instead of a hard cut. `-CollarEdgeEase 0` (env COLLAREDGE_OFF=1) = the cut.
    nonisolated(unsafe) static var collarEdgeEase = ProcessInfo.processInfo.environment["COLLAREDGE_OFF"] != "1" && !(DevArgs.enabled && UserDefaults.standard.object(forKey: "CollarEdgeEase") != nil && UserDefaults.standard.integer(forKey: "CollarEdgeEase") == 0)
    static let collarEdgeFade: Float = 0.06
    /// Set by the brain every tick: false while the locked walk / run gait drives him (the walk-lock golden reads the hard cut there, WalkPolishLockTests).
    var collarEdgeAllowed = true
    nonisolated(unsafe) static var collarCrossing = true          // (false = the old quarter-circle collar that stood tangent to the piece wall: before / after captures)
    var joinEnabled = true, collarEnabled = true
    /// 2026-11-01: 1 = the collar fillet at full height; the brain lowers it while BOTH feet are off the floor (jacks, hops, flips, the run's flight): the fillet pushes skin 7 cm along the foot axis in a polar frame about the piece,
    /// and with a lifted, rounded piece that came out as a saw-toothed rim and a pit round the leg root (the user's 'foot comes off when Teddy jumps'). One foot lifted (the walk's swing) leaves it untouched.
    nonisolated(unsafe) static var collarAirFade = true          // (false = the old collar in the air: before / after captures)
    var collarFade: Float = 1
    static let leashDepth: Float = 0.02, leashMax: Float = 0.6
    /// How far the leash moved each piece last frame (m): 0 = the piece was where the brain put it.
    private(set) var joinLeash: [Float] = [0, 0]
    /// The body-embedded hip of each foot (world, this frame's skin), how far the piece's top pole is from it, and how far the tether pulled the piece.
    private(set) var hipAnchor: [SIMD3<Float>] = [.zero, .zero]
    private var hipSeen = [false, false]
    private(set) var frameDisagree: (Float, Float) = (0, 0)          // (diagnostic) this pass's tail-landmark frame vs the brain's fit: centroid distance, angle
    /// The hip moving farther than this between two skinned frames is a teleport, not motion (a throw covers < 0.3 m a frame).
    nonisolated(unsafe) static var teleportJump: Float = 1.0
    /// Runtime guard: called (foot, pull in m, true = tether / false = leash) for every skinned frame in which the leash or the tether had to move a foot piece, i.e. the brain placed it away from the body. nil in the game;
    /// the feet tests (OnePieceInvariantTests.run) install it so an emote that places feet badly fails in every run, naming itself. `-FootLog 1` records the same frames on the phone.
    nonisolated(unsafe) static var leashObserver: ((Int, Float, Bool) -> Void)? = nil
    private(set) var weldDist: [Float] = [0, 0]
    private(set) var weldPull: [Float] = [0, 0]
    /// FootLog: the deepest of the piece's top vertices inside the fitted egg BEFORE the leash moved it (m, + inside; < 0 = the piece's top was outside the body), each foot. 1 = not measured.
    private(set) var leashPre: [Float] = [1, 1]
    /// The longest a leg may be (pole to hip, m). Set from the longest the walk, run, hop, flip ... ever reach (OnePieceInvariantTests prints the measured maximum per move).
    nonisolated(unsafe) static var weldReach: Float = 0.55
    /// Body tilt (rad, set by the brain each frame): the neck guarantee fades in between 0.3 and 0.6 rad, so the upright walk / run (the locked gait, whose toes legitimately stand out of the skin) is never touched; it is the tipped-over body (side roll, flips, dives, faceplants, held, thrown) whose feet must not slide.
    var joinTilt: Float = 0
    /// The fitted rigid pose of the body this frame (set by the brain with `joinTilt`): centroid, rotation, rest centroid.
    var joinPose: (centroid: SIMD3<Float>, rotation: simd_quatf, restCentroid: SIMD3<Float>)? = nil
    /// Per foot: the deepest pull the neck guarantee applied last frame (m), the foot axis (out of the body), for tests and captures.
    private(set) var joinPull: [Float] = [0, 0]
    private(set) var collarAxis: [SIMD3<Float>] = [SIMD3(0, -1, 0), SIMD3(0, -1, 0)]
    private var collarIds: [[Int32]] = [[], []]
    private var joinBuiltFor = -1
    /// The dent the skin keeps around each foot piece (m): the retract sinks a belly skin vertex near the foot to `retractSink` under the footless egg; the collar must give that back
    /// (the dent ring of the old join). Diagnostic, every frame the pieces are out.
    private(set) var joinDent: [Float] = [0, 0]
    private var retractK: [Int32] = []
    private var joinDef = [Float](repeating: 0, count: FootBean.around)
    private var joinDD = [SIMD3<Float>](repeating: .zero, count: FootBean.around)
    private var collarAng = [Float](repeating: 0, count: 3 * FootBean.around), collarRad = [Float](repeating: 0, count: 3 * FootBean.around)
    private var joinDir = [SIMD3<Float>](repeating: .zero, count: FootBean.around)

    func ensureJoinTris() {
        guard joinBuiltFor != retractVertices.count else { return }
        retractK = [Int32](repeating: -1, count: vertexCount)
        for (k, v) in retractVertices.enumerated() { retractK[Int(v)] = Int32(k) }
        joinBuiltFor = retractVertices.count
    }

    /// Depth (m, + inside) of world point `p` in the fitted rigid egg, and the world direction that moves it deeper.
    @inline(__always) static func fittedDepth(_ p: SIMD3<Float>, _ pose: (centroid: SIMD3<Float>, rotation: simd_quatf, restCentroid: SIMD3<Float>)) -> (Float, SIMD3<Float>) {
        let q = pose.restCentroid + pose.rotation.inverse.act(p - pose.centroid)
        let sx: Float = q.x < 0 ? -1 : 1
        let qd = SIMD3<Double>(Double(abs(q.x)), Double(q.y), Double(q.z))
        let d = -Float(BobForm.bodySDF(qd))
        let g = BobForm.eggGradient(qd)
        let gl = Float(simd_length(g))
        let dirR = gl > 1e-9 ? SIMD3<Float>(-sx * Float(g.x), -Float(g.y), -Float(g.z)) / gl : SIMD3<Float>(0, 1, 0)
        return (d, pose.rotation.act(dirR))
    }

    /// The body's rigid frame from THIS pass's skin: the three back landmark vertices (the tail's anchors) skinned with the body. `joinPose` (the brain's fit, set after each sim step) is used while it agrees with it;
    /// if a stale or missing fit disagrees (a body re-skinned from another sim state than the one the brain last fitted: centroid > 6 cm or rotation > 0.2 rad apart), this frame's own wins.
    /// 2026-11-01: the 3 back landmarks are a RIGID frame read off a soft body: a sitting / sliding body (squashed, slumped) puts them 6-8 cm / 6-12 deg off the brain's fit with nothing wrong (the old 6 cm / 0.2 rad switch
    /// made the leash judge the foot against an egg displaced by that, and fire 5-15 cm in sit, sway, decor seats, the slide). A stale or missing fit is metres / radians off, far past these.
    nonisolated(unsafe) static var frameDisagreeDist: Float = 0.12, frameDisagreeAngle: Float = 0.35
    private func bodyFrame(_ dyn: UnsafeMutablePointer<Float>) -> (centroid: SIMD3<Float>, rotation: simd_quatf, restCentroid: SIMD3<Float>)? {
        guard let jp = joinPose else { return nil }
        guard tailLM.count == 3 else { return jp }
        func lm(_ k: Int) -> SIMD3<Float> { let o = 6 * tailLM[k]; return SIMD3(dyn[o], dyn[o + 1], dyn[o + 2]) }
        func frame(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>) -> simd_float3x3 {
            let x = simd_normalize(b - a), z = simd_normalize(simd_cross(x, c - a)), y = simd_cross(z, x)
            return simd_float3x3(columns: (x, y, z))
        }
        let rr = tailLMRest, ss = [lm(0), lm(1), lm(2)]
        let Rot = frame(ss[0], ss[1], ss[2]) * frame(rr[0], rr[1], rr[2]).transpose
        let q = simd_quatf(Rot)
        guard q.vector.x.isFinite && q.vector.w.isFinite else { return jp }
        let Cr = (rr[0] + rr[1] + rr[2]) / 3, Cs = (ss[0] + ss[1] + ss[2]) / 3
        let own = (centroid: Cs + Rot * (jp.restCentroid - Cr), rotation: q, restCentroid: jp.restCentroid)
        let dc = simd_distance(own.centroid, jp.centroid)
        let ang = 2 * acosf(min(1, abs(simd_dot(own.rotation.vector, jp.rotation.vector))))
        frameDisagree = (dc, ang)
        return (dc > Self.frameDisagreeDist || ang > Self.frameDisagreeAngle) ? own : jp
    }

    private func applyBeanJoin(_ dyn: UnsafeMutablePointer<Float>) {
        joinPull = [0, 0]
        joinLeash = [0, 0]
        leashPre = [1, 1]
        weldPull = [0, 0]
        // THE TETHER: the piece's top pole may be at most `weldReach` from the body-embedded hip; farther, the whole piece is brought back along the line to the hip. No brain pose, no timing, no stale
        // fitted pose enters this: the hip is skinned from the same sim state in the same pass.
        if joinEnabled, beansActive, beanBlend > 0.05 {
            for s in 0..<2 {
                let f = beanFirst[s], o = 6 * (f + FootBean.vertexCount - 1)
                let d = SIMD3(dyn[o], dyn[o + 1], dyn[o + 2]) - hipAnchor[s]
                let L = simd_length(d)
                weldDist[s] = L
                if L > Self.weldReach && L.isFinite {
                    let sh = -d / L * (L - Self.weldReach)
                    weldPull[s] = L - Self.weldReach
                    for i in 0..<FootBean.vertexCount { let q = 6 * (f + i); dyn[q] += sh.x; dyn[q + 1] += sh.y; dyn[q + 2] += sh.z }
                }
            }
        }
        // THE LEASH (2026-10-31, user's phone: a foot lying on the floor 15 cm from a rolling Teddy during a frame-hitch burst): whatever put a foot piece away from the body, the last step of the skin
        // brings it back. Ungated: the deepest of the piece's top vertices (rings 11, 12, the pole) must lie `leashDepth` inside the fitted egg; the brain's own clamp keeps >= 4 cm there in every
        // move, so this never touches a piece that is where the brain put it (the locked walk).
        if joinEnabled, beansActive, beanBlend > 0.05, let pose = bodyFrame(dyn) {
            for s in 0..<2 {
                let f = beanFirst[s], A = FootBean.around
                var first = true
                for _ in 0..<3 {          // (the egg's gradient points straight in only near the surface: a piece far away comes in over a few passes)
                    var best = -Float.infinity, dir = SIMD3<Float>(0, 1, 0)
                    func probe(_ v: Int) {
                        let (d, g) = Self.fittedDepth(SIMD3(dyn[6 * v], dyn[6 * v + 1], dyn[6 * v + 2]), pose)
                        if d > best { best = d; dir = g }
                    }
                    probe(f + FootBean.vertexCount - 1)
                    for r in Self.joinNeckRings { for j in stride(from: 0, to: A, by: 2) { probe(f + 1 + A * r + j) } }
                    if first { leashPre[s] = best; first = false }
                    if best >= Self.leashDepth { break }
                    let pull = min(Self.leashDepth - best, Self.leashMax)
                    joinLeash[s] += pull
                    let sh = dir * pull
                    for i in 0..<FootBean.vertexCount { let o = 6 * (f + i); dyn[o] += sh.x; dyn[o + 1] += sh.y; dyn[o + 2] += sh.z }
                }
            }
        }
        if let obs = Self.leashObserver {          // (the runtime guard: only when someone listens, and only on the rare frame the leash / tether had to act)
            for s in 0..<2 where joinLeash[s] > 0.002 || weldPull[s] > 0.002 { obs(s, max(joinLeash[s], weldPull[s]), weldPull[s] > 0.002) }
        }
        let gate = max(0, min(1, (joinTilt - 0.3) / 0.3)), gateW = gate * gate * (3 - 2 * gate)
        guard joinEnabled, gateW > 0.001, beansActive, beanBlend > 0.05, let pose = bodyFrame(dyn) else { return }
        @inline(__always) func P(_ v: Int) -> SIMD3<Float> { SIMD3(dyn[6 * v], dyn[6 * v + 1], dyn[6 * v + 2]) }
        let A = FootBean.around, rings = Self.joinNeckRings
        for s in 0..<2 {
            let f = beanFirst[s]
            var any = false
            for j in 0..<A {
                var best = -Float.infinity, dir = SIMD3<Float>(0, 1, 0)
                for r in rings {
                    let (d, g) = Self.fittedDepth(P(f + 1 + A * r + j), pose)
                    if d > best { best = d; dir = g }
                }
                joinDef[j] = max(0, Self.joinMinDepth - best)
                joinDir[j] = dir
                if joinDef[j] > 0 { any = true }
            }
            if !any { continue }
            var mean = SIMD3<Float>.zero
            for j in 0..<A {
                let nb = max(joinDef[(j + 1) % A], joinDef[(j + A - 1) % A])
                let d = min(max(joinDef[j], 0.6 * nb), Self.joinMaxPull) * gateW
                joinDD[j] = joinDir[j] * d; mean += joinDD[j]
                joinPull[s] = max(joinPull[s], d)
            }
            mean /= Float(A)
            let top = rings[0]
            for r in 0..<FootBean.rings {
                let w: Float = r >= top ? 1 : (r == top - 1 ? 0.67 : r == top - 2 ? 0.33 : r == top - 3 ? 0.1 : 0)
                if w == 0 { continue }
                for j in 0..<A { let o = 6 * (f + 1 + A * r + j); let d = joinDD[j] * w; dyn[o] += d.x; dyn[o + 1] += d.y; dyn[o + 2] += d.z }
            }
            let o = 6 * (f + FootBean.vertexCount - 1); dyn[o] += mean.x; dyn[o + 1] += mean.y; dyn[o + 2] += mean.z
        }
    }

    private func applyBeanCollar(_ dyn: UnsafeMutablePointer<Float>) {
        joinDent = [0, 0]
        guard guardReady, beansActive, beanBlend > 0.05 else { return }
        ensureJoinTris()
        @inline(__always) func P(_ v: Int) -> SIMD3<Float> { SIMD3(dyn[6 * v], dyn[6 * v + 1], dyn[6 * v + 2]) }
        let A = FootBean.around, cr = Self.collarRing
        let kk = Self.collarK
        for s in 0..<2 {
            let f = beanFirst[s]
            let sole = P(f), top = P(f + FootBean.vertexCount - 1)
            let al = simd_length(sole - top); if al < 1e-4 { continue }
            let a = (sole - top) / al
            collarAxis[s] = a
            let tmp: SIMD3<Float> = abs(a.y) < 0.9 ? SIMD3(0, 1, 0) : SIMD3(1, 0, 0)
            let e1 = simd_normalize(simd_cross(a, tmp)), e2 = simd_cross(a, e1)
            var c = SIMD3<Float>.zero
            for j in 0..<A { c += P(f + 1 + A * cr + j) }
            c /= Float(A)
            // the outline the skin meets: the widest of the piece's rings 7...9 in the polar frame about the neck centre (the toe slopes down, so ring 9 alone is far narrower than the foot's footprint)
            let outlineRings = [cr - 2, cr - 1, cr]
            for (k, rr) in outlineRings.enumerated() {
                for j in 0..<A {
                    let u = P(f + 1 + A * rr + j) - c
                    let x = simd_dot(u, e1), y = simd_dot(u, e2)
                    collarAng[k * A + j] = atan2f(y, x); collarRad[k * A + j] = (x * x + y * y).squareRoot()
                }
            }
            func wrap(_ x: Float) -> Float { var v = x; while v > .pi { v -= 2 * .pi }; while v < -.pi { v += 2 * .pi }; return v }
            for vi in collarIds[s] {
                let v = Int(vi), p = P(v), u = p - c
                let h = simd_dot(u, a)
                if abs(h) > 0.22 { continue }
                // glitch-hunt-r2: the collar's reach along the foot axis used to end in a hard cut at 0.22: as a foot lifted (the wave's foot, a hop's tuck) skin vertices crossed it and their
                // fillet (up to `collarK`, 7 cm) switched on / off in one step (4-7 cm pops of the belly skin over the foot). It now fades out over the last `collarEdgeFade`.
                let eu = min(1, max(0, (abs(h) - (0.22 - Self.collarEdgeFade)) / Self.collarEdgeFade)), edge: Float = Self.collarEdgeEase && collarEdgeAllowed ? 1 - eu * eu * (3 - 2 * eu) : 1
                let x = simd_dot(u, e1), y = simd_dot(u, e2)
                let rr = (x * x + y * y).squareRoot()
                let th = atan2f(y, x)
                var R: Float = 0
                for k in 0..<3 {
                    var Rk = collarRad[k * A]
                    for j in 0..<A {
                        let j1 = (j + 1) % A
                        let a0 = collarAng[k * A + j], da = wrap(collarAng[k * A + j1] - a0); if abs(da) < 1e-5 { continue }
                        let t = wrap(th - a0) / da
                        if t >= 0 && t <= 1 { Rk = collarRad[k * A + j] + (collarRad[k * A + j1] - collarRad[k * A + j]) * t; break }
                    }
                    R = max(R, Rk)
                }
                let dd = rr - R
                var inward: Float = 0
                let rk = Int(retractK[v])
                if rk >= 0, retractSide[rk] < 0 { inward = Float(BlobBrain.retractSink) * retractWeight[rk] * beanBlend }
                if dd >= kk { joinDent[s] = max(joinDent[s], inward); continue }
                // fillet that CROSSES the wall (2026-11-10, the user's "feet look like separate pieces"): one smoothstep from 0 (tangent to the flat skin, kk outside the outline) up to kk
                // (`collarIn` inside the outline), so at the wall the skin slopes in at ~45 degrees and goes on rising into the piece, where it is hidden. The old quarter circle stood
                // VERTICAL at the outline and fell back inside it: a ridge whose crest lay along the piece's wall, tangent to it, so where the two meshes crossed wandered with the 2 cm
                // skin triangles (the sawtooth join). Deeper inside it eases back down, hidden in the piece (the skin is under the foot there).
                var bump: Float
                let kin = Self.collarIn
                if !Self.collarCrossing {          // (the old quarter circle, for before / after captures and FootJoinLineTests' self-check)
                    if dd <= 0 { bump = kk * max(0, 1 + dd / 0.03) } else { let q = kk - dd; bump = kk - (kk * kk - q * q).squareRoot() }
                } else if dd <= -kin { bump = kk * max(0, 1 - (-kin - dd) / Self.collarInFade) }
                else { let t = (kk - dd) / (kk + kin); bump = kk * t * t * (3 - 2 * t) }
                bump *= collarEnabled ? beanBlend * (Self.collarAirFade ? collarFade : 1) * edge : 0
                joinDent[s] = max(joinDent[s], inward - bump)
                let o = 6 * v
                dyn[o] += a.x * bump; dyn[o + 1] += a.y * bump; dyn[o + 2] += a.z * bump
            }
        }
    }


    // MARK: walking arm capsules
    // The same scheme for the arms: while the walking arm is active the brain poses the closed ArmCapsule of each side in world space (`armPos`,
    // blended from `armStart` = the rest nub by `armBlend`) and the rest nub's skin (`armRetract*`, rest-space deltas onto the ARMLESS egg, sunk a
    // little, rotated by `armRetractMatrix`) retracts under it at the same time, so the junction is a crease, not a fillet. blend = 0: untouched.
    var armFirst: [Int] = []
    var armPos: [[SIMD3<Float>]] = [[], []]
    var armStart: [[SIMD3<Float>]] = [[], []]
    var armBlend: Float = 0
    var armRetractVertices: [Int32] = []
    var armRetractRest: [SIMD3<Float>] = []
    var armRetractWeight: [Float] = []
    var armRetractMatrix = matrix_identity_float3x3
    /// Fillet collar (ArmCap.collar): the skin ring around each capsule arm's base, pushed outward along the egg normal (world delta per vertex, scaled by
    /// `armBlend`) so the base melts into the body like the wave's SDF fillet instead of showing a joint line.
    var armCollarVertices: [Int32] = []
    var armCollarDelta: [SIMD3<Float>] = []
    func clearArmCapsules() { armBlend = 0; armPos = [[], []]; armStart = [[], []]; armCollarDelta = [] }
    // W1d: render-side skin offsets (the physics version of the shear was eaten by the tets). `skinVerts` = body skin + face decals (not the capsules / beans);
    // `shearW` = (1 - y/Htop)^2 of the rest height, `lobeW[s]` = the lobe weight of leg s (Gaussian in the xz distance to that leg's rest footprint x a height falloff).
    // Per frame the brain sets `shearVec` (world offset at the floor) and `lobeD[s]` (world offset of the skin over foot s: the body 'picks up' with the foot).
    var skinVerts: [Int32] = []
    var shearW: [Float] = []
    var lobeW: [[Float]] = [[], []]
    var shearVec = SIMD3<Float>(0, 0, 0)
    var lobeD: [SIMD3<Float>] = [.zero, .zero]
    var armCapsulesActive: Bool { armBlend > 0 && armPos[0].count == ArmCapsule.vertexCount && armStart[0].count == ArmCapsule.vertexCount && armFirst.count == 2 }

    /// Render vertices embedded in a tet that touches any of `particles` (e.g. the foot slab prisms, whose corners are the sole particles).
    func vertices(touching particles: Set<Int32>) -> [Int32] {
        var out: [Int32] = []
        for v in 0..<vertexCount {
            let i4 = 4 * v
            if particles.contains(skinIdx[i4]) || particles.contains(skinIdx[i4 + 1]) || particles.contains(skinIdx[i4 + 2]) || particles.contains(skinIdx[i4 + 3]) { out.append(Int32(v)) }
        }
        return out
    }

    /// Switch the override off; the mat values written so far are restored by the next `takeMatWrites`.
    func clearOverride() {
        if !overrideVertices.isEmpty { pendingRestore = overrideVertices }
        overrideVertices = []; overrideDelta = []; overrideMat = []
    }

    /// What the renderer must write into its static mat channel now: the current AO values while an override runs, then
    /// (once) `values == nil` = restore the baked values of the vertices just released. nil = nothing to do.
    func takeMatWrites() -> (vertices: [Int32], values: [Float]?)? {
        if !overrideVertices.isEmpty { return (overrideVertices, overrideMat) }
        if !pendingRestore.isEmpty { let v = pendingRestore; pendingRestore = []; return (v, nil) }
        return nil
    }

    // antennae (Honey): rigid crown frame + spring-follow wobble
    private struct Antenna {
        var first: Int, count: Int
        var anchorIdx: [Int32]      // 3 points x 4 particles
        var anchorW: [Float]        // 3 points x 4 weights
        var local: [Float]          // per vertex, coordinates in the rest crown frame (3 each)
        var weights: [Float]
        var tipLocal: SIMD3<Float>
        var p = SIMD3<Float>(0, 0, 0), v = SIMD3<Float>(0, 0, 0)
        var started = false
    }
    private var antennae: [Antenna] = []
    private(set) var frameDt: Float = 1.0 / 60

    init(simTets: [UInt32], embedding: (tetOf: [UInt32], w: [Float]), vertexCount: Int, eyes: EyeRig? = nil,
         antennae rig: AntennaRig? = nil) {
        self.vertexCount = vertexCount
        var idx = [Int32](repeating: 0, count: vertexCount * 4)
        for v in 0..<vertexCount {
            let t = Int(embedding.tetOf[v])
            for k in 0..<4 { idx[4 * v + k] = Int32(simTets[4 * t + k]) }
        }
        skinIdx = idx
        skinW = embedding.w
        if let e = eyes {
            eyeIdx = e.eye; glintIdx = e.glint; browIdx = e.brow
            var ai = [Int32](repeating: 0, count: 16)
            for p in 0..<4 { let t = Int(e.anchorTet[p]); for k in 0..<4 { ai[4 * p + k] = Int32(simTets[4 * t + k]) } }
            anchorIdx = ai; anchorW = e.anchorW
            hasEyes = true
        } else {
            eyeIdx = [[], []]; glintIdx = [[], []]; browIdx = [[], []]; anchorIdx = []; anchorW = []; hasEyes = false
        }
        if let r = rig {
            for (k, info) in r.info.enumerated() {
                var ai = [Int32](repeating: 0, count: 12), aw = [Float](repeating: 0, count: 12)
                for p in 0..<3 {
                    let t = Int(r.anchorTet[3 * k + p])
                    for j in 0..<4 { ai[4 * p + j] = Int32(simTets[4 * t + j]); aw[4 * p + j] = r.anchorW[4 * (3 * k + p) + j] }
                }
                let bp = info.basePoints
                let c = SIMD3(bp[0], bp[1], bp[2]), u = SIMD3(bp[3], bp[4], bp[5]), sd = SIMD3(bp[6], bp[7], bp[8])
                let fr = Self.faceFrame(c, u, sd)
                var loc = [Float](repeating: 0, count: 3 * info.vertexCount)
                for i in 0..<info.vertexCount {
                    let v = info.firstVertex + i
                    let d = SIMD3(r.restVerts[3 * v], r.restVerts[3 * v + 1], r.restVerts[3 * v + 2]) - c
                    loc[3 * i] = simd_dot(d, fr.x); loc[3 * i + 1] = simd_dot(d, fr.y); loc[3 * i + 2] = simd_dot(d, fr.z)
                }
                let td = info.tip - c
                antennae.append(Antenna(first: info.firstVertex, count: info.vertexCount, anchorIdx: ai, anchorW: aw,
                                        local: loc, weights: info.weights,
                                        tipLocal: SIMD3(simd_dot(td, fr.x), simd_dot(td, fr.y), simd_dot(td, fr.z))))
            }
        }
    }

    private static func faceFrame(_ c: SIMD3<Float>, _ u: SIMD3<Float>, _ s: SIMD3<Float>) -> (x: SIMD3<Float>, y: SIMD3<Float>, z: SIMD3<Float>) {
        let y = simd_normalize(u - c)
        var x = s - c; x -= y * simd_dot(x, y)
        x = simd_length(x) < 1e-6 ? SIMD3(1, 0, 0) : simd_normalize(x)
        return (x, y, simd_cross(x, y))
    }

    // MARK: eye controls

    /// Expression hook: 0 = shut (lid line), 1 = fully open. Independent per eye (winks, squints).
    func setEyeOpenness(left: Float, right: Float) {
        openness = (max(0, min(1, left)), max(0, min(1, right)))
        refreshEyeHeight()
    }
    func setEyeOpenness(_ both: Float) { setEyeOpenness(left: both, right: both) }

    /// Start a blink now (optionally a quick double blink).
    func blinkNow(double: Bool = false, duration: Float = 0.12) {
        blinking = true; blinkT = 0; doubleLeft = double ? 1 : 0; gap = 0; blinkDur = duration; autoHold = 1.0
    }
    // W1c: while he walks the brows are kept RIGID to the face frame (the eye pair's frame) instead of following the jelly's local skin deformation,
    // which tilted the two brows differently (non-parallel) as the belly shears. `browsRigid` is set by the brain; the blend eases in / out over ~0.3 s.
    var browsRigid = false
    /// Dining only: while true, each brow whose slant as the fixed game camera sees it (inner end up, rad) falls below `browFloor` is turned in the
    /// screen plane (about the view axis, through its centre) up to that floor, so a leaning / turned head never reads angry. Eases in / out; off = the
    /// rest face, untouched.
    var browCounterOn = false
    static let browFloor: Float = 0.08          // a little friendly: the measured slant is only matched to ~0.13 rad on a heavily turned head
    private var browCW: Float = 0
    /// Lobby portraits: the plain rest face for one `update` (no brow tilt / raise, no rigid or counter-rotated brows, eyes fully open, no blink), whatever the mood is right now;
    /// the live face comes back after. The skinner's own blend state is saved and restored, so the next real frame is not disturbed.
    func withNeutralFace<T>(_ body: () -> T) -> T {
        let live = (browRaise, browTilt, openness, eyeHeight, blinking, blinkOpen, browW, browCW, browsRigid, browCounterOn)
        browRaise = [0, 0]; browTilt = [0, 0]; openness = (1, 1); eyeHeight = (1, 1); blinking = false; blinkOpen = 1
        browW = 0; browCW = 0; browsRigid = false; browCounterOn = false
        defer {
            browRaise = live.0; browTilt = live.1; openness = live.2; eyeHeight = live.3; blinking = live.4; blinkOpen = live.5
            browW = live.6; browCW = live.7; browsRigid = live.8; browCounterOn = live.9
        }
        return body()
    }
    /// Lobby pictures: the arms AT REST for one `update` (the plain nubs the body is made with: no walking / social / dining capsule, no wave or touch skin offsets, no wave fillet), whatever the live
    /// Jelmiko is doing right now (waving, in a trick, mid-bath, holding something up). The live arm state is saved and put back after, so the next real frame is not disturbed.
    func withRestArms<T>(_ body: () -> T) -> T {
        let live = (armBlend, armPos, armStart, armCollarDelta, overrideVertices, overrideDelta, overrideMat, extraVertices, extraDelta, waveFit, waveBlend, pendingRestore)
        armBlend = 0; armPos = [[], []]; armStart = [[], []]; armCollarDelta = []
        overrideVertices = []; overrideDelta = []; overrideMat = []; extraVertices = []; extraDelta = []
        waveFit = nil; for k in waveBlend.indices { waveBlend[k] = .zero }
        defer {
            armBlend = live.0; armPos = live.1; armStart = live.2; armCollarDelta = live.3
            overrideVertices = live.4; overrideDelta = live.5; overrideMat = live.6; extraVertices = live.7; extraDelta = live.8
            waveFit = live.9; waveBlend = live.10; pendingRestore = live.11
        }
        return body()
    }
    /// The game camera as it is NOW (the screen-space brow measure multiplies by the live aspect, so the matrix must use it too: a frozen portrait one skews the slant in landscape).
    private static var gameViewProj: simd_float4x4 { M4.mul(M4.perspective(fovy: GameCamera.fovY, aspect: GameCamera.aspect, near: 0.3, far: 60),
                                                           M4.lookAt(eye: GameCamera.eye, at: GameCamera.target, up: SIMD3(0, 1, 0))) }
    private var browW: Float = 0
    private var browRest: [[SIMD3<Float>]] = [[], []]
    private var browMidRest = SIMD3<Float>(0, 0, 0)
    private var browFrameRest = simd_float3x3(1)
    private var browEyeRest: [SIMD3<Float>] = [SIMD3(0, 0, 0), SIMD3(0, 0, 0)]
    var browsPrepared: Bool { !browRest[0].isEmpty }
    /// Expression brows (BlobBrain+Expression.swift): per brow (0 = -x) a raise along the face's up axis (rest units) and a tilt about the brow's own centre
    /// (rad, + = inner end up). Both 0 = exactly the existing brows (the rigid path runs only while `browsRigid` or an expression is on; off, `browW` decays to 0
    /// and the plain skinned brows are untouched). Ignored while the dining counter-rotation runs.
    var browRaise: [Float] = [0, 0]
    var browTilt: [Float] = [0, 0]
    var browExpressionOn: Bool { !browCounterOn && (browRaise[0] != 0 || browRaise[1] != 0 || browTilt[0] != 0 || browTilt[1] != 0) }
    /// Current blend of the rigid-brow path (tests).
    var browRigidBlend: Float { browW }
    private var browCentreOff: [SIMD3<Float>] = [.zero, .zero]
    /// Orthonormal frame (columns x, y, z) of the face: x along the eye line, y toward the brows (perpendicular to x), z = x cross y.
    private static func browFaceFrame(_ e0: SIMD3<Float>, _ e1: SIMD3<Float>, _ bm: SIMD3<Float>) -> simd_float3x3 {
        let xa = simd_normalize(e1 - e0)
        var y = bm - (e0 + e1) / 2; y -= xa * simd_dot(y, xa)
        let ya = simd_length(y) > 1e-6 ? simd_normalize(y) : SIMD3<Float>(0, 1, 0)
        return simd_float3x3(columns: (xa, ya, simd_cross(xa, ya)))
    }
    func prepareBrows(rest: [Float]) {
        guard hasEyes, browIdx[0].count > 0, browIdx[1].count > 0, eyeIdx[0].count > 0, eyeIdx[1].count > 0 else { return }
        func p(_ v: Int32) -> SIMD3<Float> { SIMD3(rest[3 * Int(v)], rest[3 * Int(v) + 1], rest[3 * Int(v) + 2]) }
        var m = SIMD3<Float>(0, 0, 0); var n: Float = 0
        for e in 0..<2 { for v in eyeIdx[e] { m += p(v); n += 1 } }
        browMidRest = m / max(n, 1)
        browRest = (0..<2).map { s in browIdx[s].map { p($0) } }
        func mean(_ a: [SIMD3<Float>]) -> SIMD3<Float> { a.reduce(SIMD3<Float>(0, 0, 0), +) / Float(max(1, a.count)) }
        let e0 = mean(eyeIdx[0].map { p($0) }), e1 = mean(eyeIdx[1].map { p($0) })
        let bm = (mean(browRest[0]) + mean(browRest[1])) / 2
        browEyeRest = [e0, e1]
        browFrameRest = Self.browFaceFrame(e0, e1, bm)
        let mid = (e0 + e1) / 2
        browCentreOff = [mean(browRest[0]) - mid, mean(browRest[1]) - mid]
    }
    /// While he walks (set by the brain): a short 0.08 s blink about every 2 s, never a double blink, never two within 1 s.
    var walkingBlinks = false
    private var blinkDur: Float = 0.12
    private var autoHold: Float = 0

    /// Advance the automatic blink; call once per rendered frame with the frame time.
    func tickBlink(dt: Float) {
        frameDt = max(1e-4, min(dt, 0.1))
        if blinking {
            blinkT += dt
            if blinkT >= blinkDur {
                blinking = false
                if walkingBlinks { doubleLeft = 0 }
                if doubleLeft > 0 { doubleLeft -= 1; gap = 0.1 } else { blinkWait = walkingBlinks ? 1.7 + 0.6 * nextRand() : 2 + 4 * nextRand() }
            }
        } else if gap > 0 {
            gap -= dt
            if gap <= 0 { blinking = true; blinkT = 0 }
        } else if autoBlink {
            autoHold = max(0, autoHold - dt)
            blinkWait -= dt
            if blinkWait <= 0 && autoHold <= 0 { blinking = true; blinkT = 0; blinkDur = walkingBlinks ? 0.112 : 0.12; doubleLeft = (!walkingBlinks && nextRand() < 0.2) ? 1 : 0 }
        }
        if blinking {
            // trapezoid: 12 ms to close, held closed, 12 ms to open (a 0.105 s walking blink is closed 0.081 s: two consecutive 24 fps frames)
            let ramp: Float = 0.012
            let k = min(1, max(0, min(blinkT, blinkDur - blinkT) / ramp))
            blinkOpen = 1 - k * k * (3 - 2 * k)
        } else { blinkOpen = 1 }
        refreshEyeHeight()
    }

    private func nextRand() -> Float {
        rng ^= rng << 13; rng ^= rng >> 17; rng ^= rng << 5
        return Float(rng >> 8) / Float(1 << 24)
    }

    private func refreshEyeHeight() {
        let c = Self.closedHeight
        eyeHeight = (c + (1 - c) * openness.left * blinkOpen, c + (1 - c) * openness.right * blinkOpen)
    }

    // MARK: skinning

    /// `dst` must hold `vertexCount * 6` floats.
    func update(x: [Float], index: [UInt32], into dst: UnsafeMutablePointer<Float>) {
        x.withUnsafeBufferPointer { xb in
            update(x: xb.baseAddress!, index: index, into: dst)
        }
    }

    func update(x: UnsafePointer<Float>, index: [UInt32], into dyn: UnsafeMutablePointer<Float>) {
        skinIdx.withUnsafeBufferPointer { si in
            skinW.withUnsafeBufferPointer { sw in
                for v in 0..<vertexCount {
                    let i4 = 4 * v, o = 6 * v
                    let a = 3 * Int(si[i4]), b = 3 * Int(si[i4 + 1]), c = 3 * Int(si[i4 + 2]), d = 3 * Int(si[i4 + 3])
                    let w0 = sw[i4], w1 = sw[i4 + 1], w2 = sw[i4 + 2], w3 = sw[i4 + 3]
                    dyn[o] = x[a] * w0 + x[b] * w1 + x[c] * w2 + x[d] * w3
                    dyn[o + 1] = x[a + 1] * w0 + x[b + 1] * w1 + x[c + 1] * w2 + x[d + 1] * w3
                    dyn[o + 2] = x[a + 2] * w0 + x[b + 2] * w1 + x[c + 2] * w2 + x[d + 2] * w3
                    dyn[o + 3] = 0; dyn[o + 4] = 0; dyn[o + 5] = 0
                }
            }
        }
        if !overrideVertices.isEmpty {
            for (k, vi) in overrideVertices.enumerated() {
                let o = 6 * Int(vi), t = overrideDelta[k]
                dyn[o] += t.x; dyn[o + 1] += t.y; dyn[o + 2] += t.z
            }
        }
        if waveFit != nil { finishWaveBlend(dyn) }
        if !extraVertices.isEmpty {                         // touch play: a smooth additive skin offset (cheek squeeze); empty = exactly the plain skin
            for (k, vi) in extraVertices.enumerated() {
                let o = 6 * Int(vi), t = extraDelta[k]
                dyn[o] += t.x; dyn[o + 1] += t.y; dyn[o + 2] += t.z
            }
        }
        if beansActive {
            let bl = beanBlend
            // THE HIP (2026-11-01): until this loop overwrites them, the foot block's vertices are the hidden resting ball deep in the belly above the foot, skinned with the body (embedded in the sim's tets,
            // same x, same pass). Its centre is a point that is part of the body whatever the brain did: `applyBeanJoin` tethers the piece to it.
            for s in 0..<2 {
                let f = beanFirst[s]
                var h = SIMD3<Float>.zero
                var n: Float = 0
                var i = 0
                while i < FootBean.vertexCount { let o = 6 * (f + i); h += SIMD3(dyn[o], dyn[o + 1], dyn[o + 2]); n += 1; i += 8 }
                let hn = h / n
                // A TELEPORT (scene change, tub, stage spot, drop): the body root jumped, the pieces did not. Whatever path moved the body, the pieces move by the same delta here, in the same frame, before the skin
                // is finished (the tether alone would leave them up to `weldReach` away for a frame or more).
                if hipSeen[s], simd_length(hn - hipAnchor[s]) > Self.teleportJump {
                    let dlt = hn - hipAnchor[s]
                    // (only a piece still at the OLD spot: one the brain already re-placed at the new spot this frame is left alone)
                    if beanPos[s].count == FootBean.vertexCount && beanStart[s].count == FootBean.vertexCount, simd_length(beanPos[s][FootBean.vertexCount - 1] - hn) > 0.5 {
                        for i in 0..<FootBean.vertexCount { beanPos[s][i] += dlt; beanStart[s][i] += dlt }
                    }
                }
                hipAnchor[s] = hn; hipSeen[s] = true
            }
            for s in 0..<2 {
                let f = beanFirst[s]
                for i in 0..<FootBean.vertexCount {
                    let o = 6 * (f + i), t = beanPos[s][i], a = beanStart[s][i]
                    dyn[o] = a.x + (t.x - a.x) * bl; dyn[o + 1] = a.y + (t.y - a.y) * bl; dyn[o + 2] = a.z + (t.z - a.z) * bl
                }
            }
            let M = retractMatrix
            for (k, vi) in retractVertices.enumerated() where !Skinner.dbgNoRetract {
                var d = M * retractRest[k]
                let sd = retractSide[k]
                if sd >= 0 { d -= retractShift[Int(sd)] }
                let o = 6 * Int(vi), w = retractWeight[k] * bl
                dyn[o] += d.x * w; dyn[o + 1] += d.y * w; dyn[o + 2] += d.z * w
            }
        }
        if armCapsulesActive {
            let bl = armBlend
            for s in 0..<2 {
                let f = armFirst[s]
                for i in 0..<ArmCapsule.vertexCount {
                    let o = 6 * (f + i), t = armPos[s][i], a = armStart[s][i]
                    dyn[o] = a.x + (t.x - a.x) * bl; dyn[o + 1] = a.y + (t.y - a.y) * bl; dyn[o + 2] = a.z + (t.z - a.z) * bl
                }
            }
            if armCollarDelta.count == armCollarVertices.count {
                for (k, vi) in armCollarVertices.enumerated() {
                    let o = 6 * Int(vi), d = armCollarDelta[k] * bl
                    dyn[o] += d.x; dyn[o + 1] += d.y; dyn[o + 2] += d.z
                }
            }
            let M = armRetractMatrix
            for (k, vi) in armRetractVertices.enumerated() where !Skinner.dbgNoArmRetract {
                let d = M * armRetractRest[k], o = 6 * Int(vi), w = armRetractWeight[k] * bl
                dyn[o] += d.x * w; dyn[o + 1] += d.y * w; dyn[o + 2] += d.z * w
            }
        }
        applyTail(dyn)
        applyTeddy(dyn)
        applyAntennas(dyn)
        eyeFixK[0] = 1; eyeFixK[1] = 1
        if hasEyes { applyEyes(x, dyn) }
        if !antennae.isEmpty { applyAntennae(x, dyn) }
        let hasShear = shearVec.x != 0 || shearVec.y != 0 || shearVec.z != 0, hasLobe = lobeD[0] != .zero || lobeD[1] != .zero
        if (hasShear || hasLobe) && lobeW[0].count == skinVerts.count && shearW.count == skinVerts.count {
            for (k, vi) in skinVerts.enumerated() {
                var d = SIMD3<Float>(0, 0, 0)
                if hasShear { d += shearVec * shearW[k] }
                if hasLobe { d += lobeD[0] * lobeW[0][k] + lobeD[1] * lobeW[1][k] }
                let o = 6 * Int(vi)
                dyn[o] += d.x; dyn[o + 1] += d.y; dyn[o + 2] += d.z
            }
        }
        if !dbgJellyOff { jelly.apply(dyn, count: vertexCount) }          // jelly follow-through (JellyJiggle.swift): a no-op unless he is moving
        if normalSmoothing > 0.001 { smoothDentPositions(dyn, index: index) }
        if cuddle.active { applyCuddle(dyn) }          // the cuddle jiggle (CuddleJiggle.swift): drawn dent / drag / let-go spring on the BODY skin only
        applyBeanGuard(dyn)
        applyBeanJoin(dyn)
        applyBeanCollar(dyn)
        if Skinner.scatterNormals { scatterNormals(dyn, index: index) } else { gatherNormals(dyn, index: index) }
        if eyeFixK[0] < 0.999 || eyeFixK[1] < 0.999 { smoothEyeNormals(dyn, index: index) }
        if normalSmoothing > 0.001 { smoothNormals(dyn, index: index) }
        blendTailNormals(dyn)
        computeLegBlend(dyn)
    }

    // MARK: legs blend (shader route; on unless -LegsBlend 0)
    /// Per body, for the body shader's smooth shading of the leg / belly join (legBlendAt in Shaders.metal / GfxBodyFast.metal). Zeros (= the old shading)
    /// with -LegsBlend 0, while no piece is out, or while shoes are worn (the stage sets `legBlendShoes`). Reads the drawn skin only; moves nothing.
    nonisolated(unsafe) static var legsBlend: Bool = UserDefaults.standard.object(forKey: "LegsBlend") == nil || UserDefaults.standard.integer(forKey: "LegsBlend") != 0
    nonisolated(unsafe) static var legsBlendK: Float = UserDefaults.standard.object(forKey: "LegsBlendK") != nil ? UserDefaults.standard.float(forKey: "LegsBlendK") : 0.07
    nonisolated(unsafe) static var legsBlendMat: Float = UserDefaults.standard.object(forKey: "LegsBlendMat") != nil ? UserDefaults.standard.float(forKey: "LegsBlendMat") : 0.10
    /// The calmer patch above a leg (fur coordinate + normal toward the fitted belly, fading out over this height above the join); 0 = off.
    nonisolated(unsafe) static var legsBlendUp: Float = UserDefaults.standard.object(forKey: "LegsBlendUp") != nil ? UserDefaults.standard.float(forKey: "LegsBlendUp") : 0.10
    static let legBlendCount = 171
    // MARK: arm blend (panda-wave-r1 spike; fragment buffer 8 of the fast body shader, GfxBodyFast.metal waveBlend*)
    static let waveBlendCount = 7
    /// [0] (on, side sigma, z-flatten, grow), [1...3] world -> body linear columns, [4] its translation, [5] (root centre, r1), [6] (tip centre, r2); all zeros = off.
    private(set) var waveBlend = [SIMD4<Float>](repeating: .zero, count: Skinner.waveBlendCount)
    func clearWaveBlend() { if waveBlend[0].x != 0 { for k in 0..<waveBlend.count { waveBlend[k] = .zero } } }
    /// The posed wave arm in body space (`geom`, +x arm convention, mirrored by `side`) and the body's pose fit (world = centroid + R (P - restCentroid), the same map the keyframe deltas ride).
    func setWaveBlend(geom g: ArmGeom, side: Int, pose: BodyPose, restCentroid c0: SIMD3<Float>) {
        let Rt = simd_float3x3(pose.rotation).transpose
        let t = c0 - Rt * pose.centroid
        waveBlend[0] = SIMD4(1, Float(side < 0 ? -1 : 1), Float(g.flatten), Float(g.grow))
        waveBlend[1] = SIMD4(Rt.columns.0, 0); waveBlend[2] = SIMD4(Rt.columns.1, 0); waveBlend[3] = SIMD4(Rt.columns.2, 0); waveBlend[4] = SIMD4(t, 1)
        waveBlend[5] = SIMD4(Float(g.A.x), Float(g.A.y), Float(g.A.z), Float(g.r1)); waveBlend[6] = SIMD4(Float(g.B.x), Float(g.B.y), Float(g.B.z), Float(g.r2))
        waveFit = WaveFit(geom: g, sigma: side < 0 ? -1 : 1)
    }
    /// What the rigid pose fit cannot know: the DRAWN capsule is the skinned (sim-embedded, so squashed / jiggled / landing-shifted) hidden capsule plus the rigid keyframe delta, so it sits off the rigid pose fit
    /// by the body's own deformation (centimetres on the Jelly Spring's arrival hop, 1.5 cm at home). `finishWaveBlend` replaces the world -> body matrix by the least-squares AFFINE map from the drawn capsule
    /// vertices (world) onto the exact posed capsule (body space): the cone is then evaluated in the space the drawn arm is in, deformation included. The cone itself stays the exact posed geometry; nothing
    /// is derived from a pose that may be a tick stale. (The shaders already treat the matrix as general: normals go through its transpose.)
    struct WaveFit { var geom: ArmGeom; var sigma: Float }
    private var waveFit: WaveFit?
    private(set) var waveResidual: (before: Double, after: Double) = (0, 0)          // (mm, max over the capsule's vertices; tests / -ArmBlendLog)
    nonisolated(unsafe) static var waveAffineOn: Bool = !(UserDefaults.standard.object(forKey: "ArmBlendAffine") != nil && UserDefaults.standard.integer(forKey: "ArmBlendAffine") == 0)
    func finishWaveBlend(_ dyn: UnsafeMutablePointer<Float>) {
        guard let wf = waveFit else { return }
        waveFit = nil
        guard waveBlend[0].x > 0.5 else { return }
        let g = wf.geom, n = ArmCapsule.vertexCount
        guard overrideVertices.count >= n else { return }
        let first = overrideVertices.count - n          // (the side's capsule vertices are the last n of the override list)
        let pts = ArmCapsule.points(g, inflate: g.capsuleInflate, sigma: Double(wf.sigma)).pos          // (body space, mirrored for the -1 side)
        func resid(_ m: simd_double3x3, _ t: SIMD3<Double>) -> Double {
            let F = PosedArmField(g); var worst = 0.0
            for k in 0..<n {
                let o = 6 * Int(overrideVertices[first + k])
                let q = m * SIMD3(Double(dyn[o]), Double(dyn[o + 1]), Double(dyn[o + 2])) + t
                worst = max(worst, abs(F.cone(SIMD3(q.x * Double(wf.sigma), q.y, q.z)) - g.capsuleInflate))
            }
            return worst * 1000
        }
        let m0 = simd_double3x3(SIMD3(Double(waveBlend[1].x), Double(waveBlend[1].y), Double(waveBlend[1].z)), SIMD3(Double(waveBlend[2].x), Double(waveBlend[2].y), Double(waveBlend[2].z)), SIMD3(Double(waveBlend[3].x), Double(waveBlend[3].y), Double(waveBlend[3].z)))
        let t0 = SIMD3(Double(waveBlend[4].x), Double(waveBlend[4].y), Double(waveBlend[4].z))
        let log = Self.waveDriftLog
        let before = resid(m0, t0)
        guard Self.waveAffineOn else { waveResidual = (before, before); return }
        // normal equations of  body = N world + t  over every capsule vertex (centred on the rigid map's mean for conditioning)
        var ata = simd_double4x4(0), atb = [SIMD4<Double>](repeating: .zero, count: 3)
        var mean = SIMD3<Double>.zero
        for k in 0..<n { let o = 6 * Int(overrideVertices[first + k]); mean += SIMD3(Double(dyn[o]), Double(dyn[o + 1]), Double(dyn[o + 2])) }
        mean /= Double(n)
        for k in 0..<n {
            let o = 6 * Int(overrideVertices[first + k])
            let w = SIMD3(Double(dyn[o]), Double(dyn[o + 1]), Double(dyn[o + 2])) - mean
            let f = SIMD4(w, 1)
            for i in 0..<4 { for j in 0..<4 { ata[i][j] += f[i] * f[j] } }
            for c in 0..<3 { atb[c] += f * pts[k][c] }
        }
        for i in 0..<3 { ata[i][i] += 1e-9 * Double(n) }
        let inv = ata.inverse
        var sol = [SIMD4<Double>](repeating: .zero, count: 3)          // per body component c: coefficients on (wx, wy, wz, 1)
        for c in 0..<3 { sol[c] = inv * atb[c] }
        // body_c = sum_j sol[c][j] * (world - mean)_j + sol[c][3]  =>  column j of N = (sol[0][j], sol[1][j], sol[2][j]); t = sol[.][3] - N mean
        let cols = (0..<3).map { j in SIMD3(sol[0][j], sol[1][j], sol[2][j]) }
        let N = simd_double3x3(cols[0], cols[1], cols[2])
        let t = SIMD3(sol[0][3], sol[1][3], sol[2][3]) - N * mean
        let after = resid(N, t)
        waveResidual = (before, min(before, after))          // (before = the rigid pose fit, after = the map that is actually applied)
        if log { fputs(String(format: "[armblend] capsule residual before %.1f mm after %.1f mm\n", before, after), stderr) }
        guard after < before else { return }          // (never worse than the rigid fit)
        for j in 0..<3 { waveBlend[1 + j] = SIMD4(Float(cols[j].x), Float(cols[j].y), Float(cols[j].z), 0) }
        waveBlend[4] = SIMD4(Float(t.x), Float(t.y), Float(t.z), 1)
    }
    nonisolated(unsafe) static var waveDriftLog: Bool = UserDefaults.standard.integer(forKey: "ArmBlendLog") != 0
    var legBlendShoes = false
    /// Flat float4 array for the body shaders' fragment buffer 6 (layout in Shaders.metal at legBlendAt); all zeros = off.
    private(set) var legBlend = [SIMD4<Float>](repeating: .zero, count: Skinner.legBlendCount)
    private var lbIds: [[Int32]] = [[], []]
    private var lbHot: [[Int32]] = [[], []]
    private var lbFrame = 0
    static let lbRescan = 6
    static let lbReach: Float = 0.24
    private var lbCross = [SIMD4<Float>](repeating: .zero, count: 32)          // per bean meridian: angle, radius, height, valid
    private var lbNrm = [SIMD3<Float>](repeating: .zero, count: 32)
    private var lbMerH = [Float](repeating: 0, count: 32 * 13), lbMerR = [Float](repeating: 0, count: 32 * 13), lbMerA = [Float](repeating: 0, count: 32)
    private var lbSumH = [Float](repeating: 0, count: 32), lbSumW = [Float](repeating: 0, count: 32), lbSumN = [SIMD3<Float>](repeating: .zero, count: 32)
    private var lbKey = [SIMD3<Float>](repeating: .zero, count: 8)
    private var lbRH = [SIMD2<Float>](repeating: .zero, count: 32), lbNN = [SIMD3<Float>](repeating: .zero, count: 32)
    nonisolated(unsafe) static var lbWall: Float = 0.02
    #if targetEnvironment(simulator)
    nonisolated(unsafe) static var lbTime = UserDefaults.standard.bool(forKey: "LegsBlendTime")
    private var lbTimeSum: Double = 0, lbTimeN = 0
    #endif
    private var lbWasOn = false
    private func computeLegBlend(_ dyn: UnsafeMutablePointer<Float>) {
        guard Self.legsBlend, !legBlendShoes, beansActive, beanBlend > 0.05, beanFirst.count == 2, tailLM.count == 3, let pose = bodyFrame(dyn) else {
            if lbWasOn { for k in 0..<legBlend.count { legBlend[k] = .zero }; lbWasOn = false; lbHot[0].removeAll(keepingCapacity: true); lbHot[1].removeAll(keepingCapacity: true) }
            return
        }
        #if targetEnvironment(simulator)
        let t0 = Self.lbTime ? CFAbsoluteTimeGetCurrent() : 0
        defer {
            if Self.lbTime {
                lbTimeSum += CFAbsoluteTimeGetCurrent() - t0; lbTimeN += 1
                if lbTimeN == 600 { NSLog("[legblend] compute %.4f ms per call (600 calls)", lbTimeSum / 600 * 1000); lbTimeSum = 0; lbTimeN = 0 }
            }
        }
        #endif
        lbWasOn = true
        lbFrame &+= 1
        // (local copies, swapped in and out: class-property access checks in the loops below cost more than the maths)
        var _lb = [SIMD4<Float>](); swap(&_lb, &legBlend)
        var _lbMerH = [Float](); swap(&_lbMerH, &lbMerH)
        var _lbMerR = [Float](); swap(&_lbMerR, &lbMerR)
        var _lbMerA = [Float](); swap(&_lbMerA, &lbMerA)
        var _lbSumH = [Float](); swap(&_lbSumH, &lbSumH)
        var _lbSumW = [Float](); swap(&_lbSumW, &lbSumW)
        var _lbSumN = [SIMD3<Float>](); swap(&_lbSumN, &lbSumN)
        var _lbCross = [SIMD4<Float>](); swap(&_lbCross, &lbCross)
        var _lbNrm = [SIMD3<Float>](); swap(&_lbNrm, &lbNrm)
        var _lbRH = [SIMD2<Float>](); swap(&_lbRH, &lbRH)
        var _lbNN = [SIMD3<Float>](); swap(&_lbNN, &lbNN)
        var _lbKey = [SIMD3<Float>](); swap(&_lbKey, &lbKey)
        var _lbHot = [[Int32]](); swap(&_lbHot, &lbHot)
        let lbIdsL = lbIds
        defer {
            swap(&_lb, &legBlend)
            swap(&_lbMerH, &lbMerH)
            swap(&_lbMerR, &lbMerR)
            swap(&_lbMerA, &lbMerA)
            swap(&_lbSumH, &lbSumH)
            swap(&_lbSumW, &lbSumW)
            swap(&_lbSumN, &lbSumN)
            swap(&_lbCross, &lbCross)
            swap(&_lbNrm, &lbNrm)
            swap(&_lbRH, &lbRH)
            swap(&_lbNN, &lbNN)
            swap(&_lbKey, &lbKey)
            swap(&_lbHot, &lbHot)
        }
        for k in 0..<_lb.count { _lb[k] = .zero }
        @inline(__always) func P(_ v: Int) -> SIMD3<Float> { SIMD3(dyn[6 * v], dyn[6 * v + 1], dyn[6 * v + 2]) }
        @inline(__always) func N(_ v: Int) -> SIMD3<Float> { SIMD3(dyn[6 * v + 3], dyn[6 * v + 4], dyn[6 * v + 5]) }
        @inline(__always) func wrapA(_ x: Float) -> Float { var v = x; if v > .pi { v -= 2 * .pi } else if v < -.pi { v += 2 * .pi }; return v }
        let A = FootBean.around, R = FootBean.rings, dA = 2 * Float.pi / Float(A)
        _lb[0] = SIMD4(1, Self.legsBlendMat, Self.legsBlendK, Self.legsBlendUp)
        for s in 0..<2 {
            let f = beanFirst[s]
            var c = SIMD3<Float>.zero
            for j in 0..<A { c += P(f + 1 + A * Self.collarRing + j) }
            c /= Float(A)
            var a = c - P(f); let al = simd_length(a); a = al > 1e-6 ? a / al : SIMD3(0, 1, 0)
            let tUp: SIMD3<Float> = abs(a.y) < 0.9 ? SIMD3(0, 1, 0) : SIMD3(1, 0, 0)
            let e1 = simd_normalize(simd_cross(a, tUp)), e2 = simd_cross(a, e1)
            // the piece's meridians in the leg frame (height, radius per ring); the wall radius range bounds the skin that can vote
            var rMin = Float.infinity, rMax: Float = 0
            for j in 0..<A {
                for r in 0..<R {
                    let q = P(f + 1 + A * r + j) - c, xx = simd_dot(q, e1), yy = simd_dot(q, e2), rr = (xx * xx + yy * yy).squareRoot()
                    _lbMerH[j * R + r] = simd_dot(q, a); _lbMerR[j * R + r] = rr
                    if r == Self.collarRing { _lbMerA[j] = atan2f(yy, xx) }
                    if r >= Self.collarRing - 4 { rMin = min(rMin, rr); rMax = max(rMax, rr) }
                }
            }
            let dir: Float = wrapA(_lbMerA[1] - _lbMerA[0]) >= 0 ? 1 : -1          // (which way the meridian index runs round the axis)
            // the piece's radius on meridian j at height h (the bracket nearest the top: the wall the skin meets); r < 0 = none
            @inline(__always) func merR(_ j: Int, _ h: Float) -> (Float, Int, Float) {
                var r = R - 2
                while r >= 0 {
                    let h0 = _lbMerH[j * R + r], h1 = _lbMerH[j * R + r + 1]
                    if (h - h0) * (h - h1) <= 0, abs(h1 - h0) > 1e-6 { let t = (h - h0) / (h1 - h0); return (_lbMerR[j * R + r] + (_lbMerR[j * R + r + 1] - _lbMerR[j * R + r]) * t, r, t) }
                    r -= 1
                }
                return (0, -1, 0)
            }
            // where each meridian goes behind the DRAWN belly skin: every skin vertex within `lbWall` of the piece's wall at its own height votes for its
            // meridian's crossing height. (The fitted analytic egg sits up to ~12 cm off the drawn skin there: only the fallback for a leg with too few votes.)
            for j in 0..<A { _lbSumH[j] = 0; _lbSumW[j] = 0; _lbSumN[j] = .zero }
            let wall = Self.lbWall
            // (cost: a full pass over the skin round the leg every `lbRescan` frames keeps the vertices near the wall (3 x the vote band); the frames in between
            // only look at those)
            let full = (lbFrame + 3 * s) % Self.lbRescan == 0 || _lbHot[s].isEmpty          // (the two legs on different frames)
            if full { _lbHot[s].removeAll(keepingCapacity: true) }
            let list = full ? lbIdsL[s] : _lbHot[s]
            for vi in list {
                let v = Int(vi), q = P(v) - c, h = simd_dot(q, a)
                if abs(h) > 0.2 { continue }
                let xx = simd_dot(q, e1), yy = simd_dot(q, e2), rv = (xx * xx + yy * yy).squareRoot()
                if full { if rv < rMin - 3 * wall || rv > rMax + 3 * wall { continue }; _lbHot[s].append(vi) }
                if rv < rMin - wall || rv > rMax + wall { continue }
                let th = atan2f(yy, xx)
                var j0 = Int((wrapA(th - _lbMerA[0]) * dir / dA).rounded()); j0 = ((j0 % A) + A) % A
                var jb = j0, db = abs(wrapA(_lbMerA[j0] - th))
                let jm = (j0 + A - 1) % A, jp = (j0 + 1) % A
                let dm = abs(wrapA(_lbMerA[jm] - th)), dp = abs(wrapA(_lbMerA[jp] - th))
                if dm < db { db = dm; jb = jm }; if dp < db { db = dp; jb = jp }
                let mr = merR(jb, h)
                if mr.1 < 0 { continue }
                let dd = abs(rv - mr.0)
                if dd >= wall { continue }
                let w = 1 - dd / wall
                _lbSumH[jb] += w * h; _lbSumW[jb] += w; _lbSumN[jb] += w * N(v)
            }
            var nValid = 0
            for j in 0..<A {
                _lbCross[j] = .zero
                guard _lbSumW[j] > 1e-4 else { continue }
                let h = _lbSumH[j] / _lbSumW[j]
                let mr = merR(j, h)
                if mr.1 < 0 { continue }
                let r = mr.1, t = mr.2
                let nL = simd_normalize(N(f + 1 + A * r + j) + (N(f + 1 + A * (r + 1) + j) - N(f + 1 + A * r + j)) * t)
                let nE = simd_length(_lbSumN[j]) > 1e-6 ? simd_normalize(_lbSumN[j]) : nL
                _lbCross[j] = SIMD4(_lbMerA[j], mr.0, h, 1)
                _lbNrm[j] = simd_normalize(nL + nE)
                nValid += 1
            }
            if nValid < 8 {
                nValid = 0
                for j in 0..<A {
                    _lbCross[j] = .zero
                    var prevP = P(f + 1 + j), prevD = Self.fittedDepth(prevP, pose).0, prevN = N(f + 1 + j)
                    for r in 1..<R {
                        let v = f + 1 + A * r + j, pv = P(v), (d, dr) = Self.fittedDepth(pv, pose)
                        if prevD < 0 && d >= 0 {
                            let t = -prevD / max(d - prevD, 1e-6), x = prevP + (pv - prevP) * t
                            let nL = simd_normalize(prevN + (N(v) - prevN) * t), nE = -dr
                            let q = x - c, h = simd_dot(q, a), xx = simd_dot(q, e1), yy = simd_dot(q, e2)
                            _lbCross[j] = SIMD4(atan2f(yy, xx), (xx * xx + yy * yy).squareRoot(), h, 1)
                            _lbNrm[j] = simd_normalize(nL + nE)
                            nValid += 1
                            break
                        }
                        prevP = pv; prevD = d; prevN = N(v)
                    }
                }
            }
            guard nValid >= 8 else { continue }
            // resample on 32 even angles round the axis (nearest valid crossings either side, by angle)
            for k in 0..<A {
                let th = dA * Float(k)
                var bestLo = -1, bestHi = -1, dLo = Float.infinity, dHi = Float.infinity
                for j in 0..<A where _lbCross[j].w > 0.5 {
                    var d = _lbCross[j].x - th; while d > .pi { d -= 2 * .pi }; while d < -.pi { d += 2 * .pi }
                    if d <= 0 && -d < dLo { dLo = -d; bestLo = j }
                    if d >= 0 && d < dHi { dHi = d; bestHi = j }
                }
                if bestLo < 0 { bestLo = bestHi; dLo = 0 }; if bestHi < 0 { bestHi = bestLo; dHi = 0 }          // (all valid crossings on one side: the nearest one)
                let t = dLo + dHi > 1e-6 ? dLo / (dLo + dHi) : 0
                let cl = _lbCross[bestLo], ch = _lbCross[bestHi]
                _lbRH[k] = SIMD2(cl.y + (ch.y - cl.y) * t, cl.z + (ch.z - cl.z) * t)
                _lbNN[k] = simd_normalize(_lbNrm[bestLo] + (_lbNrm[bestHi] - _lbNrm[bestLo]) * t)
            }
            _lb[5 + s] = SIMD4(c, 1); _lb[7 + s] = SIMD4(a, 0); _lb[9 + s] = SIMD4(e1, 0)
            for k in 0..<(A / 2) { _lb[11 + 16 * s + k] = SIMD4(_lbRH[2 * k].x, _lbRH[2 * k].y, _lbRH[2 * k + 1].x, _lbRH[2 * k + 1].y) }
            for k in 0..<A { _lb[43 + 32 * s + k] = SIMD4(_lbNN[k], 0) }
            // the calm patch above the join: the fitted belly's normal a little above each crossing (where the pulled-in skin folds)
            if Self.legsBlendUp > 0 {
                // (8 samples round the leg, every 4th direction, linear in between: the fitted belly's normal changes slowly)
                for m in 0..<8 {
                    let k = 4 * m, th = dA * Float(k), rh = _lbRH[k]
                    let x = c + a * (rh.y + 0.5 * Self.legsBlendUp) + (e1 * cosf(th) + e2 * sinf(th)) * (rh.x + 0.03)
                    var n = _lbNN[k]
                    if x.x.isFinite && x.y.isFinite && x.z.isFinite { let g = -Self.fittedDepth(x, pose).1; if simd_dot(g, n) > 0 { n = simd_normalize(g) } }
                    _lbKey[m] = n
                }
                for k in 0..<A {
                    let m0 = k / 4, m1 = (m0 + 1) % 8, t = Float(k % 4) / 4
                    _lb[107 + 32 * s + k] = SIMD4(simd_normalize(_lbKey[m0] + (_lbKey[m1] - _lbKey[m0]) * t), 0)
                }
            }
        }
        // world -> rest: the rigid frame of the three back landmarks (as the tail rides)
        func lm(_ k: Int) -> SIMD3<Float> { P(tailLM[k]) }
        func frame(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>) -> simd_float3x3 {
            let x = simd_normalize(b - a), z = simd_normalize(simd_cross(x, c - a)), y = simd_cross(z, x)
            return simd_float3x3(columns: (x, y, z))
        }
        let rr = tailLMRest, Rot = frame(lm(0), lm(1), lm(2)) * frame(rr[0], rr[1], rr[2]).transpose
        let Cr = (rr[0] + rr[1] + rr[2]) / 3, Cs = (lm(0) + lm(1) + lm(2)) / 3
        let Ri = Rot.transpose, tr = Cr - Ri * Cs
        _lb[1] = SIMD4(Ri.columns.0, 0); _lb[2] = SIMD4(Ri.columns.1, 0); _lb[3] = SIMD4(Ri.columns.2, 0); _lb[4] = SIMD4(tr, 1)
    }

    /// Body skin = the egg's vertices (below the first arm / foot / tail block) without the eyes, glints and brows.
    private func applyCuddle(_ dyn: UnsafeMutablePointer<Float>) {
        let m = cuddleBodyMask()
        let g = cuddleFeatureGroups()
        m.withUnsafeBufferPointer { cuddle.apply(dyn, count: vertexCount, mask: $0.baseAddress!, floorY: jelly.floorY, H: jelly.H, groups: g, dt: frameDt) }
    }
    private var cuddleGroups: [[Int32]]? = nil
    /// The face-feature groups that ride the skin rigidly: each eye with its glints, each brow.
    func cuddleFeatureGroups() -> [[Int32]] {
        if let g = cuddleGroups { return g }
        let g = [eyeIdx[0] + glintIdx[0], eyeIdx[1] + glintIdx[1], browIdx[0], browIdx[1]].filter { !$0.isEmpty }
        cuddleGroups = g
        return g
    }
    func cuddleBodyMask() -> [Bool] {
        let limit = bodyVertexLimit >= 0 ? bodyVertexLimit : (armFirst.min() ?? vertexCount)
        if cuddleMask.count != vertexCount || cuddleMaskLimit != limit {
            cuddleMaskLimit = limit
            cuddleMask = [Bool](repeating: false, count: vertexCount)
            for v in 0..<min(limit, vertexCount) { cuddleMask[v] = true }
            for v in faceFeatureVertices where Int(v) < vertexCount { cuddleMask[Int(v)] = false }
        }
        return cuddleMask
    }

    private func applyTail(_ dyn: UnsafeMutablePointer<Float>) {
        let f = tailFirst >= 0 ? tailFirst : TailBean.builtFirst, n = TailBean.vertexCount
        guard f >= 0, f + n <= vertexCount else { return }
        func P(_ i: Int) -> SIMD3<Float> { SIMD3(dyn[6 * (f + i)], dyn[6 * (f + i) + 1], dyn[6 * (f + i) + 2]) }
        let dt = frameDt
        // default OFF: a skinner nobody configured for the tail (test rigs, previews) or whose Jelbie is not Pip's .spines keeps the whole block collapsed on its base pole
        guard tailLM.count == 3, tailOn || tailScale > 0.002 else {
            let B = P(0)
            for i in 1..<n { let o = 6 * (f + i); dyn[o] = B.x; dyn[o + 1] = B.y; dyn[o + 2] = B.z }
            tailPrimed = false; tailYaw = 0; tailPitch = 0; tailScale = 0; tailRingQ = []
            return
        }
        // carry the tail rigidly on the frame of its three landmark egg vertices (rest -> skinned)
        func lm(_ k: Int) -> SIMD3<Float> { let o = 6 * tailLM[k]; return SIMD3(dyn[o], dyn[o + 1], dyn[o + 2]) }
        func frame(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>) -> simd_float3x3 {
            let x = simd_normalize(b - a), z = simd_normalize(simd_cross(x, c - a)), y = simd_cross(z, x)
            return simd_float3x3(columns: (x, y, z))
        }
        let rr = tailLMRest, s0 = lm(0), s1 = lm(1), s2 = lm(2)
        let Rot = frame(s0, s1, s2) * frame(rr[0], rr[1], rr[2]).transpose
        let Cr = (rr[0] + rr[1] + rr[2]) / 3, Cs = (s0 + s1 + s2) / 3
        tailRotLast = Rot
        // The long tail lies on the floor: its high part (the root) follows the body's tilt rigidly, but the low part only follows the body's heading and position
        // (a long lever would otherwise swing it through the floor whenever the egg sags or leans); the blend is by rest height.
        let fwd = Rot * SIMD3<Float>(0, 0, 1)
        let RotY = simd_quatf(angle: atan2f(fwd.x, fwd.z), axis: SIMD3(0, 1, 0))
        let wFloor = tailFloorWeight(dyn, upY: (Rot * SIMD3<Float>(0, 1, 0)).y)
        for i in 0..<n {
            let L = TailBean.localF[i]
            let full = Cs + Rot * (L - Cr)
            var flat = Cs + RotY.act(L - Cr); flat.y = L.y - TailBean.restFloor
            let w = (1 - simd_smoothstep(0.22, 0.5, TailBean.ringY[i])) * wFloor                // wFloor: 1 on the floor (TailCarry.swift), eases to 0 when he is lifted: the whole tail is then carried
            let p = full + (flat - full) * w
            let o = 6 * (f + i); dyn[o] = p.x; dyn[o + 1] = p.y; dyn[o + 2] = p.z
        }
        if tailScale > 0.001 { for (v, w) in tailBump {                                           // the swell (scaled by the tail's own ease in / out below through tailScale)
            let o = 6 * v, d = Rot * (w * tailScale)
            dyn[o] += d.x; dyn[o + 1] += d.y; dyn[o + 2] += d.z
        } }
        let B = P(0), T = P(n - 1)
        if !tailInit { tailScale = tailOn ? 1 : 0; tailInit = true }
        tailScale += max(-dt / 0.15, min(dt / 0.15, (tailOn ? 1 : 0) - tailScale))
        if !tailOn && tailScale <= 0.002 {                       // off: every vertex onto the base pole (inside the body)
            for i in 1..<n { let o = 6 * (f + i); dyn[o] = B.x; dyn[o + 1] = B.y; dyn[o + 2] = B.z }
            tailPrimed = false; tailYaw = 0; tailPitch = 0; tailRingQ = []
            return
        }
        let vel = tailPrimed ? (B - tailLastB) / dt : SIMD3<Float>.zero
        tailLastB = B; tailPrimed = true
        tailClock += dt
        let speed = (vel.x * vel.x + vel.z * vel.z).squareRoot()
        let pivot = Cs + Rot * (TailBean.rootF - Cr)                   // exactly where the tail leaves the back
        bendTail(dyn, first: f, n: n, speed: speed, vy: vel.y, heading: atan2f(fwd.x, fwd.z), pivot: pivot, base: B, tip: T, rot: Rot, cs: Cs, cr: Cr)       // the travelling-wave bend (TailMotion.swift)
    }

    // MARK: vertex normals
    // The original pass scattered every triangle's face normal onto its three vertices (nine read-modify-writes per triangle, chained through memory),
    // then normalised. `gatherNormals` gives the very same floats: the face normals once into a buffer, then per vertex the sum over its triangles in
    // ascending triangle order, which is exactly the order the scatter added them in, and the normalise in the same pass. ~2x faster.
    /// Perf A/B (SolverBenchTests): the original scatter pass.
    nonisolated(unsafe) static var scatterNormals = false
    private var faceNormals: UnsafeMutablePointer<Float>? = nil
    private var faceNormalCount = 0
    private var triAdj: TriangleAdjacency? = nil

    deinit { faceNormals?.deallocate() }

    private func gatherNormals(_ dyn: UnsafeMutablePointer<Float>, index: [UInt32]) {
        let nTri = index.count / 3
        if faceNormalCount < nTri {
            faceNormals?.deallocate(); faceNormals = UnsafeMutablePointer<Float>.allocate(capacity: max(nTri * 3, 1)); faceNormalCount = nTri
        }
        if triAdj == nil || triAdj!.triangleCount != nTri || triAdj!.vertexCount != vertexCount { triAdj = TriangleAdjacency.shared(index: index, vertexCount: vertexCount) }
        let fn = faceNormals!
        index.withUnsafeBufferPointer { ix in
            var t = 0, o = 0
            while t < ix.count {
                let a = 6 * Int(ix[t]), b = 6 * Int(ix[t + 1]), c = 6 * Int(ix[t + 2])
                let e1x = dyn[b] - dyn[a], e1y = dyn[b + 1] - dyn[a + 1], e1z = dyn[b + 2] - dyn[a + 2]
                let e2x = dyn[c] - dyn[a], e2y = dyn[c + 1] - dyn[a + 1], e2z = dyn[c + 2] - dyn[a + 2]
                fn[o] = e1y * e2z - e1z * e2y; fn[o + 1] = e1z * e2x - e1x * e2z; fn[o + 2] = e1x * e2y - e1y * e2x
                t += 3; o += 3
            }
        }
        let adj = triAdj!
        adj.start.withUnsafeBufferPointer { st in
            adj.tri.withUnsafeBufferPointer { tr in
                for v in 0..<vertexCount {
                    let o = 6 * v
                    var nx = dyn[o + 3], ny = dyn[o + 4], nz = dyn[o + 5]       // what the scatter would have started from (0 after the embed)
                    for j in Int(st[v])..<Int(st[v + 1]) {
                        let f = 3 * Int(tr[j])
                        nx += fn[f]; ny += fn[f + 1]; nz += fn[f + 2]
                    }
                    var l = (nx * nx + ny * ny + nz * nz).squareRoot()
                    if l == 0 { l = 1 }
                    dyn[o + 3] = nx / l; dyn[o + 4] = ny / l; dyn[o + 5] = nz / l
                }
            }
        }
    }

    private func scatterNormals(_ dyn: UnsafeMutablePointer<Float>, index: [UInt32]) {
        index.withUnsafeBufferPointer { ix in
            var t = 0
            while t < ix.count {
                let a = 6 * Int(ix[t]), b = 6 * Int(ix[t + 1]), c = 6 * Int(ix[t + 2])
                let e1x = dyn[b] - dyn[a], e1y = dyn[b + 1] - dyn[a + 1], e1z = dyn[b + 2] - dyn[a + 2]
                let e2x = dyn[c] - dyn[a], e2y = dyn[c + 1] - dyn[a + 1], e2z = dyn[c + 2] - dyn[a + 2]
                let nx = e1y * e2z - e1z * e2y, ny = e1z * e2x - e1x * e2z, nz = e1x * e2y - e1y * e2x
                dyn[a + 3] += nx; dyn[a + 4] += ny; dyn[a + 5] += nz
                dyn[b + 3] += nx; dyn[b + 4] += ny; dyn[b + 5] += nz
                dyn[c + 3] += nx; dyn[c + 4] += ny; dyn[c + 5] += nz
                t += 3
            }
        }
        var o = 0
        let total = vertexCount * 6
        while o < total {
            var l = (dyn[o + 3] * dyn[o + 3] + dyn[o + 4] * dyn[o + 4] + dyn[o + 5] * dyn[o + 5]).squareRoot()
            if l == 0 { l = 1 }
            dyn[o + 3] /= l; dyn[o + 4] /= l; dyn[o + 5] /= l
            o += 6
        }
    }

    /// Perf diagnostic (SolverBenchTests): the plain skin split into its passes, each timed (microseconds). Same output as `update` for a body
    /// without overrides / beans / arms / dent smoothing (those are skipped here).
    func profileUpdate(x: UnsafePointer<Float>, index: [UInt32], into dyn: UnsafeMutablePointer<Float>) -> [(String, Double)] {
        var out: [(String, Double)] = []
        var t0 = DispatchTime.now().uptimeNanoseconds
        func lap(_ s: String) { let t = DispatchTime.now().uptimeNanoseconds; out.append((s, Double(t - t0) / 1000)); t0 = t }
        skinIdx.withUnsafeBufferPointer { si in
            skinW.withUnsafeBufferPointer { sw in
                for v in 0..<vertexCount {
                    let i4 = 4 * v, o = 6 * v
                    let a = 3 * Int(si[i4]), b = 3 * Int(si[i4 + 1]), c = 3 * Int(si[i4 + 2]), d = 3 * Int(si[i4 + 3])
                    let w0 = sw[i4], w1 = sw[i4 + 1], w2 = sw[i4 + 2], w3 = sw[i4 + 3]
                    dyn[o] = x[a] * w0 + x[b] * w1 + x[c] * w2 + x[d] * w3
                    dyn[o + 1] = x[a + 1] * w0 + x[b + 1] * w1 + x[c + 1] * w2 + x[d + 1] * w3
                    dyn[o + 2] = x[a + 2] * w0 + x[b + 2] * w1 + x[c + 2] * w2 + x[d + 2] * w3
                    dyn[o + 3] = 0; dyn[o + 4] = 0; dyn[o + 5] = 0
                }
            }
        }
        lap("embed")
        eyeFixK[0] = 1; eyeFixK[1] = 1
        if hasEyes { applyEyes(x, dyn) }
        if !antennae.isEmpty { applyAntennae(x, dyn) }
        lap("eyes+antennae")
        if !dbgJellyOff { jelly.apply(dyn, count: vertexCount) }
        lap("jiggle")
        applyBeanGuard(dyn)
        if Skinner.scatterNormals { scatterNormals(dyn, index: index) } else { gatherNormals(dyn, index: index) }
        lap(Skinner.scatterNormals ? "normals (scatter+normalize)" : "normals (gather)")
        if eyeFixK[0] < 0.999 || eyeFixK[1] < 0.999 { smoothEyeNormals(dyn, index: index) }
        lap("eye normals")
        return out
    }

    /// Eye-only neighbours (built once from the triangle list).
    private func buildEyeAdjacency(_ index: [UInt32]) {
        eyeOwner = [Int8](repeating: -1, count: vertexCount)
        for e in 0..<2 { for v in eyeIdx[e] { eyeOwner[Int(v)] = Int8(e) } }
        var nb = [Int32: Set<Int32>]()
        var t = 0
        while t + 2 < index.count {
            let q = [index[t], index[t + 1], index[t + 2]]
            for a in 0..<3 { for b in 0..<3 where a != b {
                let va = Int(q[a]), vb = Int(q[b])
                if eyeOwner[va] >= 0 && eyeOwner[va] == eyeOwner[vb] { nb[Int32(va), default: []].insert(Int32(vb)) }
            } }
            t += 3
        }
        eyeNbStart = [Int32](repeating: 0, count: vertexCount + 1); eyeNb = []
        for v in 0..<vertexCount {
            let l = (nb[Int32(v)] ?? []).sorted()
            eyeNb.append(contentsOf: l); eyeNbStart[v + 1] = eyeNbStart[v] + Int32(l.count)
        }
    }

    /// A squashed eye's normals are the unsquashed (open) normals pushed through the squash (n' ~ n + (1/k - 1)(n.u)u), so the small per-vertex
    /// noise of the eye mesh's apex fan (the open eye has 0.07 mean / 0.19 worst between neighbours; it is hidden by the bead shading) is multiplied
    /// by ~1/k and one eye showed a radial star. Undo the squash on the normals, blur them over the eye's own neighbours, squash them again.
    private func smoothEyeNormals(_ dyn: UnsafeMutablePointer<Float>, index: [UInt32]) {
        if eyeNbStart.isEmpty { buildEyeAdjacency(index) }
        if smoothTmp.count < vertexCount * 3 { smoothTmp = [Float](repeating: 0, count: vertexCount * 3) }
        for e in 0..<2 where eyeFixK[e] < 0.999 {
            let k = max(eyeFixK[e], 0.02), u = eyeFixU[e]
            let t = min(1, (1 - k) / 0.08), w = 0.85 * t * t * (3 - 2 * t)
            let back = 1 - k, fwd = 1 / k - 1
            for v32 in eyeIdx[e] {                                  // un-squash
                let o = 6 * Int(v32)
                var n = SIMD3(dyn[o + 3], dyn[o + 4], dyn[o + 5])
                n -= u * (simd_dot(n, u) * back)
                n /= max(simd_length(n), 1e-9)
                dyn[o + 3] = n.x; dyn[o + 4] = n.y; dyn[o + 5] = n.z
            }
            for _ in 0..<Self.eyeNormalPasses {
                for v32 in eyeIdx[e] {
                    let v = Int(v32), o = 6 * v
                    var sx: Float = 0, sy: Float = 0, sz: Float = 0
                    let a = Int(eyeNbStart[v]), b = Int(eyeNbStart[v + 1])
                    for j in a..<b { let q = 6 * Int(eyeNb[j]); sx += dyn[q + 3]; sy += dyn[q + 4]; sz += dyn[q + 5] }
                    let inv = 1 / Float(max(b - a, 1))
                    var x = dyn[o + 3] + (sx * inv - dyn[o + 3]) * w, y = dyn[o + 4] + (sy * inv - dyn[o + 4]) * w, z = dyn[o + 5] + (sz * inv - dyn[o + 5]) * w
                    let l = (x * x + y * y + z * z).squareRoot()
                    if l > 1e-6 { x /= l; y /= l; z /= l }
                    smoothTmp[3 * v] = x; smoothTmp[3 * v + 1] = y; smoothTmp[3 * v + 2] = z
                }
                for v32 in eyeIdx[e] { let v = Int(v32); dyn[6 * v + 3] = smoothTmp[3 * v]; dyn[6 * v + 4] = smoothTmp[3 * v + 1]; dyn[6 * v + 5] = smoothTmp[3 * v + 2] }
            }
            for v32 in eyeIdx[e] {                                  // re-squash
                let o = 6 * Int(v32)
                var n = SIMD3(dyn[o + 3], dyn[o + 4], dyn[o + 5])
                n += u * (simd_dot(n, u) * fwd)
                n /= max(simd_length(n), 1e-9)
                dyn[o + 3] = n.x; dyn[o + 4] = n.y; dyn[o + 5] = n.z
            }
        }
    }

    private func buildAdjacency(_ index: [UInt32]) {
        var nb = [Set<Int32>](repeating: [], count: vertexCount)
        var t = 0
        while t + 2 < index.count {
            let a = Int(index[t]), b = Int(index[t + 1]), c = Int(index[t + 2])
            nb[a].insert(Int32(b)); nb[a].insert(Int32(c)); nb[b].insert(Int32(a)); nb[b].insert(Int32(c)); nb[c].insert(Int32(a)); nb[c].insert(Int32(b))
            t += 3
        }
        adjStart = [Int32](repeating: 0, count: vertexCount + 1)
        adjList = []
        for v in 0..<vertexCount { adjStart[v + 1] = adjStart[v] + Int32(nb[v].count); adjList.append(contentsOf: nb[v].sorted()) }
        smoothMask = [Bool](repeating: skinVerts.isEmpty, count: vertexCount)
        for v in skinVerts { smoothMask[Int(v)] = true }
        for v in faceFeatureVertices { smoothMask[Int(v)] = false }
        smoothTmp = [Float](repeating: 0, count: vertexCount * 3)
    }

    /// Relax the skin around the dent (before the normals are built): the region list + falloff weights, then Taubin passes on the positions.
    private func smoothDentPositions(_ dyn: UnsafeMutablePointer<Float>, index: [UInt32]) {
        if adjStart.isEmpty { buildAdjacency(index) }
        // the region lists are rebuilt only when the dent moved (or every 8th frame): the weights are shape-only, the ramp multiplies at use
        dentFrame += 1
        if dentList.isEmpty || dentFrame % 8 == 0 || simd_length(smoothCenter - dentBuiltAt) > 0.03 {
            dentBuiltAt = smoothCenter
            dentList.removeAll(keepingCapacity: true); dentW.removeAll(keepingCapacity: true)
            bodyList.removeAll(keepingCapacity: true); bodyW.removeAll(keepingCapacity: true)
            let r0 = Self.dentInner, r1 = Self.dentOuter, n0 = Self.normalInner, n1 = Self.normalOuter
            let c = smoothCenter, n1sq = n1 * n1
            for v in 0..<vertexCount where smoothMask[v] {
                let o = 6 * v
                let dx = dyn[o] - c.x, dy = dyn[o + 1] - c.y, dz = dyn[o + 2] - c.z
                let d2 = dx * dx + dy * dy + dz * dz
                if d2 >= n1sq { continue }
                let d = d2.squareRoot()
                let g = d <= n0 ? 1 : 1 - (d - n0) / (n1 - n0)
                bodyList.append(Int32(v)); bodyW.append(g * g * (3 - 2 * g))
                if d >= r1 { continue }
                let f = d <= r0 ? 1 : 1 - (d - r0) / (r1 - r0)
                dentList.append(Int32(v)); dentW.append(f * f * (3 - 2 * f))
            }
        }
        let k = min(1, normalSmoothing)
        if dentList.isEmpty { return }
        if dentTmp.count < dentList.count { dentTmp = [SIMD3<Float>](repeating: .zero, count: dentList.count) }
        dentTmp.withUnsafeMutableBufferPointer { tmp in
            adjStart.withUnsafeBufferPointer { st in
                adjList.withUnsafeBufferPointer { adj in
                    dentList.withUnsafeBufferPointer { list in
                        dentW.withUnsafeBufferPointer { dw in
                            for pass in 0..<Self.dentPasses {
                                let lam: Float = pass % 2 == 0 ? 0.55 : -0.58        // Taubin: smooth, then inflate back: folds go, the dimple volume stays
                                for n in 0..<list.count {
                                    let v = Int(list[n]), o = 6 * v
                                    let a = Int(st[v]), b = Int(st[v + 1])
                                    var sx: Float = 0, sy: Float = 0, sz: Float = 0
                                    for j in a..<b { let q = 6 * Int(adj[j]); sx += dyn[q]; sy += dyn[q + 1]; sz += dyn[q + 2] }
                                    let inv = 1 / Float(max(b - a, 1)), w = lam * dw[n] * k
                                    tmp[n] = SIMD3(dyn[o] + (sx * inv - dyn[o]) * w, dyn[o + 1] + (sy * inv - dyn[o + 1]) * w, dyn[o + 2] + (sz * inv - dyn[o + 2]) * w)
                                }
                                for n in 0..<list.count { let o = 6 * Int(list[n]); let t = tmp[n]; dyn[o] = t.x; dyn[o + 1] = t.y; dyn[o + 2] = t.z }
                            }
                        }
                    }
                }
            }
        }
    }

    /// Blur the unit normals of the whole body skin (not the face features) over their mesh neighbours. The coarse sim mesh makes the skin normals
    /// jump along its tet boundaries as soon as the body is pushed (a faint dark vertical line), not only under the finger, so this is global.
    private func smoothNormals(_ dyn: UnsafeMutablePointer<Float>, index: [UInt32]) {
        if adjStart.isEmpty || bodyList.isEmpty { return }
        let kn = min(1, normalSmoothing)
        smoothTmp.withUnsafeMutableBufferPointer { tmp in
            adjStart.withUnsafeBufferPointer { st in
                adjList.withUnsafeBufferPointer { adj in
                    bodyList.withUnsafeBufferPointer { list in
                        bodyW.withUnsafeBufferPointer { bw in
                            for _ in 0..<Self.normalPasses {
                                for n in 0..<list.count {
                                    let v = Int(list[n]), o = 6 * v
                                    var x = dyn[o + 3], y = dyn[o + 4], z = dyn[o + 5]
                                    var sx: Float = 0, sy: Float = 0, sz: Float = 0
                                    let a = Int(st[v]), b = Int(st[v + 1])
                                    for j in a..<b { let q = 6 * Int(adj[j]); sx += dyn[q + 3]; sy += dyn[q + 4]; sz += dyn[q + 5] }
                                    let inv = 1 / Float(max(b - a, 1)), w = 0.95 * bw[n] * kn
                                    x += (sx * inv - x) * w; y += (sy * inv - y) * w; z += (sz * inv - z) * w
                                    let l = (x * x + y * y + z * z).squareRoot()
                                    if l > 1e-6 { x /= l; y /= l; z /= l }
                                    tmp[3 * v] = x; tmp[3 * v + 1] = y; tmp[3 * v + 2] = z
                                }
                                for n in 0..<list.count { let v = Int(list[n]); dyn[6 * v + 3] = tmp[3 * v]; dyn[6 * v + 4] = tmp[3 * v + 1]; dyn[6 * v + 5] = tmp[3 * v + 2] }
                            }
                        }
                    }
                }
            }
        }
    }

    /// Carry each antenna rigidly with its crown frame, then add a damped spring-follow lag that grows toward the bobble.
    private func applyAntennae(_ x: UnsafePointer<Float>, _ dyn: UnsafeMutablePointer<Float>) {
        for k in 0..<antennae.count {
            var pts = (SIMD3<Float>.zero, SIMD3<Float>.zero, SIMD3<Float>.zero)   // no per-frame heap allocation
            for p in 0..<3 {
                var q = SIMD3<Float>(0, 0, 0)
                for j in 0..<4 {
                    let i = 3 * Int(antennae[k].anchorIdx[4 * p + j]), w = antennae[k].anchorW[4 * p + j]
                    q += SIMD3(x[i], x[i + 1], x[i + 2]) * w
                }
                if p == 0 { pts.0 = q } else if p == 1 { pts.1 = q } else { pts.2 = q }
            }
            let fr = Self.faceFrame(pts.0, pts.1, pts.2)
            let tip = pts.0 + fr.x * antennae[k].tipLocal.x + fr.y * antennae[k].tipLocal.y + fr.z * antennae[k].tipLocal.z
            // spring (semi-implicit, substepped): the bobble mass chases the rigidly carried tip
            if !antennae[k].started { antennae[k].p = tip; antennae[k].v = .zero; antennae[k].started = true }
            let sub = 4, h = frameDt / Float(sub), kS: Float = 380, cD: Float = 7
            for _ in 0..<sub {
                let a = (tip - antennae[k].p) * kS - antennae[k].v * cD
                antennae[k].v += a * h
                antennae[k].p += antennae[k].v * h
            }
            var D = antennae[k].p - tip
            let dl = simd_length(D)
            if dl > 0.3 { D *= 0.3 / dl; antennae[k].p = tip + D }
            let a = antennae[k]
            for i in 0..<a.count {
                let o = 6 * (a.first + i)
                let l = SIMD3(a.local[3 * i], a.local[3 * i + 1], a.local[3 * i + 2])
                let p = pts.0 + fr.x * l.x + fr.y * l.y + fr.z * l.z + D * a.weights[i]
                dyn[o] = p.x; dyn[o + 1] = p.y; dyn[o + 2] = p.z
            }
        }
    }

    /// Flatten each eye and its glint toward the eye's skinned centre along its current local up axis.
    private func applyEyes(_ x: UnsafePointer<Float>, _ dyn: UnsafeMutablePointer<Float>) {
        anchorIdx.withUnsafeBufferPointer { ai in
            anchorW.withUnsafeBufferPointer { aw in
                @inline(__always) func point(_ p: Int) -> (Float, Float, Float) {
                    var px: Float = 0, py: Float = 0, pz: Float = 0
                    for k in 0..<4 {
                        let i = 3 * Int(ai[4 * p + k]), w = aw[4 * p + k]
                        px += x[i] * w; py += x[i + 1] * w; pz += x[i + 2] * w
                    }
                    return (px, py, pz)
                }
                // rigid brows (W1c): the eye pair's frame carries the rest brows
                let exprOn = browExpressionOn
                browW += (((browsRigid || exprOn) ? 1 : 0) - browW) * 0.12
                if browW > 0.002 && browsPrepared {
                    // frame: the two eyes' SURFACE centres (mean of their skinned vertices; the anchor points sit inside the body) and the anchors' up direction
                    func mean(_ ids: [Int32]) -> SIMD3<Float> {
                        var a = SIMD3<Float>(0, 0, 0)
                        for vi in ids { let o = 6 * Int(vi); a += SIMD3(dyn[o], dyn[o + 1], dyn[o + 2]) }
                        return a / Float(max(1, ids.count))
                    }
                    let e0 = mean(eyeIdx[0]), e1 = mean(eyeIdx[1])
                    // brow centres of the SKINNED brows: their symmetric mean fixes the face's up direction (a shear that tilts one brow cancels in the pair)
                    let b0 = mean(browIdx[0]), b1 = mean(browIdx[1])
                    let m = (e0 + e1) / 2
                    let cur = Self.browFaceFrame(e0, e1, (b0 + b1) / 2)
                    let R = cur * browFrameRest.transpose
                    do {
                        for sd in 0..<2 {
                            // expression: the brow's rest offset is turned about its own centre (tilt) and lifted along the face's up axis (raise); both 0 skips this
                            let rise = exprOn ? browFrameRest.columns.1 * browRaise[sd] : SIMD3<Float>.zero
                            let tiltA = exprOn ? (sd == 0 ? browTilt[sd] : -browTilt[sd]) : 0
                            let tc = cosf(tiltA), ts = sinf(tiltA)
                            for (k, vi) in browIdx[sd].enumerated() {
                                var off: SIMD3<Float> = browRest[sd][k] - (browEyeRest[0] + browEyeRest[1]) / 2
                                if exprOn {
                                    if tiltA != 0 {
                                        let d = off - browCentreOff[sd]
                                        let fx = browFrameRest.columns.0, fy = browFrameRest.columns.1, fz = browFrameRest.columns.2
                                        let dx = simd_dot(d, fx), dy = simd_dot(d, fy), dz = simd_dot(d, fz)
                                        off = browCentreOff[sd] + fx * (dx * tc - dy * ts) + fy * (dx * ts + dy * tc) + fz * dz
                                    }
                                    off += rise
                                }
                                let t: SIMD3<Float> = m + R * off
                                let o = 6 * Int(vi)
                                dyn[o] += (t.x - dyn[o]) * browW; dyn[o + 1] += (t.y - dyn[o + 1]) * browW; dyn[o + 2] += (t.z - dyn[o + 2]) * browW
                            }
                        }
                    }
                }

                browCW += ((browCounterOn ? 1 : 0) - browCW) * (browCounterOn ? 0.35 : 0.12)
                if browCW > 0.002 && browIdx[0].count > 0 && browIdx[1].count > 0 {
                    let vp = Self.gameViewProj
                    let view = simd_normalize(GameCamera.target - GameCamera.eye)
                    for sd in 0..<2 {
                        // a thick, steeply slanted brow is measured by its extreme screen points, so turn it in two passes (the second removes what is left)
                        for _ in 0..<4 {          // (4 passes: a heavily turned head (the ends layout, the café) needs more than 2 to come within ~0.1 rad)
                            var c = SIMD3<Float>(0, 0, 0)
                            var lo = SIMD2<Float>(.infinity, 0), hi = SIMD2<Float>(-.infinity, 0)
                            for vi in browIdx[sd] {
                                let o = 6 * Int(vi), p = SIMD3(dyn[o], dyn[o + 1], dyn[o + 2])
                                c += p
                                let q = vp * SIMD4(p, 1), sc = SIMD2(q.x / q.w * GameCamera.aspect, q.y / q.w)
                                if sc.x < lo.x { lo = sc }
                                if sc.x > hi.x { hi = sc }
                            }
                            c /= Float(browIdx[sd].count)
                            let inner = sd == 0 ? hi : lo, outer = sd == 0 ? lo : hi
                            let raw = atan2f(inner.y - outer.y, abs(inner.x - outer.x))
                            let ang = max(0, Self.browFloor - raw) * browCW * (sd == 0 ? 1 : -1)
                            if ang == 0 { break }
                            let q = simd_quatf(angle: ang, axis: -view)
                            for vi in browIdx[sd] {
                                let o = 6 * Int(vi)
                                let p = c + q.act(SIMD3(dyn[o], dyn[o + 1], dyn[o + 2]) - c)
                                let n = q.act(SIMD3(dyn[o + 3], dyn[o + 4], dyn[o + 5]))
                                dyn[o] = p.x; dyn[o + 1] = p.y; dyn[o + 2] = p.z; dyn[o + 3] = n.x; dyn[o + 4] = n.y; dyn[o + 5] = n.z
                            }
                        }
                    }
                }
                for e in 0..<2 {
                    let k = e == 0 ? eyeHeight.left : eyeHeight.right
                    if k >= 0.999 { continue }
                    // The anchor points sit on the (extrapolated) body surface, so under a lean / dent / jiggle the skinned anchor drifts off the eye's
                    // own centre by a different amount per side; squashing toward it slid and crinkled one eye. The squash is about the eye's own
                    // skinned vertex centroid (at rest the centroid IS the anchor, so the rest face and the blink are unchanged); the anchors only
                    // give the up axis.
                    let cu = point(2 * e), u = point(2 * e + 1)
                    var c = cu
                    if !eyeIdx[e].isEmpty {
                        var mx: Float = 0, my: Float = 0, mz: Float = 0
                        for vi in eyeIdx[e] { let o = 6 * Int(vi); mx += dyn[o]; my += dyn[o + 1]; mz += dyn[o + 2] }
                        let inv = 1 / Float(eyeIdx[e].count)
                        c = (mx * inv, my * inv, mz * inv)
                    }
                    var ux = u.0 - cu.0, uy = u.1 - cu.1, uz = u.2 - cu.2
                    let ul = (ux * ux + uy * uy + uz * uz).squareRoot()
                    if ul < 1e-6 { continue }
                    ux /= ul; uy /= ul; uz /= ul
                    let squash = 1 - k
                    // glints vanish as the eye closes (scaled into the eyeball, behind its front surface)
                    let gt = min(1, max(0, (k - 0.3) / 0.25)), g = gt * gt * (3 - 2 * gt)
                    eyeFixK[e] = k; eyeFixU[e] = SIMD3(ux, uy, uz)
                    eyeIdx[e].withUnsafeBufferPointer { vs in
                        for vi in vs {
                            let o = 6 * Int(vi)
                            let dx = dyn[o] - c.0, dy = dyn[o + 1] - c.1, dz = dyn[o + 2] - c.2
                            let s = (dx * ux + dy * uy + dz * uz) * squash
                            dyn[o] -= s * ux; dyn[o + 1] -= s * uy; dyn[o + 2] -= s * uz
                        }
                    }
                    glintIdx[e].withUnsafeBufferPointer { vs in
                        for vi in vs {
                            let o = 6 * Int(vi)
                            let dx = dyn[o] - c.0, dy = dyn[o + 1] - c.1, dz = dyn[o + 2] - c.2
                            let s = (dx * ux + dy * uy + dz * uz) * squash
                            dyn[o] = c.0 + (dx - s * ux) * g; dyn[o + 1] = c.1 + (dy - s * uy) * g; dyn[o + 2] = c.2 + (dz - s * uz) * g
                        }
                    }
                }
            }
        }
    }
}

/// Vertex -> triangles (CSR, triangles ascending) of a render mesh, built once and shared by every Skinner that draws the same mesh.
nonisolated final class TriangleAdjacency {
    let vertexCount: Int
    let triangleCount: Int
    let start: [Int32]      // vertexCount + 1
    let tri: [Int32]        // index.count entries

    private init(index: [UInt32], vertexCount: Int) {
        self.vertexCount = vertexCount
        triangleCount = index.count / 3
        var count = [Int32](repeating: 0, count: vertexCount + 1)
        for i in index { count[Int(i) + 1] += 1 }
        for v in 0..<vertexCount { count[v + 1] += count[v] }
        start = count
        var fill = count
        var t = [Int32](repeating: 0, count: index.count)
        for (k, i) in index.enumerated() {               // triangles in ascending order per vertex: the scatter's addition order
            let v = Int(i); t[Int(fill[v])] = Int32(k / 3); fill[v] += 1
        }
        tri = t
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var cache: [Int: TriangleAdjacency] = [:]
    /// Keyed by a hash of the index list; a different mesh gets its own.
    static func shared(index: [UInt32], vertexCount: Int) -> TriangleAdjacency {
        var h = Hasher(); h.combine(vertexCount); h.combine(index.count)
        index.withUnsafeBytes { h.combine(bytes: $0) }
        let key = h.finalize()
        lock.lock(); defer { lock.unlock() }
        if let a = cache[key], a.vertexCount == vertexCount, a.triangleCount == index.count / 3 { return a }
        let a = TriangleAdjacency(index: index, vertexCount: vertexCount)
        cache[key] = a
        return a
    }
}

/// Closest point on a triangle (Ericson, Real-Time Collision Detection) and its barycentric weights; shared by the bean guard and the drawn-space audit.
nonisolated enum DrawnGeom {
    static func closest(_ p: SIMD3<Float>, _ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>) -> (SIMD3<Float>, SIMD3<Float>) {
        let ab = b - a, ac = c - a, ap = p - a
        let d1 = simd_dot(ab, ap), d2 = simd_dot(ac, ap)
        if d1 <= 0 && d2 <= 0 { return (a, SIMD3(1, 0, 0)) }
        let bp = p - b
        let d3 = simd_dot(ab, bp), d4 = simd_dot(ac, bp)
        if d3 >= 0 && d4 <= d3 { return (b, SIMD3(0, 1, 0)) }
        let vc = d1 * d4 - d3 * d2
        if vc <= 0 && d1 >= 0 && d3 <= 0 { let v = d1 / (d1 - d3); return (a + ab * v, SIMD3(1 - v, v, 0)) }
        let cp = p - c
        let d5 = simd_dot(ab, cp), d6 = simd_dot(ac, cp)
        if d6 >= 0 && d5 <= d6 { return (c, SIMD3(0, 0, 1)) }
        let vb = d5 * d2 - d1 * d6
        if vb <= 0 && d2 >= 0 && d6 <= 0 { let w = d2 / (d2 - d6); return (a + ac * w, SIMD3(1 - w, 0, w)) }
        let va = d3 * d6 - d5 * d4
        if va <= 0 && (d4 - d3) >= 0 && (d5 - d6) >= 0 { let w = (d4 - d3) / ((d4 - d3) + (d5 - d6)); return (b + (c - b) * w, SIMD3(0, 1 - w, w)) }
        let den = 1 / (va + vb + vc), v = vb * den, w = vc * den
        return (a + ab * v + ac * w, SIMD3(1 - v - w, v, w))
    }
}
