//
//  VolleySim.swift
//  The rules and the ball of Jelly Volleyball (v2) as one pure model (no bodies, no screen): a big floaty beach ball (slow gravity, gentle drag) that flies in x, y AND z
//  (the court has depth now), four players (the human's team of two, two visitors), rally scoring to 3 (no win-by-2), the real three-touch structure (BUMP, SET,
//  SPIKE, a fourth touch is a fault), the timing ring and its Perfect window, the combo, the body block, control switching (double-tap, auto-switch), the computer
//  players' decisions (smart teammate, tiered opponents). 
//
//  The sim never moves a body. Each step the glue gives it where the bodies ARE (x, z, lift, the surface points of the soft body) and takes back EVENTS to put on them:
//  jump / spike / dive / block for a body to perform, `contact` when the ball met a body (the glue dents the soft body there), points and the rest.
//  The ball bounces off the bodies' real soft surfaces; what it does after a hit (where it is sent) is decided here from the kind of hit (the touch count and the move),
//  its timing quality and the hitter's stats. Every hit is still a body move: belly or head bump, belly-flop spike, dig dive, body block.
//

import Foundation
import simd

/// What a hit was. The touch count and the body's move decide it: a first touch is a BUMP, a second a SET, a spike is the belly-flop smash, a dig is a dive, a free ball is
/// sent over early, a block is the wall at the net.
nonisolated enum VolleyHit: Equatable, Sendable { case bump, set, spike, dig, serve, free, block }

/// How the tap met the ball: the timing ring.
nonisolated enum VolleyQuality: Equatable, Sendable { case perfect, good, early, late }

nonisolated enum VolleyEvent: Equatable, Sendable {
    case jump(player: Int, dx: Float, dz: Float, apex: Float, block: Bool)
    case spike(player: Int)
    /// The body turns to this heading (radians, 0 = toward the camera, +pi/2 = toward +x) while it jumps for the ball: it faces what it hits.
    case face(player: Int, yaw: Float)
    case dive(player: Int, dir: Float)
    case serveToss(player: Int)
    case contact(player: Int, kind: VolleyHit, quality: VolleyQuality, point: SIMD2<Float>, normal: SIMD2<Float>, speed: Float)
    case bounce(x: Float)
    case net
    case point(team: Int, out: Bool)
    case serveReady(player: Int)
    case cheer(team: Int)
    case matchOver(winner: Int)
    /// Control moved to this player of the human's team (`auto`: the sim did it).
    case switched(to: Int, auto: Bool)
    /// A computer teammate is calling for the ball ("!" and a chirp).
    case call(player: Int)
    /// Floating text: tone 0 nice, 1 perfect, 2 weak, 3 big.
    case feedback(text: String, tone: Int)
    case combo(team: Int)
    /// A match-point spike: the slow-motion beat.
    case slowMo
    case touchCount(team: Int, count: Int)
    case fault(team: Int)
    /// The human's tap was graded Perfect: a tick and a haptic.
    case perfectTap(player: Int)
}

nonisolated enum VolleyAct: Equatable, Sendable { case stand, jump, spike, dive, block }

/// What a computer player means to do with its next hit.
nonisolated enum VolleyPlan: Equatable, Sendable { case auto, free, tip }

/// Where and when the ball will meet a body that has begun a move (jump / spike / dive / block): the plumbing every hit animation reads. Predicted from the sim's own ball state each step
/// (`VolleySim.predictContact`), handed to the body by the glue, counted down by the body every step. Nothing in the sim's rules reads it.
nonisolated struct VolleyContactPlan: Equatable, Sendable {
    var kind: VolleyAct
    /// What `contact` will call the hit (bump / set / dig / free ...), filled for a standing body's plan; nil for the moves that carry their own name (spike, block, dive).
    var hit: VolleyHit? = nil
    /// Court seconds until the contact (counted down every step; 0 = now).
    var eta: Float
    /// The ball's centre (x, y, z) at the contact, and its velocity then (x, y, vz).
    var point: SIMD3<Float>
    var ballVel: SIMD3<Float>
    /// False: no contact was predicted inside the horizon (`eta` / `point` are then the closest approach, for a swing that still has to look like a swing).
    var predicted: Bool
    /// The prediction used the spike reach zone (a leaning belly's generous sphere) rather than the crown.
    var zone: Bool
    /// The first eta this move was given (to compare with when the hit really came).
    var eta0: Float
}

nonisolated struct VolleyPlayer: Sendable {
    var team: Int
    var human: Bool
    var stats: VolleyStats
    /// 0...1 how well the computer plays.
    var skill: Float
    var x: Float
    var z: Float = 0
    /// Height of the body's centre above its resting height (0 on the sand), the crown's height, and the real soft-body surface in the x/y plane.
    var lift: Float = 0
    var top: Float = VolleyTuning.bodyTop
    var samples: [SIMD2<Float>] = []
    var grounded = true
    /// What the body is doing (the sim sets it when it commands a move; the glue says when the body is done).
    var act: VolleyAct = .stand
    var actT: Float = 0
    /// Seconds since the move began (kept running through the jump -> spike hand-over, which restarts `actT`); 0 while standing.
    var moveT: Float = 0
    var wantX: Float
    /// Measuring aid: the wish as the AI set it, before the court walls and the keep-apart rule.
    var rawX: Float = 0, rawZ: Float = 0
    var wantZ: Float = 0
    var cooldown: Float = 0
    var wait: Float = 0
    var hits = 0
    var vx: Float = 0, vz: Float = 0
    /// This jump leans into a spike once it is airborne.
    var spikePlanned = false
    var plan: VolleyPlan = .auto
    var aim: SIMD2<Float>?
    var aimT: Float = -9
    var tapQ: VolleyQuality = .good
    var tapT: Float = -9
    var calledSerial = -1
    /// The computer's misjudgement of this ball's landing (sideways, metres), rolled once per touch.
    var readSerial = -1
    var readErr: Float = 0
    var lastX: Float = 0, lastZ: Float = 0
    /// The off-ball spot held for a while (VolleyTuning.holdSecs): where, since when, for which situation, and the screen side of the partner / taker it was chosen on (-1 / 1, 0 = none yet).
    var holdX: Float = 0, holdZ: Float = 0, holdT: Float = -9
    var holdKey = -1
    var gapSide: Float = 0
    /// The top of the head (or of the hat on it) in the world: x, y, z. nil until the glue says (then the crown is taken as (x, top, z)).
    var crown: SIMD3<Float>?
    /// Where the body is facing now (radians, as the body reports it); nil until the glue says (then the rest heading, 3/4 toward the camera and the net).
    var yaw: Float?
    /// Where he is told to look (radians): at the ball while it is his to play; nil = the rest heading. The body turns to it on the ground and in the air.
    var faceGoal: Float?
    var crownPoint: SIMD3<Float> { crown ?? SIMD3(x, top, z) }
}

nonisolated struct VolleyBall: Sendable {
    var pos = SIMD2<Float>(0, 3)
    var vel = SIMD2<Float>(0, 0)
    var spin: Float = 0
    var z: Float = 0
    var vz: Float = 0
}

/// Where the ball will land, when the controlled player's tap would be ideal, and the Perfect window: the timing ring and its marker.
nonisolated struct VolleyRing: Equatable, Sendable {
    var x: Float, z: Float
    /// Seconds until the ball is at the hit height, the ideal lead for a tap, and the Perfect half window.
    var tau: Float, lead: Float, perfect: Float, good: Float
    var dig: Bool
}

nonisolated struct VolleyTiming: Sendable { var tau: Float, lead: Float, dig: Bool, x: Float, z: Float }

nonisolated enum VolleyPhase: Equatable, Sendable { case intro, serveWait, rally, pointPause, over }
nonisolated enum VolleyMode: Equatable, Sendable { case match(VolleyTier) }

nonisolated struct VolleyRng: Sendable {
    var s: UInt64
    init(_ seed: UInt64) { s = seed &* 0x9E3779B97F4A7C15 | 1 }
    mutating func next() -> Float {
        s ^= s << 13; s ^= s >> 7; s ^= s << 17
        return Float(s >> 40) / Float(1 << 24)
    }
    mutating func range(_ a: Float, _ b: Float) -> Float { a + (b - a) * next() }
}

/// How the computer team of a tier plays (the human's AI teammate plays like a Reef team).
nonisolated struct VolleyAIParams: Sendable {
    var attack: Float      // chance of a spike (not a free ball) on the third touch
    var set: Float         // chance of a proper set (not a free ball over) on the second touch
    var perfect: Float     // chance a hit is Perfect
    var block: Float       // chance to put up a block against a set
    var tip: Float         // chance an attack is a soft tip over the block
    var read: Float        // how well it aims away from the people it plays
    var react: Float       // seconds before it starts running
    /// 2026-11-17 (the owner: "make the computer a little less competitive especially in the beginning levels"): the early levels play like friendly visitors.
    /// `mishit` the chance a hit of theirs is an honest mistake (a serve or return into the net or past the line, a pass the partner cannot reach); `easy` the chance a return
    /// is aimed at the nearer of your Jelmiko (easy to reach) instead of the emptiest spot; `loft` seconds added to every flight (higher and softer); `slip` how far (u) they
    /// misjudge where the ball lands (nil: the old `1 - read`); `smash` whether they spike at all; `reactSpread` the random extra of the reaction time.
    var mishit: Float = 0
    var easy: Float = 0
    var loft: Float = 0
    var slip: Float? = nil
    var smash = true
    var reactSpread: Float = 0
    /// Spike flight time multiplier (below 1: faster, harder to dig).
    var spikeFast: Float = 1
    /// Serve flight time multiplier (below 1: a quicker serve).
    var serveFast: Float = 1
    /// Settles who takes the ball once per touch and keeps to it.
    var sticky = false
    /// How well the team notices that the human keeps putting the ball in the same part of the court (2026-11-24: 'I won every set the same way'): 0 never, 1 always. Once two
    /// hits in a row went to the same ninth of the court, one defender waits there and neither loses time reacting or misjudging it.
    var adapt: Float = 0
    static func tierBase(_ t: VolleyTier) -> VolleyAIParams {
        if VolleyTuning.old { return oldTier(t) }
        if !VolleyTuning.hard { return installTenT(t) }
        // 2026-11-24 (the owner: "slightly increase difficulty of volleyball opponents ... I won every set the same way"): the numbers after the harness round (VolleyHarness bots, 40 to 100
        // matches a cell): the visitors make fewer honest mistakes, start running sooner, smash a little faster and notice a placement the player keeps using (`adapt`).
        switch t {
        case .sandcastle: return VolleyAIParams(attack: 0, set: 0.30, perfect: 0.02, block: 0, tip: 0, read: 0.0, react: 0.90, mishit: 0.50, easy: 0.60, loft: 0.40, slip: 1.8, smash: false, reactSpread: 0.25, adapt: 0)
        case .shore: return VolleyAIParams(attack: 0.40, set: 0.80, perfect: 0.18, block: 0.20, tip: 0, read: 0.25, react: 0.40, mishit: 0.25, easy: 0.40, loft: 0.20, slip: 1.0, smash: true, reactSpread: 0.10, adapt: 0.5)
        case .reef: return VolleyAIParams(attack: 0.90, set: 0.95, perfect: 0.55, block: 0.35, tip: 0.10, read: 0.75, react: 0.06, mishit: 0.02, easy: 0.10, loft: 0.05, slip: 0.30, smash: true, reactSpread: 0.08, sticky: true, adapt: 1.0)
        case .tidal: return VolleyAIParams(attack: 0.97, set: 1.0, perfect: 0.65, block: 0.45, tip: 0.30, read: 1.0, react: 0.04, mishit: 0.02, easy: 0, loft: 0, slip: 0.05, smash: true, reactSpread: 0.03, serveFast: 0.55, sticky: true, adapt: 1)
        }
    }
    /// The computer team as installed on the phone at 10t (`-VolleyHard 0`).
    static func installTenT(_ t: VolleyTier) -> VolleyAIParams { installTenTBase(t) }
    #if STANDALONE
    static let tuneEnv: String? = ProcessInfo.processInfo.environment["TUNE"]
    /// Tuning loop (stand-alone runner only): TUNE="sandcastle:react=0.8,slip=1.6;shore:easy=0.6" overrides numbers of whichever table is live.
    static func tuned(_ base: VolleyAIParams, _ t: VolleyTier) -> VolleyAIParams {
        var r = base
        guard let v = tuneEnv else { return r }
        for part in v.split(separator: ";") {
            let a = part.split(separator: ":"); guard a.count == 2, a[0] == t.rawValue else { continue }
            for kv in a[1].split(separator: ",") {
                let b = kv.split(separator: "="); guard b.count == 2, let f = Float(b[1]) else { continue }
                switch b[0] { case "react": r.react = f; case "slip": r.slip = f; case "easy": r.easy = f; case "loft": r.loft = f; case "mishit": r.mishit = f; case "spread": r.reactSpread = f; case "perfect": r.perfect = f; case "set": r.set = f; case "sf": r.spikeFast = f; case "serveFast": r.serveFast = f; case "attack": r.attack = f; case "block": r.block = f; case "tip": r.tip = f; case "read": r.read = f; case "adapt": r.adapt = f; default: break }
            }
        }
        return r
    }
    static func tier(_ t: VolleyTier) -> VolleyAIParams { tuned(tierBase(t), t) }
    #else
    static func tier(_ t: VolleyTier) -> VolleyAIParams { tierBase(t) }
    #endif
    static func installTenTBase(_ t: VolleyTier) -> VolleyAIParams {
        switch t {
        case .sandcastle: return VolleyAIParams(attack: 0, set: 0.30, perfect: 0.02, block: 0, tip: 0, read: 0.0, react: 1.40, mishit: 0.75, easy: 0.90, loft: 0.55, slip: 2.80, smash: false, reactSpread: 0.25)
        case .shore: return VolleyAIParams(attack: 0.80, set: 0.70, perfect: 0.12, block: 0.25, tip: 0, read: 0.40, react: 0.55, mishit: 0.27, easy: 0.30, loft: 0.15, slip: 1.10, smash: true, reactSpread: 0.15)
        case .reef: return VolleyAIParams(attack: 0.80, set: 0.95, perfect: 0.30, block: 0.40, tip: 0.10, read: 0.70, react: 0.30, mishit: 0.10, easy: 0.10, loft: 0.05, slip: 0.70, smash: true, reactSpread: 0.08, sticky: true)
        case .tidal: return VolleyAIParams(attack: 0.92, set: 1.0, perfect: 0.35, block: 0.45, tip: 0.30, read: 1.0, react: 0.10, mishit: 0.08, easy: 0, loft: 0, slip: 0.05, smash: true, reactSpread: 0.03, spikeFast: 0.8, serveFast: 0.55, sticky: true)
        }
    }
    /// The play before 2026-11-17 (`-VolleyOld 1`).
    static func oldTier(_ t: VolleyTier) -> VolleyAIParams {
        switch t {
        case .sandcastle: return VolleyAIParams(attack: 0.08, set: 0.30, perfect: 0.04, block: 0, tip: 0, read: 0.0, react: 0.42)
        case .shore: return VolleyAIParams(attack: 0.45, set: 0.75, perfect: 0.18, block: 0.35, tip: 0, read: 0.25, react: 0.28)
        case .reef: return VolleyAIParams(attack: 0.90, set: 0.98, perfect: 0.38, block: 0.65, tip: 0.10, read: 0.75, react: 0.16)
        case .tidal: return VolleyAIParams(attack: 0.95, set: 1.0, perfect: 0.62, block: 0.85, tip: 0.35, read: 1.0, react: 0.08)
        }
    }
    static let teammate = VolleyAIParams(attack: 0.88, set: 1.0, perfect: 0.30, block: 0.55, tip: 0.05, read: 0.6, react: 0.10)
}

nonisolated enum FlightCap {
    static var passScale: Float = {
        #if STANDALONE
        if let v = ProcessInfo.processInfo.environment["PASSSCALE"], let f = Float(v) { return f }
        #endif
        return 1.0
    }()
    static var maxSmash: Float = {
        #if STANDALONE
        if let v = ProcessInfo.processInfo.environment["MAXSMASH"], let f = Float(v) { return f }
        #endif
        return 2.0
    }()
}

nonisolated struct VolleySim: Sendable {
    typealias T = VolleyTuning
    let mode: VolleyMode
    private(set) var players: [VolleyPlayer] = []
    private(set) var ball = VolleyBall()
    var phase: VolleyPhase = .intro
    var score = [0, 0]
    private(set) var server = 0                 // team serving
    private(set) var serverIndex = 0            // the player who serves
    private var serveRot = [0, 0]
    private(set) var lastHit = -1               // player index
    private(set) var touches = [0, 0]
    private(set) var clock: Float = 0
    /// How many times the human actually played: Hit taps, fresh stick pushes and manual switches. An idle (AFK) player stays near 0.
    private(set) var humanInputs = 0
    private(set) var phaseT: Float = 0
    var winner: Int?
    private(set) var events: [VolleyEvent] = []
    var rng: VolleyRng
    /// Accessibility: a slower ball, one-button play (the sim walks him under the ball and switches control), hits at Good timing for him, a wider Perfect window.
    var ballSpeedScale: Float = 1
    var autoMove = false
    var autoJump = false
    var wideWindow = false
    /// When the ball crosses to your side, control jumps to the nearer teammate (a double-tap holds it for 2 s).
    var autoSwitch = true
    /// The last point's story (for the cards and announcements).
    private(set) var lastPointTeam = -1
    private(set) var rallyHits = 0
    private(set) var longestRally = 0

    // control
    private(set) var controlled = 0
    private(set) var stick = SIMD2<Float>.zero
    private var lastManualSwitch: Float = -9
    // touches, timing, combo
    private(set) var possession = -1
    private(set) var touchLog: [VolleyQuality] = []
    private(set) var chain = [0, 0]
    private(set) var touchSerial = 0
    private(set) var ring: VolleyRing?
    private(set) var serveMeter: Float?
    private var servePending = false
    private(set) var fxSerial = 0
    private(set) var fxText = ""
    private(set) var fxTone = 0
    private var blockWanted = [false, false]
    private var desigSerial = [-1, -1], desigFor = [0, 0]
    /// This step, per team: who is to take the ball (-1 = the ball is with the others). The glue tells his body (`BlobBrain.volley.taking`): his steps may close on his partner and never overshoot his spot.
    private(set) var taker = [-1, -1]
    /// The serve ball: it rests ON the server's head (`restT` = seconds since it settled there, for the little settle wobble) and, after a point, travels to the next server's head by a short arc (`carry`).
    private(set) var restT: Float = 0
    private var carried = false
    private(set) var carry: (from: SIMD3<Float>, t: Float, dur: Float)?
    /// The ball sits on the server's head right now (not travelling, not in play).
    var ballOnHead: Bool { !VolleyTuning.old && (phase == .intro || phase == .serveWait) && carry == nil }
    static let carryLead: Float = 1.0, carryDur: Float = 0.85
    private var crossedFor = -1
    /// The player whose hit the ball is still leaving: it bounces off his body (no touch) until it has cleared it (a spiker never hits his own slow ball again: no fourth-touch faults).
    private var guardPlayer = -1
    /// The computer team misses reading a smash of the player's until this clock (see `digMiss`): it cannot start running for the ball.
    private var blindUntil: Float = -1
    /// A short ball the computer has read (where it is going, and until when): its nearer player goes in at once.
    private var shortRead: (spot: SIMD2<Float>, until: Float)?
    /// Measuring aids: how many balls rolled off a back turned to them, and where (x, y, z) the ball was when the last touch began.
    private(set) var turnedAway = 0
    /// Measuring aid (`-VolleyHitLog`): every roll-off (the ball met a body that was not to take it: behind his back, or the body it was just hit off), counted, with who and why. Nothing reads it.
    private(set) var rollSerial = 0, lastRollPlayer = -1, lastRollWhy = "", lastRollBall = SIMD3<Float>.zero
    /// Measuring aid: smashes played and how many fell back to a lob, per team.
    private(set) var smashCount = [0, 0], smashLobbed = [0, 0]
    private(set) var contactBall = SIMD3<Float>.zero, contactVel = SIMD3<Float>.zero          // (the ball's position and velocity at the touch, before it is struck: measuring aid)
    /// Measuring aid (`-VolleyHitLog`): the last hit was resolved by the spike reach zone, not by a body sample.
    private(set) var lastHitZone = false
    /// Measuring aid: `-VolleyZoneOld 1` (simulator only) restores the zone's old rule (fire the step the ball enters it, place from the zone centre) for before / after runs in one build.
    #if targetEnvironment(simulator)
    nonisolated(unsafe) static let zoneMode: Int = { if UserDefaults.standard.bool(forKey: "VolleyZoneOld") { return 1 }; return Int(ProcessInfo.processInfo.environment["VOLLEY_ZONE_MODE"] ?? "") ?? 0 }()          // 0 new, 1 all old, 2 old timing + new placing, 3 new timing + old placing
    #else
    static let zoneMode = 0
    #endif
    static var zoneOld: Bool { zoneMode == 1 || VolleyTuning.old }
    static var zoneOldTiming: Bool { zoneMode == 1 || zoneMode == 2 || VolleyTuning.old }
    static var zoneOldPlacing: Bool { zoneMode == 1 || zoneMode == 3 || VolleyTuning.old }
    /// The last ball step's length (ball time) and court time: `contact` looks one step ahead for a spike's closest approach.
    /// Where each body's spike zone first caught the ball (the zone's centre and the ball, x / y): the launch of a spike is solved from this, as when the zone fired on entry.
    private var zoneEntry: [SIMD4<Float>?] = [nil, nil, nil, nil]
    private var stepH: Float = 1.0 / 60, stepDt: Float = 1.0 / 60

    /// Measuring aid for the plan's cost: how many point-to-point distance tests the planners made (`planTests`), and `-` simulator only - `planPrune = false` restores the unpruned scan for a before / after.
    nonisolated(unsafe) static var planPrune = true
    nonisolated(unsafe) static var planTests = 0

    /// One ball flight, in court steps of 1/60 s, shared by every body's plan of a sim step: `states[k]` is the ball `k` steps from now, moved exactly as `stepBall` moves it (gravity, drag, the
    /// Slow Ball scale). It ends at the first state at or below the sand (that state is included: `stepBall` runs `contact` on it first) or the first one inside the net (a ball that meets the net
    /// is thrown back by `stepBall`; nothing after it is predicted).
    struct BallFlight {
        var states: [VolleyBall] = []
        /// The ball's real speed per court second is `vel * speedScale` (the stored velocities are per ball-time second).
        var speedScale: Float = 1
    }
    func ballFlight(horizon: Float = 0.6) -> BallFlight {
        let dt: Float = 1.0 / 60, h = dt * ballSpeedScale
        var f = BallFlight(speedScale: ballSpeedScale)
        var b = ball
        f.states.reserveCapacity(Int(horizon / dt) + 2)
        var t: Float = 0
        while t <= horizon {
            f.states.append(b)
            if b.pos.y <= T.ballR { break }
            if abs(b.pos.x) < T.ballR, abs(b.z) < T.netDepth, b.pos.y < T.netTop + T.ballR * 0.5, t > 0 { break }
            b.vel.y -= T.gravity * h
            b.vel.x *= max(0, 1 - T.drag * h)
            b.vz *= max(0, 1 - T.drag * h)
            b.vel.y *= max(0, 1 - 0.5 * T.drag * h)
            b.pos += b.vel * h
            b.z += b.vz * h
            t += dt
        }
        return f
    }

    /// The contact plan of player `i`: the flight (the ball's path, `ballFlight()`, built once a step for every body; nil builds its own) tested against the part of the body that will take the ball,
    /// up to `horizon` seconds. The head's path is the jump's parabola (apex / air time from his stats) over his own side; a spike's reach is the generous zone of `contact`, and a spike FIRES where
    /// `contact` fires it: at the ball's closest approach to the body (or on surface contact), not when the ball enters the zone. A body standing still has a plan only if a hit is coming.
    /// With no meeting inside the horizon a moving body's plan carries the closest approach and `predicted == false`. `ballVel` is in real metres per second.
    func predictContact(_ i: Int, horizon: Float = 0.6, flight: BallFlight? = nil) -> VolleyContactPlan? {
        guard phase == .rally, players.indices.contains(i) else { return nil }
        let fl = flight ?? ballFlight(horizon: horizon)
        if players[i].act == .stand { return predictStandingContact(i, horizon: horizon, flight: fl) }
        let p = players[i]
        let side = Self.side(p.team), net = -side
        let dt: Float = 1.0 / 60
        let apex = T.apex(hops: p.stats.hops) * (p.act == .block ? 1.05 : 1), air = T.airTime(apex: apex)
        let zone = p.act == .spike || p.spikePlanned
        var best: (d: Float, k: Int)? = nil
        let pad = T.ballR + T.contactPad(timing: p.stats.timing)
        func topAt(_ t: Float) -> Float {
            let age = p.moveT + t - T.crouch
            let u = min(1, max(0, age / air))
            return T.bodyTop + (age > 0 && age < air ? apex * 4 * u * (1 - u) : 0)
        }
        // (a spike's hit counts as a spike only after 0.06 s of the lean, and the zone ends at 0.55 s; a planned spike's lean starts at crouch + 0.10 s)
        func liveAt(_ t: Float) -> Bool { p.act == .spike ? (p.actT + t > 0.06 && p.actT + t < 0.55) : (p.spikePlanned ? p.moveT + t > T.crouch + 0.16 : true) }
        func plan(_ k: Int, predicted: Bool) -> VolleyContactPlan {
            let b = fl.states[k]
            return VolleyContactPlan(kind: p.act, eta: Float(k) * dt, point: SIMD3(b.pos.x, b.pos.y, b.z), ballVel: SIMD3(b.vel.x, b.vel.y, b.vz) * fl.speedScale, predicted: predicted, zone: zone, eta0: Float(k) * dt)
        }
        let last = min(fl.states.count - 1, Int(horizon / dt))
        for k in 0...max(0, last) {
            let t = Float(k) * dt, b = fl.states[k]
            let top = topAt(t)
            let s: SIMD2<Float>, r: Float
            switch p.act {
            case .dive: s = SIMD2(p.x, 0.45); r = 1.3          // (measured: a dive is hit a median 0.1 s before the ball is 1.1 m from his centre, 1.2 to 1.5 m at the hit)
            case .spike: s = SIMD2(p.x + net * 0.5, top - 0.15); r = 0.78
            default:
                if zone { s = SIMD2(p.x + net * 0.5, top - 0.15); r = 0.78 } else { s = SIMD2(p.x, top - 0.1); r = T.ballR + T.contactPad(timing: p.stats.timing) + 0.1 }
            }
            let live = liveAt(t), zOK = abs(b.z - p.z) < T.zReach
            var d = simd_length(b.pos - s)
            let crown = SIMD2(p.x, top - 0.05)
            if zone {          // (a ball over the crown meets the head's own samples as soon as it is in their reach, no later than the zone: the first of the two is the contact)
                d = min(d, simd_length(b.pos - crown) - (pad - 0.78))
            }
            if live, d < (best?.d ?? .infinity) { best = (d, k) }
            if live, zOK, d < r {
                var fire = true
                if zone, !Self.zoneOldTiming, simd_length(b.pos - crown) >= pad, k < fl.states.count - 1 {
                    // in the zone, not yet touching: the sim fires at the closest approach to the body (see `contact`), a step before the ball leaves the zone, or at the window's end
                    let nb = fl.states[k + 1], tn = t + dt, topN = topAt(tn)
                    let sN = SIMD2(p.x + net * 0.5, topN - 0.15)
                    fire = (simd_length(nb.pos - sN) >= r - Self.zoneEdge && simd_length(nb.pos - sN) > simd_length(b.pos - s)) || !liveAt(tn) || simd_length(nb.pos - SIMD2(p.x, topN - 0.05)) >= simd_length(b.pos - crown)
                }
                if fire { return plan(k, predicted: true) }
            }
        }
        guard let bk = best?.k else { return plan(0, predicted: false) }
        return plan(bk, predicted: false)
    }

    /// How far inside the zone's edge the delayed zone hit is forced (m): the body moves a little between a step and the next, so a ball this close to leaving is hit now (see `contact`).
    static let zoneEdge: Float = 0.08
    /// Measuring knobs for the smash (simulator only, see `VolleyKnob`): the spike's flight time scale, the clearance over the net tape, the launch from the placed point, the computer defenders' decision time against a smash.
    static let spikeTFK: Float = VolleyKnob.value("SpikeTF") ?? 1          // (the smash's own flight time is 0.6 of the old rule's; the net-clearance loop below slows it as far as the geometry needs)
    static let spikeNeedK: Float = VolleyKnob.value("SpikeNeed") ?? 0.14
    static let spikePlacedK: Float = VolleyKnob.value("SpikePlaced") ?? 1          // (1 = the launch is solved from the point the ball is really placed at)
    static let spikeMinTFK: Float = VolleyKnob.value("SpikeMinTF") ?? 0          // (a smash never lands sooner than this, s: a ready defender still has a ball to dig)
    static let spikeReactK: Float = VolleyKnob.value("SpikeReact") ?? 1          // (> 1 = defenders decide sooner)

    /// A body that stands still gets a plan only when the ball, on its current flight, WILL be counted as a hit on it by `contact` (the same sample reach, depth, facing and cooldown tests, the kind
    /// `contact` will give it); nil when none is coming inside `horizon`. Nothing here changes whether or when the sim counts that hit. The body is taken as it stands now (a body walking to a spot
    /// moves under the plan: it is re-made every step). A cheap box around the body is tested first, so the samples are scanned only for the few steps the ball is near him.
    private func predictStandingContact(_ i: Int, horizon: Float, flight: BallFlight) -> VolleyContactPlan? {
        let p = players[i]
        guard p.cooldown <= 0, !p.samples.isEmpty, !(i == guardPlayer && lastKind != .block) else { return nil }
        let dt: Float = 1.0 / 60
        let R = T.ballR + T.contactPad(timing: p.stats.timing) * (isHuman(i) ? 1 : 0.6)
        var lo = SIMD2<Float>(repeating: .infinity), hi = SIMD2<Float>(repeating: -.infinity)
        if Self.planPrune { for s in p.samples { lo = simd_min(lo, s); hi = simd_max(hi, s) } } else { lo = SIMD2(-1e9, -1e9); hi = SIMD2(1e9, 1e9) }
        let last = min(flight.states.count - 1, Int(horizon / dt))
        for k in 0...max(0, last) {
            let b = flight.states[k]
            if lastHit < 0, i == serverIndex, phaseT + Float(k) * dt < 0.3 { continue }          // (the toss pops off the server's own crown: no touch, see `contact`)
            guard abs(b.z - p.z) < T.zReach, b.pos.x > lo.x - R, b.pos.x < hi.x + R, b.pos.y > lo.y - R, b.pos.y < hi.y + R else { continue }
            var sum = SIMD2<Float>.zero, n: Float = 0
            let r2 = R * R
            for s in p.samples { let d = s - b.pos; Self.planTests += 1; if d.x * d.x + d.y * d.y < r2 { sum += s; n += 1 } }
            if n > 0 {
                if T.facing, !ballInFront(i, at: SIMD2(b.pos.x, b.z)) { return nil }          // (behind his back: it rolls off him, no touch)
                let c = sum / n
                let rel = c.y - (T.bodyTop * 0.5 + p.lift)
                var kind: VolleyHit = rel > -0.1 ? contextual(i, before: touches[p.team], human: isHuman(i)) : .dig
                if kind == .dig, touches[p.team] >= T.maxTouches - 1 { kind = .free }
                if lastHit < 0 && i == serverIndex { kind = .serve }
                return VolleyContactPlan(kind: .stand, hit: kind, eta: Float(k) * dt, point: SIMD3(b.pos.x, b.pos.y, b.z), ballVel: SIMD3(b.vel.x, b.vel.y, b.vz) * flight.speedScale, predicted: true, zone: false, eta0: Float(k) * dt)
            }
        }
        return nil
    }
    /// The ninths of the computer's court the human team's last shots were sent to (see `VolleyAIParams.adapt`), and the last outgoing target.
    private var humanCells: [Int] = []
    private var lastTgt = SIMD2<Float>.zero
    /// Where the last shot was finally aimed (after the aim scatter and the net clearance): a test aid.
    private(set) var solvedTarget = SIMD2<Float>.zero
    /// Measuring aid: the flight time the last shot was solved with (after the net-clearance loop) and the base time before it.
    private(set) var solvedTF: Float = 0, baseTF: Float = 0
    private(set) var lastKind: VolleyHit = .bump
    private(set) var comboFlash: Float = 0
    /// Measuring aid (VolleyLedger.swift): how the points end. Only filled while `VolleyLedger.on`; reads the sim, never changes it.
    var led = VolleyLedgerState()
    /// Measuring aid: the last shot's `mishit` roll came up (a deliberate miss).
    private(set) var shotMishit = false

    var tier: VolleyTier? { if case .match(let t) = mode { return t }; return nil }
    var human: Int { controlled }
    static func side(_ team: Int) -> Float { team == 0 ? -1 : 1 }
    func isHuman(_ i: Int) -> Bool { players.indices.contains(i) && i == controlled && players[i].team == 0 }

    init(mode: VolleyMode, mine: [VolleyStats], seed: UInt64, firstServe: Int = 0) {
        self.mode = mode
        rng = VolleyRng(seed)
        switch mode {
        case .match(let tier):
            let opp = VolleyStats.team(tier)
            let m0 = mine.first ?? VolleyStats(), m1 = mine.count > 1 ? mine[1] : VolleyStats.team(tier.below ?? .sandcastle)
            let skills: [Float] = [1, 0.75, tier.skill, max(0, tier.skill - 0.05)]
            let st = [m0, m1, opp, VolleyStats.avg(opp, VolleyStats.team(tier.below ?? tier))]
            for i in 0..<4 {
                players.append(VolleyPlayer(team: i / 2, human: i == 0, stats: st[i], skill: skills[i], x: T.startX[i], z: T.startZ[i], wantX: T.startX[i], wantZ: T.startZ[i]))
            }
            server = firstServe
        }
        serverIndex = server * 2
        if players.indices.contains(serverIndex) {          // (the first frames, under the fade: the ball is already on the first server's head)
            let c = players[serverIndex].crownPoint
            ball.pos = SIMD2(c.x, c.y + T.ballR); ball.z = c.z
        }
    }

    /// Runs a ledger hook with the state moved out of the sim (no overlapping access) and the sim read-only.
    private mutating func ledgerDo(_ f: (inout VolleyLedgerState, VolleySim) -> Void) {
        var l = VolleyLedgerState(); swap(&l, &led); f(&l, self); swap(&l, &led)
    }

    mutating func takeEvents() -> [VolleyEvent] { let e = events; events.removeAll(keepingCapacity: true); return e }
    var servingPlayer: Int { serverIndex }
    var waitingToServe: Bool { phase == .serveWait }
    /// The server stands outside the court past his own back line (the only place a serve may start).
    var serverBehindLine: Bool { players.indices.contains(serverIndex) && abs(players[serverIndex].x) >= T.serveBehind }
    /// The serve may start: the whole body is behind the line, or he has not got there in `serveStallSeconds` (blocked, clamped by something): then it starts at once and the ball is struck from the nearest legal spot behind the line.
    var serverMayToss: Bool { serverBehindLine || (phase == .serveWait && phaseT > (T.old ? 8 : T.serveStallSeconds)) }
    /// A tap by the human server tosses now (what the tap, the button's dimming and the prompt all go by). The old play (`-VolleyOld 1`) is the shipped rule: only from behind the line.
    var tapTosses: Bool { T.old ? serverBehindLine : serverMayToss }
    var humanTeamWon: Bool { winner == 0 }
    /// Enough real input that the match counts as played (an idle loss pays nothing, gives no points and no close-loss credit).
    static let minInputsToCount = 3
    var humanPlayed: Bool { humanInputs >= Self.minInputsToCount }
    var closeLoss: Bool { winner == 1 && score[0] >= score[1] - 1 }          // (lost by one point: at first-to-3 that is 2-3)
    private var params: [VolleyAIParams] { [.teammate, tier.map(VolleyAIParams.tier) ?? .teammate] }

    private mutating func fx(_ text: String, _ tone: Int) {
        fxSerial += 1; fxText = text; fxTone = tone
        events.append(.feedback(text: text, tone: tone))
    }

    // MARK: control

    /// The floating stick: x is toward the screen's right (+x on the court), y toward the camera (+z). Magnitude 0...1.
    mutating func setStick(_ s: SIMD2<Float>) {
        let m = simd_length(s)
        if m > 0.3, simd_length(stick) <= 0.3 { humanInputs += 1 }          // (a fresh push, not a held stick)
        stick = m > 1 ? s / m : s
    }

    /// Double-tap on a Jelbie of the human's team: take control of him.
    mutating func switchTo(_ i: Int, manual: Bool = true) {
        guard players.indices.contains(i), players[i].team == 0, i != controlled else { return }
        controlled = i
        for k in players.indices { players[k].human = (k == i) }
        stick = .zero
        if manual { humanInputs += 1 }
        if manual { lastManualSwitch = clock }
        events.append(.switched(to: i, auto: !manual))
    }

    /// A swipe on the Hit button: where on the other court the next hit is aimed (x: -1 short ... +1 deep, y: -1 far ... +1 near the camera). nil clears it.
    mutating func setAim(_ a: SIMD2<Float>?) {
        guard players.indices.contains(controlled) else { return }
        players[controlled].aim = a
        players[controlled].aimT = clock
    }

    /// The Hit button went down. Serves when it is his serve (a second tap at the top of the toss is the power serve); otherwise it hits, in a way the situation decides.
    /// `lag`: seconds the sim state is behind the touch (positive: the touch came after the last step); the grade is taken at the touch, not at the next step.
    mutating func tap(lag: Float = 0) {
        guard players.indices.contains(controlled) else { return }
        humanInputs += 1
        tapLag = max(-0.1, min(0.1, lag)); defer { tapLag = 0 }
        if phase == .serveWait {
            if serverIndex == controlled, carry == nil, tapTosses { toss(controlled) }
            return
        }
        if phase == .rally, lastHit < 0, serverIndex == controlled, !T.old || servePending {
            // his own serve, until the ball is struck: the first tap after the toss is the serve jump; any other tap (before it is possible, or in the air after it) does nothing, never a spike lean
            if servePending { serveJump(controlled, quality: judge(timing(for: controlled), controlled)) }
            return
        }
        guard phase == .rally else { return }
        if tapDeferred { return }          // (his partner is already up for this ball: the tap leaves it to him, and the button is dimmed meanwhile, see `hitDimmed`)
        action(controlled, ai: false)
    }

    /// His partner is already up for this ball and is the one under it: a tap now would put two players on one ball, so it is left to him. Only a partner who is NOT the last to touch it, is in a real
    /// jump (not a block, not a dive), is still rising and has the ball within that jump's true reach (0.6) counts; in every other case the tap acts.
    var tapDeferred: Bool {
        guard !T.old, phase == .rally, lastHit >= 0, players.indices.contains(controlled), players[controlled].act == .stand,
              let tH = timeToHeight(1.55) ?? timeToHeight(T.ballR), xAfter(tH) * Self.side(players[controlled].team) > -0.35 else { return false }
        let m = controlled ^ 1
        guard players.indices.contains(m), m != lastHit, players[m].team == players[controlled].team, players[m].act == .jump else { return false }
        let pm = players[m]
        guard pm.actT < T.crouch + 0.5 * T.airTime(apex: T.apex(hops: pm.stats.hops)) else { return false }          // (still rising: after the top he is coming down and the ball is not his any more)
        return simd_distance(SIMD2(xAfter(tH), zAfter(tH)), SIMD2(pm.x, pm.z)) < 0.6
    }

    /// The button is dimmed when a tap now would do nothing: the serve button until a tap will toss (`serverMayToss`, the condition the tap uses), and a tap left to his partner.
    var hitDimmed: Bool {
        guard players.indices.contains(controlled) else { return false }
        if phase == .serveWait, serverIndex == controlled { return !tapTosses }
        return tapDeferred
    }

    // MARK: the action: what a tap (or a computer player's decision) does

    private func ballOnMySide(_ team: Int) -> Bool { ball.pos.x * Self.side(team) > 0 }

    /// The opponents have it and are about to attack near the net: a jump here is a block.
    private func blockSituation(_ i: Int) -> Bool {
        let p = players[i], opp = 1 - p.team
        guard !ballOnMySide(p.team) || abs(ball.pos.x) < 0.4, abs(p.x) < 1.85, abs(ball.pos.x) < 2.6, ball.pos.y > 0.9 else { return false }
        if touches[opp] >= 2 { return true }
        return players.contains { $0.team == opp && !$0.grounded && ($0.act == .jump || $0.act == .spike) && abs($0.x) < 2.4 }
    }

    /// Should this jump lean into a spike? The third touch always; any touch at the net with a high ball is an attack.
    private func spikeIntent(_ i: Int, timing tm: VolleyTiming?) -> Bool {
        let p = players[i], t = touches[p.team]
        guard let tm, !tm.dig else { return false }
        // a smash is struck square to the net: only with the ball in front of that heading (a ball that will pass behind him is played, not smashed)
        if T.facing, !ballInFront(i, at: SIMD2(xAfter(tm.tau), zAfter(tm.tau)), yaw: -Self.side(p.team) * .pi / 2) { return false }
        if t >= 2 { return true }
        let nearNet = abs(tm.x) < 1.75
        let highEnough = ball.pos.y > T.netTop + 0.5 || (timeToHeight(T.netTop + 0.8).map { $0 < 2.5 } ?? false)
        return nearNet && highEnough && t >= 1
    }

    /// What the next tap would do, for the button label.
    var hitLabel: String {
        guard players.indices.contains(controlled) else { return "Hit" }
        if T.old {
            // the shipped labels, exactly (the old play is the frozen reference)
            if phase == .serveWait, serverIndex == controlled { return "Toss" }
            if servePending, serverIndex == controlled { return "Serve!" }
            guard phase == .rally else { return "Hit" }
            let p = players[controlled]
            if p.act == .jump, !p.grounded { return "Spike" }
            if blockSituation(controlled) { return "Block" }
            if let tm = timing(for: controlled) {
                if tm.dig, ball.pos.y < 1.4 { return "Dig" }
                if spikeIntent(controlled, timing: tm) { return "Spike" }
                return touches[p.team] == 1 ? "Set" : touches[p.team] >= 2 ? "Send" : "Bump"
            }
            return "Jump"
        }
        if phase == .serveWait, serverIndex == controlled { return "Toss" }          // (the serve label all through the walk to the line: the button is dimmed until a tap will toss, `hitDimmed`)
        if servePending, serverIndex == controlled { return "Serve!" }
        guard phase == .rally else { return "Hit" }
        let p = players[controlled]
        if lastHit < 0, serverIndex == controlled, phase == .rally { return "Hit" }          // (his own serve is on its way: nothing more to press; first, so his serve jump never reads "Spike")
        if p.act == .jump, !p.grounded { return !p.spikePlanned && p.actT > T.crouch + 0.02 ? "Spike" : "Hit" }          // ("Spike" in the air only when a second tap really leans him into one: see `action`)
        if blockSituation(controlled) { return "Block" }
        if let tm = timing(for: controlled) {
            if tm.dig, ball.pos.y < 1.4 { return "Dig" }
            if spikeIntent(controlled, timing: tm) { return "Spike" }
            return touches[p.team] == 1 ? "Set" : touches[p.team] >= 2 ? "Send" : "Bump"
        }
        return "Jump"
    }

    private mutating func action(_ i: Int, ai: Bool) {
        let p = players[i]
        let s = Self.side(p.team)
        if p.act == .jump, !p.grounded {
            // a second tap in the air: lean into the spike right now
            if !p.spikePlanned, p.actT > T.crouch + 0.02 { players[i].spikePlanned = true; players[i].act = .spike; players[i].actT = 0; events.append(.spike(player: i)) }
            return
        }
        guard p.act == .stand else { return }
        let tm = timing(for: i)
        if blockSituation(i) {
            let apex = T.blockApex(hops: p.stats.hops)
            players[i].act = .block; players[i].actT = 0; players[i].spikePlanned = false
            players[i].tapQ = .good; players[i].tapT = clock
            events.append(.jump(player: i, dx: 0, dz: max(-0.5, min(0.5, (p.wantZ - p.z) * 0.9)), apex: apex, block: true))
            return
        }
        let q: VolleyQuality = ai ? rollQuality(i) : judge(tm, i)
        players[i].tapQ = q; players[i].tapT = clock
        if !ai, q == .perfect { events.append(.perfectTap(player: i)) }
        // a low ball is a dig: a dive at it
        let low = ball.pos.y < 1.05 + 0.35 && ball.vel.y < 1.0
        let reach = ball.pos.x - p.x
        if low, abs(reach) > 0.35, abs(reach) < T.diveReach + 0.35, ball.pos.x * s > -0.2, abs(ball.z - p.z) < 0.9, !T.facing || ballInFront(i, at: SIMD2(ball.pos.x, ball.z), yaw: reach > 0 ? .pi / 2 : -.pi / 2) {
            players[i].act = .dive; players[i].actT = 0
            events.append(.dive(player: i, dir: reach > 0 ? 1 : -1))
            return
        }
        let spike = ai ? players[i].plan != .free && players[i].plan != .tip && spikeIntent(i, timing: tm) && aiAttacks(i) : spikeIntent(i, timing: tm)
        players[i].spikePlanned = spike
        if !ai { players[i].plan = (!spike && players[i].aim != nil && clock - players[i].aimT < 1.2) ? .free : .auto }
        let apex = T.apex(hops: p.stats.hops)
        let dx = max(-0.5, min(0.5, (p.wantX - p.x) * 0.9)), dz = max(-0.5, min(0.5, (p.wantZ - p.z) * 0.9))
        players[i].act = .jump; players[i].actT = 0
        if !spike, let y = faceForBall(i, landing: tm.map { SIMD2(xAfter($0.tau), zAfter($0.tau)) }) { events.append(.face(player: i, yaw: y)) }          // (toward where the ball will be when it is at his hitting height)
        events.append(.jump(player: i, dx: dx, dz: dz, apex: apex, block: false))
    }

    /// Does this computer player attack (spike) with its coming third touch?
    private mutating func aiAttacks(_ i: Int) -> Bool { players[i].team == 0 || params[1].smash }

    /// A repeatable 0...1 from two integers (no random-stream draw: the computer's reaction jitter must not shift the match's seed).
    private func unit(_ a: Int, _ b: Int) -> Float {
        var h = UInt64(truncatingIfNeeded: a) &* 0x9E3779B97F4A7C15 ^ UInt64(truncatingIfNeeded: b) &* 0xBF58476D1CE4E5B9
        h ^= h >> 29; h = h &* 0x94D049BB133111EB; h ^= h >> 32
        return Float(h >> 40) / Float(1 << 24)
    }

    // MARK: timing

    func timing(for i: Int) -> VolleyTiming? {
        guard players.indices.contains(i) else { return nil }
        let p = players[i], s = Self.side(p.team)
        guard let tl = timeToHeight(T.ballR) else { return nil }
        let lx = xAfter(tl), lz = zAfter(tl)
        guard lx * s > -0.25 else { return nil }
        let apex = T.apex(hops: p.stats.hops)
        let hitH = T.bodyTop + apex * 0.9 + 0.3
        if let t = timeToHeight(hitH) { return VolleyTiming(tau: t, lead: T.crouch + 0.5 * T.airTime(apex: apex), dig: false, x: lx, z: lz) }
        return VolleyTiming(tau: timeToHeight(0.6) ?? tl, lead: 0.28, dig: true, x: lx, z: lz)
    }

    /// Set while a tap is graded (see `tap(lag:)`).
    private var tapLag: Float = 0
    /// What the player saw was about a frame old by the time the glass showed it: the grade allows for it.
    static let displayLatency: Float = 1.0 / 60

    private func judge(_ tm: VolleyTiming?, _ i: Int) -> VolleyQuality {
        guard let tm, players.indices.contains(i) else { return .good }
        let st = players[i].stats.timing
        let pw = T.perfectWindow(timing: st, wide: wideWindow), gw = T.goodWindow(timing: st, wide: wideWindow)
        let e = tm.tau - tapLag + Self.displayLatency - tm.lead
        if abs(e) <= pw { return .perfect }
        if abs(e) <= gw { return .good }
        return e > 0 ? .early : .late
    }

    private mutating func rollQuality(_ i: Int) -> VolleyQuality {
        var pr = players[i].team == 0 ? params[0].perfect : params[1].perfect
        if T.hard, players[i].team == 1, readsHabit() { pr += 0.25 * params[1].adapt }
        let r = rng.next()
        if r < pr { return .perfect }
        if r < pr + (1 - pr) * 0.8 { return .good }
        return rng.next() < 0.5 ? .early : .late
    }

    // MARK: serve

    private mutating func toss(_ i: Int) {
        guard phase == .serveWait else { return }
        if VolleyTuning.old { ball.vel = SIMD2(0, 2.3) }
        else {
            // the ball pops up off the head. Its flight from the old hover (0.75 above the crown, 2.3 up) is the serve's timing: the pop speed is solved so the ball comes back down
            // to the serve height at the very same moment, whatever height it starts from (a hat raises it).
            let g = T.gravity, p = players[i]
            let hitH = T.bodyTop + T.apex(hops: p.stats.hops) * 0.9 + 0.3
            let y0 = p.top + 0.75
            let tOld = (2.3 + max(2.3 * 2.3 + 2 * g * (y0 - hitH), 0).squareRoot()) / g
            ball.vel = SIMD2(0, (hitH - ball.pos.y + 0.5 * g * tOld * tOld) / tOld)
            carry = nil
        }
        phase = .rally; phaseT = 0
        lastHit = -1; touches = [0, 0]; rallyHits = 0; possession = -1; touchLog = []; chain = [0, 0]; touchSerial += 1
        servePending = true
        if VolleyLedger.on { ledgerDo { $0.begin($1, server: i) } }
        events.append(.serveToss(player: i))
    }

    private mutating func serveJump(_ i: Int, quality q: VolleyQuality) {
        guard servePending, players[i].act == .stand else { return }
        servePending = false
        let p = players[i]
        players[i].act = .jump; players[i].actT = 0; players[i].spikePlanned = false
        players[i].tapQ = q; players[i].tapT = clock
        if isHuman(i), q == .perfect { events.append(.perfectTap(player: i)) }
        events.append(.jump(player: i, dx: Self.side(p.team) * 0.25, dz: 0, apex: T.apex(hops: p.stats.hops), block: false))
    }

    private mutating func startServe() {
        phase = .serveWait; phaseT = 0; carried = false
        serverIndex = server * 2 + serveRot[server]
        touches = [0, 0]; lastHit = -1; possession = -1; touchLog = []; ring = nil; serveMeter = nil; servePending = false; guardPlayer = -1
        events.append(.serveReady(player: serverIndex))
        if serverIndex < players.count {
            players[serverIndex].wait = T.serveWaitAI
            // a human team serves with the server in hand: control moves to him
            if players[serverIndex].team == 0, serverIndex != controlled { switchTo(serverIndex, manual: false) }
        }
    }

    // MARK: step

    mutating func tick(dt: Float) {
        clock += dt; phaseT += dt
        comboFlash = max(0, comboFlash - dt)
        for i in players.indices {
            players[i].cooldown = max(0, players[i].cooldown - dt)
            players[i].actT += dt
            players[i].moveT = players[i].act == .stand ? 0 : players[i].moveT + dt
            if players[i].act != .stand, players[i].actT > 2.5 { players[i].act = .stand; players[i].spikePlanned = false }      // stuck-state guard: no move lasts this long
        }
        if phase != .rally { for i in players.indices { players[i].faceGoal = nil } }          // (nobody keeps staring at a ball that is not in play)
        switch phase {
        case .intro:
            hover(dt: dt)
            runAI(dt: dt)
            if phaseT >= T.introSeconds { startServe() }
        case .serveWait:
            hover(dt: dt)
            if !isHuman(serverIndex), carry == nil, players[serverIndex].wait > 0 {
                players[serverIndex].wait -= dt
                if players[serverIndex].wait <= 0 {
                    if serverMayToss { toss(serverIndex) } else { players[serverIndex].wait = 0.05 }          // (he walks out behind the line first)
                }
            }
            runAI(dt: dt)
        case .rally:
            followServer(dt: dt)
            stepBall(dt: dt)
            // soft-lock guard: a rally that somehow never ends is called for whoever did not touch last
            if phase == .rally, phaseT > 60 { awardPoint(lastHit >= 0 ? 1 - players[lastHit].team : 1 - server, out: false, cause: .softLock); return }
            if phase == .rally {
                updateRing()
                runAI(dt: dt)
                updateFacing()
                fireSpikes()
                serverJump()
                autoSwitchTick()
                if VolleyLedger.on { ledgerDo { $0.track($1) } }
            }
        case .pointPause:
            if carry == nil, VolleyTuning.old || winner != nil || phaseT < T.pointPause - Self.carryLead { restBall(dt: dt) } else { hover(dt: dt, toNext: true) }
            runAI(dt: dt)
            ring = nil; serveMeter = nil
            if phaseT >= T.pointPause {
                if let w = winner { phase = .over; events.append(.matchOver(winner: w)) } else { startServe() }
            }
        case .over:
            ring = nil
            if !VolleyTuning.old { restBall(dt: dt) }          // (the ball always comes to rest on the sand: never left hanging)
        }
    }

    /// volley-serve-r1: a tossed ball that nobody has struck yet stays over its server in DEPTH. The server's body drifts in z after the toss (he is still walking to his wish, the jump and the
    /// partner-keeping nudge him) while the ball kept the depth it was tossed at: on real bodies that left the ball 0.8..1.0 u beside him, past `zReach`, and the serve was never struck (7.5 % of the
    /// computer's serves, the ledger). The toss is thrown straight up from his head; it now follows his depth until the first touch. Old play (`VolleyTuning.old`) is unchanged.
    private mutating func followServer(dt: Float) {
        guard !VolleyTuning.old, lastHit < 0, players.indices.contains(serverIndex) else { return }
        ball.z += (players[serverIndex].z - ball.z) * min(1, 12 * dt)
        ball.vz = 0
    }

    private mutating func restBall(dt: Float) {
        ball.vel.y -= T.gravity * dt
        ball.pos += ball.vel * dt
        ball.z += ball.vz * dt
        ball.vel.x *= 0.99; ball.vz *= 0.99
        if ball.pos.y <= T.ballR { ball.pos.y = T.ballR; ball.vel.y = abs(ball.vel.y) > 0.6 ? abs(ball.vel.y) * 0.45 : 0; ball.vel.x *= 0.85; ball.vz *= 0.85 }
    }

    /// The ball before a serve. Old: hovering above the server. Now: ON the server's crown (skin gap 0, following the head), with a tiny settle wobble; after a point it first travels to the next
    /// server's head by a short arc (`toNext`: it starts from where it lies and is homed on the tracked head every step, so it lands on it with no jump).
    private mutating func hover(dt: Float, toNext: Bool = false) {
        guard players.indices.contains(serverIndex) else { return }
        let p = players[serverIndex]
        if VolleyTuning.old {
            ball.pos = SIMD2(p.x + Self.side(p.team) * 0.1, p.top + 0.75 + 0.06 * sinf(clock * 3))
            ball.z = p.z
            ball.vel = .zero; ball.vz = 0
            return
        }
        let nextIdx = toNext ? server * 2 + serveRot[server] : serverIndex
        guard players.indices.contains(nextIdx) else { return }
        let c = players[nextIdx].crownPoint
        let target = SIMD3(c.x, c.y + T.ballR, c.z)
        if toNext, carry == nil, !carried {
            carry = (SIMD3(ball.pos.x, ball.pos.y, ball.z), 0, Self.carryDur)
        }
        if var k = carry {
            k.t += dt
            let u = min(1, k.t / k.dur)
            let e = u * u * (3 - 2 * u)
            let dist = simd_length(SIMD2(target.x - k.from.x, target.z - k.from.z))
            let h = (0.8 + 0.12 * dist) * 4 * u * (1 - u)
            ball.pos = SIMD2(k.from.x + (target.x - k.from.x) * e, k.from.y + (target.y - k.from.y) * u + h)
            ball.z = k.from.z + (target.z - k.from.z) * e
            ball.vel = .zero; ball.vz = 0
            ball.spin += 3 * dt
            if u >= 1 { carry = nil; carried = true; restT = 0 } else { carry = k }
            return
        }
        restT += dt
        let wob = 0.014 * expf(-restT * 3.5) * 0.5 * (1 - cosf(2 * .pi * 4 * restT))          // (a settle: it only ever rises off the head, never sinks into it)
        ball.pos = SIMD2(target.x, target.y + wob)
        ball.z = target.z
        ball.vel = .zero; ball.vz = 0
    }

    /// Fires the leans: a spike-planned jump tips onto its belly once it is a little way up.
    private mutating func fireSpikes() {
        for i in players.indices where players[i].act == .jump && players[i].spikePlanned && !players[i].grounded && players[i].actT >= T.crouch + 0.10 {
            // he tips onto his belly square to the net only when the ball really is in front of that heading by now (a ball that has drifted behind him is played with the head, facing it)
            if T.facing, !ballInFront(i, at: SIMD2(xAfter(0.25), zAfter(0.25)), yaw: -Self.side(players[i].team) * .pi / 2) { players[i].spikePlanned = false; continue }
            players[i].act = .spike; players[i].actT = 0
            events.append(.spike(player: i))
        }
    }

    /// The server's jump: the human's second tap does it; with no second tap (or for a computer server) it goes at the ideal moment.
    private mutating func serveJumpTick() {}
    private mutating func serverJump() {
        guard servePending, lastHit < 0, players.indices.contains(serverIndex) else { serveMeter = nil; return }
        let i = serverIndex, p = players[i]
        let apex = T.apex(hops: p.stats.hops), lead = T.crouch + 0.5 * T.airTime(apex: apex)
        let hitH = T.bodyTop + apex * 0.9 + 0.3
        guard let t = timeToHeight(hitH) else { serveMeter = nil; return }
        let pw = T.perfectWindow(timing: p.stats.timing, wide: wideWindow)
        if isHuman(i) {
            serveMeter = min(1, max(0, (1 - max(-0.25, min(1, t - lead))) / 1.25))   // 0.8 is exactly the ideal moment (t == lead)
            _ = pw
            if t <= lead - 0.24, p.act == .stand { serveJump(i, quality: .late) }
        } else {
            serveMeter = nil
            if t <= lead + 0.02, p.act == .stand { serveJump(i, quality: rollQuality(i)) }
        }
    }

    var serveSweet: (center: Float, half: Float) {
        guard players.indices.contains(serverIndex) else { return (0.8, 0.05) }
        let pw = T.perfectWindow(timing: players[serverIndex].stats.timing, wide: wideWindow)
        return (0.8, max(0.025, pw / 1.25))      // meter units are seconds / 1.25, the same scale the grade uses
    }

    // MARK: ball

    /// Seconds until the (descending) ball centre reaches height `y`, nil if it never does.
    func timeToHeight(_ y: Float, from b: VolleyBall? = nil) -> Float? {
        let b = b ?? ball
        let g = T.gravity
        // y(t) = y0 + vy t - g t^2 / 2 (drag ignored): the later root, in ball time
        let a = -0.5 * g, bb = b.vel.y, c = b.pos.y - y
        let disc = bb * bb - 4 * a * c
        guard disc >= 0 else { return nil }
        let r = (-bb - disc.squareRoot()) / (2 * a)          // a < 0: this is the later root
        guard r >= 0 else { return nil }
        return r / max(ballSpeedScale, 0.05)
    }

    func xAfter(_ t: Float) -> Float { let tb = t * ballSpeedScale; return ball.pos.x + ball.vel.x * (1 - 0.5 * T.drag * tb) * tb }
    func zAfter(_ t: Float) -> Float { let tb = t * ballSpeedScale; return ball.z + ball.vz * (1 - 0.5 * T.drag * tb) * tb }

    private mutating func stepBall(dt: Float) {
        let h = dt * ballSpeedScale
        stepH = h; stepDt = dt
        let sideBefore = ball.pos.x
        ball.vel.y -= T.gravity * h
        ball.vel.x *= max(0, 1 - T.drag * h)
        ball.vz *= max(0, 1 - T.drag * h)
        ball.vel.y *= max(0, 1 - 0.5 * T.drag * h)
        ball.pos += ball.vel * h
        ball.z += ball.vz * h
        ball.spin += ball.vel.x * 2.2 * h
        let R = T.ballR
        // the net (it runs the width of the court)
        if abs(ball.pos.x) < R, abs(ball.z) < T.netDepth, ball.pos.y < T.netTop + R * 0.5 {
            if ball.pos.y > T.netTop - 0.05 {         // the top tape: a little bounce up
                ball.vel.y = max(ball.vel.y, 0.8 * abs(ball.vel.x) + 0.8)
                if T.hard { ball.vel.x = (ball.vel.x >= 0 ? 1 : -1) * max(abs(ball.vel.x) * 0.6, 0.7) }          // (it rolls over the tape, it is not thrown on at full speed; never slower than a roll, or it would sit on the tape)
            } else {
                let s: Float = sideBefore >= 0 ? 1 : -1
                ball.pos.x = s * R
                ball.vel.x = abs(ball.vel.x) * 0.4 * s
                events.append(.net)
                if VolleyLedger.on { led.netSince += 1; led.netTotal += 1; led.netTimes.append(String(format: "%.2f", clock - led.tossClock)) }
            }
        }
        // side walls (beyond the playing sand: a soft fence of the beach)
        if abs(ball.pos.x) > 4.2 { ball.pos.x = 4.2 * (ball.pos.x > 0 ? 1 : -1); ball.vel.x *= -0.5 }
        if abs(ball.z) > 3.2 { ball.z = 3.2 * (ball.z > 0 ? 1 : -1); ball.vz *= -0.5 }
        if ball.pos.y > 7 { ball.pos.y = 7; ball.vel.y = -abs(ball.vel.y) * 0.3 }
        // crossing to the human's side hands control to the nearer teammate
        if lastHit >= 0, players[lastHit].team == 1, sideBefore >= 0, ball.pos.x < 0, crossedFor != touchSerial {
            crossedFor = touchSerial
            autoSwitchNow(reason: .crossed)
        }
        // bodies
        if T.hard || (T.guardFix && !T.old), guardPlayer >= 0 {
            let g = players[guardPlayer]
            var near = abs(ball.z - g.z) < T.zReach + 0.2 && g.samples.contains { simd_length($0 - ball.pos) < R + 0.4 }
            if g.act == .spike, abs(ball.z - g.z) < T.zReach + 0.2, simd_length(SIMD2(g.x - Self.side(g.team) * 0.5, g.top - 0.15) - ball.pos) < 0.78 + 0.4 { near = true }          // (the leaning belly's generous zone, see `contact`)
            if !near { guardPlayer = -1 }
        }
        for i in players.indices { contact(i) }
        // the sand
        if phase == .rally, ball.pos.y <= R {
            ball.pos.y = R
            events.append(.bounce(x: ball.pos.x))
            landed()
        }
    }

    private mutating func landed() {
        let x = ball.pos.x, zb = ball.z
        let out = abs(x) > T.outLine || abs(zb) > T.outZ
        // who loses the point
        var loser: Int
        if lastHit < 0 { loser = server }
        else if out { loser = players[lastHit].team }
        else { loser = x < 0 ? 0 : 1 }
        awardPoint(1 - loser, out: out, cause: .landed)
    }

    private func wins(_ team: Int) -> Bool {
        score[team] >= T.pointsToWin
    }

    private mutating func awardPoint(_ team: Int, out: Bool, cause: VolleyEndCause = .forced) {
        guard phase == .rally else { return }
        if VolleyLedger.on { let lk = lastKind; ledgerDo { $0.finish($1, team: team, out: out, cause: cause, lastKind: lk) } }
        score[team] += 1
        lastPointTeam = team
        if team != server { serveRot[team] ^= 1 }          // side out: the other server of the winning team
        server = team
        longestRally = max(longestRally, rallyHits)
        phase = .pointPause; phaseT = 0; carry = nil; carried = false
        ring = nil; serveMeter = nil; servePending = false
        events.append(.point(team: team, out: out))
        events.append(.cheer(team: team))
        ball.vel = SIMD2(ball.vel.x * 0.2, 1.4); ball.vz *= 0.2
        if wins(team) { winner = team }
    }

    /// Would this team win the match with one more point?
    private func matchPoint(_ team: Int) -> Bool {
        score[team] + 1 >= T.pointsToWin
    }

    // MARK: contact

    private mutating func contact(_ i: Int) {
        let p = players[i]
        guard phase == .rally, p.cooldown <= 0, !p.samples.isEmpty, abs(ball.z - p.z) < T.zReach else { return }
        if !VolleyTuning.old, lastHit < 0, i == serverIndex, phaseT < 0.3 { return }          // (the toss pops off the server's own crown: that is no touch)
        let human = isHuman(i)
        let R = T.ballR + T.contactPad(timing: p.stats.timing) * (human ? 1 : 0.6)
        var sum = SIMD2<Float>.zero, n: Float = 0
        for s in p.samples where simd_length(s - ball.pos) < R { sum += s; n += 1 }
        var zoneHit = false
        let spikeWindow = p.act == .spike && p.actT > 0.06 && p.actT < 0.55
        if spikeWindow, simd_length(SIMD2<Float>(p.x - Self.side(p.team) * 0.5, p.top - 0.15) - ball.pos) < 0.78 {
            if zoneEntry[i] == nil { zoneEntry[i] = SIMD4(p.x - Self.side(p.team) * 0.5, p.top - 0.15, ball.pos.x, ball.pos.y) }
        } else { zoneEntry[i] = nil }
        if n == 0, spikeWindow {
            // the leaning body's round front reaches a little further than its sampled surface: a generous zone in front of the belly
            let front = SIMD2<Float>(p.x - Self.side(p.team) * 0.5, p.top - 0.15)
            if simd_length(front - ball.pos) < 0.78 {
                // The zone only says the spike CONNECTS (the same balls as before connect: the test is unchanged). It FIRES at the ball's closest approach to the body, or at true surface contact (the samples
                // above, whichever comes first), and never later than the step before the ball would leave the zone (a margin `zoneEdge` for the body's own move) or the move's window closes. The body is
                // then at the ball when the hit is placed. The contact point is the body's own nearest surface point (where the ball is put); the launch is still solved from the zone's old start point, `launchC`.
                let h = stepH
                var nv = ball.vel
                nv.y -= T.gravity * h; nv.x *= max(0, 1 - T.drag * h); nv.y *= max(0, 1 - 0.5 * T.drag * h)          // (the ball's next step, as `stepBall` makes it)
                let next = ball.pos + nv * h
                func nearest(_ q: SIMD2<Float>) -> Float { p.samples.reduce(Float.infinity) { min($0, simd_length_squared($1 - q)) } }
                let leaving = (simd_length(front - next) >= 0.78 - Self.zoneEdge && simd_length(front - next) > simd_length(front - ball.pos)) || p.actT + stepDt >= 0.55          // (receding and within a step of the edge)
                if Self.zoneOldTiming || leaving || nearest(next) >= nearest(ball.pos) {
                    zoneHit = true; n = 1
                    sum = Self.zoneOldPlacing ? front : (p.samples.min(by: { simd_length_squared($0 - ball.pos) < simd_length_squared($1 - ball.pos) }) ?? front)          // (the body's own nearest surface point is the contact; see `launchC` below)
                }
            }
        }
        guard n > 0 else { return }
        lastHitZone = zoneHit
        let c = sum / n
        contactBall = SIMD3(ball.pos.x, ball.pos.y, ball.z); contactVel = SIMD3(ball.vel.x, ball.vel.y, ball.vz)
        if T.facing, !(lastHit < 0 && i == serverIndex), !ballInFront(i, at: SIMD2(ball.pos.x, ball.z)) {          // (the server's own toss is always over his head)
            // behind his back: he has not turned to it, so it is not his ball. It rolls off him (no touch)
            turnedAway += 1
            rollSerial += 1; lastRollPlayer = i; lastRollWhy = "back"; lastRollBall = SIMD3(ball.pos.x, ball.pos.y, ball.z)
            rollOff(i, at: c)
            return
        }
        if T.hard || (T.guardFix && !T.old), i == guardPlayer, lastKind != .block {
            // still inside the body it was just hit off: it rolls off him, no touch
            rollSerial += 1; lastRollPlayer = i; lastRollWhy = "own"; lastRollBall = SIMD3(ball.pos.x, ball.pos.y, ball.z)
            rollOff(i, at: c)
            return
        }
        var nrm = ball.pos - c
        let L = simd_length(nrm)
        nrm = L > 1e-4 ? nrm / L : SIMD2(0, 1)
        let rel = c.y - (T.bodyTop * 0.5 + p.lift)
        let team = p.team
        let isServe = lastHit < 0 && i == serverIndex
        let before = touches[team]
        // what kind of hit: the body's move first, then the touch count
        var kind: VolleyHit
        switch p.act {
        case .spike: kind = p.actT < 0.06 ? .bump : .spike
        case .dive: kind = .dig
        case .block: kind = .block
        default: kind = rel > -0.1 ? .bump : .dig
        }
        if kind == .bump { kind = contextual(i, before: before, human: human) }
        if kind == .dig, before >= T.maxTouches - 1 { kind = .free }
        if isServe { kind = .serve }
        let fresh = clock - p.tapT < 1.3
        var q: VolleyQuality = fresh ? p.tapQ : .good
        if kind == .block { q = .good }
        // the combo: a Perfect bump, set and spike in one rally
        var combo = false
        if q == .perfect, kind == .bump || kind == .dig { chain[team] = 1 }
        else if q == .perfect, kind == .set, chain[team] == 1 { chain[team] = 2 }
        else if q == .perfect, kind == .spike, chain[team] == 2 { combo = true; chain[team] = 0 }
        else if kind != .block { chain[team] = 0 }
        // A zone hit's launch is solved from where the old rule started the ball (out from the zone's centre toward the ball, as when the zone fired on entry): the shot goes where it always did. The
        // ball itself is then put out from the body (above), so the placing step is the few centimetres the body is from the ball, not the 0.3 m the zone centre was from the head.
        var launchC = c, launchN = nrm
        if spikeWindow, !Self.zoneOldPlacing, Self.spikePlacedK <= 0, let e = zoneEntry[i] {
            let front = SIMD2(e.x, e.y), d = SIMD2(e.z, e.w) - front, l = simd_length(d)
            launchC = front; launchN = l > 1e-4 ? d / l : nrm
        }
        let v = outgoing(i, kind: kind, quality: q, combo: combo, at: launchC, normal: launchN)
        ball.vel = SIMD2(v.x, v.y); ball.vz = v.z
        if T.hard, team == 0, kind == .spike, unit(touchSerial, 55) < Self.digMiss(tier) { blindUntil = clock + 2.2 }
        if T.hard, team == 0, kind == .free || kind == .serve, abs(lastTgt.x) < 1.5, lastTgt.x * Self.side(1) > 0, unit(touchSerial, 33) < (params[1].read) { shortRead = (lastTgt, clock + 2.4) } else if T.hard, team == 0 { shortRead = nil }
        if T.hard, team == 0, kind != .block, lastTgt.x * Self.side(1) > 0 { humanCells.append(Self.cell(lastTgt)); if humanCells.count > 4 { humanCells.removeFirst() } }
        ball.pos = c + nrm * (T.ballR + 0.02)
        if ball.pos.y < T.ballR { ball.pos.y = T.ballR }
        players[i].cooldown = 0.35
        zoneEntry[i] = nil
        players[i].hits += 1
        players[i].aim = nil
        players[i].tapT = -9
        if players[i].act == .jump { players[i].spikePlanned = false }
        rallyHits += 1
        touchSerial += 1
        servePending = false
        // the touch count
        let prevPossession = possession
        if kind == .block {
            touches[team] = 0; touches[1 - team] = 0; possession = -1; touchLog = []
        } else if isServe {
            touches[team] = 0; touches[1 - team] = 0; possession = team; touchLog = []
        } else {
            if prevPossession != team { touchLog = [] }
            touches[team] += 1; touches[1 - team] = 0; possession = team
            touchLog.append(q)
        }
        lastHit = i; lastKind = kind; guardPlayer = i
        events.append(.contact(player: i, kind: kind, quality: q, point: c, normal: nrm, speed: simd_length(v)))
        if VolleyLedger.on { let dm = shotMishit; ledgerDo { $0.touch($1, player: i, kind: kind, quality: q, designedMiss: dm) } }
        if !isServe, kind != .block { events.append(.touchCount(team: team, count: touches[team])) }
        // feedback text (for the human's team)
        if team == 0 {
            if combo { fx("Combo!", 3) }
            else if kind == .block { fx("Block!", 3) }
            else if q == .perfect { fx("Perfect!", 1) }
            else if q == .early { fx("Early", 2) }
            else if q == .late { fx("Late", 2) }
            else if kind == .spike || kind == .set { fx("Nice!", 0) }
        } else if kind == .block, team == 1 { fx("Blocked!", 2) }
        if combo { comboFlash = 1.2; events.append(.combo(team: team)) }
        // a match-point spike gets the slow beat
        if kind == .spike, matchPoint(team) { events.append(.slowMo) }
        // roll a block for the other side when a set goes up
        if kind == .set || (kind == .bump && before == 1) {
            blockWanted[1 - team] = rng.next() < params[1 - team].block
        }
        // control follows the ball after a hit by the controlled player
        if team == 0 { autoSwitchNow(reason: .touched) }
        // a fourth touch is a fault
        if kind != .block, !isServe, touches[team] > T.maxTouches {
            events.append(.fault(team: team))
            fx("4 touches", 2)
            awardPoint(1 - team, out: false, cause: .fault)
        }
    }

    /// A plain body hit's name from the touch count (and what the hitter means to do).
    private func contextual(_ i: Int, before: Int, human: Bool) -> VolleyHit {
        let p = players[i]
        if p.plan != .auto, !human || (clock - p.aimT < 1.2) { return .free }
        if human, p.aim != nil, clock - p.aimT < 1.2 { return .free }
        switch before {
        case 0: return .bump
        case 1: return .set
        default: return .free
        }
    }

    // MARK: where the hit sends the ball

    private func openSpot(from team: Int, read: Float) -> SIMD2<Float> {
        // the opponents' court in nine cells; the emptiest one
        let o = Self.side(1 - team)
        var best = SIMD2<Float>(o * 1.7, 0), bestScore: Float = -.infinity
        let opp = players.filter { $0.team == 1 - team }
        var salt = rng
        for cx: Float in [0.95, 1.75, 2.45] {
            for cz: Float in [-0.85, 0, 0.85] {
                let pt = SIMD2<Float>(o * cx, cz)
                var d: Float = 9
                for q in opp { d = min(d, simd_distance(pt, SIMD2(q.x + q.vx * 0.3 * read, q.z + q.vz * 0.3 * read))) }
                let sc = d + salt.range(0, 1.2 * (1 - read))
                if sc > bestScore { bestScore = sc; best = pt }
            }
        }
        return best
    }

    private func aimTarget(_ a: SIMD2<Float>, team: Int) -> SIMD2<Float> {
        let o = Self.side(1 - team)
        return SIMD2(o * 1.7 + 0.95 * a.x, 0.9 * a.y)
    }

    private mutating func chooseTarget(_ i: Int) -> SIMD2<Float> {
        let p = players[i]
        if isHuman(i) {
            if let a = p.aim, clock - p.aimT < 1.4 { return aimTarget(a, team: p.team) }
            return openSpot(from: p.team, read: 0.8)
        }
        _ = rng.next()
        let pr = params[p.team]
        if !VolleyTuning.old, p.team == 1, pr.easy > 0, rng.next() < pr.easy {
            // an easy ball: toward the nearer of the human's two Jelmiko (it lands where he can get to it), a little short of him
            let mates = players.indices.filter { players[$0].team == 0 }
            if let m = mates.min(by: { abs(players[$0].x - 1.7 * Self.side(0)) < abs(players[$1].x - 1.7 * Self.side(0)) }) {
                let q = players[m]
                return SIMD2(max(-2.4, min(-0.9, q.x + rng.range(-0.25, 0.25))), max(-0.9, min(0.9, q.z + rng.range(-0.25, 0.25))))
            }
        }
        return openSpot(from: p.team, read: pr.read)
    }

    /// The chance a computer serve is a real fault (a ball just past the line): the first two courts 3 percent, the last two 2 percent.
    static func serveFault(_ t: VolleyTier?) -> Float { t == .sandcastle || t == .shore ? 0.03 : 0.02 }

    private mutating func outgoing(_ i: Int, kind: VolleyHit, quality q: VolleyQuality, combo: Bool, at c: SIMD2<Float>, normal n: SIMD2<Float>) -> SIMD3<Float> {
        let p = players[i]
        shotMishit = false
        let s = Self.side(p.team), opp = -s
        // (a server who never got behind the line, `serveStallSeconds`: the serve is solved from the point the ball really leaves from, so it lands where it is aimed)
        let g = T.gravity
        let qf: Float = q == .perfect ? 0.25 : q == .good ? 1 : 1.8
        var err = (isHuman(i) ? T.aimError(timing: p.stats.timing) : (1 - p.skill) * 0.9 + 0.08) * qf
        if combo { err = 0 }
        if T.hard, p.team == 1, tier != .sandcastle {
            // the visitors above the first level pass and set to each other much more truly than they smash (the aim scatter is for the big shots; the honest misses are `mishit`)
            err *= (kind == .bump || kind == .dig || kind == .set) ? 0.40 : 0.75
        }
        let focused = T.hard && p.team == 1 && readsHabit()          // (it has seen the same placement again and again: it plays this rally tight)
        if focused { err *= 0.6 }
        var tgt: SIMD2<Float>
        var tf: Float
        var over = true
        var missed = false, serveFaulted = false, serveSoft = false, softMiss = false
        let partner: VolleyPlayer? = players.indices.contains(p.team * 2 + (1 - i % 2)) && p.team * 2 + (1 - i % 2) != i ? players[p.team * 2 + (1 - i % 2)] : nil
        let slow: Float = q == .early || q == .late ? 1.12 : 1
        do {
            switch kind {
            case .serve:
                tgt = chooseTarget(i)
                tf = T.flightTime(power: p.stats.power, over: true) + 0.1 - (q == .perfect ? 0.3 : 0) + (q == .early || q == .late ? 0.2 : 0)
                let back = max(0, abs(c.x) - T.backX), run = abs(tgt.x - c.x)          // (served from behind the line: a longer way, so a longer flight: the ball is as quick as from the old spot)
                if back > 0, run > back + 0.5 { tf *= run / (run - back) }
            case .spike:
                tgt = p.plan == .tip ? SIMD2(opp * rng.range(0.5, 0.85), rng.range(-0.8, 0.8)) : chooseTarget(i)
                tf = p.plan == .tip ? 1.4 : T.spikeTime(power: p.stats.power) * (q == .perfect ? 0.88 : slow) * (combo ? 0.72 : 1)
            case .free:
                if p.plan == .tip { tgt = SIMD2(opp * rng.range(0.5, 0.85), rng.range(-0.8, 0.8)); tf = 1.4 }
                else { tgt = chooseTarget(i); tf = T.flightTime(power: p.stats.power, over: true) + 0.15 }
            case .block:
                tgt = SIMD2(opp * rng.range(0.8, 1.9), ball.z); tf = 0.8
            case .bump, .dig:
                if touches[p.team] >= 2 { tgt = chooseTarget(i); tf = 2.0 }
                else {
                    // up and toward the teammate's spot (clamped to the front half so a set can follow)
                    let px = partner.map { s * min(max(abs($0.x), 1.15), 2.1) } ?? s * 1.3
                    tgt = SIMD2(px, max(-0.9, min(0.9, (partner?.z ?? 0) * 0.7)))
                    tf = kind == .dig ? 2.05 : 1.95
                }
                over = tgt.x * s < 0
            case .set:
                // high and soft near the net, for the spike
                let sz = max(-0.8, min(0.8, (partner?.z ?? 0) * 0.5))
                tgt = SIMD2(s * 1.05, sz); tf = 2.15 * (q == .perfect ? 0.97 : slow); over = false
            }
        }
        if kind == .spike, p.plan != .tip, !Self.zoneOld { tf *= Self.spikeTFK }
        if T.hard, kind == .bump || kind == .dig || kind == .set || kind == .free { tf *= FlightCap.passScale }          // (every pass and set is a little quicker: the rallies keep to about their old length)
        if !VolleyTuning.old, p.team == 1, !combo {
            let pr = params[1]
            if kind != .block, kind != .set { tf += pr.loft * (kind == .bump || kind == .dig ? (touches[1] >= 2 ? 1 : 0) : 1) }          // (higher and softer over the net)
            if kind == .spike, p.plan != .tip { tf *= pr.spikeFast }
            if kind == .serve { tf *= pr.serveFast }
            let mishitRoll: Float? = kind != .block && pr.mishit > 0 ? rng.next() : nil
            var mishitChance = pr.mishit * (focused ? 0.3 : 1) * (q == .perfect ? 0.3 : 1) * ((kind == .bump || kind == .dig || kind == .set) ? 0.5 : 1)
            if kind != .serve, rallyHits > 6 { mishitChance += min(0.03, Float(rallyHits - 6) * 0.005) }          // (2026-12-19, "volleyball takes too long": the longer a rally runs the likelier the visitors slip, so a long rally ends in the player's favour sooner)
            if let m = mishitRoll, m < mishitChance {
                switch kind {
                case .serve where T.old, .spike where T.old, .free where T.old:
                    missed = true
                    if rng.next() < 0.5 { tgt = rng.next() < 0.5 ? SIMD2(opp * rng.range(3.4, 3.9), tgt.y) : SIMD2(tgt.x, (rng.next() < 0.5 ? -1 : 1) * rng.range(2.0, 2.4)) }          // long, or wide
                    else { tgt = SIMD2(opp * rng.range(0.15, 0.4), tgt.y); over = false; tf *= 0.75 }          // into the net
                case .serve:
                    // 2026-12-18 (the owner: "I got a point because opponent missed the serve"): the computer's serve is struck and lands in nearly always. Its own tiny fault chance (the first
                    // `serveFault` of the roll: a ball just past the line, never into the net and never a wild one); the rest of what used to be a thrown-away serve is a soft, high, easy serve at the
                    // player (that is how the easy courts stay easy). The same draws as before, in the same order.
                    let d1 = rng.next()
                    var d2: Float = 0, sgn: Float = 1
                    if d1 < 0.5 { d2 = rng.next(); if d2 >= 0.5 { sgn = rng.next() < 0.5 ? -1 : 1 } }
                    let d3 = rng.next()
                    if m < Self.serveFault(tier) {
                        missed = true; serveFaulted = true; shotMishit = true
                        if d1 < 0.5, d2 >= 0.5 { tgt = SIMD2(tgt.x, sgn * (T.outZ + 0.2 + 0.25 * d3)) }          // wide, just past the side line
                        else { tgt = SIMD2(opp * (T.outLine + 0.15 + 0.3 * d3), tgt.y) }          // long, just past the back line
                    } else {
                        serveSoft = true
                        let mates = players.indices.filter { players[$0].team == 0 }
                        if let mm = mates.min(by: { abs(players[$0].x - 1.7 * Self.side(0)) < abs(players[$1].x - 1.7 * Self.side(0)) }) {
                            let q0 = players[mm]
                            tgt = SIMD2(max(-2.4, min(-0.9, q0.x + (d3 - 0.5) * 0.5)), max(-0.9, min(0.9, q0.z + (d1 - 0.5) * 0.5)))
                        }
                        tf += 0.35
                    }
                case .spike, .free:
                    // 2026-12-18: the computer's mistakes on a smash or a free ball look like honest play. Three out of four are a soft, loopy ball aimed at the player (easy to reach); one in four is a ball
                    // just past the line. Never a ball driven into the net, and never one far wide. The same draws as before, in the same order.
                    let d1 = rng.next()
                    var d2: Float = 0, sgn: Float = 1
                    if d1 < 0.5 { d2 = rng.next(); if d2 >= 0.5 { sgn = rng.next() < 0.5 ? -1 : 1 } }
                    let d3 = rng.next()
                    if d1 < 0.5, d2 < 0.2 {
                        missed = true; serveFaulted = true; shotMishit = true          // (it keeps its place just past the line: no aim scatter pulls it back in)
                        tgt = SIMD2(opp * (T.outLine + 0.1 + 0.3 * d3), tgt.y)          // just long
                    } else {
                        let mates = players.indices.filter { players[$0].team == 0 }
                        if let mm = mates.min(by: { abs(players[$0].x - 1.7 * Self.side(0)) < abs(players[$1].x - 1.7 * Self.side(0)) }) {
                            let q0 = players[mm]
                            tgt = SIMD2(max(-2.4, min(-0.9, q0.x + (d3 - 0.5) * 0.5)), max(-0.9, min(0.9, q0.z + (d1 - 0.5) * 0.5)))
                        }
                        tf += kind == .spike ? 0.55 : 0.35          // (softer and loftier: a smash that is not one)
                        softMiss = true
                    }
                case .bump, .dig, .set:
                    missed = true; shotMishit = true
                    tgt += SIMD2(rng.range(-1.7, 1.7), rng.range(-1.1, 1.1))          // a wild pass the partner cannot reach
                default: break
                }
            }
        }
        lastTgt = tgt          // (where he MEANT it to go: the habit the computer notices is the aim, not the scatter)
        let scatter: Float = serveFaulted ? 0 : (serveSoft || softMiss ? 0.5 : 1)          // (a serve that is meant to fault keeps its place just past the line; a soft one is aimed true)
        tgt.x += rng.range(-1, 1) * err * scatter
        tgt.y += rng.range(-1, 1) * err * 0.7 * scatter
        if q == .early || q == .late { tgt += SIMD2(rng.range(-0.35, 0.35), rng.range(-0.25, 0.25)) * scatter }
        if kind == .serve, !serveFaulted, !VolleyTuning.old {
            // a serve is struck onto the court: the aim scatter never throws it out or back on its own side. A mistimed tap (Early / Late) is a riskier serve, nearer the line, never thin air.
            let band: Float = q == .early || q == .late ? 0.2 : 0.45
            tgt.x = opp * min(max(abs(tgt.x), 1.0), T.outLine - band)
            tgt.y = max(-(T.outZ - band), min(T.outZ - band, tgt.y))
        }
        // solve the launch for the landing spot; lift it until it clears the net when it must cross
        var vx: Float = 0, vy: Float = 0
        let lp = T.hard || (T.netFix && !T.old) || (kind == .serve && !VolleyTuning.old) ? c + n * (T.ballR + 0.02) : c          // (where the ball really starts: its centre, out from the body's surface point, see `contact`)
        if T.hard || (T.netFix && !T.old), over, kind != .block {
            // a shot is only played where it can be: a ball in play lands on the court (the computer's deliberate misses aside), and a spike that cannot clear the net from where it is
            // struck goes deeper first (a steeper ball needs room), then is slowed, and last of all becomes a plain lob: never a ball pushed into the tape that pops out the far side
            let aimedOut = missed || abs(tgt.x) > T.outLine || abs(tgt.y) > T.outZ          // (a deliberate miss, or the human's own aim: left as it is)
            if T.hard, !aimedOut, p.team == 1, tier != .sandcastle {          // (the computer's shots from Shore up land on the court unless it means to miss: no stray balls from the aim error)
                tgt.x = opp * min(abs(tgt.x), T.outLine - 0.45); tgt.y = max(-T.outZ + 0.45, min(T.outZ - 0.45, tgt.y))
            }
            if !aimedOut { tgt.x = opp * max(abs(tgt.x), 0.6) }
            // the net's top band: the ball must be above it (its centre over `netTop + R / 2`, with a margin) at BOTH edges of the band, the far one being the lowest for a falling ball
            let need = T.netTop + T.ballR * 0.5 + (kind == .spike ? (Self.zoneOld ? 0.14 : Self.spikeNeedK) : 0.24)          // (a little over the band: the real ball sags under its drag)
            func clears(_ tg: SIMD2<Float>, _ f: Float) -> Bool {
                if abs(lp.x) < T.ballR + 0.02 { return true }
                let vx0 = (tg.x - lp.x) / (f * (1 - 0.5 * T.drag * f)), vy0 = (T.ballR - lp.y) / f + 0.5 * g * f
                for e: Float in [-opp * T.ballR, opp * T.ballR] {
                    let te = (e - lp.x) / vx0
                    if te <= 0 || te > f { continue }
                    if lp.y + vy0 * te - 0.5 * g * te * te < need + 0.08 * f { return false }          // (a long flight sags more under its drag)
                }
                return true
            }
            if kind == .spike, p.plan != .tip { smashCount[p.team] += 1 }
            if !clears(tgt, tf) {
                var done = false
                if !aimedOut { for k in 0..<6 { var t2 = tgt; t2.x = opp * min(abs(tgt.x) + 0.25 * Float(k + 1), T.outLine - 0.45); if clears(t2, tf) { tgt = t2; done = true; break } } }
                if !done { var f = tf; for _ in 0..<60 { f *= 1.05; if f > FlightCap.maxSmash { break }; if clears(tgt, f) { tf = f; done = true; break } } }
                if !done {
                    if kind == .spike { smashLobbed[p.team] += 1 }
                    if !aimedOut { tgt.x = opp * max(abs(tgt.x), 1.6) }
                    tf = max(tf, T.flightTime(power: p.stats.power, over: true) + 0.1)
                    for _ in 0..<6 where !clears(tgt, tf) { tf *= 1.12 }
                }
            }
        }
        if kind == .spike, p.plan != .tip, !Self.zoneOld, Self.spikeMinTFK > 0 { tf = max(tf, Self.spikeMinTFK) }
        solvedTarget = tgt; solvedTF = tf
        if T.hard || (T.netFix && !T.old), over, kind != .block {
            vx = (tgt.x - lp.x) / (tf * (1 - 0.5 * T.drag * tf))
            vy = (T.ballR - lp.y) / tf + 0.5 * g * tf
        } else {
        for _ in 0..<8 {
            vx = (tgt.x - lp.x) / (tf * (1 - 0.5 * T.drag * tf))
            vy = (T.ballR - lp.y) / tf + 0.5 * g * tf
            if !over || abs(lp.x) < 0.02 { break }
            let tc = -lp.x / vx
            if tc <= 0 || tc > tf { break }
            let yc = lp.y + vy * tc - 0.5 * g * tc * tc
            if yc >= T.netTop + T.ballR + (kind == .spike || kind == .block ? 0.02 : kind == .serve && !T.old ? 0.32 : 0.16) { break }
            tf *= 1.12
        }
        }
        var vz = (tgt.y - ball.z) / (tf * (1 - 0.5 * T.drag * tf))
        if kind == .serve, !VolleyTuning.old {
            // a serve lands where it is aimed: solved with the drag the ball really has (the sideways drag and the one on the climb and fall), so it is never a metre deeper than meant
            let dr = T.drag, k = 0.5 * T.drag
            func vyFor(_ f: Float) -> Float { (T.ballR - lp.y + g / k * f) * k / (1 - expf(-k * f)) - g / k }
            func yAt(_ v0: Float, _ t: Float) -> Float { lp.y + (v0 + g / k) * (1 - expf(-k * t)) / k - g / k * t }
            for _ in 0..<12 {
                vx = (tgt.x - lp.x) * dr / (1 - expf(-dr * tf)); vy = vyFor(tf)
                if !over || abs(lp.x) < 0.02 { break }
                let u = (opp * T.ballR - lp.x) * dr / vx          // (the far edge of the net's slab: a falling ball is lowest there)
                if u <= 0 || u >= 1 { break }
                let tc = -logf(1 - u) / dr
                if tc > tf || yAt(vy, tc) >= T.netTop + T.ballR * 0.5 + 0.3 { break }
                tf *= 1.1
            }
            vz = (tgt.y - ball.z) * dr / (1 - expf(-dr * tf))
        }
        // off-centre hits steer a little
        if (kind == .bump || kind == .dig), q != .perfect { vx += n.x * 0.45 }
        return SIMD3(vx, vy, vz)
    }

    // MARK: facing: nobody hits a ball behind his back

    /// A ball that met a body without being hit (his back is to it, or it is still leaving him): it glances off the surface and is nudged sideways along the sand, off his body, so it falls
    /// clear instead of sliding along him.
    private mutating func rollOff(_ i: Int, at c: SIMD2<Float>) {
        let p = players[i]
        var o = ball.pos - c
        let lo = simd_length(o)
        o = lo > 1e-4 ? o / lo : SIMD2(0, 1)
        let vn = simd_dot(ball.vel, o)
        if vn < 0 { ball.vel -= 1.5 * vn * o }
        ball.pos = c + o * (T.ballR + 0.02)
        var h = SIMD2(ball.pos.x - p.x, ball.z - p.z)
        let lh = simd_length(h)
        h = lh > 1e-3 ? h / lh : SIMD2(0, 1)
        let away = ball.vel.x * h.x + ball.vz * h.y
        if lh < 0.8, away < 1.0 { ball.vel.x += h.x * (1.0 - away); ball.vz += h.y * (1.0 - away) }          // (up to a gentle 1 u/s away from him, never more)
    }

    /// The heading a team's body rests at (3/4 toward the camera, facing the net): the brain's `restYaw`.
    static func restYaw(team: Int) -> Float { -side(team) * VolleyTuning.restYaw }
    static func forward(_ yaw: Float) -> SIMD2<Float> { SIMD2(sinf(yaw), cosf(yaw)) }
    /// The heading that looks from `p` at `target` (x, z).
    static func bearing(from p: SIMD2<Float>, to target: SIMD2<Float>) -> Float { atan2f(target.x - p.x, target.y - p.y) }
    /// Is the ball in the front of this body (inside `facingHalfAngle` of where he looks), or right over him (inside `overheadRadius`, where the notion of front does not apply)?
    func ballInFront(_ i: Int, at ballXZ: SIMD2<Float>, yaw: Float? = nil) -> Bool {
        let p = players[i]
        let d = ballXZ - SIMD2(p.x, p.z)
        let l = simd_length(d)
        if l < T.overheadRadius { return true }
        let f = Self.forward(yaw ?? p.yaw ?? Self.restYaw(team: p.team))
        return simd_dot(f, d / l) >= cosf(T.facingHalfAngle)
    }
    /// The heading to jump with so the coming ball is in front of him: nil (keep the rest heading) when it already is.
    private func faceForBall(_ i: Int, landing: SIMD2<Float>?) -> Float? {
        guard T.facing, let landing else { return nil }
        let p = players[i]
        if ballInFront(i, at: landing, yaw: Self.restYaw(team: p.team)) { return nil }
        let want = Self.bearing(from: SIMD2(p.x, p.z), to: landing)
        // face it, but never past the net: the heading stays within a quarter turn of the rest heading toward the camera / net side
        return want
    }

    /// Everybody keeps his eyes on the ball while it is on his side of the net (or coming over it) and near him: he turns to it before it gets to him, and a hit never starts behind his back.
    private mutating func updateFacing() {
        guard T.facing else { return }
        for i in players.indices {
            let p = players[i]
            var goal: Float?
            let near = SIMD2(ball.pos.x - p.x, ball.z - p.z)
            if ball.pos.x * Self.side(p.team) > -0.6 || (lastHit >= 0 && players[lastHit].team != p.team && ball.vel.x * Self.side(p.team) > 0), simd_length(near) > T.overheadRadius, simd_length(near) < 3.2 {
                goal = atan2f(near.x, near.y)
            }
            players[i].faceGoal = goal
        }
    }

    /// The share of the player's smashes the computer team does not read in time, by tier (the dig rate of the harness bots is about 1 - this over the natural 0.9).
    static func digMiss(_ t: VolleyTier?) -> Float {
        #if STANDALONE
        if let v = ProcessInfo.processInfo.environment["DIGMISS"] { let a = v.split(separator: ",").compactMap { Float($0) }; if a.count == 4, let t { return a[t.index] } }
        #endif
        switch t { case .sandcastle?: return 0.60; case .shore?: return 0.30; case .reef?: return 0.15; case .tidal?: return 0.0; default: return 0 }
    }
    private var computerBlind: Bool { T.hard && clock < blindUntil }

    // MARK: the computer notices a habit

    /// The ninth of the court (x in three bands from the net, z in three) a point is in, 0...8.
    static func cell(_ p: SIMD2<Float>) -> Int {
        let ix = abs(p.x) < 1.35 ? 0 : abs(p.x) < 2.1 ? 1 : 2
        let iz = p.y < -0.45 ? 0 : p.y < 0.45 ? 1 : 2
        return ix * 3 + iz
    }
    /// The middle of ninth `c` on the computer's side.
    static func cellCentre(_ c: Int) -> SIMD2<Float> { SIMD2([Float(0.95), 1.75, 2.45][c / 3] * side(1), [Float(-0.85), 0, 0.85][c % 3]) }
    /// The ninth the human keeps using (his last two shots went there), if the computer team is the sort to notice.
    private var habitCell: Int? {
        guard T.hard, params[1].adapt > 0, humanCells.count >= 2, humanCells[humanCells.count - 1] == humanCells[humanCells.count - 2] else { return nil }
        return humanCells[humanCells.count - 1]
    }
    /// Whether this ball is one the computer is ready for: a habit it noticed, and it is paying attention (a repeatable draw per touch, see `unit`).
    private func readsHabit() -> Bool { habitCell != nil && unit(touchSerial, 77) < params[1].adapt }

    // MARK: control switching

    private enum SwitchReason { case crossed, touched }

    private mutating func autoSwitchNow(reason: SwitchReason) {
        guard players.count >= 4, autoSwitch || autoMove, clock - lastManualSwitch > 2.0 || phase == .serveWait else { return }
        var target = controlled
        switch reason {
        case .touched:
            // the ball goes to the partner of the one who just hit it
            guard lastHit >= 0, players[lastHit].team == 0, lastHit == controlled, touches[0] >= 1, touches[0] < T.maxTouches else { return }
            target = 1 - controlled
        case .crossed:
            guard let tl = timeToHeight(1.55) ?? timeToHeight(T.ballR) else { return }
            let lx = xAfter(tl), lz = zAfter(tl)
            let t0 = walkTime(0, lx, lz), t1 = walkTime(1, lx, lz)
            target = t0 <= t1 ? 0 : 1
            if abs(t0 - t1) < 0.15 { target = controlled }
        }
        if target != controlled { switchTo(target, manual: false) }
    }

    private mutating func autoSwitchTick() {}

    private func walkTime(_ i: Int, _ x: Float, _ z: Float) -> Float {
        let p = players[i]
        // a body that is off the ground (a block, a jump, a dive) cannot take a step for a good while yet: the partner on his feet is nearer in time
        let busy: Float = T.hard ? (p.act == .stand && p.grounded ? 0 : max(0.3, 1.3 - p.actT)) : 0
        return simd_length(SIMD2(p.x - x, p.z - z)) / max(T.walkSpeed(p), 0.3) + busy
    }

    // MARK: the ring

    private mutating func updateRing() {
        guard players.indices.contains(controlled), controlled < players.count else { ring = nil; return }
        let p = players[controlled]
        // not while the team's three touches are spent
        if touches[p.team] >= T.maxTouches { ring = nil; return }
        guard let tm = timing(for: controlled), tm.x * Self.side(p.team) > -0.2 else { ring = nil; return }
        let pw = T.perfectWindow(timing: p.stats.timing, wide: wideWindow), gw = T.goodWindow(timing: p.stats.timing, wide: wideWindow)
        ring = VolleyRing(x: tm.x, z: tm.z, tau: tm.tau, lead: tm.lead, perfect: pw, good: gw, dig: tm.dig)
    }

    // MARK: computer players (and the helper for the human when assists are on)

    /// The human is (about to be) the server and is not yet behind his line: he walks there on his own, from the point pause on.
    static let lineWalkGrace: Float = 1.0
    static let readT: Float = 0.15          // (a misread is corrected only in the last moments)
    static let lungeD: Float = 0.6          // (how far off the ball a last-chance lunge still tries)
    private func walksToServeLine(_ i: Int) -> Bool {
        guard players[i].team == 0, abs(players[i].x) < T.serveBehind else { return false }
        switch phase {
        case .intro, .serveWait: return i == serverIndex
        case .pointPause: return winner == nil && i == server * 2 + serveRot[server]
        default: return false
        }
    }

    private mutating func runAI(dt: Float) {
        taker = [-1, -1]
        for i in players.indices {
            let p = players[i]
            let human = isHuman(i)
            // movement help depends on the movement assist only: with it off the stick always drives him and he walks to the serve line himself, whatever "Jump for me over hurdles" says
            // (`autoJump` only decides whether the jump is taken for him). The old play keeps the shipped rule.
            let helped = human && (T.old ? (autoMove || autoJump) : autoMove)
            if human && !helped {
                if !T.old, autoJump { ai(i, dt: dt, moveToo: false, hitToo: true) }          // (the jump is taken for him; his feet stay his own: the stick below overrides any wish the call made)
                let p = players[i]
                let m = simd_length(stick)
                if !T.old, phase == .rally, lastHit < 0, i == serverIndex { players[i].wantX = p.x; players[i].wantZ = p.z }          // (from the toss until the ball is struck the server stays under it: the stick cannot walk him out from under his own serve or over the line)
                else if !T.old, walksToServeLine(i), phaseT > Self.lineWalkGrace { players[i].wantX = Self.side(p.team) * T.serveX; players[i].wantZ = p.z }          // (he has had a moment to walk himself there: now the stick no longer keeps him in front of the line)
                else if m > 0.12 { players[i].wantX = p.x + stick.x * 0.9; players[i].wantZ = p.z + stick.y * 0.9 }
                else if walksToServeLine(i) { players[i].wantX = Self.side(p.team) * T.serveX; players[i].wantZ = p.z }          // (his serve: he walks out behind his back line by himself; the stick still overrides)
                else { players[i].wantX = p.x; players[i].wantZ = p.z }
                continue
            }
            ai(i, dt: dt, moveToo: !human || autoMove, hitToo: !human || autoJump)
            if human, autoMove, !autoJump, simd_length(stick) > 0.12 { players[i].wantX = p.x + stick.x * 0.9; players[i].wantZ = p.z + stick.y * 0.9 }
        }
        // the wishes stay on the court, then teammates are kept apart: the human on the stick (else the one whose wish is nearer the ball) keeps his spot and the other steps aside,
        // clear of both his wish and his body (a body is ~1.1 wide: they never merge)
        for i in players.indices { players[i].rawX = players[i].wantX; players[i].rawZ = players[i].wantZ }
        for i in players.indices { players[i].wantX = clampX(players[i].wantX, team: players[i].team, server: i == serverIndex); players[i].wantZ = min(max(players[i].wantZ, -T.zLimit), T.zLimit) }
        for team in 0..<2 where players.count >= 4 && !T.keepApart {          // (the old rule, for the A/B: the wishes alone, and the court's walls could undo it)
            let a = team * 2, b = a + 1
            let wa = SIMD2(players[a].wantX, players[a].wantZ), wb = SIMD2(players[b].wantX, players[b].wantZ)
            let d = simd_distance(wa, wb)
            if d < T.minGap {
                let dir: SIMD2<Float> = d > 1e-3 ? (wb - wa) / d : SIMD2(0, 1)
                let push = (T.minGap - d) / 2
                if isHuman(a) { players[b].wantX += dir.x * push * 2; players[b].wantZ += dir.y * push * 2 }
                else if isHuman(b) { players[a].wantX -= dir.x * push * 2; players[a].wantZ -= dir.y * push * 2 }
                else {
                    players[a].wantX -= dir.x * push; players[a].wantZ -= dir.y * push
                    players[b].wantX += dir.x * push; players[b].wantZ += dir.y * push
                }
            }
            players[a].wantX = clampX(players[a].wantX, team: team, server: a == serverIndex); players[b].wantX = clampX(players[b].wantX, team: team, server: b == serverIndex)
            players[a].wantZ = min(max(players[a].wantZ, -T.zLimit), T.zLimit); players[b].wantZ = min(max(players[b].wantZ, -T.zLimit), T.zLimit)
        }
        for team in 0..<2 where players.count >= 4 && T.keepApart {
            let a = team * 2, b = a + 1
            var ballP = SIMD2(ball.pos.x, ball.z)
            if phase == .rally, let tH = timeToHeight(1.55) ?? timeToHeight(T.ballR) { ballP = SIMD2(xAfter(tH), zAfter(tH)) }          // (where it will be at head height: whoever is going for it keeps his spot)
            let da = simd_distance(SIMD2(players[a].wantX, players[a].wantZ), ballP), db = simd_distance(SIMD2(players[b].wantX, players[b].wantZ), ballP)
            let assisted = T.old ? (autoMove || autoJump) : autoMove          // (a thumb on the stick keeps his spot; with the move assist he is a computer player)
            let busyA = T.hard && (players[a].act != .stand || !players[a].grounded), busyB = T.hard && (players[b].act != .stand || !players[b].grounded)          // (a body off the ground keeps nothing: his partner on his feet keeps his spot)
            let keeper = isHuman(a) && !assisted ? a : isHuman(b) && !assisted ? b : busyA != busyB ? (busyA ? b : a) : (da <= db ? a : b), mover = keeper == a ? b : a
            var w = SIMD2(players[mover].wantX, players[mover].wantZ)
            let lane = Self.side(team)          // (dead on the same spot: step back, away from the net)
            w = clear(w, of: SIMD2(players[keeper].wantX, players[keeper].wantZ), gap: T.partnerGap, team: team, lane: lane)
            w = clear(w, of: SIMD2(players[keeper].x, players[keeper].z), gap: T.minCentreGap, team: team, lane: lane)
            players[mover].wantX = w.x; players[mover].wantZ = w.y
        }
    }

    private func clampX(_ x: Float, team: Int, server: Bool = false) -> Float {
        let s = Self.side(team)
        let lim = server && (phase != .rally || lastHit < 0) ? T.standLimit : T.halfCourt + 0.2          // (room behind the line only for the server, for his serve: everyone else, and the play, keep the old walls)
        return min(max(x, s < 0 ? -lim : T.netMargin), s < 0 ? -T.netMargin : lim)
    }

    /// `w` moved to the nearest point at least `gap` from `centre` that is still on the team's half of the court (it keeps `w` when it is clear already).
    private func clear(_ w: SIMD2<Float>, of centre: SIMD2<Float>, gap: Float, team: Int, lane: Float) -> SIMD2<Float> {
        if simd_distance(w, centre) >= gap - 1e-4 { return w }
        func onCourt(_ p: SIMD2<Float>) -> SIMD2<Float> { SIMD2(clampX(p.x, team: team), min(max(p.y, -T.zLimit), T.zLimit)) }
        var out = w - centre
        if simd_length(out) < 1e-3 { out = SIMD2(lane, 0) }
        let direct = onCourt(centre + simd_normalize(out) * gap)
        if simd_distance(direct, centre) >= gap - 1e-3 { return direct }
        var best: SIMD2<Float>?
        for k in 0..<24 {          // (against a wall: the nearest clear point round the circle)
            let a = Float(k) / 24 * 2 * .pi
            let p = centre + SIMD2(cosf(a), sinf(a)) * gap
            guard simd_distance(onCourt(p), p) < 1e-3 else { continue }
            if best == nil || simd_distance(p, w) < simd_distance(best!, w) { best = p }
        }
        if let best { return best }
        // the keeper stands where no clear point is left (mid-court, the court being ~2 wide): the farthest corner
        let xs = [clampX(-100, team: team), clampX(100, team: team)], zs = [-T.zLimit, T.zLimit]
        var far = w
        for x in xs { for z in zs where simd_distance(SIMD2(x, z), centre) > simd_distance(far, centre) { far = SIMD2(x, z) } }
        return far
    }

    /// `w` moved (by construction, not by a push) to the nearest spot whose SCREEN horizontal (the camera's right axis) is at least `screenGap` from `o`'s: along z first (the court's depth),
    /// then along x when the depth is used up. `side` (-1 / 1) is the side it stood on last time: it keeps it unless the other is clearly nearer. Returns `w` itself when it is clear already.
    private func clearOnScreen(_ w: SIMD2<Float>, of o: SIMD2<Float>, team: Int, side: inout Float) -> SIMD2<Float> {
        let u = T.screenAxis, g = T.gap(team: team)
        let uo = simd_dot(u, o), cur = simd_dot(u, w) - uo
        if abs(cur) >= g { side = cur > 0 ? 1 : -1; return w }
        let zc = T.zLimit - 0.15
        var best: SIMD2<Float>?, bestCost = Float.infinity, bestSide: Float = 0
        for sg: Float in [-1, 1] {
            let target = uo + sg * g
            var c = SIMD2(w.x, (target - u.x * w.x) / u.y)
            if abs(c.y) > zc {
                guard abs(u.x) > 0.05 else { continue }
                let z = max(-zc, min(zc, c.y))
                c = SIMD2(clampX((target - u.y * z) / u.x, team: team), z)
                if abs(simd_dot(u, c) - uo) < g - 0.05 { continue }
            }
            var cost = simd_distance(c, w)
            if side == sg { cost -= 0.6 }
            if cost < bestCost { bestCost = cost; best = c; bestSide = sg }
        }
        guard let b = best else { return w }
        side = bestSide
        return b
    }

    /// An off-ball spot is held (not re-chosen every step): it changes at once for a new situation (`key`), else only after `holdSecs` and when the new spot is clearly elsewhere.
    private func hold(_ p: inout VolleyPlayer, key: Int, x: Float, z: Float) {
        if p.holdKey != key || (clock - p.holdT >= T.holdSecs && simd_distance(SIMD2(x, z), SIMD2(p.holdX, p.holdZ)) > T.holdDead) {
            p.holdX = x; p.holdZ = z; p.holdT = clock; p.holdKey = key
        }
        p.wantX = p.holdX; p.wantZ = p.holdZ
    }

    /// The teammate who should take the ball: after a touch, the other one; otherwise the nearer in time (the human a little favoured).
    private func designated(team: Int, landX: Float, landZ: Float) -> Int {
        let a = team * 2, b = a + 1
        guard players.indices.contains(b) else { return a }
        if lastHit >= 0, players[lastHit].team == team, touches[team] >= 1, touches[team] < T.maxTouches { return lastHit == a ? b : a }
        let ta = walkTime(a, landX, landZ) - (isHuman(a) ? 0.25 : 0), tb = walkTime(b, landX, landZ) - (isHuman(b) ? 0.25 : 0)
        return ta <= tb + 0.1 ? a : b
    }

    private mutating func ai(_ i: Int, dt: Float, moveToo: Bool, hitToo: Bool) {
        var p = players[i]
        let s = Self.side(p.team), team = p.team
        let backX = s * T.backX, frontX = s * T.frontX
        let roleBack = i % 2 == 0
        let homeX = roleBack ? backX : frontX
        let homeZ = T.startZ[min(i, 3)]
        let pr = params[team]
        if phase == .serveWait || phase == .intro {
            if moveToo { p.wantX = (i == serverIndex) ? s * T.serveX : (team == server || T.old ? frontX : homeX); p.wantZ = (i == serverIndex) ? 0 : homeZ
                if T.has(.serverMate, team: team), team == server, i != serverIndex, players.indices.contains(serverIndex) {          // (the server's partner stands clear of the server on the screen, by where he is put)
                    var side = p.gapSide
                    let c = clearOnScreen(SIMD2(p.wantX, p.wantZ), of: SIMD2(s * T.serveX, 0), team: team, side: &side)
                    p.gapSide = side; p.wantX = c.x; p.wantZ = c.y
                }
            }
            p.holdKey = -1          // (the receivers wait at their own job's spot, the back one deep and the front one at the net, not both at the net; the server's partner stays at the net, clear of the server)
            players[i] = p
            return
        }
        guard phase == .rally else {
            if moveToo, phase != .rally {
                p.wantX = homeX; p.wantZ = homeZ
                if phase == .pointPause, winner == nil, team == 0, i == server * 2 + serveRot[server] { p.wantX = backX }          // (our next server, when the partner, heads for his line: near it when he gets the ball)
            }
            p.holdKey = -1
            players[i] = p
            return
        }
        // where will the ball be when it comes down to head height (or the sand)?
        guard let tH = timeToHeight(1.55) ?? timeToHeight(T.ballR) else { players[i] = p; return }
        let landX = xAfter(tH), landZ = zAfter(tH)
        if computerBlind, team == 1, moveToo, p.act == .stand {
            // wrong-footed: it read the smash to the other side of the court and goes there; the ball comes down where nobody is
            p.wantX = s * (abs(landX) < 1.7 ? 2.4 : 1.0); p.wantZ = landZ > 0 ? -0.8 : 0.8
            players[i] = p
            return
        }
        let mine = landX * s > -0.35 && (ballOnMySide(team) || ball.vel.x * s > 0.3 || lastHit < 0)
        if servePending, i == serverIndex {          // the server waits under his toss
            players[i] = p
            return
        }
        guard mine else {
            // the ball is with the others: be ready, and put up a block against a set
            p.wait = pr.react + pr.reactSpread * unit(touchSerial, i)
            if team == 1, readsHabit() { p.wait = 0 }
            aiBlock(&p, i: i, pr: pr)
            if moveToo, p.act == .stand {
                let blocking = blockWanted[team] && touches[1 - team] >= 2 && abs(p.x) < 2.2 && (players.indices.contains(team * 2 + 1) ? abs(p.x) <= abs(players[team * 2 + (i % 2 == 0 ? 1 : 0)].x) : true)
                if !blocking {
                    // the partner (the human too) is front or back: take the other job, and stagger across the court
                    let mate = players.indices.contains(team * 2 + (i % 2 == 0 ? 1 : 0)) ? players[team * 2 + (i % 2 == 0 ? 1 : 0)] : nil
                    var hx = homeX, hz = homeZ + max(-0.5, min(0.5, ball.z * 0.3))
                    if let mate {
                        hx = abs(mate.x) < 1.7 ? backX : frontX
                        hz = max(-0.9, min(0.9, -mate.z * 0.6 + ball.z * 0.2))
                        if T.has(.role, team: team) {
                            // the pair's two jobs are settled together (the farther from the net is the back one; level: whoever was back, else the even one), so both never pick the same spot
                            let dx = abs(p.x) - abs(mate.x)
                            let iBack: Bool
                            if dx > 0.2 { iBack = true } else if dx < -0.2 { iBack = false }
                            else { let pb = abs(p.wantX) > 1.8, mb = abs(mate.wantX) > 1.8; iBack = pb != mb ? pb : i % 2 == 0 }
                            hx = iBack ? backX : frontX          // (his job's own side of the court, chosen for the camera: the pair is apart on the screen by construction, whatever the partner does)
                            hz = T.roleZ(team: team, back: hx == backX) + max(-0.3, min(0.3, ball.z * 0.25))
                            let mi = team * 2 + (i % 2 == 0 ? 1 : 0)
                            if T.has(.stickMate, team: team), isHuman(mi), !autoMove {          // (a partner on the stick stands wherever his thumb put him: clear of his body)
                                var side = p.gapSide
                                let c = clearOnScreen(SIMD2(hx, hz), of: SIMD2(mate.x, mate.z), team: team, side: &side)
                                p.gapSide = side; hx = c.x; hz = c.y
                            }
                        }
                        if !T.old, T.rallyZBlend > 0 { hz += (max(-T.zLimit + 0.15, min(T.zLimit - 0.15, T.startZ[team * 2 + (hx == backX ? 0 : 1)] + ball.z * 0.2)) - hz) * T.rallyZBlend }          // (end-on view: 0 = the old pull toward the middle (they cross over to the other side of the court and end up on one line, one drawn on top of the other); 1 = the back one keeps his side and the front one the other, a `homeSpread` apart)
                    }
                    p.wantX = hx; p.wantZ = hz
                    if T.hard, team == 1, let sr = shortRead, clock < sr.until, players.indices.contains(team * 2 + 1) {
                        let a = team * 2, b = a + 1
                        let nearer = simd_distance(SIMD2(players[a].x, players[a].z), sr.spot) <= simd_distance(SIMD2(players[b].x, players[b].z), sr.spot) ? a : b
                        if i == nearer { p.wantX = max(T.netMargin + 0.15, sr.spot.x * s * s); p.wantZ = max(-T.zLimit, min(T.zLimit, sr.spot.y)); p.wait = 0 }
                    }
                    if T.hard, team == 1, touches[0] >= 2, lastHit >= 0, players[lastHit].team == 0, players.indices.contains(team * 2 + 1), unit(touchSerial, 91) < pr.read {
                        // the human team has set the ball up: the nearer defender goes to the emptiest part of the court (where a smash would go), and the other keeps the rest
                        let spot = openSpot(from: 0, read: 0)
                        let a = team * 2, b = a + 1
                        let nearer = simd_distance(SIMD2(players[a].x, players[a].z), spot) <= simd_distance(SIMD2(players[b].x, players[b].z), spot) ? a : b
                        if i == nearer { p.wantX = spot.x; p.wantZ = spot.y }
                    }
                    if team == 1, readsHabit(), let hc = habitCell, players.indices.contains(team * 2 + 1) {
                        // one defender (the nearer) goes to wait where the last two balls went
                        let ctr = Self.cellCentre(hc)
                        let a = team * 2, b = a + 1
                        let nearer = simd_distance(SIMD2(players[a].x, players[a].z), ctr) <= simd_distance(SIMD2(players[b].x, players[b].z), ctr) ? a : b
                        if i == nearer { p.wantX = ctr.x; p.wantZ = ctr.y }
                    }
                    if T.has(.hold, team: team) { hold(&p, key: touchSerial * 4, x: p.wantX, z: p.wantZ) }
                } else { p.holdKey = -1 }
            }
            players[i] = p
            return
        }
        var d = designated(team: team, landX: landX, landZ: landZ)
        if !VolleyTuning.old, team == 1 || !isHuman(d) {
            // the stronger teams settle who takes the ball at the touch and keep to it (no two players dithering over who goes)
            if desigSerial[team] == touchSerial { d = desigFor[team] } else { desigSerial[team] = touchSerial; desigFor[team] = d }
        }
        if !VolleyTuning.old, d != i, team == 1 || !isHuman(d), team == 1 || !isHuman(i), players.indices.contains(d), players[d].team == team {
            // the one who is plainly nearer to where it comes down calls it, and the other one backs off to cover (no ball landing beside a player who stands and watches)
            let mine = simd_distance(SIMD2(landX, landZ), SIMD2(p.x, p.z)), his = simd_distance(SIMD2(landX, landZ), SIMD2(players[d].x, players[d].z))
            if i != lastHit, mine < his - 0.4, mine < 1.6, players[d].act == .stand { d = i; desigFor[team] = i }
        }
        if !VolleyTuning.old, d == i, !isHuman(i), players.indices.contains(controlled), players[controlled].team == team, controlled != i {
            // the human is plainly nearer to where it comes down: it is his ball, the partner covers (the tap is the human's call)
            let dl = SIMD2(landX, landZ)
            let dh = simd_distance(dl, SIMD2(players[controlled].x, players[controlled].z)), da = simd_distance(dl, SIMD2(p.x, p.z))
            if controlled != lastHit, dh < da + 0.1, dh < 1.4, players[controlled].act == .stand || players[controlled].act == .jump { d = controlled }
        }
        let t0 = touches[team]
        taker[team] = d
        if d == i {
            p.holdKey = -1
            let apex = T.apex(hops: p.stats.hops)
            let lead = T.crouch + 0.5 * T.airTime(apex: apex)
            let hitH = T.bodyTop + apex * 0.9 + 0.3
            // a lower-tier player misjudges the landing now and then (a miss that is the ball's fault, never an impossible save)
            if p.readSerial != touchSerial {
                p.readSerial = touchSerial
                let slip = pr.slip ?? (1 - pr.read) * 1.0
                p.readErr = (rng.next() - 0.5) * 2 * slip
                if rng.next() < 0.5 { p.readErr *= 0.3 }
                if team == 1, readsHabit() { p.readErr *= 0.15 }
                if T.hard, team == 1, tier != .sandcastle, lastHit >= 0, players[lastHit].team == team { p.readErr *= 0.2 }          // (the pass of his own partner: he knows where it is going)
            }
            let readK = T.old ? 1 : min(1, tH / Self.readT)          // (he commits early to where he thinks it lands and corrects as it comes: the last second takes the error out)
            var tx = landX + p.readErr * readK
            if t0 >= 2 { tx = landX + s * 0.45 + p.readErr * readK }
            if moveToo {
                p.wait = max(0, p.wait - dt * ((!Self.zoneOld && lastKind == .spike && players.indices.contains(lastHit) && players[lastHit].team != team) ? Self.spikeReactK : 1))          // (a smash: the jumper was seen, the decision comes sooner by this factor)
                if computerBlind, team == 1 { p.wait = max(p.wait, blindUntil - clock) }
                if p.wait <= 0 { p.wantX = tx; p.wantZ = landZ }
                else if !VolleyTuning.old, p.act == .stand {
                    // still making up his mind: he does not freeze, he drifts a little toward where it is going (a slow friendly player is not a statue)
                    let toX = tx - p.x, toZ = landZ - p.z, dd = max(0.001, (toX * toX + toZ * toZ).squareRoot())
                    if dd > 0.3 { p.wantX = p.x + toX / dd * 0.25; p.wantZ = p.z + toZ / dd * 0.25 }
                }
            }
            // a teammate calls for it
            if team == 0, !isHuman(i), p.calledSerial != touchSerial, tH < 2.4, lastHit >= 0 || tH < 1.6 {
                p.calledSerial = touchSerial
                events.append(.call(player: i))
            }
            let dist = simd_length(SIMD2(landX - p.x, landZ - p.z))
            let mateIdx = team * 2 + (i % 2 == 0 ? 1 : 0)
            let mateGoing = !VolleyTuning.old && players.indices.contains(mateIdx) && (players[mateIdx].act == .jump || players[mateIdx].act == .dive || players[mateIdx].act == .spike) && simd_distance(SIMD2(landX, landZ), SIMD2(players[mateIdx].x, players[mateIdx].z)) < 1.6          // (his partner is already up for it: he backs off and covers)
            if hitToo, !mateGoing, p.act == .stand, p.grounded, p.cooldown <= 0 {
                if let tJ = timeToHeight(hitH), tJ <= lead, dist < 0.6, ball.pos.x * s > -0.2 {
                    decideAttack(&p, t0: t0, pr: pr, near: abs(landX) < 1.95)
                    players[i] = p
                    action(i, ai: true)
                    return
                }
                if let tL = timeToHeight(T.ballR + 0.3), tL < 0.62, tL > 0.25, abs(landX - p.x) > 0.45, abs(landX - p.x) < T.diveReach, abs(landZ - p.z) < (T.hard && team == 1 ? 0.7 + 0.25 * pr.read : 0.7), ball.vel.y < 0.5, !(computerBlind && team == 1), !T.hard || (ball.pos.x * s > -0.3 && !(landX * s < p.x * s && abs(p.x) - T.netMargin < 0.25)),          // (never a dive at a ball that is between him and the net: the body would be turned away from it)
                   
                   !T.facing || ballInFront(i, at: SIMD2(landX, landZ), yaw: landX > p.x ? .pi / 2 : -.pi / 2) {
                    players[i] = p
                    players[i].act = .dive; players[i].actT = 0
                    players[i].tapQ = .good; players[i].tapT = clock
                    events.append(.dive(player: i, dir: landX > p.x ? 1 : -1))
                    return
                }
                if !T.old, let tJ = timeToHeight(hitH), tJ <= lead - 0.1, dist < Self.lungeD, ball.pos.x * s > -0.2 {
                    // the jump test failed (he is not under it) and the dive did not fit: a last-chance lunge at the ball instead of standing and watching it fall
                    p.wantX = landX; p.wantZ = landZ
                    decideAttack(&p, t0: t0, pr: pr, near: abs(landX) < 1.95)
                    players[i] = p
                    action(i, ai: true)
                    return
                }
            }
        } else if moveToo {
            // the other one covers or gets ready to attack
            let recv = players[d]
            p.wait = pr.react * 0.5
            switch t0 {
            case 0:
                let recvFront = abs(recv.x) < 1.45
                p.wantX = s * (recvFront ? T.backX : T.frontX)
                p.wantZ = max(-0.9, min(0.9, -recv.z * 0.7 + (recvFront ? 0 : 0.3)))
            case 1:
                // I just bumped: go to the net to attack the set
                p.wantX = s * 1.55; p.wantZ = max(-0.7, min(0.7, landZ * 0.6))
            default:
                // I just set: cover behind the spiker
                p.wantX = s * T.backX; p.wantZ = max(-0.8, min(0.8, -recv.z * 0.8))
            }
            if T.has(.cover, team: team), T.coverMask & (1 << min(t0, 2)) != 0 {          // (the spot is picked clear of where the ball is coming down, on the screen, and held)
                var side = p.gapSide
                let c = clearOnScreen(SIMD2(p.wantX, p.wantZ), of: SIMD2(landX + (t0 >= 2 ? s * 0.45 : 0), landZ), team: team, side: &side)
                p.gapSide = side
                if T.has(.hold, team: team) { hold(&p, key: touchSerial * 4 + 1, x: c.x, z: c.y) } else { p.wantX = c.x; p.wantZ = c.y }
            }
        }
        players[i] = p
    }

    /// The computer decides what its coming hit is: a spike, a tip, or a free ball over (by tier).
    private mutating func decideAttack(_ p: inout VolleyPlayer, t0: Int, pr: VolleyAIParams, near: Bool) {
        p.plan = .auto
        switch t0 {
        case 0:
            // the first touch: a bump to the partner, unless the ball is a gift near the net
            if ball.pos.y > T.netTop + 0.7, near, rng.next() < pr.attack * 0.5 { p.plan = .auto } else { p.plan = .auto }
        case 1:
            if rng.next() >= pr.set { p.plan = .free }
        default:
            if rng.next() >= pr.attack || !near { p.plan = .free }
            else if rng.next() < pr.tip { p.plan = .tip }
        }
        // a tip is a jump that pushes the ball over softly (no lean)
    }

    /// Blocks: the front player jumps when the attacker goes up.
    private mutating func aiBlock(_ p: inout VolleyPlayer, i: Int, pr: VolleyAIParams) {
        let team = p.team
        guard blockWanted[team], touches[1 - team] >= 2, p.act == .stand, p.grounded, abs(p.x) < 2.2 else { return }
        // only the front-most of the pair blocks
        let mate = team * 2 + (i % 2 == 0 ? 1 : 0)
        if players.indices.contains(mate), abs(players[mate].x) < abs(p.x) - 0.05 { return }
        // walk to the net opposite the attack
        if let tl = timeToHeight(1.8) {
            p.wantX = Self.side(team) * (T.netMargin + 0.05)
            p.wantZ = max(-T.zLimit, min(T.zLimit, zAfter(tl)))
        }
        guard !(isHuman(i) && !autoJump) else { return }
        // go up when the attacker does (after a human-sized reaction)
        let react = 0.04 + (1 - p.skill) * 0.25
        if players.contains(where: { $0.team == 1 - team && !$0.grounded && ($0.act == .jump || $0.act == .spike) && $0.actT > react && abs($0.x) < 2.4 }) {
            if abs(p.z - p.wantZ) < 0.7 { players[i].act = .block; players[i].actT = 0; p.act = .block
                players[i].tapQ = .good; players[i].tapT = clock
                events.append(.jump(player: i, dx: 0, dz: max(-0.5, min(0.5, (p.wantZ - p.z) * 0.9)), apex: T.blockApex(hops: p.stats.hops), block: true)) }
        }
    }

    // MARK: sync from the bodies

    mutating func setBody(_ i: Int, x: Float, z: Float = 0, lift: Float, top: Float, grounded: Bool, yaw: Float? = nil) {
        guard players.indices.contains(i) else { return }
        if let yaw { players[i].yaw = yaw }
        players[i].vx = (x - players[i].x) / (1.0 / 60); players[i].vz = (z - players[i].z) / (1.0 / 60)
        players[i].x = x; players[i].z = z; players[i].lift = lift; players[i].top = top; players[i].grounded = grounded
    }
    /// Puts the ball on the server's head now (the fade-in frames, before the match steps).
    mutating func placeBallOnHead() { if ballOnHead { hover(dt: 0) } }
    /// The glue says where the top of the head (or of the hat) is.
    mutating func setCrown(_ i: Int, _ c: SIMD3<Float>) { if players.indices.contains(i) { players[i].crown = c } }
    mutating func setSamples(_ i: Int, _ f: (inout [SIMD2<Float>]) -> Void) { if players.indices.contains(i) { f(&players[i].samples) } }
    /// The body says its move has finished (landed and settled).
    mutating func bodyDone(_ i: Int) {
        guard players.indices.contains(i) else { return }
        players[i].act = .stand; players[i].actT = 0; players[i].spikePlanned = false
    }
    mutating func forcePoint(team: Int) { awardPoint(team, out: false) }
    mutating func debugBall(pos: SIMD2<Float>, vel: SIMD2<Float>, z: Float = 0) { ball.pos = pos; ball.vel = vel; ball.z = z; ball.vz = 0 }
    mutating func debugTouches(_ t: [Int], last: Int) { touches = t; lastHit = last }
    /// Test aid: what a body is doing right now.
    mutating func debugAct(_ i: Int, _ act: VolleyAct, t: Float) { if players.indices.contains(i) { players[i].act = act; players[i].actT = t } }
    /// Capture aid: a rally in progress, with a few touches already in.
    mutating func debugRally(possession team: Int, touches count: Int) {
        phase = .rally; phaseT = 0; touches = [0, 0]; touches[team] = count; self.possession = team
        touchLog = Array(repeating: .good, count: count); servePending = false
    }
}

nonisolated extension VolleyTuning {
    static func walkSpeed(_ p: VolleyPlayer) -> Float { walkSpeed(speed: p.stats.speed) }
}
