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

nonisolated enum EarsMove: Int, CaseIterable, Sendable {
    case sideStep         // r2's step-touch: the body shifts onto the standing foot, left and right, a lean into it
    case stepTouch        // step out, close, step back, close (big, to each side in turn)
    case forwardBack      // four steps toward the front, four back
    case march            // high-knee march on the spot, a bar's stomp with the arms up
    case stepKick         // a big kick, a step, the other foot kicks, a step
    case grapevine        // a travelling side step along the line and back
    case bounce           // r2's springy steps, the arms up with the stomp on each bar's downbeat
    case hop              // hops: every beat a stomp (arms up, a jiggle on the landing)
    case twistStep        // big steps with the belly twisting toward the stepping foot

    var title: String {
        switch self {
        case .sideStep: return "side-step"; case .stepTouch: return "step-touch"; case .forwardBack: return "forward-back"; case .march: return "march"
        case .stepKick: return "step-kick"; case .grapevine: return "grapevine"; case .bounce: return "bounce"; case .hop: return "hop"; case .twistStep: return "twist-step"
        }
    }
    /// Every move is one 8-count phrase.
    var beats: Int { 8 }

    /// Step `ctx.n` of a move that is at beat `k` (0 ..< 8): the foot, how the body travels and moves, and whether it is a stomp (arms up, a jiggle on the landing).
    static func spec(_ m: EarsMove, k: Int, ctx c: EarsStepCtx) -> (spec: DanceStepSpec, accent: Bool) {
        var p = DanceStepSpec()
        p.side = c.n % 2
        let ev = Float(c.every)
        var accent = false
        let toMark = SIMD2<Float>(-c.off.x * 0.5, -c.off.y * 0.5)
        switch m {
        case .sideStep:
            let sched = ScheduledDanceStep(plant: 0, side: p.side, bar: 0, j: k, n: 8, st: c.st, prompt: false)
            var sp = ShowDancePlan.spec(.stepTouch, step: sched, off: c.off.x, yaw: c.yaw, lively: false, final: false)
            // r2's step-touch, a little wider (and 1.5 x for the half-time steps of a fast song)
            sp.rootD.x = (sp.rootD.x + c.off.x) * 1.45 * (c.every >= 2 ? 1.4 : 1) - c.off.x
            sp.peak = max(sp.peak, 0.10)
            return (sp, false)
        case .stepTouch:
            // beats 0-3 to one side, 4-7 to the other: out (a big step), close (the foot comes in), back to the middle, close
            let side: Float = k < 4 ? 1 : -1
            let path: [Float] = [1, 1, 0, 0]
            let tgt = side * 0.20 * path[k % 4]
            p.rootD = SIMD2(tgt - c.off.x, -c.off.y * 0.5); p.inPlace = false
            let step = k % 2 == 0
            p.peak = step ? 0.12 : 0.07; p.sway = 0.14; p.bob = 0.08; p.rock = 0.3; p.lean = step ? 0.12 : 0.04
        case .forwardBack:
            let dir: Float = k < 4 ? 1 : -1                                 // (net zero)
            p.rootD = SIMD2(-c.off.x * 0.5, dir * 0.10 * ev); p.inPlace = false
            p.peak = 0.10; p.sway = 0.08; p.bob = 0.08; p.rock = 0.4
        case .march:
            accent = k % 4 == 0
            p.rootD = toMark
            p.peak = 0.12; p.sway = 0.07; p.bob = 0.12; p.rock = 0.3; p.pitch = -0.08
        case .stepKick:
            // kick (right), step (left), kick (left), step (right): the kick swings the foot wide and high
            let kick = k % 2 == 0
            p.side = (k / 2) % 2 == 0 ? (kick ? 0 : 1) : (kick ? 1 : 0)
            if c.every >= 2 { p.side = c.n % 2 }
            accent = kick && c.every < 2
            p.rootD = toMark
            if kick { p.peak = 0.13; p.out = 2.4; p.sway = 0.18; p.bob = 0.09; p.rock = 0.2; p.pitch = -0.05 }
            else { p.peak = 0.07; p.sway = 0.08; p.bob = 0.08; p.rock = 0.3 }
            if c.every >= 2 { p.peak = 0.13; p.out = 2.2; p.sway = 0.16 }
        case .grapevine:
            // along the line over four beats (a step a beat), back over the next four: the position after the step is a triangle wave (0.4 at the far end, back on the mark)
            let x = Float(k + c.every) / 8
            let tgt: Float = 0.40 * (x < 0.5 ? 2 * x : 2 * (1 - x))
            p.rootD = SIMD2(tgt - c.off.x, -c.off.y * 0.5); p.inPlace = false
            p.peak = 0.11; p.sway = 0.13; p.bob = 0.07; p.rock = 0.3; p.lean = k < 4 ? 0.10 : -0.10
        case .bounce:
            accent = k % 4 == 0                                             // (beat 1 of each bar)
            p.rootD = toMark
            p.peak = accent ? 0.07 : 0.09; p.sway = 0.06; p.bob = 0.14; p.rock = 0.3
        case .hop:
            accent = true
            p.rootD = toMark
            p.peak = 0.09; p.sway = 0.05; p.bob = 0.16; p.rock = 0.4
        case .twistStep:
            p.rootD = toMark
            p.peak = 0.11; p.sway = 0.14; p.bob = 0.08; p.rock = 0.2; p.twist = 0.22
        }
        let e = wrapAngle(0 - c.yaw)
        p.dyaw = max(-0.5, min(0.5, e * 0.35))          // (square up to the front a little with every step)
        if abs(p.rootD.x) > 0.004 || abs(p.rootD.y) > 0.004 || abs(p.dyaw) > 0.004 { p.inPlace = false }
        // a quick step (a half beat) lifts less; a half-time step (a fast song) lifts a little more
        p.peak *= max(0.75, min(1, c.st / 0.45)) * (c.every >= 2 ? 1.15 : 1)
        return (p, accent)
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
        let m = moves.last ?? .sideStep
        return (m, min(b - (beats - m.beats), m.beats - 1))
    }

    static let all: [EarsChoreo] = [
        EarsChoreo(id: 0, name: "Side Slide",   moves: [.sideStep, .grapevine, .stepTouch, .bounce]),
        EarsChoreo(id: 1, name: "Kick Line",    moves: [.march, .stepKick, .forwardBack, .hop]),
        EarsChoreo(id: 2, name: "Party Hop",    moves: [.hop, .stepTouch, .stepKick, .bounce]),
        EarsChoreo(id: 3, name: "Parade",       moves: [.march, .forwardBack, .grapevine, .bounce]),
        EarsChoreo(id: 4, name: "Twist n Shout", moves: [.twistStep, .sideStep, .stepKick, .hop]),
        EarsChoreo(id: 5, name: "Shuffle Slide", moves: [.stepTouch, .twistStep, .grapevine, .march]),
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
