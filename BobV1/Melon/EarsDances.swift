//
//  EarsDances.swift
//  Music Ears, the line dance (ears-dance-r3): the step vocabulary, the six named dances and the shuffle bag that picks them.
//
//  Every move is written in BEATS (a fast song steps every second beat, so a move reads at half the steps: its beat-in-move is `step * every`). Each step goes through the
//  Show's step engine (`danceLaunch`: the feet never slide or cross), one foot per step, `side = step % 2`. Every move nets zero travel and zero turn over its length, and
//  every dancer does the same feet on the same beats (the gaps between them stay constant); the one thing that differs between dancers is the arms of the wave and the
//  side the neighbour turn faces. Arms ride on `DanceStepSpec.arms` (BlobBrain.danceTick eases them: never a snap).
//  A dance is 32 beats (8 bars) of 3 to 5 moves of 4 to 8 beats; the last move of every dance faces the front.
//

import Foundation
import simd

/// An arm gesture of one step (`BlobBrain.armDir*`: elevation / sweep in rad, the stub nudged `out`); eased to, held until the next step's gesture.
nonisolated struct DanceArms: Sendable, Equatable {
    var el: [Float], sa: [Float], out: Float
    /// Both arms up (the idle cheer's shape).
    static let up = DanceArms(el: [0.95, 0.95], sa: [0.10, 0.10], out: 0.07)
    /// The clap: the arms pump from out at the sides (up, as the cheer's) to down at the belly on the beat (from the front a clap overhead is lost, the stubs are short).
    static let clap = DanceArms(el: [0.95, 0.95], sa: [0.10, 0.10], out: 0.07)
    static let clapOpen = DanceArms(el: [-0.05, -0.05], sa: [0.10, 0.10], out: 0.0)
    /// One arm up and out (a point at the ceiling), the other down; `side` 0 / 1 is the arm that points.
    static func point(_ side: Int) -> DanceArms {
        var a = DanceArms(el: [-0.05, -0.05], sa: [0.10, 0.10], out: 0.07)
        a.el[side] = 0.85
        return a
    }
    /// A loose flap (the bounce's: one up a little more, the other less); `s` is -1 or 1.
    static func flap(_ s: Float) -> DanceArms { DanceArms(el: [0.45 + 0.12 * s, 0.45 - 0.12 * s], sa: [0.10, 0.10], out: 0.05) }
}

/// What a move needs to know about the dancer and the step.
nonisolated struct EarsStepCtx: Sendable {
    var st: Float = 0.5
    /// How far the body is from its mark (world x, z), and its heading relative to the front.
    var off = SIMD2<Float>.zero
    var yaw: Float = 0
    /// Steps of the routine so far (0 based), beats per step (1, or 2 on a fast song), the dancer's place in the row and how many dance.
    var n = 0, every = 1
    var rank = 0, count = 1
    /// The heading (relative to the front) that faces the neighbour.
    var goal: Float = 1.0
}

nonisolated enum EarsMove: Int, CaseIterable, Sendable {
    case sideStep         // step-touch: the body shifts onto the standing foot, left and right, a lean into it            (4 beats)
    case forwardBack      // four steps toward the front, four steps back                                                   (8)
    case bounce           // springy steps on the spot, the arms up with the stomp on each bar's downbeat                   (4)
    case grapevine        // step, together, step, tap: four beats along the line, four back                               (8)
    case spin             // a hop-turn around to face away, and back                                                        (8)
    case clapPoint        // four beats of clap, four of pointing up with alternate arms                                     (8)
    case kickTap          // kick, ball, change, tap (twice)                                                                 (8)
    case shimmy           // quick small steps with the shoulders twisting and the arms flapping                             (4)
    case wave             // springy steps; the arms go up down the line, each dancer one step after the one before          (8)
    case hopTurn          // hop-steps, turn to face the neighbour, hop, turn back to the front                              (8)

    var title: String {
        switch self {
        case .sideStep: return "side-step"; case .forwardBack: return "forward-back"; case .bounce: return "bounce"; case .grapevine: return "grapevine"
        case .spin: return "spin"; case .clapPoint: return "clap-point"; case .kickTap: return "kick-tap"; case .shimmy: return "shimmy"
        case .wave: return "wave"; case .hopTurn: return "hop-turn"
        }
    }
    /// Beats (4 or 8).
    var beats: Int {
        switch self { case .sideStep, .bounce, .shimmy: return 4; default: return 8 }
    }
    /// The wave's arms go up for one step in every `wavePeriod(every)`.
    static func wavePeriod(every: Int) -> Int { every >= 2 ? 2 : 4 }
    /// Does this dancer's arm pump on step `n` of a wave? (rank 0 first, rank 1 one step later, ...)
    static func wavePumps(n: Int, rank: Int, every: Int) -> Bool {
        let p = wavePeriod(every: every)
        return ((n - rank) % p + p) % p == 0
    }

    /// Step `ctx.n` of a move that is at beat `k` (0 ..< beats): the foot, how the body travels and moves, and whether it is a bar's stomp (arms up with an accent).
    static func spec(_ m: EarsMove, k: Int, ctx c: EarsStepCtx) -> (spec: DanceStepSpec, accent: Bool) {
        var p = DanceStepSpec()
        p.side = c.n % 2
        let ev = Float(c.every)
        var accent = false
        var squareUp = true
        switch m {
        case .sideStep:
            let sched = ScheduledDanceStep(plant: 0, side: p.side, bar: 0, j: k, n: 8, st: c.st, prompt: false)
            return (ShowDancePlan.spec(.stepTouch, step: sched, off: c.off.x, yaw: c.yaw, lively: false, final: false), false)
        case .forwardBack:
            let dir: Float = k < 4 ? 1 : -1                                 // (net zero)
            p.rootD = SIMD2(-c.off.x * 0.5, dir * 0.09 * ev); p.inPlace = false
            p.peak = 0.08; p.sway = 0.07; p.bob = 0.06; p.rock = 0.3
        case .bounce:
            accent = k % 4 == 0                                             // (beat 1 of each bar)
            p.rootD = SIMD2(-c.off.x * 0.5, 0)
            p.peak = accent ? 0.06 : 0.07; p.sway = 0.05; p.bob = 0.10; p.rock = 0.3
        case .grapevine:
            // along the line on four beats (step, together, step, tap), the other way on the next four: absolute targets from the mark (net zero, bounded by 0.27)
            let path: [Float] = [0.09, 0.18, 0.27, 0.27, 0.18, 0.09, 0, 0]
            let target = path[min(k, 7)]
            p.rootD = SIMD2(target - c.off.x, -c.off.y * 0.5); p.inPlace = false
            let tap = k == 3 || k == 7
            p.peak = tap ? 0.04 : 0.08; p.sway = 0.10; p.bob = 0.06; p.rock = 0.3; p.lean = tap ? 0 : 0.08
        case .spin, .hopTurn:
            squareUp = false
            let out = k < 4          // (the first four beats turn out, the last four come back)
            let goal: Float = m == .spin ? 2.4 : c.goal
            let want: Float = out ? goal : 0
            let last = k >= m.beats - c.every
            let e = wrapAngle(want - c.yaw)
            p.dyaw = max(-0.55, min(0.55, e * (last ? 0.9 : 0.6)))
            p.rootD = SIMD2(-c.off.x * 0.5, -c.off.y * 0.5)
            p.peak = 0.09; p.sway = 0.05; p.bob = 0.12; p.rock = 0.3
            p.inPlace = false
            // the arms ride up on the hop-turn's turn-around
            if m == .spin { p.arms = out ? .up : nil } else if k % 4 == 3 || k % 4 == 0 { p.arms = nil }
        case .clapPoint:
            p.rootD = SIMD2(-c.off.x * 0.5, -c.off.y * 0.5)
            if k < 4 {
                p.peak = 0.07; p.sway = 0.05; p.bob = 0.08; p.rock = 0.3
                p.arms = (k % 2 == 0) ? .clap : .clapOpen
            } else {
                p.peak = 0.07; p.sway = 0.06; p.bob = 0.08; p.rock = 0.3
                p.arms = .point((c.n % 2 == 0) ? 1 : 0)
            }
        case .kickTap:
            p.rootD = SIMD2(-c.off.x * 0.5, -c.off.y * 0.5)
            switch k % 4 {
            case 0: p.peak = 0.11; p.out = 2; p.sway = 0.14; p.bob = 0.07; p.rock = 0.2; p.pitch = -0.04          // the kick
            case 1: p.peak = 0.06; p.sway = 0.07; p.bob = 0.07; p.rock = 0.3                                       // ball
            case 2: p.peak = 0.06; p.sway = 0.07; p.bob = 0.07; p.rock = 0.3                                       // change
            default: p.peak = 0.04; p.out = 0.5; p.sway = 0.07; p.bob = 0.05; p.rock = 0.3                         // tap
            }
        case .shimmy:
            p.rootD = SIMD2(-c.off.x * 0.5, -c.off.y * 0.5)
            p.peak = 0.035; p.sway = 0.18; p.bob = 0.09; p.rock = 0.2; p.twist = 0.26
            p.arms = .flap(c.n % 2 == 0 ? 1 : -1)
        case .wave:
            p.rootD = SIMD2(-c.off.x * 0.5, -c.off.y * 0.5)
            p.peak = 0.08; p.sway = 0.06; p.bob = 0.11; p.rock = 0.3
            if wavePumps(n: c.n, rank: c.rank, every: c.every) { p.arms = .up }
        }
        if squareUp {
            let e = wrapAngle(0 - c.yaw)
            p.dyaw = max(-0.5, min(0.5, e * 0.35))          // (square up to the front a little with every step)
        }
        if abs(p.rootD.x) > 0.004 || abs(p.rootD.y) > 0.004 || abs(p.dyaw) > 0.004 { p.inPlace = false }
        p.peak *= max(0.6, min(1, c.st / 0.45))
        return (p, accent)
    }
}

/// A named dance: a fixed sequence of moves, 32 beats.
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
        EarsChoreo(id: 0, name: "Side Slide",    moves: [.sideStep, .grapevine, .shimmy, .grapevine, .sideStep, .bounce]),         // 4+8+4+8+4+4
        EarsChoreo(id: 1, name: "Bounce Party",  moves: [.bounce, .clapPoint, .wave, .bounce, .clapPoint]),                        // 4+8+8+4+8
        EarsChoreo(id: 2, name: "Turn Around",   moves: [.forwardBack, .spin, .kickTap, .shimmy, .sideStep]),                    // 8+8+8+4+4
        EarsChoreo(id: 3, name: "Disco Kicks",   moves: [.kickTap, .clapPoint, .grapevine, .kickTap]),                             // 8+8+8+8
        EarsChoreo(id: 4, name: "Face Off",      moves: [.hopTurn, .shimmy, .wave, .hopTurn, .sideStep]),                        // 8+4+8+8+4
        EarsChoreo(id: 5, name: "Wiggle Wave",   moves: [.shimmy, .wave, .forwardBack, .sideStep, .shimmy, .bounce]),              // 4+8+8+4+4+4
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
