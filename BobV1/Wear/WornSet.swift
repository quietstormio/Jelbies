//
//  WornSet.swift
//  What every Jelly wears on screen: the state machine (a piece poofs ON, stays, poofs OFF with a puff and a quiet pop, exactly like the sleep mask), the hide
//  rules, and the per-frame world mesh. Rigid pieces ride the body's fitted pose + squash (EyeMaskModel.Carry), surface-bound pieces follow the SKINNED
//  surface under them (WearBody.world, read from the CPU-skinned vertex buffer, so they move with the local jiggle), hanging parts add a cheap spring swing,
//  and the mitts / wristbands follow the posed arm capsule frame (A, B, r2).
//
//  Hide rules (WearRules.hide): hats and face items are off while he lies down to sleep and sleeps (the mask takes their place) and back when the roll
//  back is half done; sunglasses are off while he eats; tall hats, ears, the cape and the backpack are off during flips and rolls; everything is off in
//  the wash. Hats stay on in a race (the player's; the rivals wear only their numbered bib).
//
//  Arm gloves and ArmCap: a glove is a skin over the arm capsule's tip (at most 1.15x its radius, the axial extent clamped to the capsule's end), so it
//  never adds exposed arm length; the cap measures the capsule (ArmCapTests) and the glove has its own bound test (WearTests).
//

import simd
import Foundation

nonisolated enum WearTuning {
    static let popTime: Float = 0.25
    static let poofTime: Float = DiningCurve.poofDuration
    static let puffRadius: Float = 0.2
    static let soundVolume: Float = 0.22
    /// Hanging parts: spring (rad/s), damping ratio, how hard body acceleration pushes, the largest swing (world units).
    static let swingOmega: Float = 11, swingZeta: Float = 0.28, swingGain: Float = 0.012, swingMax: Float = 0.09
    /// Propeller spin (rad/s).
    static let spin: Float = 14
    static let propellerCentre = SIMD3<Float>(0, 1.4408, 0)
    /// Glove geometry never reaches further than this many arm radii from the capsule axis, nor past the tip.
    static let gloveRadiusLimit: Float = 1.15
}

/// Where the DRAWN arm is (world): tip centre B, shoulder end A, the two sphere radii, the z flatten, and the body's forward / right axes. One record per mode:
/// the rest nub, the keyframed skin arm (wave / dining / held up) or the walking capsule, built by `GameCare.armFrames` from the same data the skin draws.
nonisolated struct ArmFrameWorld: Sendable {
    var a = SIMD3<Float>.zero, b = SIMD3<Float>.zero
    var r1: Float = 0.058, r2: Float = 0.15
    var flatten: Float = 1
    var forward = SIMD3<Float>(0, 0, 1), right = SIMD3<Float>(1, 0, 0)
    /// Where this arm's revolve starts in the skinned stream (-1 = unknown) and how far it is shrunk under / grown over the visible skin: the band is read from those vertices when the skin is there.
    var first = -1
    var inflate: Float = 0
    /// How far the arm is OUT of the body: 0 = the rest nub (a short bulb half sunk in the body), 1 = a raised / extended / walking arm (the keyframed arm's `grow`, or the walking capsule's blend, whichever is larger: smooth in both). Sets where the wristband sits (`WornSet.wristStation`).
    var out: Float = 1

    /// Silhouette radius of the arm's round cone (tip sphere r2 at B, root sphere r1 at A) at axial distance `s` from B toward A.
    func hullRadius(_ s: Float) -> Float {
        let L = max(simd_length(a - b), 1e-5)
        let sa = min(max((r2 - r1) / L, -0.95), 0.95), ca = (1 - sa * sa).squareRoot()
        let s2 = r2 * sa, s1 = L + r1 * sa
        if s <= s2 { return max(r2 * r2 - s * s, 0).squareRoot() }
        if s <= s1 { return r2 * ca - (s - s2) * sa / ca }
        let d = s - L
        return max(r1 * r1 - d * d, 0).squareRoot()
    }
}

/// The Circuit role of a Jelly while a race trip is on.
nonisolated enum WearRaceRole: Equatable, Sendable {
    case none
    case player(team: WearTeam, number: Int)
    case rival(team: WearTeam, number: Int)
}

@MainActor
final class WornSet {
    enum Phase { case hidden, popIn, shown, poofOut }
    struct Item {
        var look: WearLook?
        var phase: Phase = .hidden
        var t: Float = 0
        var scale: Float = 0
        var from: Float = 1
    }
    struct Slot {
        var items: [WearSlot: Item] = [:]
        var carry = EyeMaskModel.Carry()
        var primed = false
        /// Hanging parts' world-space lag and its velocity.
        var swing = SIMD3<Float>.zero, swingV = SIMD3<Float>.zero
        /// Rain boots: whether a step was running last tick, steps landed so far, the clock of the last splash.
        var prevSwinging = false, landings = 0, lastSplash: Float = 10
        var lastCentroid = SIMD3<Float>.zero, lastVel = SIMD3<Float>.zero
        var role = WearRaceRole.none
        /// The jersey (shader band) and the numbered bib this Jelly shows now.
        var jersey: WearTeam?
        var bib: (team: WearTeam, number: Int)?
        var hideAll = false
        var arms: [ArmFrameWorld] = [ArmFrameWorld(), ArmFrameWorld()]
        /// wear-fit-neck-r1: 0...1, how much the neck pieces follow the skin's drop (WearLevel.followDrop): ramps up while he sits or crouches for a super-jump, back down when he leaves it (no snap).
        var follow: Float = 0
        /// Worn art id -> the variant art drawn instead (the hat Moss's daisy sits on; GameCare+Features sets it from the feature fit).
        var artOverride: [String: String] = [:]
        /// neck-fit-r1: the arm-clearance bulge each levelled vertex / rigid part had at the last drawn frame, per piece (a reference, so the by-value `Slot` handed to `emit` keeps it): the bulge may change by `WearLevel.bulgeRate` per frame at most.
        let bulgeMemory = BulgeMemory()
    }
    final class BulgeMemory { var last: [WearLook: [Float]] = [:]; nonisolated deinit {} }
    private(set) var slots: [Slot] = []
    /// One world box per Jelly that wears something, from the last `frame` (the room cache re-shades them).
    private(set) var lastBounds: [(lo: SIMD3<Float>, hi: SIMD3<Float>)] = []
    let puffs = PuffEffect()
    /// The rain boots' water spray (2026-12-02): a few tiny droplets and a small ring of them where a boot lands, on every other step, quietly and rarely (see `splashStep`).
    let splashes = PuffEffect()
    private(set) var splashEvents = 0
    var soundOn = true
    /// The fitting room shows the piece whatever the Jelly is doing.
    var ignoreHide = false
    private(set) var puffSpawns = 0, popIns = 0, poofOuts = 0
    private var puffSphere = RoomMesh()
    private var splashSphere = RoomMesh()          // (the same soft sphere in a light water blue: cream droplets would vanish on the cream rug)
    private var sphereTint: SIMD3<Float>?
    var body: WearBody?

    nonisolated deinit {}

    // MARK: queries

    func item(_ id: Int, _ s: WearSlot) -> Item? { slots.indices.contains(id) ? slots[id].items[s] : nil }
    func slot(_ id: Int) -> Slot? { slots.indices.contains(id) ? slots[id] : nil }
    /// The variant art drawn for a worn piece on Jelly `id` (Features: the nopom / nobutton / short hats under Moss's daisy).
    func setArtOverride(_ id: Int, _ o: [String: String]) { while slots.count <= id { slots.append(Slot()) }; if slots[id].artOverride != o { slots[id].artOverride = o } }
    /// The piece of this slot that is on screen (scale > 0) now.
    func shown(_ id: Int, _ s: WearSlot) -> WearLook? { item(id, s).flatMap { $0.scale > 0.001 ? $0.look : nil } }
    func jersey(_ id: Int) -> WearTeam? { slots.indices.contains(id) ? slots[id].jersey : nil }
    var anyShown: Bool { slots.contains { $0.items.values.contains { $0.scale > 0.001 } || $0.bib != nil } }
    var isActive: Bool { anyShown || puffs.isActive || splashes.isActive }
    func reset() { slots = slots.map { _ in Slot() }; puffs.reset(); splashes.reset() }

    // MARK: hide rules

    /// He is lying down to sleep, asleep, or the roll back is not yet half done: hats and face items stay off (the mask takes their place).
    static func sleepHides(_ b: BlobBrain) -> Bool {
        guard b.idleState.kind == .sleep else { return false }
        let st = b.sleep.stage
        if st == 2 || st == 3 { return true }
        return st == 4 && b.sleep.t < b.sleep.rollDur * SleepMaskTuning.holdRoll
    }
    static func eating(_ b: BlobBrain) -> Bool {
        switch b.script { case .dine, .eat: return true; default: return false }
    }
    static func flipping(_ b: BlobBrain) -> Bool {
        if b.isFlipping { return true }
        return false
    }
    /// THE rule for body orientation (held, thrown, flipped, upside down, headstand, back bounce): NO wearable and NO species feature hides because the body is not
    /// upright. Every piece is carried by the body's FULL rotation (`Carry.rotation`, never a yaw-only or world-up frame) and the surface-bound parts ride the skinned
    /// mesh, so they follow in every orientation. Only sleep, the wash and the scene hides (`hideAll`) take a piece off. A later trick that finds a piece that clips
    /// the floor in a pose names it HERE (one place), with the reason, instead of hiding by script.
    static func hidesWhileTipped(_ look: WearLook) -> Bool { false }
    static func hidesWhileTipped(_ feature: JellyFeature) -> Bool { false }
    /// Does a hide rule hide `look` for this Jelly right now (the wash is handled by `hideAll`)?
    static func hidden(_ look: WearLook, _ b: BlobBrain) -> Bool {
        let h = WearRules.hide(look)
        if h.contains(.asleep), sleepHides(b) { return true }
        if h.contains(.eating), eating(b) { return true }
        if flipping(b), hidesWhileTipped(look) { return true }          // (never true today: see `hidesWhileTipped`)
        return false
    }

    // MARK: tick

    /// Once per fixed step for Jelly `id`.
    func tick(id: Int, brain: BlobBrain, sim: SoftBody, outfit: [WearSlot: WearLook], role: WearRaceRole, hideAll: Bool, instant: Bool = false, dt: Float) {
        while slots.count <= id { slots.append(Slot()) }
        var s = slots[id]
        let pose = sim.bodyPose(iterations: 3)
        s.carry = EyeMaskModel.Carry(centroid: pose.centroid, rotation: pose.rotation, squash: sim.attractor.squash, restCentroid: sim.restCentroid)
        s.role = role; s.hideAll = hideAll
        let folded = brain.idleState.kind == .sit || brain.idleState.kind == .superSpring
        s.follow = min(max(s.follow + (folded ? 6 : -4) * dt, 0), 1)
        stepSwing(&s, dt: dt)
        splashStep(&s, id: id, brain: brain, sim: sim, wearing: role == .none && !hideAll && outfit[.feet] == .rainBoots, dt: dt)
        var burst = false
        var jerseyTeam: WearTeam?
        for slot in WearSlot.allCases where slot != .feet {
            var want = outfit[slot]
            switch role {
            case .rival: want = nil
            case .player: if slot == .body { want = nil }
            case .none: break
            }
            var it = s.items[slot] ?? Item()
            let hide = hideAll || (!ignoreHide && (want.map { Self.hidden($0, brain) } ?? false))
            let desired = hide ? nil : want
            if hideAll || instant || !s.primed {                     // the wash / the first frame / coming home from the track: no puff, just there or not
                it.look = desired; it.phase = desired == nil ? .hidden : .shown; it.scale = desired == nil ? 0 : 1; it.t = 0
            } else {
                step(&it, desired: desired, dt: dt, spawn: { [self] in spawnPuff(id: id, look: $0, carry: s.carry); burst = true })
            }
            s.items[slot] = it
            if slot == .body, let l = it.look, it.scale > 0.001 { jerseyTeam = Self.jerseyTeam(of: l) }
        }
        switch role {
        case .player(let team, let n): s.jersey = team; s.bib = (team, n)
        case .rival(let team, let n): s.jersey = team; s.bib = (team, n)
        case .none:
            s.jersey = jerseyTeam
            if let t = jerseyTeam, let l = s.items[.body]?.look, Self.isBib(l) { s.bib = (t, WearTeam.playerNumber(roster: id)) } else { s.bib = nil }
        }
        if hideAll { s.jersey = nil; s.bib = nil }
        s.primed = true
        slots[id] = s
        if burst, soundOn { AudioHub.shared.play(.bubblepop, jelly: id, x: brain.px, volume: WearTuning.soundVolume) }
    }

    static func jerseyTeam(of l: WearLook) -> WearTeam? {
        switch l { case .bibSky, .sashSky: return .sky; case .bibPink, .sashPink: return .pink; default: return nil }
    }
    static func isBib(_ l: WearLook) -> Bool { l == .bibSky || l == .bibPink }

    private func step(_ it: inout Item, desired: WearLook?, dt: Float, spawn: (WearLook) -> Void) {
        switch it.phase {
        case .hidden:
            if let d = desired { it.look = d; it.phase = .popIn; it.t = 0; it.scale = 0; popIns += 1; spawn(d) }
        case .popIn:
            it.t += dt
            if desired != it.look { startOut(&it, spawn) }
            else if it.t >= WearTuning.popTime { it.phase = .shown; it.scale = 1 }
            else { it.scale = DiningCurve.pop(it.t / WearTuning.popTime) }
        case .shown:
            if desired != it.look { startOut(&it, spawn) } else { it.scale = 1 }
        case .poofOut:
            it.t += dt
            if it.t >= WearTuning.poofTime { it.phase = .hidden; it.scale = 0; it.look = nil }
            else { it.scale = it.from * DiningCurve.poof(it.t / WearTuning.poofTime) }
        }
    }
    private func startOut(_ it: inout Item, _ spawn: (WearLook) -> Void) {
        it.phase = .poofOut; it.t = 0; it.from = max(it.scale, 0.001); poofOuts += 1
        if let l = it.look { spawn(l) }
    }
    private func spawnPuff(id: Int, look: WearLook, carry: EyeMaskModel.Carry) {
        puffs.spawn(at: carry.world(look.row.anchorRest == .zero ? SIMD3(0, 0.5, 0) : look.row.anchorRest), radius: WearTuning.puffRadius)
        puffSpawns += 1
    }
    func stepPuffs(dt: Float) { puffs.update(dt: dt); splashes.update(dt: dt) }

    /// The rain boots splash: when a boot lands (the swing of that foot ends), every OTHER landing, at most twice a second, a few small droplets jump and a tiny ring of droplets spreads under that boot (the shared puff
    /// effect, quarter size, quick to fade), with the existing soft splash sound very quietly. It does nothing without the boots, in a race, or when the Jelly is not walking on the spot it stepped.
    static let splashMinGap: Float = 0.5
    private func splashStep(_ s: inout Slot, id: Int, brain: BlobBrain, sim: SoftBody, wearing: Bool, dt: Float) {
        let sg = brain.feet.swinging                              // (the swing of one foot ends = that boot has just landed: FootGait plants it at t = swingTime)
        defer { s.prevSwinging = sg }
        guard wearing else { return }
        s.lastSplash += dt
        guard s.prevSwinging, !sg else { return }
        s.landings += 1
        guard s.landings % 2 == 0, s.lastSplash >= Self.splashMinGap else { return }
        let side = min(max(brain.feet.side, 0), 1)                 // (the boot that just landed)
        let foot = brain.feet.pos[side]
        let y = sim.floorY + 0.012
        s.lastSplash = 0; splashEvents += 1
        for k in 0..<3 {                                           // a few droplets that jump
            let a = Float(k) * 2.094 + Float(s.landings) * 0.7
            splashes.spawn(at: SIMD3(foot.x + cosf(a) * 0.035, y + 0.045, foot.y + sinf(a) * 0.035), radius: 0.046)
        }
        for k in 0..<6 {                                           // a tiny ring on the floor
            let a = Float(k) * 1.0472
            splashes.spawn(at: SIMD3(foot.x + cosf(a) * 0.085, y, foot.y + sinf(a) * 0.085), radius: 0.022)
        }
        if soundOn { AudioHub.shared.play(.splash, jelly: id, x: brain.px, volume: 0.10) }
    }

    /// A critically-ish damped spring chasing "no lag"; the body's acceleration pushes it the other way (a hanging scarf tail trails the walk).
    private func stepSwing(_ s: inout Slot, dt: Float) {
        let v = (s.carry.centroid - s.lastCentroid) / max(dt, 1e-4)
        let acc = (v - s.lastVel) / max(dt, 1e-4)
        s.lastCentroid = s.carry.centroid; s.lastVel = v
        guard s.primed else { return }
        let w = WearTuning.swingOmega, z = WearTuning.swingZeta
        let push = -acc * WearTuning.swingGain * 0.05
        s.swingV += (-w * w * s.swing - 2 * z * w * s.swingV + push * w * w) * dt
        s.swing += s.swingV * dt
        let l = simd_length(s.swing)
        if l > WearTuning.swingMax { s.swing *= WearTuning.swingMax / l }
        if !(l.isFinite) { s.swing = .zero; s.swingV = .zero }
    }

    /// The body's pose RIGHT NOW, read after this frame's sim steps and just before the pieces are emitted. `tick` runs BEFORE the step (hopTick), so its
    /// carry is a step stale; rigid parts rode that stale pose while surface-bound parts read this frame's skin, and the two drifted apart in fast moves.
    func syncCarry(_ id: Int, sim: SoftBody) {
        guard slots.indices.contains(id) else { return }
        let pose = sim.bodyPose(iterations: 3)
        slots[id].carry = EyeMaskModel.Carry(centroid: pose.centroid, rotation: pose.rotation, squash: sim.attractor.squash, restCentroid: sim.restCentroid)
    }

    /// Stores the posed arm frames of Jelly `id` (world), from the brain (GameCare+Wear).
    func setArms(_ id: Int, _ f: [ArmFrameWorld]) { if slots.indices.contains(id) { slots[id].arms = f } }

    // MARK: frame

    private let headFitCache = HeadFit.Cache()
    /// perf-a3-r1: how many vertices / indices the last frame's opaque mesh ended with, reserved once at the start of the next frame (capacity only; the per-piece reserves copied the whole mesh built so far, once per piece).
    private var lastOpVertices = 0, lastOpIndices = 0

    /// Everything worn, in world space. `skin(id)` = the Jelly's CPU-skinned vertex stream (6 floats per vertex), nil = rigid only.
    func frame(theme: RoomTheme, hidden: Bool = false, time: Float, skin: (Int) -> UnsafePointer<Float>?) -> (opaque: RoomMesh, translucent: RoomMesh) {
        var op = RoomMesh()
        let tr = RoomMeshBuilder(); tr.material = .plain
        lastBounds = []
        guard !hidden else { return (op, tr.mesh) }
        if PushGridStats.on { PushGridStats.begin(effects: puffs.instances.count + splashes.instances.count) }
        defer { if PushGridStats.on { PushGridStats.end() } }
        op.vertices.reserveCapacity(lastOpVertices); op.indices.reserveCapacity(lastOpIndices)
        for (id, s) in slots.enumerated() {
            let sk = skin(id)
            headFitCache.reset()          // (perf-wear-r1: every head / face piece of THIS body this tick shares one head fit)
            // the limbs standing out of the egg right now, read from the same skin the pieces are bound to (see WearLimbs)
            var limbs: WearLimbs?
            if WearLimbs.enabled, let sk, let body, !body.limbBlocks.isEmpty, s.items.values.contains(where: { $0.scale > 0.001 }) || s.bib != nil {
                limbs = WearLimbs.build(blocks: body.limbBlocks) { i in SIMD3(sk[6 * i], sk[6 * i + 1], sk[6 * i + 2]) }
            }
            let first = op.vertices.count
            defer {
                if op.vertices.count > first {
                    var lo = SIMD3<Float>(repeating: .infinity), hi = SIMD3<Float>(repeating: -.infinity)
                    for v in op.vertices[first...] { let q = SIMD3(v.pos.x, v.pos.y, v.pos.z); lo = simd_min(lo, q); hi = simd_max(hi, q) }
                    lastBounds.append((lo, hi))
                }
            }
            for (slot, it) in s.items where it.scale > 0.001 {
                guard let look = it.look, let body, let p = WearMeshes.prepare(look, body: body, art: s.artOverride[look.art]) else { continue }
                if slot == .hands { Self.emitArms(p, into: &op, slot: s, skin: sk, scale: it.scale) }
                else { Self.emit(p, into: &op, slot: s, skin: sk, limbs: p.frontOnly ? nil : limbs, scale: it.scale, time: time, headFit: headFitCache) }          // (the front-only Diamond J sits where no arm ever comes: the limb push would only pop its pendant)
            }
            if let b = s.bib, let body, let p = WearMeshes.bib(team: b.team, number: b.number, body: body) {
                let sc: Float = s.role == .none ? (s.items[.body]?.scale ?? 0) : 1
                if sc > 0.001 { Self.emit(p, into: &op, slot: s, skin: sk, limbs: limbs, scale: sc, time: time, headFit: headFitCache) }
            }
        }
        if puffs.isActive || splashes.isActive {
            if sphereTint != theme.tint {
                puffSphere = DiningModels.puffSphere(theme: theme); sphereTint = theme.tint
                splashSphere = puffSphere
                for i in splashSphere.vertices.indices { splashSphere.vertices[i].color = SIMD4(0.45, 0.90, 1.55, splashSphere.vertices[i].color.w) }
            }
            // perf-pushgrid-r1: ONE capacity reserve for every sphere about to be appended. DiningModels.append reserves `count + one sphere` before each sphere, which allocates exactly that and copies the whole
            // mesh built so far every time: a rain-boot landing (9 instances x 6 spheres x 425 vertices) copied about 37 MB and cost about 2.9 ms in this one frame. Capacity only: the vertices are the same.
            let spheres = (puffs.instances.count + splashes.instances.count) * PuffEffect.spheresPerPuff
            tr.mesh.vertices.reserveCapacity(tr.mesh.vertices.count + spheres * puffSphere.vertices.count)
            tr.mesh.indices.reserveCapacity(tr.mesh.indices.count + spheres * puffSphere.indices.count)
            puffs.append(to: tr, sphere: puffSphere)
            splashes.append(to: tr, sphere: splashSphere)
        }
        lastOpVertices = op.vertices.count; lastOpIndices = op.indices.count
        return (op, tr.mesh)
    }

    nonisolated(unsafe) private static var scratchQ: [SIMD3<Float>] = [], scratchWall: [SIMD3<Float>] = []
    /// One rest-anchored piece (rigid + surface-bound + swinging parts) at `scale` about its pivot.
    static func emit(_ p: WearPrepared, into m: inout RoomMesh, slot s: Slot, skin: UnsafePointer<Float>?, limbs: WearLimbs? = nil, scale: Float, time: Float, headFit: HeadFit.Cache? = nil) {
        // face and head pieces ride the HEAD frame fitted to the drawn skin (WearHeadFit), every other slot the body carry
        let c = (p.look.slot == .head || p.look.slot == .face) ? HeadFit.carry(s.carry, skin: skin, body: WearBody.shared, stretch: HeadFit.stretchFollow.contains(p.look), cache: headFit) : s.carry
        if WearLevel.record { WearLevel.recBulge = [Float](repeating: 0, count: p.rest.count); WearLevel.recRaw = WearLevel.recBulge }
        let R = simd_float3x3(c.rotation)
        let sxz = 1 / c.squash.squareRoot()
        let M = R * simd_float3x3(diagonal: SIMD3(sxz, c.squash, sxz))
        let Minv = simd_float3x3(diagonal: SIMD3(1 / sxz, 1 / c.squash, 1 / sxz)) * R.transpose
        let wp = c.centroid + M * (p.pivot - c.restCentroid)
        let base = UInt32(m.vertices.count)
        let spinA = time * WearTuning.spin
        let cs = cosf(spinA), sn = sinf(spinA)
        let swing = s.swing
        var lift: Float = 0, widen: Float = 1, seat: Float = 0
        if p.crownEnclosing, let skin { (lift, widen, seat) = CrownFit.fit(p, carry: c, skin: skin, body: WearBody.shared) }
        let faceOff = p.look.slot == .face ? HeadFit.faceOverHat(p.look, hat: s.items[.head]?.look, hatScale: s.items[.head]?.scale ?? 0) : HeadFit.seatOffset(p.look)
        let faceOffW = M * faceOff                                                     // (the bound strap is carried the same way: the whole piece moves up onto the hat)
        let mats = p.mat
        let lvOn = skin != nil && WearLevel.enabled && p.levelPiece && p.level.count == p.rest.count
        let zc = WearBody.shared.axisZ
        /// The outward direction of a levelled point in the world (the body-frame radial direction through the carry).
        // perf-wear-r1: the node radii / drops and the part drops live in reusable buffers (WearScratch), valid for this piece only
        let scratch = WearScratch.shared
        var nodeRho = scratch.rho, nodeDrop = scratch.drop
        if lvOn, let skin { WearLevel.skinRadii(into: scratch, p, skin: skin, zc: zc, carry: c, M: M, Minv: Minv, follow: s.follow); nodeRho = scratch.rho; nodeDrop = scratch.drop }
        // wear-fit-neck-r1: a neck piece's carried parts (the medal's disc, a scarf's knot) drop with the skin under them (WearLevel.followDrop)
        var partDropOn = false
        var partDrop = scratch.partDrop
        if WearLevel.followY, s.follow > 0, let skin, !p.partFollow.isEmpty {
            let body = WearBody.shared
            scratch.reservePart(p.partFollow.count); partDrop = scratch.partDrop; partDropOn = true
            for k in p.partFollow.indices { partDrop[k] = p.partFollow[k].map { WearLevel.followDrop((Minv * (WearBody.footPoint($0, skin: skin) - c.centroid) + c.restCentroid).y - body.restFoot($0).y, az: p.partFollowAz[k], squash: c.squash, follow: s.follow) } ?? 0 }
        }
        func radialW(_ d: SIMD2<Float>) -> SIMD3<Float> { simd_normalize(M * SIMD3(d.x, 0, d.y)) }
        let useLimbs = skin != nil && !(limbs?.isEmpty ?? true) && p.limbFree.count == p.rest.count
        if useLimbs { scratchQ.removeAll(keepingCapacity: true); scratchWall.removeAll(keepingCapacity: true) }
        /// One vertex: the carried, skinned and swung world position, and the wall normal under it when the limb push may move it.
        let clusterXfCount = p.hasClusters && skin != nil ? p.clusterRep.count : 0
        let clusterXf = scratch.resetXf(clusterXfCount)          // (per cluster, nil until computed; reusable buffer)
        func place(_ i: Int) -> (q: SIMD3<Float>, wall: SIMD3<Float>?) {
            var r = p.rest[i]
            if p.spin[i] {
                let o = r - WearTuning.propellerCentre
                r = WearTuning.propellerCentre + SIMD3(o.x * cs + o.z * sn, o.y, -o.x * sn + o.z * cs)
            }
            if lift != 0 || widen != 1 || seat != 0 { r = SIMD3(c.restCentroid.x + (r.x - c.restCentroid.x) * widen, r.y + seat + lift * CrownFit.liftWeight(r.y - p.pivot.y), c.restCentroid.z + (r.z - c.restCentroid.z) * widen) }
            var q = c.centroid + M * (r - c.restCentroid)
            let w = p.w[i]
            var wall: SIMD3<Float>?
            if w > 0.001, let skin {
                let k = Int(p.partOfVertex[i])
                if k < clusterXfCount, p.clusterRep[k] >= 0 {
                    // a small part rides its centre's skin frame as one rigid piece
                    if clusterXf[k] == nil {
                        if lvOn, p.clusterLevel[k] {
                            // a small part on a levelled loop: its centre keeps the loop's height, the part rides the BODY frame (a rigid pearl / knot on a level string)
                            let cw = WearLevel.position(rho: nodeRho[Int(p.clusterNode[k])] + p.clusterExcess[k], y: p.clusterY0[k] + nodeDrop[Int(p.clusterNode[k])], dir: p.clusterDir[k], zc: zc, carry: c, M: M)
                            clusterXf[k] = (cw, M, radialW(p.clusterDir[k]))
                        } else {
                            let (cw, f1) = WearBody.worldFrame(p.clusterBind[k], skin: skin)
                            clusterXf[k] = (cw, f1 * p.clusterFrame0[k].transpose, f1.columns.2)
                        }
                    }
                    let x = clusterXf[k]!
                    q = x.c + x.R * (p.rest[i] - p.clusterCentre[k])
                    if useLimbs, !(lvOn && p.clusterLevel[k]) { wall = x.wall }
                } else if lvOn, p.level[i] {
                    let yy = p.lvY0[i] + (r.y - p.rest[i].y)                            // (the crown fit's lift moves the whole loop level)
                    let lq = WearLevel.position(rho: nodeRho[Int(p.lvNode[i])] + p.lvExcess[i], y: yy + nodeDrop[Int(p.lvNode[i])], dir: p.lvDir[i], zc: zc, carry: c, M: M)
                    q += (lq - q) * w                                                    // (no wall: the limb push below does not slide a levelled vertex, it bulges it radially)
                } else {
                    let (wpos, wn) = WearBody.worldWithNormal(p.bind[i], skin: skin)
                    if partDropOn, w < 1 { q += M * SIMD3(0, partDrop[k], 0) * (1 - w) }          // (the carried share of a part that is not wholly on the skin)
                    q += (wpos - q) * w
                    if useLimbs, p.limbFree[i] { wall = wn }
                }
            } else if partDropOn {
                q += M * SIMD3(0, partDrop[Int(p.partOfVertex[i])], 0)                         // (a wholly rigid part of a neck piece)
            }
            if p.h[i] > 0 { q += swing * p.h[i] }
            q += faceOffW
            return (q, wall)
        }
        if useLimbs, let limbs {
            // pass 1: where everything is before the limbs are considered; pass 2: small parts move rigidly out of a limb (they stay round), the rest vertex by vertex
            for i in 0..<p.rest.count { let (q, wall) = place(i); scratchQ.append(q); scratchWall.append(wall ?? .zero) }
            // levelled loops clear a limb by a smooth radial bulge (never by sliding up or down the wall)
            var lvDelta = [SIMD3<Float>](repeating: .zero, count: lvOn && WearLevel.bulge ? p.rest.count : 0)
            var lvClusterDelta = [SIMD3<Float>](repeating: .zero, count: lvOn && WearLevel.bulge ? p.clusterRep.count : 0)
            if lvOn, WearLevel.bulge {
                struct Unit { var pos: SIMD3<Float>, dirW: SIMD3<Float>, dir: SIMD2<Float>, y: Float, margin: Float, raw: Float, e: Float; var vertex: Int; var cluster: Int }
                var units: [Unit] = []
                func clearance(_ q: SIMD3<Float>, _ d: SIMD3<Float>, _ m: Float) -> Float {
                    var e: Float = 0
                    let pen0 = limbs.penetration(q)
                    guard pen0 > -m else { return 0 }
                    for _ in 0..<5 { let pen = limbs.penetration(q + d * e); if pen > -m { e += max(pen + m, 0.002) } else { break } }
                    let u = min((pen0 + m) / 0.02, 1)                           // (zero at first contact, full 2 cm into the limb: the clearance never jumps as an arm swings by)
                    return e * u * u * (3 - 2 * u)
                }
                for i in 0..<p.rest.count where p.level[i] && (p.limbFree[i] || p.lvRing[i]) && !(p.clusterRep.indices.contains(Int(p.partOfVertex[i])) && p.clusterRep[Int(p.partOfVertex[i])] >= 0) && p.w[i] > 0.001 {
                    let d = radialW(p.lvDir[i])
                    units.append(Unit(pos: scratchQ[i], dirW: d, dir: p.lvDir[i], y: p.lvY0[i], margin: WearLimbs.margin, raw: 0, e: 0, vertex: i, cluster: -1))
                    units[units.count - 1].raw = clearance(scratchQ[i], d, WearLimbs.margin); units[units.count - 1].e = units[units.count - 1].raw * WearLevel.fade(units[units.count - 1].raw)
                }
                for k in p.clusterRep.indices where p.clusterRep[k] >= 0 && p.clusterLevel[k] {
                    guard let x = clusterXf[k] else { continue }
                    let m = p.clusterRadius[k] + WearLimbs.margin
                    units.append(Unit(pos: x.c, dirW: x.wall, dir: p.clusterDir[k], y: p.clusterY0[k], margin: m, raw: 0, e: 0, vertex: -1, cluster: k))
                    units[units.count - 1].raw = clearance(x.c, x.wall, m); units[units.count - 1].e = units[units.count - 1].raw * WearLevel.fade(units[units.count - 1].raw)
                }
                // sources thinned to the strongest per cell of 0.08 rad x 5 cm (the window is far wider than a cell), so the cost stays flat however many vertices a piece has
                var cellBest: [Int: Unit] = [:]
                for u in units where u.e > 0.0005 {
                    let key = Int((atan2(u.dir.x, u.dir.y) + 4) / 0.08) &* 4096 &+ Int((u.y + 1) / 0.05)
                    if let b = cellBest[key], b.e >= u.e { continue }
                    cellBest[key] = u
                }
                let src = Array(cellBest.values)
                let prevBulge: [Float]? = { if let a = s.bulgeMemory.last[p.look], a.count == p.rest.count + p.clusterRep.count { return a }; return nil }()
                var nextBulge = [Float](repeating: 0, count: p.rest.count + p.clusterRep.count)
                defer { s.bulgeMemory.last[p.look] = nextBulge }
                let cosW = cosf(WearLevel.window)
                for u in units {
                    var e: Float = 0
                    for s in src {
                        let cs = u.dir.x * s.dir.x + u.dir.y * s.dir.y
                        if cs <= cosW { continue }
                        let az = atan2(u.dir.x * s.dir.y - u.dir.y * s.dir.x, cs)
                        let k = WearLevel.bump(az, WearLevel.window)
                        if k <= 0 { continue }
                        let ky = WearLevel.bump(u.y - s.y, WearLevel.reachY)
                        e = max(e, s.e * k * ky)
                    }
                    if WearLevel.bulgeRate > 0, p.look.slot == .neck {
                        let key = u.vertex >= 0 ? u.vertex : p.rest.count + u.cluster
                        if let pv = prevBulge, key < pv.count { e = min(max(e, pv[key] - WearLevel.bulgeRate), pv[key] + WearLevel.bulgeRate) }
                        if key < nextBulge.count { nextBulge[key] = e }
                    }
                    let d = u.dirW * e
                    if u.vertex >= 0 { lvDelta[u.vertex] = d } else { lvClusterDelta[u.cluster] = d }
                    if WearLevel.record {                                                   // (tests: which vertices the bulge moved, and which an arm swallows - the arm is drawn over those)
                        if u.vertex >= 0 { WearLevel.recBulge[u.vertex] = e; WearLevel.recRaw[u.vertex] = u.raw }
                        else { for i in 0..<p.rest.count where Int(p.partOfVertex[i]) == u.cluster { WearLevel.recBulge[i] = e; WearLevel.recRaw[i] = u.raw } }
                    }
                }
            }
            // a pushed point goes back down onto the SKIN at its authored height (a slide along the wall's tangent plane would leave the curved wall: the piece would hang in the air)
            let body = WearBody.shared
            func rehug(_ q: SIMD3<Float>, _ h0: Float) -> SIMD3<Float> {
                guard WearLimbs.rehugBlend > 0, let skin, let nb = body.bind(Minv * (q - c.centroid) + c.restCentroid) else { return q }
                var b = nb; b.off = SIMD3(0, 0, h0)
                return WearBody.world(b, skin: skin)
            }
            // units: a small part moves by ONE displacement (its centre's), every other bound vertex by its own
            var delta = [SIMD3<Float>](repeating: .zero, count: p.clusterRep.count)
            var srcPos: [SIMD3<Float>] = [], srcDelta: [SIMD3<Float>] = []
            for k in p.clusterRep.indices where p.clusterRep[k] >= 0 && !(lvOn && p.clusterLevel[k]) {
                if let x = clusterXf[k] {
                    let m = p.clusterRadius[k] + WearLimbs.margin, h0 = p.clusterBind[k].off.z
                    var d = limbs.push(x.c, wallNormal: x.wall, margin: m) - x.c
                    if simd_length_squared(d) > 1e-5 {
                        if WearLimbs.rehugBlend > 0 {
                            let slid = x.c + d, down = rehug(slid, h0)
                            d = slid + (down - slid) * WearLimbs.rehugBlend - x.c
                        }
                    }
                    delta[k] = d
                    if simd_length_squared(d) > 1e-5 { srcPos.append(x.c); srcDelta.append(d) }
                }
            }
            var own = [SIMD3<Float>](repeating: .zero, count: p.rest.count)
            var pushed: [Int] = []
            for i in 0..<p.rest.count {
                let k = Int(p.partOfVertex[i])
                if k < p.clusterRep.count, p.clusterRep[k] >= 0 { continue }
                if scratchWall[i] != .zero {
                    let d = limbs.push(scratchQ[i], wallNormal: scratchWall[i], cap: WearLimbs.maxPushVertex) - scratchQ[i]
                    own[i] = d
                    if simd_length_squared(d) > 1e-5 {
                        pushed.append(i)
                        if srcPos.count < 600 { srcPos.append(scratchQ[i]); srcDelta.append(d) }
                    }
                }
            }
            // the biggest vertex pushes go back down towards the skin (a few only: each is a nearest-triangle query)
            if WearLimbs.rehugBlend > 0, p.look.slot == .neck, !pushed.isEmpty {
                pushed.sort { simd_length_squared(own[$0]) > simd_length_squared(own[$1]) }
                for i in pushed.prefix(WearLimbs.rehugVertexBudget) {
                    let slid = scratchQ[i] + own[i], down = rehug(slid, p.bind[i].off.z)
                    own[i] = slid + (down - slid) * WearLimbs.rehugBlend - scratchQ[i]
                }
            }
            // the push is spread along the strand: a neighbour within `reach` of a pushed point follows it by a falling share, so the string leaves and rejoins the wall in a smooth
            // curve instead of a V (WearLimbs.spread)
            // (perf-pushgrid-r1: the sources sit in a sorted list of their cells, see PushShare: the dense grid over the whole padded box cost millions of empty arrays when one source was far from the rest.
            // nil = a source is not a finite point, or the box is not a box: no spread for this piece this frame.)
            if !srcPos.isEmpty, let grid = PushShare(srcPos: srcPos) {
                if PushGridStats.on { PushGridStats.entry(cells: Double(grid.dim.x) * Double(grid.dim.y) * Double(grid.dim.z)) }
                func share(_ q: SIMD3<Float>) -> SIMD3<Float> { grid.share(q, srcPos: srcPos, srcDelta: srcDelta) }
                for k in p.clusterRep.indices where p.clusterRep[k] >= 0 && !(lvOn && p.clusterLevel[k]) {
                    if let x = clusterXf[k], simd_length_squared(delta[k]) < 1e-5 { delta[k] = share(x.c) }
                }
                for i in 0..<p.rest.count where scratchWall[i] != .zero {
                    let k = Int(p.partOfVertex[i])
                    if k < p.clusterRep.count, p.clusterRep[k] >= 0 { continue }
                    let sh = share(scratchQ[i])
                    own[i] = simd_length_squared(sh) > simd_length_squared(own[i]) ? sh : own[i]
                }
            }
            for i in 0..<p.rest.count {
                let k = Int(p.partOfVertex[i])
                if k < p.clusterRep.count, p.clusterRep[k] >= 0 {
                    scratchQ[i] += lvOn && p.clusterLevel[k] ? (lvClusterDelta.isEmpty ? .zero : lvClusterDelta[k]) : delta[k]
                } else { scratchQ[i] += own[i] + (lvDelta.isEmpty ? .zero : lvDelta[i]) }
            }
        }
        for i in 0..<p.rest.count {
            var n = p.nrm[i]
            if p.spin[i] { n = SIMD3(n.x * cs + n.z * sn, n.y, -n.x * sn + n.z * cs) }
            var q = useLimbs ? scratchQ[i] : place(i).q
            if scale != 1 { q = wp + (q - wp) * scale }
            m.vertices.append(RoomVertex(pos: SIMD4(q, mats.isEmpty ? 0 : mats[i]), normal: SIMD4(R * n, p.ao[i]), color: SIMD4(p.col[i], 1)))
        }
        for i in p.idx { m.indices.append(i + base) }
        if !p.sparkleSites.isEmpty { emitGlints(p, into: &m, base: Int(base), slot: s, scale: scale, time: time) }
    }

    /// Twinkles on jewellery: a handful of small 4-point star glints that pop and fade at the gems (each site on its own phase and period, busier while
    /// the Jelbie moves). Written into the mesh already being built: no allocation beyond the reserved capacity.
    static func emitGlints(_ p: WearPrepared, into m: inout RoomMesh, base: Int, slot s: Slot, scale: Float, time: Float) {
        let speed = min(1, simd_length(s.lastVel) * 0.25)
        let rate = 0.65 + 1.9 * speed
        for (k, site) in p.sparkleSites.enumerated() {
            let h1 = Float((k &* 2654435761) & 1023) / 1023, h2 = Float((k &* 40503 &+ 7) & 255) / 255
            var u = time * rate * (0.65 + 0.7 * h2) + h1 * 7
            u -= u.rounded(.down)
            let duty = 0.22 + 0.12 * speed                      // more of them lit at once while he moves
            guard u < duty else { continue }
            let a = sinf(Float.pi * u / duty)
            let v = m.vertices[base + site]
            let c = SIMD3<Float>(v.pos.x, v.pos.y, v.pos.z), n = simd_normalize(SIMD3<Float>(v.normal.x, v.normal.y, v.normal.z))
            let ref: SIMD3<Float> = abs(n.y) > 0.9 ? SIMD3(1, 0, 0) : SIMD3(0, 1, 0)
            let r = simd_normalize(simd_cross(n, ref)), up = simd_cross(n, r)
            let L = 0.078 * scale * a, S = L * 0.16
            let centre = c + n * 0.020
            let col = SIMD4<Float>(2.2, 2.4, 2.9, 1)
            let first = UInt32(m.vertices.count)
            m.vertices.append(RoomVertex(pos: SIMD4(centre, 0), normal: SIMD4(n, 2), color: col))
            for q in 0..<8 {                                    // 8 rays round the normal (long on the axes, short on the diagonals): no temporary arrays
                let ang = Float(q) * (Float.pi / 4)
                let len = q % 2 == 0 ? L : S
                m.vertices.append(RoomVertex(pos: SIMD4(centre + (r * cosf(ang) + up * sinf(ang)) * len, 0), normal: SIMD4(n, 2), color: col))
            }
            for q in 0..<8 { m.indices.append(first); m.indices.append(first + 1 + UInt32(q)); m.indices.append(first + 1 + UInt32((q + 1) % 8)) }
        }
    }

    /// Where on the drawn arm a worn band sits: this fraction of the way from the root to the tip. On the rest nub (a short bulb half sunk in the body) a ring at 0.65 sat where the bulb meets the body and read as a
    /// shoulder cuff with its inner half hidden: it sits at 0.83 there (the whole ring outside the body, round the lower bulb) and slides to 0.70 on a raised / extended / walking arm, smoothly with the arm's `out`.
    static let wristStationRest: Float = 0.83, wristStationOut: Float = 0.70
    static func wristStation(out: Float) -> Float { let t = min(max(out, 0), 1), k = t * t * (3 - 2 * t); return wristStationRest + (wristStationOut - wristStationRest) * k }
    /// A band's wall and width are drawn at the authored size now (the art has its final 1.5 cm wall and 7 cm width: the old code-side 0.25 wall / 0.8 width slimming is gone); its inner surface is this far outside the arm's skin.
    static let wristWall: Float = 1, wristGap: Float = 0.004, wristWidth: Float = 1
    /// Under this skin radius at the station the arm is tucked away and the band is gone; it is whole again `tuckedFade` above it.
    static let tuckedRadius: Float = 0.035, tuckedFade: Float = 0.03
    /// The art's own ring: inner radius at the middle of its width (0.098..0.108 along it) and the middle of its axial extent.
    static let bandInner: Float = 0.098, bandMid: Float = 0.060, bandSquash: Float = 0.90

    /// Mitts and wristbands on both arms, FITTED to the drawn arm (`ArmFrameWorld`: root A, tip B, radii, flatten) in code: the ring sits `wristStation` of the way from
    /// the root to the tip, perpendicular to the arm's axis, its inner surface `wristGap` outside the arm's own round-cone silhouette (so it hugs the arm's real radius there
    /// and follows its taper), the wall at its authored thickness, the z flatten of the arm applied. The art is authored in arm-local axes (x outward across the arm, y toward the
    /// shoulder, z forward), mirrored for the -x arm; its mesh is not changed.
    static func emitArms(_ p: WearPrepared, into m: inout RoomMesh, slot s: Slot, skin: UnsafePointer<Float>? = nil, scale: Float) {
        for side in 0..<2 {
            if WearLook.oneArm.contains(p.look) && side != WearLook.oneArmSide { continue }          // pack 2 wrist pieces: ONE copy, on the Jelmiko's own left arm only
            let f = s.arms[side]
            let sigma: Float = side == 1 ? 1 : -1
            let rings = skin != nil && f.first >= 0 ? ArmRings.fit(skin: skin!, first: f.first, inflate: f.inflate, r1: f.r1, r2: f.r2, length: simd_length(f.a - f.b)) : nil          // the arm as the skin draws it, else the model of it
            let L = rings?.L ?? simd_length(f.a - f.b)
            guard rings != nil || L > 1e-5 else {          // no arm to speak of (the capsule is a point): the band is a point there (the vertex count stays fixed)
                let base = UInt32(m.vertices.count)
                for i in 0..<p.rest.count { m.vertices.append(RoomVertex(pos: SIMD4(f.b, 0), normal: SIMD4(0, 1, 0, p.ao[i]), color: SIMD4(p.col[i], 1))) }
                for i in p.idx { m.indices.append(i + base) }
                continue
            }
            let Y = rings?.U ?? (f.a - f.b) / L
            let B = rings?.B ?? f.b
            var Z0 = f.forward - Y * simd_dot(f.forward, Y)
            if simd_length(Z0) < 0.25 {                                          // the arm points along the body's forward axis (a reach): turn the frame about the body's side axis instead
                let side0 = f.right * sigma
                Z0 = simd_cross(side0 - Y * simd_dot(side0, Y), Y)
                if simd_dot(Z0, f.forward) < 0 { Z0 = -Z0 }
            }
            Z0 = simd_normalize(Z0)
            let X = simd_normalize(simd_cross(Y, Z0))
            let Z = simd_cross(X, Y)
            let sc = L * (1 - wristStation(out: f.out))                          // axial distance from the tip centre B toward the shoulder
            let centre = B + Y * sc
            let zS = 1 / max(f.flatten, 0.5)
            // An arm tucked into the body (a sit, a flop: its skin radius at the station collapses) has no wrist to wear it on: the band shrinks away to nothing with the arm (the vertex count stays fixed).
            let rStation = rings.map { 0.5 * ($0.radius(at: sc, theta: 0) + $0.radius(at: sc, theta: .pi / 2)) } ?? f.hullRadius(sc)
            let vt = min(max((rStation - tuckedRadius) / tuckedFade, 0), 1)
            let fit = vt * vt * (3 - 2 * vt)          // (0 = the band collapsed to a zero-width ring on the skin: it thins and narrows, it never sinks)
            let base = UInt32(m.vertices.count)
            for i in 0..<p.rest.count {
                let v = p.rest[i]
                let rho = (v.x * v.x + (v.z / bandSquash) * (v.z / bandSquash)).squareRoot()
                let cs = rho > 1e-6 ? v.x / rho : 1, sn = rho > 1e-6 ? v.z / bandSquash / rho : 0
                let axial = sc + (v.y - bandMid) * wristWidth                                  // (the wall's own axial span is already ~0.09: a band, not a sleeve)
                let dir = X * (sigma * cs) + Z * sn
                let skinR = rings.map { $0.radius(at: axial, theta: atan2(simd_dot(dir, $0.e2), simd_dot(dir, $0.e1))) } ?? f.hullRadius(axial) * simd_length(SIMD2(cs, sn * zS))
                let R = skinR + (wristGap + max(rho - bandInner, 0) * wristWall) * fit
                let q = centre + Y * ((axial - sc) * fit) + dir * R
                let qs = scale == 1 ? q : centre + (q - centre) * scale
                let nl = SIMD3<Float>(sigma * p.nrm[i].x, p.nrm[i].y, p.nrm[i].z)
                let n = simd_normalize(X * nl.x + Y * nl.y + Z * nl.z)
                m.vertices.append(RoomVertex(pos: SIMD4(qs, 0), normal: SIMD4(n, p.ao[i]), color: SIMD4(p.col[i], 1)))
            }
            if sigma > 0 { for i in p.idx { m.indices.append(i + base) } }
            else { var t = 0; while t + 2 < p.idx.count { m.indices.append(p.idx[t] + base); m.indices.append(p.idx[t + 2] + base); m.indices.append(p.idx[t + 1] + base); t += 3 } }
        }
    }
}

/// perf-pushgrid-r1: developer counters for the clothing frame (counts and times only, nothing is drawn differently). Off unless `-PushGridStats 1` is passed and `DevArgs.enabled`; every 600 wear frames
/// one NSLog line: how many frames entered the limb-push grid block and the cells the dense grid would have needed (width x height x depth of the padded box), and the frame time in four classes
/// (entered the block or not, a splash / puff alive or not), so a grid cost can be told from a splash cost.
nonisolated enum PushGridStats {
    nonisolated(unsafe) static let on: Bool = DevArgs.enabled && UserDefaults.standard.integer(forKey: "PushGridStats") == 1
    nonisolated(unsafe) static var frames = 0, frameCells: Double = 0, frameStart: UInt64 = 0, live = 0, windows = 0
    nonisolated(unsafe) static var everMaxCells: Double = 0, everMaxLive = 0
    nonisolated(unsafe) static var cells: [Double] = []
    nonisolated(unsafe) static var us: [[Double]] = [[], [], [], []]            // 0 plain, 1 entered grid, 2 effect alive, 3 both
    static func begin(effects: Int) { frameCells = 0; live = effects; frameStart = clock_gettime_nsec_np(CLOCK_UPTIME_RAW) }
    static func entry(cells c: Double) { frameCells += c }
    static func end() {
        let t = Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - frameStart) / 1000
        frames += 1
        let k = (frameCells > 0 ? 1 : 0) + (live > 0 ? 2 : 0)
        us[k].append(t)
        if frameCells > 0 { cells.append(frameCells); everMaxCells = max(everMaxCells, frameCells) }
        everMaxLive = max(everMaxLive, live)
        guard frames % 600 == 0 else { return }
        func pct(_ a: [Double], _ q: Double) -> Double { a.isEmpty ? 0 : a.sorted()[min(a.count - 1, Int(Double(a.count) * q))] }
        windows += 1
        let names = ["plain", "entered grid", "effect alive", "both"]
        var line = String(format: "[pushgrid] window %d: %d wear frames, %d entered the grid block, cells per entering frame median %.0f p95 %.0f max %.0f (all-time max %.0f), most live puff / splash instances %d;", windows, frames, cells.count, pct(cells, 0.5), pct(cells, 0.95), pct(cells, 1), everMaxCells, everMaxLive)
        for i in 0..<4 { line += String(format: " %@: n=%d us median %.0f p95 %.0f max %.0f;", names[i], us[i].count, pct(us[i], 0.5), pct(us[i], 0.95), pct(us[i], 1)) }
        NSLog("%@", line)
        frames = 0; cells = []; us = [[], [], [], []]
    }
}

/// perf-pushgrid-r1: the spread of a limb push along a strand (the `share` of `WornSet.emit`). The old code built a dense grid of empty arrays over the padded box of the pushed points every
/// frame an arm pushed a piece, so its cost followed the box VOLUME (and a source far from the rest, or a non-finite one, would have meant millions of cells or a trap on `Int(non-finite)`).
/// Now: a box of up to `denseLimit` cells (every real piece: the largest seen is 2,210 cells) is one flat counting-sorted list in reusable buffers (no allocation per frame); a bigger box is a list of
/// the sources sorted by (z, y, x, index) with a binary search per row. Either way cell membership (`cell`, the clamps, `lo` / `hi` / `dim`), the visit order (z, then y, then x, then sources in
/// ascending index) and every floating-point expression are the old code's, so the chosen vector is bit-identical, ties included.
/// Main thread only: the scratch buffers are static; a lookup keeps its own reference to them, so build the next one only after the last is no longer used (one piece at a time, as `emit` does).
nonisolated struct PushShare {
    static let denseLimit = 16384
    let R: Float, lo: SIMD3<Float>, hi: SIMD3<Float>, dim: SIMD3<Int>, dense: Bool
    nonisolated(unsafe) private static var scratchStart: [Int32] = [], scratchList: [Int32] = [], scratchCell: [SIMD3<Int>] = []
    private(set) var start: [Int32] = []                // dense: per cell, where its sources begin in `list` (cell count + 1 entries)
    private(set) var list: [Int32] = []                 // dense: source indices grouped by cell, ascending within a cell; sparse: source indices sorted by (z, y, x, index)
    private(set) var cellOf: [SIMD3<Int>] = []          // sparse: per source, its cell
    /// nil when a source is not a finite point or the box is too big to count in cells (the old code trapped, or tried to allocate for ever, on those): the piece then gets no spread for that frame.
    init?(srcPos: [SIMD3<Float>], denseLimit: Int = PushShare.denseLimit) {
        R = WearLimbs.spread
        var lo = srcPos[0], hi = srcPos[0]
        for q in srcPos { lo = simd_min(lo, q); hi = simd_max(hi, q) }
        lo -= R; hi += R
        let ext = (hi - lo) / R
        guard lo.x.isFinite, lo.y.isFinite, lo.z.isFinite, hi.x.isFinite, hi.y.isFinite, hi.z.isFinite, ext.x < 1e12, ext.y < 1e12, ext.z < 1e12 else { return nil }
        for q in srcPos { guard q.x.isFinite, q.y.isFinite, q.z.isFinite else { return nil } }
        self.lo = lo; self.hi = hi
        dim = SIMD3<Int>(Int(((hi.x - lo.x) / R).rounded(.up)) + 1, Int(((hi.y - lo.y) / R).rounded(.up)) + 1, Int(((hi.z - lo.z) / R).rounded(.up)) + 1)
        dense = Double(dim.x) * Double(dim.y) * Double(dim.z) <= Double(denseLimit)
        if dense {
            let n = dim.x * dim.y * dim.z
            var st = Self.scratchStart, ls = Self.scratchList
            Self.scratchStart = []; Self.scratchList = []                       // (so the two arrays below are uniquely held and keep their capacity between frames)
            st.removeAll(keepingCapacity: true); st.append(contentsOf: repeatElement(0, count: n + 1))
            ls.removeAll(keepingCapacity: true); ls.append(contentsOf: repeatElement(0, count: srcPos.count))
            for j in srcPos.indices { let c = cell(srcPos[j]); st[(c.z * dim.y + c.y) * dim.x + c.x + 1] += 1 }
            for i in 0..<n { st[i + 1] += st[i] }                               // (st[i] = where cell i begins, st[i + 1] = where it ends)
            // a stable counting sort: sources go in by ascending index, each cell's cursor is its start slot, which then holds the cell's END = the next cell's start
            for j in srcPos.indices { let c = cell(srcPos[j]), i = (c.z * dim.y + c.y) * dim.x + c.x; ls[Int(st[i])] = Int32(j); st[i] += 1 }
            var i = n
            while i > 0 { st[i] = st[i - 1]; i -= 1 }
            st[0] = 0
            start = st; list = ls
            Self.scratchStart = st; Self.scratchList = ls
        } else {
            var cs = Self.scratchCell, ls = Self.scratchList
            Self.scratchCell = []; Self.scratchList = []
            cs.removeAll(keepingCapacity: true); ls.removeAll(keepingCapacity: true)
            for j in srcPos.indices { cs.append(cell(srcPos[j])); ls.append(Int32(j)) }
            let cells = cs
            ls.sort { a, b in
                let ca = cells[Int(a)], cb = cells[Int(b)]
                if ca.z != cb.z { return ca.z < cb.z }
                if ca.y != cb.y { return ca.y < cb.y }
                if ca.x != cb.x { return ca.x < cb.x }
                return a < b
            }
            cellOf = cs; list = ls
            Self.scratchCell = cs; Self.scratchList = ls
        }
    }
    func cell(_ q: SIMD3<Float>) -> SIMD3<Int> { let f = ((q - lo) / R).rounded(.down); return SIMD3(min(max(Int(f.x), 0), dim.x - 1), min(max(Int(f.y), 0), dim.y - 1), min(max(Int(f.z), 0), dim.z - 1)) }
    /// Sorted-list mode: the first position in `list` whose (z, y, x) is not below the given cell.
    private func lowerBound(_ z: Int, _ y: Int, _ x: Int) -> Int {
        var a = 0, b = list.count
        while a < b {
            let m = (a + b) >> 1, c = cellOf[Int(list[m])]
            let below = c.z != z ? c.z < z : (c.y != y ? c.y < y : c.x < x)
            if below { a = m + 1 } else { b = m }
        }
        return a
    }
    func share(_ q: SIMD3<Float>, srcPos: [SIMD3<Float>], srcDelta: [SIMD3<Float>]) -> SIMD3<Float> {
        guard all(q .>= lo) && all(q .<= hi) else { return .zero }
        let c0 = cell(q)
        var best = SIMD3<Float>.zero, bestL: Float = 0
        @inline(__always) func visit(_ j: Int) {
            let d = simd_distance(q, srcPos[j])
            if d >= R { return }
            let f = (1 - d / R) * (1 - d / R)
            var v = srcDelta[j] * f
            let ln = simd_length(v)
            if ln > WearLimbs.spreadMax { v *= WearLimbs.spreadMax / ln }          // a neighbour never leaves the wall by more than this on a push that is not its own
            let l = simd_length_squared(v)
            if l > bestL { bestL = l; best = v }
        }
        for z in max(c0.z - 1, 0)...min(c0.z + 1, dim.z - 1) { for y in max(c0.y - 1, 0)...min(c0.y + 1, dim.y - 1) {
            let x0 = max(c0.x - 1, 0), x1 = min(c0.x + 1, dim.x - 1)
            if dense {
                // the cells x0...x1 of one row are neighbours in the cell order, so their sources are one run of `list`: x ascending, then source index ascending
                let row = (z * dim.y + y) * dim.x
                var k = Int(start[row + x0]); let end = Int(start[row + x1 + 1])
                while k < end { visit(Int(list[k])); k += 1 }
            } else {
                var n = lowerBound(z, y, x0)
                while n < list.count {
                    let j = Int(list[n]), c = cellOf[j]
                    if c.z != z || c.y != y || c.x > x1 { break }
                    n += 1
                    visit(j)
                }
            }
        } }
        return best
    }
}
