//
//  EarsDances.swift
//  Music Ears, the line dance (ears-dance-r3, rebuilt in ears-dance-r4): the leg-step vocabulary, the six named dances and the shuffle bag that picks them.
//
//  r4: the owner found r3's steps "not like a choreographed dance". Every move is now a BIG LEG STEP (at least r2's size, mostly larger: a clear foot lift, a stride of
//  a third of the body, a visible weight shift) on every beat; the arms are only an accent (the stomp's pump) on top of the feet, never the move. A dance is four
//  8-count phrases (32 beats), each phrase one move, all dancers doing the same feet on the same beats. Moves are written in BEATS (a fast song steps every second
//  beat: the same move then travels and lifts more per step, so it never looks lazy). Each step goes through the Show's step engine (`danceLaunch`), one foot per step.
//

import Foundation
import simd

/// What a move needs to know about the dancer and the step.
nonisolated struct EarsStepCtx: Sendable {
    var st: Float = 0.5
    /// How far the body is from its mark (world x, z), and its heading relative to the front.
    var off = SIMD2<Float>.zero
    var yaw: Float = 0
    /// Steps of the routine so far (0 based) and beats per step (1, or 2 on a fast song).
    var n = 0, every = 1
}

/// ears-dance-r5: the owner (and the reviewer) could not see r4's 7-9 % foot lifts at phone size. The dances are now built from WHOLE-BODY motion:
///   ground  steps that move the body 0.34 u (a quarter of the body's height) sideways / to the front on every beat, with a lean and a bob (the Show's step engine,
///           the body travel through the step's root offset)
///   air     real hops (the Hop trick's machinery, `gait.hop`) 0.24 u high (the Super spring's apex): one a beat, landing ON the beat, a squash on the landing
///   turn    a full spin on the spot (`BlobBrain.startSpin`, rate set so a turn takes exactly 3 beats), facing front again at the end
nonisolated enum EarsMove: Int, CaseIterable, Sendable {
    case sideRock         // rock from one side to the other every beat: 0.34 u a step, a lean into each
    case grapevine        // travel to one side and back through the middle to the other side (a four-beat swing), 0.34 u a beat
    case hop              // eight hops, the arms up in the air
    case jacks            // hops with the arms up on one and down on the next (jumping jacks)
    case spin             // two full turns, three beats each, a beat's rest after each

    enum Family { case ground, air, turn }
    var family: Family {
        switch self { case .sideRock, .grapevine: return .ground; case .hop, .jacks: return .air; case .spin: return .turn }
    }
    var title: String {
        switch self {
        case .sideRock: return "side-rock"; case .grapevine: return "grapevine"
        case .hop: return "hop"; case .jacks: return "jacks"; case .spin: return "spin"
        }
    }
    /// Every move is one 8-count phrase.
    var beats: Int { 8 }

    /// The sideways / front-back swing of the ground moves: the body moves this far from one beat to the next.
    /// (The soft body follows its commanded root with about 60 % of the swing, so the commanded swing is 0.58 u for the 0.34 u the eye sees: measured by EarsAmpProbeTests.)
    static let shift: Float = 0.58
    static let seen: Float = 0.34

    /// Step `ctx.n` of a ground move that is at beat `k` (0 ..< 8): the foot and how the body moves; the second value is a stomp (arms up, a jiggle on the landing).
    /// The body travels by `rootD` (a target from the mark minus where it is now, so it never drifts); the feet follow the Show's step engine.
    static func spec(_ m: EarsMove, k: Int, ctx c: EarsStepCtx) -> (spec: DanceStepSpec, accent: Bool) {
        var p = DanceStepSpec()
        p.side = c.n % 2
        let evs: Float = c.every >= 2 ? 1.5 : 1          // (a fast song steps every second beat: bigger steps, so it is never lazy)
        var accent = false
        let half = shift / 2
        // (the phrase's last step brings the body back to its mark)
        let s: Float = k + c.every >= 8 ? 0 : (k / c.every) % 2 == 0 ? 1 : -1
        switch m {
        case .sideRock:
            // swing about the mark: +-0.17 u (0.34 u from one beat to the next; 0.68 u a step on a fast song)
            p.rootD = SIMD2(s * half * evs - c.off.x, -c.off.y * 0.5); p.inPlace = false
            p.peak = 0.12; p.sway = 0.16; p.bob = 0.14; p.rock = 0.3; p.lean = 0.16
            accent = k % 4 == 0
        case .grapevine:
            // out to one side and back through the middle to the other side and back (a swing of four beats, travelling): the position after the step
            let path: [Float] = [1, 0, -1, 0]
            let tgt = path[(k / c.every) % 4] * shift
            p.rootD = SIMD2(tgt - c.off.x, -c.off.y * 0.5); p.inPlace = false
            p.peak = 0.12; p.sway = 0.14; p.bob = 0.12; p.rock = 0.3; p.lean = 0.12
        case .hop, .jacks, .spin:
            break          // (not steps)
        }
        let e = wrapAngle(0 - c.yaw)
        p.dyaw = max(-0.5, min(0.5, e * 0.35))          // (square up to the front a little with every step)
        p.inPlace = false
        p.peak *= max(0.75, min(1, c.st / 0.45))
        return (p, accent)
    }
}

/// The air moves' numbers (the hop machinery: crouch, air, land) and the beats a phrase may hop on.
nonisolated enum EarsAir {
    /// The apex (u) of a dance hop (a bit above the Super spring's 0.24, below the Corkscrew's 0.32) and of the ta-da hop that ends the dance.
    static let apex: Float = 0.30, taDaApex: Float = 0.36
    /// The air time (s) of a hop on a beat period `period`: most of the beat, never more than 0.45 s.
    static func air(period: Double) -> Float { Float(min(period * 0.66, 0.45)) }
    /// Seconds from `gait.hop` to the landing of a chained hop (its crouch is 0.4 of the plain 0.13 s).
    static func lead(period: Double, crouch: Float = 0.052) -> Double { Double(crouch + air(period: period)) }
    /// Seconds the landing keeps the gait busy (`GaitDriver` .land ends at 0.55 s).
    static let landBusy: Double = 0.55
    /// How many beats (1...3) a spin turn takes: its second turn starts at the phrase's 5th beat and must be over `nextLead` seconds before the next phrase's first beat (a step needs the body
    /// free that long before its beat, a hop `lead`).
    static func turnBeats(beatSec: Double, nextLead: Double) -> Int {
        max(1, min(3, Int(((4 * beatSec - nextLead - 0.05) / beatSec).rounded(.down))))
    }
    /// The last beat (of a phrase's 8) an air phrase may still hop on when the phrase after it is not an air phrase: the landing must be over (the gait idle, the script ended)
    /// before the next phrase's first step / spin starts. `beatSec`: seconds per beat; `lead`: seconds before the next phrase's first beat that its first launch needs the body free.
    static func lastHop(beatSec: Double, nextLead: Double) -> Int {
        let k = Int(((8 * beatSec - nextLead - landBusy - 0.05) / beatSec).rounded(.down))
        return min(7, max(0, k))
    }
}

/// A named dance: four 8-count phrases, 32 beats.
nonisolated struct EarsChoreo: Sendable, Equatable {
    let id: Int
    let name: String
    let moves: [EarsMove]
    var beats: Int { moves.reduce(0) { $0 + $1.beats } }
    var title: String { name }

    /// The move at beat `b` of the dance and the beat in that move.
    func at(beat b: Int) -> (move: EarsMove, k: Int) {
        var start = 0
        for m in moves {
            if b < start + m.beats { return (m, b - start) }
            start += m.beats
        }
        let m = moves.last ?? .sideRock
        return (m, min(b - (beats - m.beats), m.beats - 1))
    }

    static let all: [EarsChoreo] = [
        EarsChoreo(id: 0, name: "Rock Hop",     moves: [.sideRock, .hop, .grapevine, .jacks]),
        EarsChoreo(id: 1, name: "Spin Cycle",   moves: [.hop, .spin, .sideRock, .jacks]),
        EarsChoreo(id: 2, name: "Party Slide",  moves: [.grapevine, .jacks, .spin, .hop]),
        EarsChoreo(id: 3, name: "Jumpin Jacks", moves: [.jacks, .hop, .spin, .grapevine]),
        EarsChoreo(id: 4, name: "Boogie",       moves: [.sideRock, .spin, .hop, .grapevine]),
        EarsChoreo(id: 5, name: "Hop n Rock",   moves: [.hop, .jacks, .sideRock, .grapevine]),
    ]
    static func named(_ i: Int) -> EarsChoreo { all[min(max(i, 0), all.count - 1)] }
}

/// The shuffle bag: every dance once before any twice; the first draw of a new bag is never the last one drawn. A session draws two (its dance and the one it
/// alternates with). Persisted across launches (`save` / `load`); the store and the random source are injectable so tests never touch the real defaults.
nonisolated struct EarsDanceBag: Equatable, Sendable {
    var remaining: [Int]
    /// The last session's dance and its partner.
    var last: [Int]

    static let key = "EarsDanceBag", lastKey = "EarsDanceLast"
    static var size: Int { EarsChoreo.all.count }

    init(remaining: [Int] = [], last: [Int] = []) { self.remaining = remaining; self.last = last }

    static func load(_ d: UserDefaults) -> EarsDanceBag {
        let rem = (d.array(forKey: key) as? [Int] ?? []).filter { $0 >= 0 && $0 < size }
        let last = (d.array(forKey: lastKey) as? [Int] ?? []).filter { $0 >= 0 && $0 < size }
        return EarsDanceBag(remaining: Array(Set(rem)).sorted(), last: last)
    }
    func save(_ d: UserDefaults) { d.set(remaining, forKey: Self.key); d.set(last, forKey: Self.lastKey) }

    /// One draw: from the bag (refilled when empty), never one of `avoid` while anything else is left.
    mutating func draw(avoid: Set<Int>, using g: inout some RandomNumberGenerator) -> Int {
        if remaining.isEmpty { remaining = Array(0..<Self.size) }
        var pool = remaining.filter { !avoid.contains($0) }
        if pool.isEmpty {
            // only avoided ones are left: start the next bag (the avoided ones are drawn last)
            let fresh = Array(0..<Self.size).filter { !avoid.contains($0) }
            remaining = remaining + fresh.filter { !remaining.contains($0) }
            pool = remaining.filter { !avoid.contains($0) }
            if pool.isEmpty { pool = remaining }
        }
        let pick = pool[Int.random(in: 0..<pool.count, using: &g)]
        remaining.removeAll { $0 == pick }
        return pick
    }

    /// A new session's dance and its partner: the dance differs from the last session's dance (and its partner), the partner from the dance.
    mutating func session(using g: inout some RandomNumberGenerator) -> (dance: Int, partner: Int) {
        let a = draw(avoid: Set(last), using: &g)
        let b = draw(avoid: [a], using: &g)
        last = [a, b]
        return (a, b)
    }
}
