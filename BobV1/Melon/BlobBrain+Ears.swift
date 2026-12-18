//
//  BlobBrain+Ears.swift
//  "Ears on": what the Jellies DO when they hear something. Two parts:
//    EarsPose    a small additive channel on the brain's pose (pitch / roll about his facing, squash), like the touch and social channels, so
//                a giggle, a startle flinch or a curious tilt ride on top of whatever he is doing without a new script. Eased toward its wants.
//    EarsReactor dispatches detector events to the Jellies in the room with the locks (meal, close-up approach, bath, voice, training, race) and
//                drives the dance. THE DANCE (ears-twostep-r1) is ONE simple move, a TWO-STEP side to side on the beat, WHERE THEY STAND: step right, together,
//                step left, together (four beats, every Jelly on the same beat, in unison): small steps with a real foot lift through the Show's step engine
//                (`danceLaunch`: feet never slide or cross) and a body shift small enough that the legs stay attached. No routines, no hops
//                or spins. (dance-lineup-r1: after `EarsDance.lineUpAfter` seconds of steady music they walk, with the plain locked walk, into a formation and go on dancing there: `EarsLineUp`.) The beat is the sway clock (Audio/EarsSway.swift: a free-running clock steered by the tempo tracker, so nothing pops) and the steps
//                are timed on it, so they go on at the clock's own tempo through a lost beat (the clock coasts) until the music stops; before the first beat is heard the clock
//                runs at its slow idle tempo. When the music stops they finish the step, close their feet and go back to normal life. Sleeping
//                Jellies only stir unless it is very loud. Cooldowns are the detector's. The music-note thought bubble above each dancer is drawn by
//                Needs/MusicBubbleView.swift (from `Ears.dancingIDs`).
//  Body, face and the walk are untouched: the pose channel is applied in `drivePose` next to the touch channel (`BlobBrain.ears`).
//

import Foundation
import simd
import CoreGraphics

/// Additive pose channel (rad, rad, factor). `set` eases toward the wants; `write` sets the pose now (the beat-locked dance).
nonisolated struct EarsPose: Equatable {
    var pitch: Float = 0, roll: Float = 0, squash: Float = 1
    var wantPitch: Float = 0, wantRoll: Float = 0, wantSquash: Float = 1
    /// Ease rate (1/s).
    var rate: Float = 9
    /// A dance is on (the brain stays awake and in place).
    var dancing = false

    var isNeutral: Bool {
        abs(pitch) < 1e-3 && abs(roll) < 1e-3 && abs(squash - 1) < 1e-3 && abs(wantPitch) < 1e-3 && abs(wantRoll) < 1e-3 && abs(wantSquash - 1) < 1e-3
    }
    var isActive: Bool { dancing || !isNeutral }

    mutating func set(pitch p: Float = 0, roll r: Float = 0, squash s: Float = 1) { wantPitch = p; wantRoll = r; wantSquash = s }
    mutating func write(pitch p: Float, roll r: Float, squash s: Float) { pitch = p; roll = r; squash = s; wantPitch = p; wantRoll = r; wantSquash = s }
    mutating func clear() { set() }
    mutating func ease(dt: Float) {
        let k = min(1, rate * dt)
        pitch += (wantPitch - pitch) * k; roll += (wantRoll - roll) * k; squash += (wantSquash - squash) * k
        if abs(pitch) < 1e-4 && wantPitch == 0 { pitch = 0 }
        if abs(roll) < 1e-4 && wantRoll == 0 { roll = 0 }
        if abs(squash - 1) < 1e-4 && wantSquash == 1 { squash = 1 }
    }
}

extension BlobBrain {
    /// The ears channel is doing something (a dance, or a pose not yet back to neutral): the sim must not sleep.
    var earsActive: Bool { ears.isActive }
}


nonisolated enum EarsDance {
    /// The sway (rad of roll, one side to the other) and the small bob (squash at each extreme of the sway): the gentle fallback while there is no beat.
    static let sway: Float = 0.14
    static let bob: Float = 0.06
    /// They keep dancing this long after the music stopped, the last `fade` seconds of it easing the sway out.
    static let tail: Double = 2.5
    static let fade: Double = 0.8
    /// The sway grows in over this many seconds once a Jelly stands free.
    static let grow: Float = 0.8
    /// A beat shorter than this (fast songs: above ~143 BPM) is stepped on every second beat; the steps are never longer than `maxStep` seconds.
    static let fastBeat: Double = 0.42
    static let maxStep: Float = 0.75
    /// The sway fades out over this long as the steps begin (the step pose takes over).
    static let fadeToSteps: Float = 0.35
    /// The first step starts at least this many beats ahead (its foot leaves the floor `swingFrac` of a step before its beat).
    static let leadBeats: Double = 1
    /// A dancer whose stepping is closing up after a hard stop gives up (the step script ends where it is) after this long.
    static let closeGiveUp: Float = 3
    /// A dancer who is held up (a leg, an idle move, a pending request) this long is freed so the steps can start: `ears.dancing` means a foot plants within a couple of beats.
    static let blockedGiveUp: Float = 2.5
    /// The side shift of the body (u, commanded, in the body's frame: + = screen right) on the step out. The soft body follows part of it; the EarsTwoStepTests
    /// measure what the eye sees and that the feet stay attached.
    static let shift: Float = 0.05
    /// dance-lineup-r1: seconds of steady music (the dance on, no end pending) before the dancers walk into the formation; the middle one of three stands this far behind the two at the sides (toward the back of the room).
    static let lineUpAfter: Double = 8
    static let lineUpBack: Float = 0.3
    /// A walk to the spot is given up after this long (he dances where he stands); the turn to the camera likewise.
    static let walkGiveUp: Float = 14
    static let turnGiveUp: Float = 3
}

/// dance-lineup-r1: where the dancers stand once the music has been steady for a while, and who goes where. One: the centre. Two: side by side. Three: a row across, the two at the sides slightly in
/// front (toward the camera), the middle one `EarsDance.lineUpBack` behind them. Pure placement; the reactor walks them there with the plain walk. `-EarsLineUp 0` switches it off (today's dance in place).
nonisolated enum EarsLineUp {
    private static let env = ProcessInfo.processInfo.environment
    static var on: Bool = {
        if let e = env["EARSLINEUP"] { return e != "0" }
        guard DevArgs.enabled, let v = UserDefaults.standard.string(forKey: "EarsLineUp") else { return true }
        return !["0", "no", "false", "off"].contains(v.lowercased())
    }()
    /// Centre-to-centre spacings tried (widest first) and the least any two may be apart.
    static let spacings: [Float] = [2.0, 1.9, 1.8, 1.7, 1.6]
    static let minGap: Float = 1.6
    /// Depths (z of the side spots; the call spot is 2.4): the middle of the floor first, then any.
    static let middle: [Float] = [1.8, 2.0, 1.6, 2.2, 1.4]
    static let depths: [Float] = [2.0, 1.8, 1.6, 2.2, 1.4, 1.2, 0.8, 0.4]
    static let slides: [Float] = [0, -0.4, 0.4, -0.8, 0.8]
    static let bodyRadius: Float = 0.8
    /// A spot is at least this far from a body that will not move (a sleeper, a diner on his way).
    static let clearOfOthers: Float = 1.2

    /// The shapes tried, in stages (each stage widest first): the normal one, then, for a narrow floor, a tighter one with the middle dancer deeper, then a shallow V / a diagonal. Offsets from the
    /// formation's anchor (x, z; + z = toward the camera), left to right; every pair of them is at least `minGap` apart centre to centre (checked again in `spots`).
    /// Three: row x = -s, 0, +s with the middle `back` behind: centre-to-side distance sqrt(s^2 + back^2) >= 1.6 and side-to-side 2 s >= 1.6.
    ///   normal  s 2.0 ... 1.6, back 0.3 (the owner's picture: the two at the sides slightly in front);
    ///   tight   (s, back) = (1.55, 0.45) (1.5, 0.6) (1.45, 0.7) (1.4, 0.8) (1.33, 0.9): the middle up to 0.9 behind;
    ///   V       (1.2, 1.1) (1.0, 1.3) (0.8, 1.4): a shallow V, the sides abreast 2 s apart.
    /// Two: abreast 2.0 ... 1.6 apart; else a diagonal (dx, dz) = (1.2, 1.1) (1.0, 1.26) (0.8, 1.4), the left one in front. One: the anchor.
    static func shapeStages(count n: Int, back: Float) -> [[[SIMD2<Float>]]] {
        typealias V = SIMD2<Float>
        func row(_ s: Float, _ b: Float) -> [V] { [V(-s, 0), V(0, -b), V(s, 0)] }
        func diag(_ dx: Float, _ dz: Float) -> [V] { [V(-dx / 2, dz / 2), V(dx / 2, -dz / 2)] }
        let tight: [(Float, Float)] = [(1.55, 0.45), (1.5, 0.6), (1.45, 0.7), (1.4, 0.8), (1.33, 0.9)]
        let vee: [(Float, Float)] = [(1.2, 1.1), (1.0, 1.3), (0.8, 1.4)]
        switch n {
        case 1: return [[[V(0, 0)]]]
        case 2: return [spacings.map { (sp: Float) -> [V] in [V(-sp / 2, 0), V(sp / 2, 0)] }, [(1.2, 1.1), (1.0, 1.26), (0.8, 1.4)].map { (d: (Float, Float)) -> [V] in diag(d.0, d.1) }]
        case 3: return [spacings.map { (sp: Float) -> [V] in row(sp, back) }, tight.map { row($0.0, $0.1) }, vee.map { row($0.0, $0.1) }]
        default: return []
        }
    }
    static func gapsOK(_ ps: [SIMD2<Float>]) -> Bool {
        for a in 0..<ps.count { for b in (a + 1)..<max(ps.count, a + 1) where simd_distance(ps[a], ps[b]) < minGap - 1e-4 { return false } }
        return true
    }

    /// `n` spots (left to right; for three the middle one is second), empty when nothing fits (nobody moves). `edge`: how far inside `halfWidth(z)` a centre must stay (0.85 on the old fixed floor;
    /// the roam floor's own half width is already a centre limit, so the game passes 0.1).
    static func spots(count n: Int, back: Float = EarsDance.lineUpBack, edge: Float = 0.85, free: (SIMD2<Float>) -> Bool, halfWidth: (Float) -> Float) -> [SIMD2<Float>] {
        guard n >= 1, n <= 3 else { return [] }
        func fit(_ shape: [SIMD2<Float>], _ z: Float) -> [SIMD2<Float>]? {
            guard gapsOK(shape) else { return nil }
            for cx in slides {
                let ps = shape.map { SIMD2<Float>(cx + $0.x, z + $0.y) }
                guard ps.allSatisfy({ abs($0.x) <= halfWidth($0.y) - edge }) else { continue }
                if ps.allSatisfy(free) { return ps }
            }
            return nil
        }
        for stage in shapeStages(count: n, back: back) {
            // the widest shape that fits in the middle band of the floor, nearest the middle first ...
            for shape in stage { for z in middle { if let r = fit(shape, z) { return r } } }
            // ... else the nearest depth at all that takes a shape of this stage
            for z in depths { for shape in stage { if let r = fit(shape, z) { return r } } }
        }
        return []
    }

    /// For each dancer (index into `from`) the index of his spot: the assignment with the least total walking distance, which never has two paths crossing (a crossing could be uncrossed to a shorter total).
    static func assign(from: [SIMD2<Float>], to spots: [SIMD2<Float>]) -> [Int] {
        let n = from.count
        guard n == spots.count, n > 0 else { return [] }
        var best = Array(0..<n), bestCost = Float.infinity
        func go(_ k: Int, _ cur: inout [Int], _ used: inout [Bool], _ cost: Float) {
            if cost >= bestCost { return }
            if k == n { bestCost = cost; best = cur; return }
            for s in 0..<n where !used[s] {
                used[s] = true; cur.append(s)
                go(k + 1, &cur, &used, cost + simd_distance(from[k], spots[s]))
                cur.removeLast(); used[s] = false
            }
        }
        var cur = [Int](), used = [Bool](repeating: false, count: n)
        go(0, &cur, &used, 0)
        return best
    }

    /// The body (and a little either side) is inside the picture and clear of the HUD rails, as the room camera sees the floor.
    static func onScreenClear(_ p: SIMD2<Float>) -> Bool {
        let asp = GameCamera.aspect
        let size = CGSize(width: CGFloat(1000 * asp), height: 1000)
        let rails = HUDLayout.railRects(aspect: asp)
        for dx: Float in [-0.6, 0, 0.6] {
            guard let sp = GameCamera.screenPoint(floor: SIMD2(p.x + dx, p.y), size: size) else { return false }
            let f = CGPoint(x: sp.x / size.width, y: sp.y / size.height)
            if f.x < 0.03 || f.x > 0.97 || f.y < 0.2 || f.y > 0.92 { return false }
            for r in rails where r.insetBy(dx: -0.01, dy: -0.03).contains(f) { return false }
        }
        return true
    }

    /// The game's floor: free of furniture, inside the roam floor, clear of the bodies that stay (`avoid`), and a place the walk can really end at (`reach`: the floor's rules (`GameCamera.constrain`) leave it where it is); in the picture and clear of the HUD first, free floor only when no such formation fits.
    static func gameSpots(count n: Int, avoid: [SIMD2<Float>], reach: (SIMD2<Float>) -> Bool = { _ in true }) -> [SIMD2<Float>] {
        func base(_ p: SIMD2<Float>) -> Bool {
            guard FreeFloor.isFree(p, radius: bodyRadius) else { return false }
            guard p.y <= (GameCamera.roamFloor?.maxZ ?? 5) - 0.3, p.y >= (GameCamera.roamFloor?.minZ ?? -2) + 0.3 else { return false }
            return reach(p) && avoid.allSatisfy { simd_distance($0, p) >= clearOfOthers }
        }
        let hw: (Float) -> Float = { z in GameCamera.roamFloor?.halfWidth(at: z) ?? 2.6 }
        let edge: Float = GameCamera.roamFloor != nil ? 0.1 : 0.85          // (the roam floor's half width already holds the body's side extent)
        let strict = spots(count: n, edge: edge, free: { base($0) && onScreenClear($0) && (GameCamera.roamFloor?.stopOK($0) ?? true) }, halfWidth: hw)
        return strict.isEmpty ? spots(count: n, edge: edge, free: base, halfWidth: hw) : strict
    }
}

/// The two-step: four steps, one a beat (every second beat on a fast song). The body goes to one side on the step out, stays there for the foot that closes up
/// ("together"), goes to the other side on the next step out and stays for its "together". Pure numbers; the reactor times them on the sway clock.
nonisolated enum EarsTwoStep {
    /// Which of the four beats step `k` is (0 ... 3).
    static func phase(_ k: Int) -> Int { ((k % 4) + 4) % 4 }
    /// The step of beat `p`: the foot (1 = the one drawn on the screen's right), where the body goes (+ = screen right, `off` = how far it is from its mark now, in its own frame),
    /// and whether the feet end apart (a step out).
    static func spec(phase p: Int, off: SIMD2<Float>, yaw: Float, shift: Float = EarsDance.shift) -> (spec: DanceStepSpec, apart: Bool) {
        var s = DanceStepSpec()
        let out = p % 2 == 0
        s.side = [1, 0, 0, 1][p]
        let target: Float = p < 2 ? shift : -shift
        s.rootD = SIMD2(target - off.x, -off.y * 0.5); s.inPlace = false
        s.peak = 0.09; s.sway = 0.12; s.bob = 0.08; s.rock = 0.3; s.lean = out ? 0.12 : 0
        s.dyaw = max(-0.5, min(0.5, wrapAngle(0 - yaw) * 0.35))          // (square up to the front a little with every step)
        return (s, out)
    }
}

/// ears-dance2-r1: the SECOND dance, an eight-count phrase from the same machinery and the same small steps as the two-step (a foot a beat, `EarsDance.shift` at most each way, no hop, no spin):
/// 0 step right, 1 together, 2 step left, 3 together (the two-step), 4 a small step forward, 5 a small step back, 6 and 7 a little bounce in place (two tiny steps, a deeper bob).
/// Every count aims at a mark in the body's frame (`off` = how far he is from his own mark now), so the phrase ends where it began and nothing drifts.
nonisolated enum EarsDanceTwo {
    static let counts = 8
    /// The forward step (u, body frame; + = toward the camera): smaller than the side shift.
    static let forward: Float = 0.04
    static func count(_ k: Int, origin: Int) -> Int { (((k - origin) % counts) + counts) % counts }
    static func spec(count c: Int, off: SIMD2<Float>, yaw: Float, shift: Float = EarsDance.shift) -> (spec: DanceStepSpec, apart: Bool) {
        var s = DanceStepSpec()
        var tx: Float = 0, ty: Float = 0, apart = false
        s.peak = 0.09; s.sway = 0.12; s.bob = 0.08; s.rock = 0.3
        switch c {
        case 0: s.side = 1; tx = shift; apart = true; s.lean = 0.12
        case 1: s.side = 0; tx = shift
        case 2: s.side = 0; tx = -shift; apart = true; s.lean = 0.12
        case 3: s.side = 1; tx = -shift
        case 4: s.side = 0; ty = forward; apart = true; s.out = 0.6; s.lean = 0.08
        case 5: s.side = 1; s.out = 0.6
        case 6: s.side = 1; s.peak = 0.06; s.sway = 0.05; s.bob = 0.12; s.rock = 0.15
        default: s.side = 0; s.peak = 0.06; s.sway = 0.05; s.bob = 0.12; s.rock = 0.15
        }
        s.rootD = SIMD2(tx - off.x, ty - off.y); s.inPlace = false
        s.dyaw = max(-0.5, min(0.5, wrapAngle(0 - yaw) * 0.35))
        return (s, apart)
    }
    /// How many dances rotate (ears-dance3-r1): 0 the two-step, 1 this one, 2 `EarsDanceThree`.
    static let dances = 3
    /// Which dance (0 = the two-step, 1 = this one, 2 = the turning dance) step `k` is, and how many steps into it: the session's first dance for its first run of steps from `origin` (and before it), then they go round 0, 1, 2, 0 ...
    /// The two-steps run `blockSteps` steps; dance 3 runs its whole cycle (`EarsDanceThree.cycle` steps, ears-turn3-r2) and never hands over while it is facing away.
    static func slot(k: Int, origin: Int, first: Int, blockSteps: Int) -> (dance: Int, offset: Int) {
        var rel = k - origin
        if rel < 0 { return (first, 0) }
        let len = [blockSteps, blockSteps, EarsDanceThree.cycle]
        rel %= len.reduce(0, +)
        var d = first
        while rel >= len[d] { rel -= len[d]; d = (d + 1) % dances }
        return (d, rel)
    }
    static func dance(k: Int, origin: Int, first: Int, blockSteps: Int) -> Int { slot(k: k, origin: origin, first: first, blockSteps: blockSteps).dance }
    /// A switch every 16 beats: in steps (a fast song steps every second beat).
    static func blockSteps(every: Int) -> Int { max(8, 16 / max(every, 1)) }
}

/// ears-dance3-r1 / ears-turn3-r2: the THIRD dance, a 32-count cycle of four eight-count segments. Segments 0-2 are little two-steps (counts 0-6 of the segment: right out, close, left out, close, right out, close, then
/// in to the mark) in the body's own frame at a smaller shift, then count 7 is one 120 degree turn in place (the brain's eased exact pivot, feet together, on the "together" beat). After the third turn he faces the
/// camera again; segment 3 is the full two-step facing front with the big arm moves and claps. No hop, no step wider than the two-step's. The rotation holds the whole cycle (`EarsDanceTwo.slot`).
nonisolated enum EarsDanceThree {
    static let segments = 4, perSegment = 8
    static let cycle = segments * perSegment
    static let turn: Float = 2 * .pi / 3
    /// The two-step's shift is scaled by this while he faces away (the steps are in his own frame, so the feet stay square under him).
    static let turnedShift: Float = 0.6
    static func segment(_ c: Int) -> Int { c / perSegment }
    static func isTurn(_ c: Int) -> Bool { segment(c) < 3 && c % perSegment == perSegment - 1 }
    /// The heading (against the camera) the segment is danced at.
    static func heading(segment s: Int) -> Float { wrapAngle(Float(s) * turn) }
    /// Counts of the cycle as a foot step; nil on the three turn counts. `yaw` = heading against the camera, `off` = the body's offset from its mark in its own frame.
    static func spec(count c: Int, off: SIMD2<Float>, yaw: Float, shift: Float = EarsDance.shift) -> (spec: DanceStepSpec, apart: Bool)? {
        if isTurn(c) { return nil }
        let seg = segment(c), r = c % perSegment
        if seg == 3 { return EarsTwoStep.spec(phase: r % 4, off: off, yaw: yaw, shift: shift) }
        var (s, apart) = EarsTwoStep.spec(phase: r % 4, off: off, yaw: yaw, shift: shift * turnedShift)
        if r == 6 { s.rootD = SIMD2(-off.x, -off.y); s.lean = 0; apart = false }          // (in to the mark, feet together, for the turn)
        s.dyaw = max(-0.5, min(0.5, wrapAngle(heading(segment: seg) - yaw) * 0.35))          // (hold the segment's heading)
        return (s, apart)
    }
    /// The turn of count `c` (radians, positive = the spin's way round) from a heading `yaw` against the camera: 120 degrees plus whatever the heading is off its segment's, so the third ends exactly square to the camera.
    static func turnAngle(count c: Int, yaw: Float) -> Float { turn + wrapAngle(heading(segment: segment(c)) - yaw) }
    /// The arms of a count (elevation / sweep per arm, index 0 = the arm drawn on the screen's left, 1 = the right; and the outward nudge): on a step out the arm on the side the body
    /// steps toward is thrown up and the other one drops; on a close both come together in front (a clap); on a turn both are up.
    typealias Arms = (el: [Float], sa: [Float], out: Float)
    static let up: Float = 1.15, low: Float = -0.15
    static func arms(count c: Int) -> Arms {
        if isTurn(c) { return ([1.0, 1.0], [0.10, 0.10], 0.07) }
        switch (c % perSegment) % 4 {
        case 0: return ([low, up], [0.10, 0.10], 0.08)          // right out: the right arm up, the left one down
        case 2: return ([up, low], [0.10, 0.10], 0.08)          // left out
        default: return ([0.30, 0.30], [1.15, 1.15], 0.03)      // together: a clap in front
        }
    }
    /// A turn begins when its count's foot would have lifted and is over `margin` s before the next count's foot lifts, and only `fill` of that long (the rest is the settle): seconds it may take from `now` (clock units).
    static let spinMargin = 0.06, spinShortest = 0.25, spinFastest: Float = 14, fill = 0.85
    static func spinSeconds(nowU: Double, endU: Double, rate: Double) -> Double { ((endU - nowU) / rate - spinMargin) * fill }
}

/// Dispatches ear events to the room. Plain class, ticked from the stage (main thread); tests tick it with MotionRigs.
final class EarsReactor {
    /// What stops a reaction. `blocksAll`: nothing happens. `focus` (the close-up): only the small reactions, no come and no dance.
    struct Locks: Equatable {
        var meal = false, focus = false, focusApproach = false, bath = false, voice = false, training = false, race = false
        var blocksAll: Bool { meal || focusApproach || bath || voice || training || race }
        var blocksBig: Bool { blocksAll || focus }
    }
    struct Jelly {
        let id: Int
        let brain: BlobBrain
        let sim: SoftBody
        init(id: Int, brain: BlobBrain, sim: SoftBody) { self.id = id; self.brain = brain; self.sim = sim }
    }
    struct Dance: Equatable {
        /// The beat as last heard (nil = none / lost).
        var beat: EarBeat?
        var started: Double
        var endAt: Double?
    }
    /// One dancer's place in the row and how far along he is.
    enum Anim: Equatable { case perk, giggle, startle(level: Float), curious, tilt, stir }
    /// One dancer's stepping state: where he began (the steps swing about it), the next step on the shared beat grid, and whether the last step left his feet apart.
    struct Stepper {
        var mark: SIMD2<Float>
        var k: Int?
        var apart = false
        var lastSide = 0
        var wasSwinging = false
        var blocked: Float = 0
        var gain: Float = 0
        /// ears-dance3-r1: the arms are being driven (dance 3), their eased pose; a spin is in flight; the step to carry on with after it.
        var arms3 = false
        var armEl: [Float] = [0.12, 0.12], armSa: [Float] = [0.10, 0.10], armOut: Float = 0.03
        var armWantEl: [Float] = [0.12, 0.12], armWantSa: [Float] = [0.10, 0.10], armWantOut: Float = 0.03
        var spinning = false
        var resume: Int?
    }

    /// dance-lineup-r1: one dancer's walk into the formation: close the feet, walk (the plain `.goTo`), turn to the camera; then he steps again where he stands.
    struct Placing {
        enum Phase { case closing, walking, turning }
        var spot: SIMD2<Float>
        var phase: Phase = .closing
        var t: Float = 0
        var lastAsk: Float = -10
        var asks = 0
        var turned = false
    }
    enum LineUpState { case waiting, active, noFit }

    /// Seconds of steady music before the formation (nil = off: today's dance in place, nothing else touched). Tests pin it.
    var lineUpAfter: Double? = EarsLineUp.on ? EarsDance.lineUpAfter : nil
    /// Where the formation goes (count, bodies that stay, whether a walk can end at a point) -> spots; the game's floor by default, tests give their own.
    var lineUpSpots: (Int, [SIMD2<Float>], (SIMD2<Float>) -> Bool) -> [SIMD2<Float>] = { EarsLineUp.gameSpots(count: $0, avoid: $1, reach: $2) }
    private(set) var lineUp = LineUpState.waiting
    private var steadySince: Double = 0
    private(set) var placing: [Int: Placing] = [:]
    var locks = Locks()
    /// The Full Game page's hero: only the two-step, never the other two dances of the rotation.
    var twoStepOnly = false
    /// Another worker's lock (the race): read every tick.
    var extraLock: () -> Bool = { false }
    /// Care hooks (GameCare.comeHere / comeHereEveryone); tests count them.
    var comeHere: (Int) -> Void = { _ in }
    var comeEveryone: () -> Void = {}
    /// The dance started / ended (the hub fades its own music down while they dance to someone else's).
    var onDance: (Bool) -> Void = { _ in }
    private(set) var dance: Dance?
    /// Ears sets this while a dance that the mic HOLD started is running (the voice lock is the hold itself, not a reason to stop).
    var voiceExempt = false
    /// The sway clock all dancers share.
    private(set) var sway = EarsSway()
    private(set) var steppers: [Int: Stepper] = [:]
    /// ears-dance2-r1: the saved rotation (nil = in memory only: tests). Each music session starts with the next dance of the three (the two-step first).
    var store: UserDefaults?
    static let firstKey = "earsFirstDance"
    private var memoryFirst = 0
    /// This session's first dance (0 = the two-step, 1 = the eight-count, 2 = the arms-and-spin) and the step (k, a multiple of 4) the first full block starts at.
    private(set) var firstDance = 0
    private var originK: Int?
    /// The dance each step was launched as, newest last (tests).
    private(set) var launched: [(id: Int, k: Int, dance: Int)] = []
    /// Dancers whose dance ended hard (a meal, a bath, the close-up, a reset) with their feet out to the side: the step in the air lands and the feet close up (the same `closeStance`) after the dance.
    private var closing: [Int: (jelly: Jelly, sr: Stepper)] = [:]
    /// ears-dance-r5-fix: every brain this dance has marked as dancing. A Jelmiko who drops out of the tick's list mid-dance
    /// (removed from the row / roster, gone from the room) is put back to normal here, since `endDance` only walks the list it is given.
    private var danced: [ObjectIdentifier: BlobBrain] = [:]
    /// ears-dance3-r1: brains whose spin is the dance's (their `spinExact` / `spinRate` go back once the turn is over, even after the dance has ended), and brains whose arms the dance is driving.
    private var spinWatch: [ObjectIdentifier: BlobBrain] = [:]
    private var armsOwned: [ObjectIdentifier: BlobBrain] = [:]
    /// ears-turn3-r1: brains that turned in dance 3: once the dance is over (a hard stop part-way round) they are turned the rest of the way to face the camera.
    private var faceWatch: [ObjectIdentifier: Jelly] = [:]
    /// Beats a dancer was too late for (id, step index): tests assert none.
    private(set) var skips: [(Int, Int)] = []
    /// Plants (a foot coming down on a step) each dancer has had since the dance began: tests compare them with the beats.
    private(set) var events: [Int: Int] = [:]
    /// How many times a held-up dancer had to be freed so the steps could start (should stay 0 in a quiet room).
    private(set) var freed = 0
    private var anims: [Int: (anim: Anim, t: Float)] = [:]
    private var hurrying: Set<Int> = []
    private var whistleComeAt: Double?
    private var startleHopped: Set<Int> = []
    private var startleTurned: Set<Int> = []
    /// The one very loud bang heard last (no sound for 3 s after it).
    private var loudAt: Double = -10
    /// Tests / the log: what was done.
    private(set) var log: [String] = []
    var isDancing: Bool { dance != nil }
    /// The Full Game page's party: the dance ends at the next tick (no tail), and `isSettled` is true once the feet have closed up and nobody steps any more.
    func endDanceNow(now: Double) { if dance != nil { dance?.endAt = now } }
    var isSettled: Bool { dance == nil && closing.isEmpty }
    func anim(of id: Int) -> Anim? { anims[id]?.anim }

    init() {}
    nonisolated deinit {}

    // MARK: locks

    /// The locks from the game's state (plus `extraLock`).
    @MainActor
    func update(care: GameCare) {
        var l = Locks()
        l.meal = care.trayOut || care.wanted != nil || care.meal != nil || care.groupActive
        l.focus = care.focus.isActive
        l.focusApproach = care.focus.isActive && care.focus.phase == .approaching
        l.bath = care.bath.active
        l.voice = care.voice.mode.phase != .idle && !voiceExempt
        l.training = false
        // Jelly Circuit / Rhythm Steps: from the moment a race or drill is asked (even while he is still rolling up) until the trip is over
        l.race = care.race.active || care.raceWait != nil || extraLock()
        locks = l
    }

    // MARK: events

    func handle(_ e: EarEvent, jellies: [Jelly], now: Double) {
        locks.race = extraLock()
        guard !locks.blocksAll else { note("blocked \(e)"); return }
        // a reserved Jelly (his meal is coming) waits where he stands: no reaction at all. (`idleBlocked` is NOT a reason: the close-up
        // sets it on everybody, and there the small reactions still land, see `Locks.focus`.)
        let free = jellies.filter { !$0.brain.reserved }
        let awake = free.filter { !$0.brain.isSleeping }          // (on his way to bed or rolling counts as asleep for sound)
        let asleep = free.filter { $0.brain.isSleeping }
        // (ears-dance-r2: a Jelly who is dancing keeps dancing: no clap / whistle calls him, nothing startles, perks or hops him out of his place; a dance that
        // the room's other Jellies (not dancing) hear still gets the reactions)
        let react = dance != nil ? awake.filter { !$0.brain.ears.dancing } : awake
        switch e {
        case .heard(.clap), .heard(.snap):
            for j in asleep { start(.stir, j) }
            guard !locks.blocksBig else { for j in react { start(.giggle, j) }; return }
            for j in react { start(.perk, j) }
            if let near = nearestToFront(react) { come(near); note("clap: \(near.id) comes") }
        case .doubleClap:
            for j in asleep { start(.stir, j) }
            guard !locks.blocksBig else { for j in react { start(.giggle, j) }; return }
            if !asleep.isEmpty || dance != nil {          // sleepers in the room (or a dance on: nobody is called away from it): a double clap is only a clap (nobody calls everyone and wakes them)
                for j in react { start(.perk, j) }
                if let near = nearestToFront(react) { come(near); note("double clap (sleepers): \(near.id) comes") }
                return
            }
            for j in react { start(.perk, j); j.brain.hurry = true; hurrying.insert(j.id) }
            comeEveryone(); note("double clap: everyone comes")
        case .musicStarted(let b):
            guard !locks.blocksBig else { return }
            if dance == nil {
                dance = Dance(beat: b, started: now); sway.reset(); onDance(true); note("dance on \(b.map { "\($0.bpm) bpm" } ?? "no beat")")
                steppers.removeAll(); skips.removeAll(); events.removeAll(); closing.removeAll(); launched.removeAll(); originK = nil
                steadySince = now; lineUp = .waiting; placing.removeAll()
                if let st = store { firstDance = st.integer(forKey: Self.firstKey) % EarsDanceTwo.dances; st.set((firstDance + 1) % EarsDanceTwo.dances, forKey: Self.firstKey) }
                else { firstDance = memoryFirst; memoryFirst = (memoryFirst + 1) % EarsDanceTwo.dances }
                if Self.stepLog { NSLog("[ears] DANCE start (two-step)") }
            }
            else {
                if dance?.endAt != nil, lineUp == .waiting { steadySince = now }          // (the music came back in the tail: the wait starts again)
                dance?.endAt = nil; dance?.beat = b ?? dance?.beat
            }
            if let b { sway.hear(b, now: now) }
            for j in awake {
                j.brain.ears.dancing = true; danced[ObjectIdentifier(j.brain)] = j.brain; j.brain.face(.joyArc, hold: 1.6); j.brain.blushBump(hold: 2.4, peak: 0.5)          // the dance: "^^" eyes and a blush
                // he sways where he stands: an idle move he is in finishes by itself (as the Show's dancers' do), nothing else starts (`held`)
                if j.brain.idleState.kind != nil, !j.brain.idleState.yielding { j.brain.idleState.yielding = true; j.brain.idleState.yieldT = 0 }
            }
            for j in asleep { start(.stir, j) }
        case .musicBeat(let b):
            dance?.beat = b
            if dance != nil { sway.hear(b, now: now) }
        case .musicBeatLost:
            dance?.beat = nil
            sway.lost()
        case .musicStopped:
            if dance != nil, dance?.endAt == nil { dance?.endAt = now + EarsDance.tail; note("music stopped: dance ends in \(EarsDance.tail) s") }
        case .heard(.laugh):
            for j in react { start(.giggle, j) }
            for j in asleep { start(.stir, j) }
        case .heard(.whistle):
            for j in react { start(.tilt, j) }
            for j in asleep { start(.stir, j) }
            if !locks.blocksBig { whistleComeAt = now + 2.4 }
        case .heard(.dogBark), .heard(.doorbell):
            for j in react { start(.startle(level: 0.5), j) }
            for j in asleep { start(.stir, j) }
        case .heard(.catMeow), .heard(.babyCry):
            for j in react { start(.curious, j) }
        case .bang(let level):
            if level >= EarsTuning.veryLoud { loudAt = now }
            for j in react { start(.startle(level: level), j) }
            for j in asleep {
                if level >= SleepTuning.earsWakeLevel { j.brain.sleepWake(groggy: true, fast: true, slow: true); start(.startle(level: level), j); note("bang woke \(j.id)") }
                else { start(.stir, j) }
            }
        case .heard(.speech), .heard(.music), .heard(.loudBang):
            break
        }
    }

    // MARK: tick

    func tick(jellies: [Jelly], dt: Float, now: Double) {
        // the dance ends a little after the music, or at once when something takes the room (meal, bath ...)
        if let d = dance {
            if locks.blocksBig || (d.endAt.map { now >= $0 } ?? false) { endDance(jellies) }
            else { driveDance(jellies, dt: dt, now: now); restoreGone(jellies) }
        }
        for (id, c) in closing {
            var sr = c.sr
            sr.blocked += dt
            let here = jellies.contains { $0.brain === c.jelly.brain }
            if here, sr.blocked < EarsDance.closeGiveUp, c.jelly.brain.danceDrive != nil { closeStance(c.jelly, &sr) }
            else if c.jelly.brain.danceDrive != nil { stopSteps(c.jelly.brain) }          // (he left the room, or the feet would not close: the stepping script ends where it is)
            if c.jelly.brain.danceDrive == nil { closing[id] = nil } else { closing[id] = (c.jelly, sr) }
        }
        for (k, b) in spinWatch {          // (a dance spin is let finish its turn, whatever ended the dance; then the plain spin's numbers are back)
            if case .spin = b.script { continue }
            b.spinExact = false; b.spinTurn = 0; b.spinRate = 5.5; spinWatch[k] = nil
        }
        if dance == nil {
            for (k, j) in faceWatch {
                let b = j.brain
                if case .spin = b.script { continue }
                if b.danceDrive != nil || b.feet.active { continue }          // (the feet are closing up first)
                faceWatch[k] = nil
                _ = turnToFront(j)
            }
        }
        if let t = whistleComeAt, now >= t {
            whistleComeAt = nil
            if !locks.blocksBig, let near = nearestToFront(jellies.filter { !$0.brain.isSleeping && !$0.brain.ears.dancing }) { come(near); note("whistle: \(near.id) comes") }
        }
        for j in jellies {
            if hurrying.contains(j.id) {
                j.brain.hurryUpdate(dt: dt)
                if !j.brain.hurry { hurrying.remove(j.id) }
            }
            guard var a = anims[j.id] else { continue }
            a.t += dt
            if drive(a.anim, t: a.t, j) { anims[j.id] = nil; if !j.brain.ears.dancing { j.brain.ears.clear() } } else { anims[j.id] = a }
        }
    }

    /// `-EarsLog 1`: the roll the render is given each sim step; the largest step between two steps is printed once a second.
    static let stepLog = UserDefaults.standard.bool(forKey: "EarsLog")
    private var stepPrev: [Int: Float] = [:]
    private var stepMax: Float = 0, stepAt: Double = 0, rollMaxSeen: Float = 0
    private func logStep(_ id: Int, _ roll: Float, now: Double) {
        if let p = stepPrev[id] { stepMax = max(stepMax, abs(roll - p)) }
        stepPrev[id] = roll; rollMaxSeen = max(rollMaxSeen, abs(roll))
        if now - stepAt >= 1 { stepAt = now; NSLog("[ears] roll step max %.4f rad/step, |roll| max %.3f", stepMax, rollMaxSeen); stepMax = 0 }
    }

    /// Every dancer, every tick: the two-step on the sway clock while the music plays (on the beat once one is locked; before that, or after it is lost, on the clock's own tempo); when the
    /// music has stopped the step in the air lands, the feet close up, and he sways gently where he stands as the tail fades out.
    private func driveDance(_ jellies: [Jelly], dt: Float, now: Double) {
        guard let d = dance else { return }
        sway.tick(dt: Double(dt))
        updateLineUp(jellies, now: now)
        if StallLedger.on, !(placing.isEmpty && StallLedger.shared.lineUp.isEmpty) {          // (stuck-measure-r1: measuring only, the ledger learns who has a formation spot)
            var m: [Int: SIMD2<Float>] = [:]
            for (id, pl) in placing { if let j = jellies.first(where: { $0.id == id }) { m[j.brain.steerID] = pl.spot } }
            StallLedger.shared.lineUp = m
        }
        // the last `fade` seconds of the tail ease the sway out
        let tailK = Float(d.endAt.map { min(1, max(0, ($0 - now) / EarsDance.fade)) } ?? 1)
        let beatOK = d.endAt == nil
        for j in jellies where j.brain.ears.dancing {
            let brain = j.brain
            if brain.isNapping || brain.reserved || anims[j.id] != nil { continue }
            // stay for the song: no wander legs or idle specials start while dancing
            if Int(now * 1.5) != Int((now - Double(dt)) * 1.5) { brain.face(.joyArc, hold: 1.2) }          // (ears-dance-r4: a happy face the whole dance, never an idle grump mid-step)
            brain.restTimer = max(brain.restTimer, 1.5)
            brain.idleState.cooldown = max(brain.idleState.cooldown, 1.5)
            var sr = steppers[j.id] ?? Stepper(mark: brain.position)
            let free: Bool = { if case .none = brain.script, brain.pending == nil, !brain.gait.isBusy { return true } else { return false } }()
            if placing[j.id] != nil, driveLineUp(j, &sr, free: free, dt: dt, tailK: tailK, beatOK: beatOK) { steppers[j.id] = sr; continue }          // (closing up / walking in / turning: no steps, no `blocked()` freeing)
            if beatOK, sway.settled || brain.danceDrive != nil || sr.spinning { driveTwoStep(j, &sr, now: now, dt: dt) }          // (a clock still catching up with the first beat waits: the first steps would be rushed)
            else if brain.danceDrive != nil, !beatOK { closeStance(j, &sr); releaseArms(brain, &sr) }
            else { sr.k = nil; sr.resume = nil; sr.blocked = 0; if !brain.gait.isBusy { resetAir(brain) }; releaseArms(brain, &sr) }
            // the sway: gentle, where he stands, whenever his feet are not doing the steps (it fades out as the steps begin and grows back when they stop)
            let stepsOn = brain.danceDrive != nil
            if stepsOn { sr.gain = max(0, sr.gain - dt / EarsDance.fadeToSteps) }
            else if free { sr.gain = min(1, sr.gain + dt / EarsDance.grow) }
            if sr.gain > 0 {
                let g = sr.gain * tailK, amp = brain.amplitude
                let sq = 1 - (1 - sway.squash(depth: EarsDance.bob)) * g
                brain.ears.write(pitch: 0, roll: sway.roll(maxRoll: EarsDance.sway) * g * amp, squash: 1 - (1 - sq) * amp)
                if Self.stepLog { logStep(j.id, brain.ears.roll, now: now) }
            } else { brain.ears.clear() }
            steppers[j.id] = sr
        }
    }

    // MARK: the formation (dance-lineup-r1)

    /// Once per dance, after `lineUpAfter` s of steady music (no end pending), in the home room only, with nobody mid-spin: the dancers who are free get their spots and start to walk.
    private func updateLineUp(_ jellies: [Jelly], now: Double) {
        guard let after = lineUpAfter else { return }
        placing = placing.filter { id, _ in jellies.contains { $0.id == id && $0.brain.ears.dancing } }
        guard lineUp == .waiting, let d = dance, d.endAt == nil, now - steadySince >= after, !locks.blocksBig else { return }
        let dancing = jellies.filter { $0.brain.ears.dancing }
        guard !dancing.isEmpty, dancing.allSatisfy({ $0.brain.homeRoom }) else {
            if Self.stepLog, Int(now) != Int(now - 0.02), Int(now) % 5 == 0 { NSLog("[ears] LINEUP waiting: dancing=%d homeRoom=%@", dancing.count, dancing.map { String($0.brain.homeRoom) }.joined(separator: ",")) }
            return
        }
        let dancers = dancing.filter { !$0.brain.isNapping && !$0.brain.reserved }
        guard !dancers.isEmpty else { return }
        // wait (a tick at a time) for a turn in the air or a reaction to be over
        for j in dancers {
            if anims[j.id] != nil || steppers[j.id]?.spinning == true { return }
            if case .spin = j.brain.script { return }
        }
        let ids = Set(dancers.map { $0.id })
        let avoid = jellies.filter { !ids.contains($0.id) }.map { GameCare.floorPos($0.brain, $0.sim) }
        let reach: (SIMD2<Float>) -> Bool = { p in          // (the floor's own rules, not the brain's `resolve`: that one also keeps him off the other bodies as they stand now)
            let q = GameCamera.constrain(SIMD3(p.x, 0, p.y), radius: dancers.map { $0.brain.footprint }.max() ?? 0.7, lowPropScale: RoomLayout.lowPropRadiusScale)
            return simd_distance(SIMD2(q.x, q.z), p) < 0.15
        }
        let spots = lineUpSpots(dancers.count, avoid, reach)
        let from = dancers.map { GameCare.floorPos($0.brain, $0.sim) }
        guard spots.count == dancers.count else {
            lineUp = .noFit; note("dance: no formation fits, dancing where they stand")
            if Self.stepLog { NSLog("[ears] LINEUP no fit for %d: halfWidth(1.8)=%.2f floorMinZ=%.2f floorMaxZ=%.2f aspect=%.3f", dancers.count, GameCamera.roamFloor?.halfWidth(at: 1.8) ?? -1, GameCamera.roamFloor?.minZ ?? -9, GameCamera.roamFloor?.maxZ ?? -9, GameCamera.aspect) }
            return
        }
        lineUp = .active
        let pick = EarsLineUp.assign(from: from, to: spots)
        for (i, j) in dancers.enumerated() {
            let spot = spots[pick[i]]
            if dancers.count == 1, simd_distance(from[i], spot) < 0.4 { continue }          // (already at the centre)
            placing[j.id] = Placing(spot: spot)
        }
        note("dance: formation of \(dancers.count)")
        if Self.stepLog { NSLog("[ears] LINEUP go spots=%@ from=%@", spots.map { String(format: "(%.2f,%.2f)", $0.x, $0.y) }.joined(separator: " "), from.map { String(format: "(%.2f,%.2f)", $0.x, $0.y) }.joined(separator: " ")) }
    }

    /// One tick of one dancer's way into the formation. True while he is closing up / walking / turning (the caller skips the steps and the sway); false once he is placed (or the walk was given up): he steps again from where he stands.
    private func driveLineUp(_ j: Jelly, _ sr: inout Stepper, free: Bool, dt: Float, tailK: Float, beatOK: Bool) -> Bool {
        guard var pl = placing[j.id] else { return false }
        let b = j.brain
        pl.t += dt
        func fade() {
            sr.gain = max(0, sr.gain - dt / EarsDance.fadeToSteps)
            if sr.gain > 0 {
                let g = sr.gain * tailK, amp = b.amplitude
                b.ears.write(pitch: 0, roll: sway.roll(maxRoll: EarsDance.sway) * g * amp, squash: 1 - (1 - sway.squash(depth: EarsDance.bob)) * g * amp)
            } else { b.ears.clear() }
        }
        func done(_ why: String) { placing[j.id] = nil; if Self.stepLog { NSLog("[ears] LINEUP %d %@ at (%.2f,%.2f)", j.id, why, GameCare.floorPos(b, j.sim).x, GameCare.floorPos(b, j.sim).y) } }
        switch pl.phase {
        case .closing:
            fade()
            if b.danceDrive != nil {
                if pl.t < EarsDance.closeGiveUp { closeStance(j, &sr); releaseArms(b, &sr) } else { stopSteps(b); releaseArms(b, &sr) }
                placing[j.id] = pl
                return true
            }
            sr.k = nil; sr.resume = nil; sr.apart = false; sr.blocked = 0
            releaseArms(b, &sr)
            if free { pl.phase = .walking; pl.t = 0 }
        case .walking:
            fade()
            let here = GameCare.floorPos(b, j.sim)
            if simd_distance(here, pl.spot) < 0.3, free { pl.phase = .turning; pl.t = 0 }
            else if free, beatOK, pl.t - pl.lastAsk >= 1, pl.asks < 12 { pl.lastAsk = pl.t; pl.asks += 1; b.requestNow(.goTo(pl.spot)) }
            else if pl.t > EarsDance.walkGiveUp { done("gave up the walk"); return false }
            else if !beatOK, free { done("music ended on the way"); return false }
        case .turning:
            fade()
            let off = abs(wrapAngle(b.yaw - b.faceCameraYaw()))
            if !pl.turned, free {
                pl.turned = true
                if off > 0.3 { b.startTurn(to: b.faceCameraYaw(), sim: j.sim) } else { done("placed"); return false }
            } else if pl.turned, free, off < 0.4 || pl.t > EarsDance.turnGiveUp { done("placed"); return false }
            else if pl.t > EarsDance.turnGiveUp + 2 { done("placed"); return false }
        }
        placing[j.id] = pl
        return true
    }

    /// The two-step of one dancer, one beat (one step) at a time on the sway clock: the foot leaves the floor `swingFrac` of a step before its beat and plants ON it (the Show's step
    /// engine, `danceLaunch`). All dancers use the same beat grid and the same four-beat phase, so they step together. A beat that came too late is skipped, never played late.
    private func driveTwoStep(_ j: Jelly, _ sr: inout Stepper, now: Double, dt: Float) {
        let b = j.brain
        if sr.wasSwinging, !b.feet.swinging { plantLog(id: j.id, side: b.feet.side, now: now) }
        sr.wasSwinging = b.feet.swinging
        if sr.arms3 { easeArms(b, &sr, dt: dt) }
        if sr.spinning { if case .spin = b.script { return }; sr.spinning = false }          // (a spin turns by itself; once it is over the stepping is set up again below)
        let rate = max(sway.ratePerSecond, 0.1)
        let beatU = max(sway.unit, 0.25), beatSec = beatU / rate
        let every = beatSec < EarsDance.fastBeat ? 2 : 1
        let stepU = Double(every) * beatU
        let st = Float(min(stepU / rate / Double(ShowDancePlan.rateFactor), Double(EarsDance.maxStep)))
        func blocked() {
            sr.blocked += dt
            // held up by a plain walk / turn / look or a waiting request (nothing else: not a sleeper, not a ride, not a held or touched body): let go of it, the steps must start
            let walkish: Bool = { switch b.script { case .walk, .turn, .look: return true; default: return false } }()
            if sr.blocked >= EarsDance.blockedGiveUp, walkish || b.pending != nil, b.idleState.kind == nil, !b.heldBase, !b.isSleeping, b.social == nil {
                sr.blocked = 0; freed += 1; note("dancer \(j.id) freed for the steps")
                b.pending = nil; b.interruptScript = true
            }
        }
        if b.danceDrive == nil {
            guard case .none = b.script, b.idleState.kind == nil, b.pending == nil, !b.gait.isBusy else { blocked(); return }
            resetAir(b)
            b.danceDrive = DanceStepDrive()
            b.startStepping(seconds: 1e9, sim: j.sim)
            if let r = sr.resume { sr.k = r; sr.resume = nil }          // (after the spin: carry on with count 0 of the next phrase, on the same mark)
            else { sr.mark = b.position; sr.k = nil }
            sr.apart = false; sr.blocked = 0
        }
        guard case .stepInPlace = b.script else { blocked(); return }
        sr.blocked = 0
        var k = sr.k ?? Int(((sway.u + EarsDance.leadBeats * beatU) / stepU).rounded(.up))
        while sway.u > Double(k) * stepU + 0.12 * rate { skips.append((j.id, k)); k += 1 }          // (a late frame: that beat's moment has gone by)
        sr.k = k
        guard sway.u >= Double(k) * stepU - Double(ShowDancePlan.swingFrac * st) * rate else { return }
        let off = rotXZ(b.position - sr.mark, -b.yaw)          // (the body's own frame: + x is the screen's right while he faces the camera)
        if originK == nil { originK = ((k + 3) / 4) * 4 }          // (every dancer shares the origin: the first full block starts on a multiple of four steps)
        let origin = originK ?? 0, yaw = wrapAngle(b.yaw - b.faceCameraYaw())
        let slot = EarsDanceTwo.slot(k: k, origin: origin, first: firstDance, blockSteps: EarsDanceTwo.blockSteps(every: every))
        var which = twoStepOnly ? 0 : slot.dance
        if which == 2, k < origin || lineUp == .active { which = 0 }          // (in the formation the turning dance is the two-step: everyone faces the camera and no arm swings out)
        var c3 = 0
        let spec: DanceStepSpec, apart: Bool
        switch which {
        case 0: let t = EarsTwoStep.spec(phase: EarsTwoStep.phase(k), off: off, yaw: yaw); spec = t.spec; apart = t.apart
        case 1: let t = EarsDanceTwo.spec(count: EarsDanceTwo.count(k, origin: origin), off: off, yaw: yaw); spec = t.spec; apart = t.apart
        default:
            c3 = slot.offset
            guard let t = EarsDanceThree.spec(count: c3, off: off, yaw: yaw) else {
                // counts 5-7: one 120 degree turn each, started where that count's foot would have lifted and over just before the next count's foot lifts
                guard !b.feet.active, !b.gait.isBusy else { return }
                let swingU = Double(ShowDancePlan.swingFrac * st) * rate
                let secs = EarsDanceThree.spinSeconds(nowU: sway.u, endU: Double(k + 1) * stepU - swingU, rate: rate)
                guard secs >= EarsDanceThree.spinShortest else { sr.k = k + 1; return }
                let turn = EarsDanceThree.turnAngle(count: c3, yaw: yaw)
                b.danceDrive = nil
                b.spinTurn = turn; b.spinRate = min(EarsDanceThree.spinFastest, Float(Double(turn) / secs)); b.spinExact = true
                b.startSpin(sim: j.sim)
                spinWatch[ObjectIdentifier(b)] = b; faceWatch[ObjectIdentifier(b)] = j
                setArms(b, &sr, EarsDanceThree.arms(count: c3))
                sr.spinning = true; sr.resume = k + 1; sr.k = nil; sr.apart = false
                launched.append((j.id, k, which)); if launched.count > 400 { launched.removeFirst(100) }
                note("dance 3 turn \(j.id)")
                return
            }
            spec = t.spec; apart = t.apart
        }
        if b.danceLaunch(spec, st: st, accent: false) {
            sr.k = k + 1; sr.apart = apart; sr.lastSide = spec.side
            if which == 2 { setArms(b, &sr, EarsDanceThree.arms(count: c3)) } else { releaseArms(b, &sr) }
            launched.append((j.id, k, which)); if launched.count > 400 { launched.removeFirst(100) }
        }
    }

    /// The arms of dance 3: take the pose of a count (eased by `easeArms`, written onto the brain's arm override every tick).
    private func setArms(_ b: BlobBrain, _ sr: inout Stepper, _ a: EarsDanceThree.Arms) {
        if !sr.arms3 { sr.arms3 = true; armsOwned[ObjectIdentifier(b)] = b; sr.armEl = [0.12, 0.12]; sr.armSa = [0.10, 0.10]; sr.armOut = 0.03 }
        sr.armWantEl = a.el; sr.armWantSa = a.sa; sr.armWantOut = a.out
    }
    private func easeArms(_ b: BlobBrain, _ sr: inout Stepper, dt: Float) {
        let k = min(1, dt * 14)
        for i in 0..<2 { sr.armEl[i] += (sr.armWantEl[i] - sr.armEl[i]) * k; sr.armSa[i] += (sr.armWantSa[i] - sr.armSa[i]) * k }
        sr.armOut += (sr.armWantOut - sr.armOut) * k
        b.armWalkWant = 1
        b.armDirW = 1; b.armDirEl = sr.armEl; b.armDirSa = sr.armSa; b.armDirOut = sr.armOut
    }
    /// The dance stops driving the arms (another dance, the music is over, a hard stop): with no stepping script to let them go (`danceTick` does that), they go back to rest at once (the brain eases the drawing).
    private func releaseArms(_ b: BlobBrain, _ sr: inout Stepper) {
        guard sr.arms3 else { return }
        sr.arms3 = false; armsOwned[ObjectIdentifier(b)] = nil
        if b.danceDrive == nil { b.armDirW = 0; b.armDirOut = 0; b.armWalkWant = 0 }
    }

    /// ears-turn3-r2: a dancer who is left facing away (a hard stop or the music's end between the dance 3 turns) is turned the rest of the way round to the camera by the dance's own eased pivot (feet together under him),
    /// never by the brain's stepped turn (its planted foot drags). Only with his feet down and no other script. True if the turn was started.
    @discardableResult
    private func turnToFront(_ j: Jelly) -> Bool {
        let b = j.brain
        if b.feet.active { return false }
        switch b.script { case .none, .stepInPlace: break; default: return false }
        var r = wrapAngle(b.faceCameraYaw() - b.yaw); if r < 0 { r += 2 * .pi }
        guard r > 0.1, r < 2 * .pi - 0.1 else { return false }
        b.danceDrive = nil
        b.spinTurn = r; b.spinRate = max(5, r / 0.6); b.spinExact = true
        b.startSpin(sim: j.sim)
        spinWatch[ObjectIdentifier(b)] = b
        return true
    }

    /// The steps are over (the music stopped, the beat went, a lock): the step in the air lands, a foot left out to the side is brought in beside the other (the stance's own width), then the stepping
    /// script ends. He is standing on two feet under his belly when this is done.
    private func closeStance(_ j: Jelly, _ sr: inout Stepper) {
        let b = j.brain
        if b.feet.active { return }          // (the step in the air lands first)
        if sr.apart, case .stepInPlace = b.script, b.danceDrive != nil {
            var s = DanceStepSpec()
            s.side = 1 - sr.lastSide; s.settle = true; s.inPlace = false
            s.peak = 0.06; s.sway = 0.04; s.bob = 0.03; s.rock = 0.2
            if b.danceLaunch(s, st: 0.3, accent: false) { sr.apart = false; sr.k = nil }
            return
        }
        sr.apart = false; sr.k = nil
        if faceWatch[ObjectIdentifier(b)] != nil, turnToFront(j) { faceWatch[ObjectIdentifier(b)] = nil; return }
        stopSteps(b)
    }

    /// The shared hop numbers back to the plain hop's and the spin's (the dance sets none now; kept so a brain that ever carried them is cleaned: EarsDanceLeakTests).
    private func resetAir(_ b: BlobBrain) {
        if b.gait.hopApex != 0.10 || b.gait.hopDuration != 0.26 { b.gait.hopApex = 0.10; b.gait.hopDuration = 0.26 }
        if b.spinExact { if case .spin = b.script {} else { b.spinExact = false; b.spinTurn = 0; b.spinRate = 5.5 } }
    }

    /// His stepping script ends once the step in the air has landed (the normal end of a step-in-place: feet together, heading where it was).
    private func stopSteps(_ b: BlobBrain) {
        guard b.danceDrive != nil else { return }
        b.danceDrive = nil; b.armDirW = 0; b.armWalkWant = 0
        if case .stepInPlace = b.script { b.script = .stepInPlace(t: 1, dur: 0) }
    }

    /// `-EarsLog 1`: each plant of a step. `gridErr`: milliseconds from the nearest beat of the grid the tracker sent (anchor + k * period); `uErr`: from the
    /// nearest beat of the sway clock; `rate`: the clock's side changes a second.
    private func plantLog(id: Int, side: Int, now: Double) {
        events[id, default: 0] += 1
        guard Self.stepLog else { return }
        var gridErr = Double.nan
        if let bt = dance?.beat {
            let period = 60 / Double(bt.bpm)
            gridErr = (now - bt.anchor - ((now - bt.anchor) / period).rounded() * period) * 1000
        }
        let unit = max(sway.unit, 0.25)
        let bu = sway.u / unit
        let uErr = (bu - bu.rounded()) * (unit / max(sway.ratePerSecond, 0.1)) * 1000
        NSLog("[ears] PLANT id=%d side=%d host=%.4f gridErr=%+.0f ms uErr=%+.0f ms", id, side, now, gridErr, uErr)
    }

    private func endDance(_ jellies: [Jelly]) {
        dance = nil
        for j in jellies where placing[j.id] != nil { if case .goTo? = j.brain.pending { j.brain.pending = nil } }          // (a walk not yet begun is dropped; one under way ends by itself)
        placing.removeAll(); lineUp = .waiting
        for j in jellies {
            let b = j.brain
            // feet out to the side (or a step in the air): finish it and close up after the dance (`closing`, ticked below); otherwise the stepping script just ends
            // (ears-turn3-r2: facing away: the stepping script is held until the feet are down, then the turn to the front is the dance's own pivot, not the brain's stepped turn)
            let facingAway = faceWatch[ObjectIdentifier(b)] != nil && abs(wrapAngle(b.faceCameraYaw() - b.yaw)) > 0.1
            if b.danceDrive != nil, b.ears.dancing, let sr = steppers[j.id], sr.apart || b.feet.active || facingAway { closing[j.id] = (j, { var c = sr; c.blocked = 0; return c }()) } else { stopSteps(b) }
            b.gait.hopApex = 0.10; b.gait.hopDuration = 0.26; b.ears.dancing = false
            // (a dance spin that is under way finishes its turn first, `spinWatch` puts the numbers back after it)
            if spinWatch[ObjectIdentifier(b)] != nil, case .spin = b.script {} else { b.spinExact = false; b.spinTurn = 0; b.spinRate = 5.5; spinWatch[ObjectIdentifier(b)] = nil }
            if var sr = steppers[j.id] { releaseArms(b, &sr) }
            if anims[j.id] == nil { b.ears.clear() }
        }
        steppers.removeAll()
        restoreGone(jellies, all: true)
        onDance(false)
        note("dance off")
    }

    /// The dance's brains that are no longer in `jellies` (`all`: whoever is left of them, the dance is over) get the plain hop, the plain spin and no dancing mark back.
    private func restoreGone(_ jellies: [Jelly], all: Bool = false) {
        guard !danced.isEmpty else { return }
        let live = Set(jellies.map { ObjectIdentifier($0.brain) })
        for (k, b) in danced where all || !live.contains(k) {
            if !live.contains(k) {
                stopSteps(b); b.gait.hopApex = 0.10; b.gait.hopDuration = 0.26; b.spinExact = false; b.spinTurn = 0; b.spinRate = 5.5; b.ears.dancing = false; b.ears.clear()
                spinWatch[k] = nil
                if armsOwned[k] != nil, b.danceDrive == nil { b.armDirW = 0; b.armDirOut = 0; b.armWalkWant = 0 }
                armsOwned[k] = nil
            }
            danced[k] = nil
        }
    }

    /// Stops everything (Ears switched off, app backgrounded).
    func reset(_ jellies: [Jelly]) {
        if dance != nil { endDance(jellies) }
        for j in jellies { j.brain.ears.clear(); if hurrying.contains(j.id) { j.brain.hurry = false } }
        anims.removeAll(); hurrying.removeAll(); whistleComeAt = nil; startleHopped.removeAll(); startleTurned.removeAll()
    }

    // MARK: the small reactions

    private func start(_ a: Anim, _ j: Jelly) {
        if case .stir = a, anims[j.id] != nil { return }
        if case .startle = a { startleHopped.remove(j.id); startleTurned.remove(j.id) }
        anims[j.id] = (a, 0)
        note("\(a) \(j.id)")
        // the face goes with it (the liveliness expression layer, BlobBrain+Expression.swift): a clap perks the brows up, a laugh is "^^" eyes,
        // a bang is wide-eyed, a meow / whistle is the one-brow tilt. Sleepers only stir, no face.
        switch a {
        case .perk: j.brain.face(.happy, hold: 1.2)
        case .giggle: j.brain.face(.joyArc, hold: 1.0)
        case .startle(let level): j.brain.face(.surprised, hold: 1.0 + 0.6 * level)
        case .curious, .tilt: j.brain.face(.curious, hold: 1.4)
        case .stir: break
        }
    }

    /// One frame of a reaction; true when it is over.
    private func drive(_ a: Anim, t: Float, _ j: Jelly) -> Bool {
        let brain = j.brain, amp = brain.amplitude
        switch a {
        case .perk:
            // ears up: a blink, a small lift, and he turns to the front if he is free and facing away
            if t < 0.02 { brain.blinkRequested = true }
            brain.ears.set(pitch: -0.06 * amp)
            if t >= 0.1, t < 0.1 + 1.0 / 60, case .none = brain.script, brain.idleState.kind == nil, abs(wrapAngle(brain.yaw - brain.faceCameraYaw())) > 0.35 {
                brain.startTurn(to: brain.faceCameraYaw(), sim: j.sim)
            }
            if t >= 0.9 { brain.ears.clear() }
            return t >= 1.2
        case .giggle:
            let d: Float = 1.0, k = max(0, 1 - t / d)
            brain.ears.write(pitch: 0, roll: 0.05 * amp * k * sinf(2 * .pi * 2.5 * t), squash: 1 - 0.07 * amp * k * abs(sinf(2 * .pi * 5 * t)))
            return t >= d
        case .startle(let level):
            let depth: Float = (0.12 + 0.1 * level) * amp
            if t < 0.12 { brain.ears.write(pitch: 0.04 * amp, roll: 0, squash: 1 - depth * (t / 0.12)) }          // the flinch: down fast
            else if t < 0.3 { brain.ears.write(pitch: 0.04 * amp * (1 - (t - 0.12) / 0.18), roll: 0, squash: 1 - depth * (1 - (t - 0.12) / 0.18)) }
            else { brain.ears.clear() }
            if t >= 0.18, !startleHopped.contains(j.id) {
                startleHopped.insert(j.id)
                if case .none = brain.script, brain.pending == nil { brain.startHopPlay(sim: j.sim, distance: 0.0001) }
            }
            if t >= 0.9, !startleTurned.contains(j.id), case .none = brain.script, brain.idleState.kind == nil, !brain.gait.isBusy {
                startleTurned.insert(j.id)
                // look toward the door (the front, where the player is)
                if abs(wrapAngle(brain.yaw - brain.faceCameraYaw())) > 0.25 { brain.startTurn(to: brain.faceCameraYaw(), sim: j.sim) }
            }
            return t >= 2.2
        case .curious:
            if t < 0.02 { brain.blinkRequested = true }
            if t < 1.2 { brain.ears.set(pitch: -0.08 * amp, roll: 0.09 * amp) } else { brain.ears.clear() }
            return t >= 1.6
        case .tilt:
            if t < 0.6 { brain.ears.set(roll: 0.14 * amp) }
            else {
                brain.ears.clear()
                if t < 0.6 + 1.0 / 60, case .none = brain.script, brain.idleState.kind == nil, !locks.focus { brain.commandedIdle = .look }
            }
            return t >= 1.0
        case .stir:
            let d: Float = 0.8
            brain.ears.write(pitch: 0, roll: 0.03 * amp * sinf(2 * .pi * 3 * t) * max(0, 1 - t / d), squash: 1)
            return t >= d
        }
    }

    // MARK: helpers

    private func nearestToFront(_ js: [Jelly]) -> Jelly? {
        js.min { simd_length($0.brain.position - GameCamera.callSpot) < simd_length($1.brain.position - GameCamera.callSpot) }
    }
    private func come(_ j: Jelly) {
        j.brain.hurry = true; hurrying.insert(j.id)
        comeHere(j.id)
    }
    private func note(_ s: String) { log.append(s); if log.count > 60 { log.removeFirst() } }
}
