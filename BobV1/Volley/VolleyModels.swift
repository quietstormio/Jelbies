//
//  VolleyModels.swift
//  Jelly Volleyball (the third earning game): the data. Tiers (ranks), the court's numbers, per-Jelbie volleyball stats (Speed, Power, Hops, Timing)
//  with their training gain rules, the tier unlocks, and the Drops. Pure values: no bodies, no screen.
//
//  The court is a side view along x: the net at x = 0, the player's team on the left (x < 0), two Jelbies a side, everybody on (or a step off) the plane z = 0.
//

import Foundation
import simd
import Observation

/// Every volleyball launch argument (`-VolleyDemo`, `-VolleyHitLog`, `-VolleyAidLog`, `-VolleyTier`, `-VolleySlow`, the A / B switches ...) is read through here: compiled in only for a Debug build, the simulator
/// (the Release build the capture scripts and tests use) and the standalone rig. A device Release build reads none of them: every read answers "not set", so the shipping rules and no log file are all it has.
nonisolated enum VolleyDev {
    #if DEBUG || STANDALONE || targetEnvironment(simulator)
    static let on = true
    #else
    static let on = false
    #endif
    static func object(forKey k: String) -> Any? { on ? UserDefaults.standard.object(forKey: k) : nil }
    static func bool(forKey k: String) -> Bool { on ? UserDefaults.standard.bool(forKey: k) : false }
    static func string(forKey k: String) -> String? { on ? UserDefaults.standard.string(forKey: k) : nil }
    static func double(forKey k: String) -> Double { on ? UserDefaults.standard.double(forKey: k) : 0 }
    static func integer(forKey k: String) -> Int { on ? UserDefaults.standard.integer(forKey: k) : 0 }
}

/// Measuring aid (simulator only): a number set by the launch argument `-<Name> x` or the environment variable `VOLLEY_<NAME>` (the test host gets it as TEST_RUNNER_VOLLEY_<NAME>), nil otherwise.
/// The game's own values are the defaults at the places that read it; a device build reads none.
nonisolated enum VolleyKnob {
    static func value(_ name: String) -> Float? {
        #if targetEnvironment(simulator)
        if let o = UserDefaults.standard.string(forKey: name), let f = Float(o) { return f }
        if let e = ProcessInfo.processInfo.environment["VOLLEY_" + name.uppercased()], let f = Float(e) { return f }
        #endif
        return nil
    }
}

nonisolated enum VolleyTier: String, CaseIterable, Codable, Sendable {
    case sandcastle, shore, reef, tidal
    var title: String { switch self { case .sandcastle: return "Sandcastle"; case .shore: return "Shore"; case .reef: return "Reef"; case .tidal: return "Tidal" } }
    var className: String { switch self { case .sandcastle: return "Starter"; case .shore: return "Rookie"; case .reef: return "Pro"; case .tidal: return "Champion" } }
    var blurb: String {
        switch self {
        case .sandcastle: return "Easygoing visitors. Learn the basics."
        case .shore: return "Quicker feet, sneakier hits."
        case .reef: return "They dig everything. Spike it down."
        case .tidal: return "The big wave. They almost never miss."
        }
    }
    var index: Int { VolleyTier.allCases.firstIndex(of: self) ?? 0 }
    var below: VolleyTier? { index > 0 ? VolleyTier.allCases[index - 1] : nil }
    /// How good the computer team is (0...1): feeds their stats and their mistakes.
    var skill: Float { (VolleyTuning.old ? [0.20, 0.45, 0.70, 0.92] : [0.14, 0.34, 0.56, 0.80])[index] }          // (2026-12-19: "a little lower", volleyball took too long; -VolleyOld keeps the old numbers)
}

nonisolated enum VolleyTuning {
    // court (world units; a Jelbie is ~1.35 tall and ~1.1 wide)
    static let halfCourt: Float = 2.7            // the side lines / back lines
    static let outLine: Float = 3.15             // a ball landing past this is out
    static let netTop: Float = 1.45
    /// The nearest a body's centre may come to the net plane (the half width of the body plus a margin), and the two zones: back and front.
    static let netMargin: Float = 0.9
    static let backX: Float = 2.5, frontX: Float = 1.1
    /// The drawn back line (VolleyScene.lx). A server tosses only from behind it: his centre at least `serveBehind` out (a body is ~1.1 wide, so he reads as standing behind the line), and he walks to `serveX`; `standLimit` is how far out a server may stand.
    static let drawnLine: Float = 2.95
    /// 2026-12-18 (the owner: "ensure the user can't serve until they're behind the line"): the WHOLE body is behind the line, not just its centre: `bodyHalf` is the half width of a Jelmiko (the harness body's 0.55),
    /// so the centre must be `bodyHalf` past the drawn line. The server walks a little beyond that to `serveX`, and may stand as far out as `standLimit`.
    static let bodyHalf: Float = 0.55
    /// (`-VolleyOld 1` keeps the old geometry: the centre behind the line.)
    static var serveBehind: Float { old ? drawnLine + 0.1 : drawnLine + bodyHalf }
    static var serveX: Float { old ? drawnLine + 0.25 : drawnLine + bodyHalf + 0.15 }
    static var standLimit: Float { old ? drawnLine + 0.45 : drawnLine + bodyHalf + 0.35 }
    /// How long a server may take to get behind the line before the serve starts anyway (struck from the nearest legal spot behind the line).
    static let serveStallSeconds: Float = 6.0
    static let netDepth: Float = 1.5             // the net runs from z = -netDepth to +netDepth
    static let ballR: Float = 0.34
    static let gravity: Float = 2.7              // floaty
    static let drag: Float = 0.10
    static let ballZ: Float = 0.06
    static let bodyTop: Float = 1.35             // a resting Jelbie's crown
    /// `-VolleyOld 1`: the play and the serve ball as they were before 2026-11-17 (the "before" numbers of the win-rate table and the serve-timing pin).
    nonisolated(unsafe) static var old: Bool = VolleyDev.bool(forKey: "VolleyOld")
    /// `-VolleyHard 1`: the harder-opponent tuning of 2026-11-24 (parked: off by default; the facing rule below is separate and on). With it off the play and the computer are as at install 10t.
    nonisolated(unsafe) static var hard: Bool = {
        #if STANDALONE
        if let v = ProcessInfo.processInfo.environment["HARD"] { return v != "0" }
        #endif
        return VolleyDev.bool(forKey: "VolleyHard")          // (off unless asked: the harder-opponent tuning is parked, see VolleyHardTests)
    }()
    /// 2026-12-18: the bug-fix half of the parked harder tuning, on by default and independent of `hard` (which keeps only the difficulty half): `guardFix` the ball that has just left a body is not hit by it again
    /// (the double hit that ended in a fourth-touch fault); `netFix` a shot is solved to clear the net with the ball's real drag and lands on the court (a smash is never pushed into the tape)(the third part of `hard`'s bug-fix half, the busy handover, is not shipped: the harness shows no fault it fixes, and it doubles the two-players-for-one-ball mix-ups).
    /// `-VolleyGuardFix 0` / `-VolleyNetFix 0` give the old play for the A/B.
    nonisolated(unsafe) static var guardFix: Bool = flag("VolleyGuardFix", env: "FIXGUARD")
    nonisolated(unsafe) static var netFix: Bool = flag("VolleyNetFix", env: "FIXNET")
    private static func flag(_ key: String, env: String) -> Bool {
        #if STANDALONE
        if let v = ProcessInfo.processInfo.environment[env] { return v != "0" }
        #endif
        return VolleyDev.object(forKey: key) == nil ? true : VolleyDev.bool(forKey: key)
    }
    /// `-VolleyFacing 0`: bodies do not turn to the ball and a touch may begin with the ball behind the hitter (as before 2026-11-24). Independent of `hard`: `-VolleyHard 0 -VolleyFacing 1` is the old play with only the facing rule.
    nonisolated(unsafe) static var facing: Bool = {
        #if STANDALONE
        if let v = ProcessInfo.processInfo.environment["FACING"] { return v != "0" }
        #endif
        return VolleyDev.object(forKey: "VolleyFacing") == nil ? true : VolleyDev.bool(forKey: "VolleyFacing")
    }()
    // match
    static let pointsToWin = 3               // rally scoring: first to 3, no win-by-2, no cap
    static let maxTouches = 3                // bump, set, spike
    static let pointPause: Float = 2.1
    static let serveWaitAI: Float = 1.1
    static let introSeconds: Float = 1.6
    // players
    /// A hit starts only with the ball in front of the hitter: inside this half angle of where he looks, or inside `overheadRadius` of him (right over his head).
    static let facingHalfAngle: Float = .pi / 3, overheadRadius: Float = 0.45
    static let restYaw: Float = 0.95             // 3/4 toward the camera, facing the net
    /// Two bodies on one side never come closer than this (centre to centre): a body is ~1.1 wide, plus a margin. `partnerGap` is how far apart two teammates' wishes are
    /// kept (the one nearer the ball keeps his spot, the other steps aside); `brainGap` is the least a step, jump or dive may end from the partner's body.
    static let bodyDiameter: Float = 1.1
    static let minCentreGap: Float = bodyDiameter + 0.5          // (the margin: a body's centre sways a little as it walks, and two steps can be taken at once)
    static let partnerGap: Float = bodyDiameter + 0.5, brainGap: Float = bodyDiameter + 0.5
    static let minGap: Float = 1.3              // teammates keep this far apart (the old wish-to-wish gap)
    /// A hook for the before / after measurements and captures: `-VolleyKeepApart 0` plays with the old rules (only the wishes of two computer teammates are pushed apart,
    /// and the bodies walk, jump and dive straight through each other).
    nonisolated(unsafe) static var keepApart: Bool = VolleyDev.object(forKey: "VolleyKeepApart") == nil ? true : VolleyDev.bool(forKey: "VolleyKeepApart")
    /// `q` (where a body is heading, from `p`) moved out to the circle of radius `brainGap` round the partner `m` when it is inside it (or a little more than his distance now, when
    /// he is closer already): the partner's body is a wall to walk, jump and dive round. `lane` (an x direction, away from the net) picks the way when everything is dead centre.
    static func clearOfMate(_ q: SIMD2<Float>, from p: SIMD2<Float>, mate m: SIMD2<Float>, lane: Float = 1, gap: Float = brainGap) -> SIMD2<Float> {
        let d0 = simd_distance(p, m)
        let dmin = d0 < gap ? min(gap, d0 + 0.15) : gap          // (already too close: the move must open the gap, not keep it)
        guard simd_distance(q, m) < dmin else { return q }
        var out = q - m
        if simd_length(out) < 1e-3 { out = p - m }
        if simd_length(out) < 1e-3 { out = SIMD2(lane, 0) }
        return m + simd_normalize(out) * dmin
    }
    /// 2026-12-18 (volley-stand-r2, the owner: "How is that returning the ball"): a STANDING hit needs the body under the ball. Measured on the real bodies: 44 % of the standing hits that missed by more than 0.2 m in depth
    /// were taken by a body held back by the brain's own keep-apart rule (the partner who is to take the ball was kept `brainGap` = 1.6 m from his partner's body: the ball comes down between the two), and the walk overshot its
    /// spot by up to 0.3 m. `takerGap`: how close the TAKER's body may come to his partner's body on his ground steps (jumps, dives, slides keep `brainGap`); `takerStop`: the taker's last steps never carry the root past his spot.
    /// `-VolleyTakerGap <m>` / `-VolleyTakerStop 0` for the A/B (simulator and tests only); both do nothing under `-VolleyOld 1`.
    nonisolated(unsafe) static var takerGap: Float = VolleyDev.object(forKey: "VolleyTakerGap") == nil ? 1.3 : Float(VolleyDev.double(forKey: "VolleyTakerGap"))
    nonisolated(unsafe) static var takerStop: Bool = flag("VolleyTakerStop", env: "TAKERSTOP")
    static let startX: [Float] = [-2.5, -1.1, 2.5, 1.1]
    /// 2026-12-18 (the end-on camera): the two team-mates' home / start / wait / receive spots sit this far apart ACROSS the court (z), so seen from behind one end they stand side by side with clear space
    /// between them instead of one drawn on top of the other (the x gap alone, 1.4, is mostly depth on screen). The back one stands at +spread/2 and the front one at -spread/2; the rivals mirror it, so the
    /// front rival is not in line with the player's front one. Inside `zLimit` (1.15) with a margin: 1.4 -> +-0.7. Old play (`-VolleyOld 1`) keeps the old +-0.35.
    nonisolated(unsafe) static var homeSpread: Float = VolleyDev.object(forKey: "VolleyHomeSpread") == nil ? 0.7 : Float(VolleyDev.double(forKey: "VolleyHomeSpread"))
    /// How far the rally's "ball is with the others" z target follows the home sides above instead of the old pull toward the middle (0 = old, 1 = fixed sides). Measured 12-18: 1 moves the computer's play too much (win cells +20), so it is a number, not a rule.
    nonisolated(unsafe) static var rallyZBlend: Float = VolleyDev.object(forKey: "VolleyRallyZ") == nil ? 0 : Float(VolleyDev.double(forKey: "VolleyRallyZ"))
    static var startZ: [Float] {
        let h = old ? 0.35 : homeSpread / 2
        return [has(.role, team: 0) ? roleZ(team: 0, back: true) : h, has(.role, team: 0) ? roleZ(team: 0, back: false) : -h,
                has(.role, team: 1) ? roleZ(team: 1, back: true) : -h, has(.role, team: 1) ? roleZ(team: 1, back: false) : h]
    }
    // MARK: the off-ball spots for the camera in use (2026-12-18, volley-gap-r2)
    /// The pair's off-ball spots are chosen so that, on the SCREEN, the two bodies stand at least `screenGap` apart along the screen's horizontal axis (cos az, -sin az) by construction
    /// (the back one and the front one of a team stand on opposite z sides, the side that adds to the x depth step instead of cancelling it), instead of being pushed apart afterwards.
    /// `-VolleyGapDesign 0` (or `-VolleyOld 1`) = the spots as before. `designAz` is the camera's azimuth (radians; the scene sets it each frame; the default is the phone's diagonal view, -66 degrees):
    /// at a side-on camera (the screen axis mostly along x) the old spots stand as they are.
    nonisolated(unsafe) static var gapDesign: Bool = devNumber("VolleyGapDesign", env: "VOLLEY_GAP_DESIGN").map { $0 != 0 } ?? true
    nonisolated(unsafe) static var designAz: Float = -66 * .pi / 180
    nonisolated(unsafe) static var screenGap: Float = devNumber("VolleyGapG", env: "VOLLEY_GAP_G").map { Float($0) } ?? 1.1
    /// The visitors' gap: they stand further from the eye and their cover decides the rally (the rig: a wider pair of defenders loses the middle of the court), so theirs is smaller and only their spots (not their reactions) are designed.
    nonisolated(unsafe) static var screenGapRival: Float = devNumber("VolleyGapGR", env: "VOLLEY_GAP_GR").map { Float($0) } ?? 0.8
    static func gap(team: Int) -> Float { team == 0 ? screenGap : screenGapRival }
    /// Which cover jobs are placed clear of the taker on the screen: bit 0 = after nobody has touched, bit 1 = after the bump (the next spiker's approach), bit 2 = after the set (`-VolleyGapCover n`, default 7).
    nonisolated(unsafe) static var coverMask: Int = devNumber("VolleyGapCover", env: "VOLLEY_GAP_COVER").map { Int($0) } ?? 7
    /// Capture / test aid (simulator and debug only): a launch default, else the process environment (the xctest host takes no launch switches).
    static func devNumber(_ key: String, env: String) -> Double? {
        guard VolleyDev.on else { return nil }
        if VolleyDev.object(forKey: key) != nil { return VolleyDev.double(forKey: key) }
        return ProcessInfo.processInfo.environment[env].flatMap { Double($0) }
    }
    /// An off-ball spot is held at least this long (seconds) unless the ball changes sides / a touch is made; a new spot nearer than `holdDead` (metres) to the held one is not taken.
    nonisolated(unsafe) static var holdSecs: Float = devNumber("VolleyGapHold", env: "VOLLEY_GAP_HOLD").map { Float($0) } ?? 0.5
    static let holdDead: Float = 0.3
    nonisolated(unsafe) static var wide: Bool = devNumber("VolleyGapWide", env: "VOLLEY_GAP_WIDE").map { $0 != 0 } ?? false
    static var screenAxis: SIMD2<Float> { SIMD2(cosf(designAz), -sinf(designAz)) }
    static var design: Bool { gapDesign && !old && abs(sinf(designAz)) > 0.3 }
    /// The parts of the design (for the A/B): the role spots, the held spots (off by default: measured no gain), the cover spots, the server's partner, the partner on the stick (the player's team: 29; the visitors: role + server's partner, 9, their cover decides the rally); and which teams (bit 0 = the player's, bit 1 = the visitors).
    enum Part: Int { case role = 1, hold = 2, cover = 4, serverMate = 8, stickMate = 16 }
    nonisolated(unsafe) static var partMask: Int = devNumber("VolleyGapParts", env: "VOLLEY_GAP_PARTS").map { Int($0) } ?? 29
    nonisolated(unsafe) static var partMaskRival: Int = devNumber("VolleyGapPartsR", env: "VOLLEY_GAP_PARTS_R").map { Int($0) } ?? 9
    nonisolated(unsafe) static var teamMask: Int = devNumber("VolleyGapTeams", env: "VOLLEY_GAP_TEAMS").map { Int($0) } ?? 3
    static func has(_ part: Part, team: Int) -> Bool { design && (team == 0 ? partMask : partMaskRival) & part.rawValue != 0 && teamMask & (1 << team) != 0 }
    /// The z of the back (or front) home / rally spot of a team: the back one on the screen-outer side so the pair is `screenGap` apart on screen.
    static func roleZ(team: Int, back: Bool) -> Float {
        let u = screenAxis, s: Float = team == 0 ? -1 : 1, screenGap = gap(team: team)
        let xc = u.x * s * (backX - frontX)
        var delta: Float
        if wide {          // (the old sides, back one on its old side, spread far enough that the y step wins over the x step)
            delta = (screenGap + abs(xc)) / abs(u.y)
            if xc * u.y > 0 { delta = -delta }
        } else {          // (the sides that add to the x step: the least spread)
            delta = max(0, screenGap - abs(xc)) / abs(u.y)
            if xc * u.y < 0 { delta = -delta }
        }
        delta = max(-2.0, min(2.0, delta))
        return back ? delta / 2 : -delta / 2
    }
    /// Depth: the players roam this far either side of the centre line; a ball landing past `outZ` is out; a body must be within `zReach` of the ball's depth to touch it.
    static let zLimit: Float = 1.15, outZ: Float = 1.75, zReach: Float = 0.78
    /// Timing: the Perfect and Good half windows (seconds, around the ideal tap) from the Timing stat; the wide ones are for assists.
    static func perfectWindow(timing: Float, wide: Bool) -> Float { (0.075 + 0.10 * clamp01(timing)) * (wide ? 1.8 : 1) }
    static func goodWindow(timing: Float, wide: Bool) -> Float { perfectWindow(timing: timing, wide: wide) + 0.14 * (wide ? 1.5 : 1) }
    /// The body block jumps a little higher than a plain hop.
    static func blockApex(hops: Float) -> Float { apex(hops: hops) * 1.05 + 0.04 }
    // movement: speed comes from step rate and stride, like racing (RaceTuning)
    static func stride(speed: Float) -> Float { 0.27 + 0.05 * clamp01(speed) }
    static func rate(speed: Float) -> Float { 3.0 + 1.2 * clamp01(speed) }
    static func walkSpeed(speed: Float) -> Float { stride(speed: speed) * rate(speed: speed) }
    // jumps
    static func apex(hops: Float) -> Float { 0.46 + 0.34 * clamp01(hops) }
    static let jumpGravity: Float = {
        #if STANDALONE
        if let v = ProcessInfo.processInfo.environment["JUMPG"], let f = Float(v) { return f }          // (the measuring loop only: how a shorter hang time would play)
        #endif
        return 7.0
    }()
    static func airTime(apex: Float) -> Float { 2 * (2 * apex / jumpGravity).squareRoot() }
    static let crouch: Float = 0.13
    static let diveReach: Float = 1.25
    // hits
    static func flightTime(power: Float, over: Bool) -> Float { over ? 1.75 - 0.5 * clamp01(power) : 1.8 }
    static func spikeTime(power: Float) -> Float { 0.95 - 0.40 * clamp01(power) }
    /// Aim error (u) of a hit: the timing stat tightens the human's; computer teams use the tier skill.
    static func aimError(timing: Float) -> Float { 0.55 * (1 - clamp01(timing)) + 0.06 }
    static func contactPad(timing: Float) -> Float { 0.02 + 0.10 * clamp01(timing) }

    static func clamp01(_ v: Float) -> Float { min(max(v, 0), 1) }

    // payout: a win pays 305 / 485 / 665 / 910 by tier, a loss 90 / 145 / 200 / 270 (a loss pays only if the player played, see VolleyFlow.settle)
    static func drops(win: Bool, tier: VolleyTier) -> Int {
        let w = [305, 485, 665, 910], l = [90, 145, 200, 270]
        return win ? w[tier.index] : l[tier.index]
    }
}

/// One Jelbie's volleyball stats, 0...1.
nonisolated struct VolleyStats: Codable, Equatable, Sendable {
    var speed: Float = 0.35, power: Float = 0.35, hops: Float = 0.35, timing: Float = 0.30
    var sessions = 0, day = 0, daySessions = 0
    var matches = 0, wins = 0
    init(speed: Float = 0.35, power: Float = 0.35, hops: Float = 0.35, timing: Float = 0.30) { self.speed = speed; self.power = power; self.hops = hops; self.timing = timing }
    init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        speed = c.value(.speed, speed); power = c.value(.power, power); hops = c.value(.hops, hops); timing = c.value(.timing, timing)
        sessions = c.value(.sessions, 0); day = c.value(.day, 0); daySessions = c.value(.daySessions, 0); matches = c.value(.matches, 0); wins = c.value(.wins, 0)
    }
    static func avg(_ a: VolleyStats, _ b: VolleyStats) -> VolleyStats {
        VolleyStats(speed: (a.speed + b.speed) / 2, power: (a.power + b.power) / 2, hops: (a.hops + b.hops) / 2, timing: (a.timing + b.timing) / 2)
    }
    /// The computer team of a tier.
    static func team(_ t: VolleyTier) -> VolleyStats {
        let s = t.skill
        let add: Float = VolleyTuning.hard ? 0.20 : 0          // (2026-11-24: the visitors are a lot quicker on their feet, by tier)
        let more: Float = VolleyTuning.hard ? 0.10 : 0          // (and a little stronger, higher and truer at the top)
        return VolleyStats(speed: min(1, 0.15 + 0.7 * s + add * (0.4 + s)), power: min(1, 0.2 + 0.6 * s + more * s), hops: min(1, 0.2 + 0.6 * s + more * s), timing: min(1, 0.2 + 0.7 * s + more * s))
    }
}

nonisolated enum VolleyTraining {
    static func diminishing(_ stat: Float) -> Float { powf(max(0, 1 - min(max(stat, 0), 1)), 1.5) }
}

nonisolated enum VolleyStatKind: String, CaseIterable, Sendable {
    case speed, power, hops, timing
    var title: String { rawValue.capitalized }
}

/// Wins, close losses and unlocks per tier (a win, or three close losses, opens the next tier; saved).
nonisolated struct VolleyRecord: Codable, Equatable, Sendable {
    var matches = 0, wins = 0, close = 0
    init(matches: Int = 0, wins: Int = 0, close: Int = 0) { self.matches = matches; self.wins = wins; self.close = close }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        matches = c.value(.matches, 0); wins = c.value(.wins, 0); close = c.value(.close, 0)
    }
}

@MainActor
@Observable
final class VolleyBook {
    private(set) var stats: [String: VolleyStats] = [:]
    private(set) var records: [String: VolleyRecord] = [:]
    var chosen: VolleyTier = .sandcastle
    var slowBall = false { didSet { if persists { defaults.set(slowBall, forKey: "volley.slowBall") } } }
    /// When the ball crosses to your side, control jumps to the teammate nearer the landing spot (a double-tap always wins for 2 s). On by default.
    var autoSwitch = true { didSet { if persists { defaults.set(autoSwitch, forKey: "volley.autoSwitch") } } }
    /// The teammate chosen in the lobby, by CHARACTER (nil = the first other Jelbie). Used only while it still names a Jelbie in the room other than the player.
    var partner: Int? { didSet { if persists { if let p = partner { defaults.set(p, forKey: "volley.partner") } else { defaults.removeObject(forKey: "volley.partner") } } } }
    @ObservationIgnored private let persists: Bool
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let dayKey: () -> Int
    static let key = "Volley.book.v1"
    nonisolated deinit {}

    private struct Saved: Codable {
        var stats: [String: VolleyStats]; var records: [String: VolleyRecord]; var chosen: VolleyTier
        init(stats: [String: VolleyStats], records: [String: VolleyRecord], chosen: VolleyTier) { self.stats = stats; self.records = records; self.chosen = chosen }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            stats = c.value(.stats, [:]); records = c.value(.records, [:]); chosen = c.value(.chosen, .sandcastle)
        }
    }

    init(persists: Bool = false, defaults: UserDefaults = .standard, dayKey: @escaping () -> Int = { MainActor.assumeIsolated { DayClock.shared.dayKey } }) {
        self.persists = persists; self.defaults = defaults; self.dayKey = dayKey
        guard persists else { return }
        slowBall = defaults.bool(forKey: "volley.slowBall")
        autoSwitch = defaults.object(forKey: "volley.autoSwitch") == nil ? true : defaults.bool(forKey: "volley.autoSwitch")
        partner = defaults.object(forKey: "volley.partner") == nil ? nil : defaults.integer(forKey: "volley.partner")
        if let s = SaveRecovery.decode(Saved.self, key: Self.key, defaults: defaults) { stats = s.stats; records = s.records; chosen = s.chosen }
    }

    func stats(character c: Int) -> VolleyStats {
        var s = stats["\(c)"] ?? VolleyStats()
        if s.day != dayKey() { s.day = dayKey(); s.daySessions = 0 }
        return s
    }
    func record(_ t: VolleyTier) -> VolleyRecord { records[t.rawValue] ?? VolleyRecord() }
    func unlocked(_ t: VolleyTier) -> Bool {
        guard let b = t.below else { return true }
        let r = record(b)
        return r.wins >= 1 || r.close >= 3
    }
    var unlockedTiers: [VolleyTier] { VolleyTier.allCases.filter(unlocked) }

    /// A match is over. Returns whether a new tier opened.
    @discardableResult
    func finishMatch(character c: Int, tier: VolleyTier, win: Bool, closeLoss: Bool) -> VolleyTier? {
        let before = Set(unlockedTiers)
        var r = record(tier)
        r.matches += 1
        if win { r.wins += 1 } else if closeLoss { r.close += 1 }
        records[tier.rawValue] = r
        var s = stats(character: c)          // (no stat creep: skills rise by spending Upgrade points, Upgrade/UpgradeBook.swift)
        s.matches += 1; if win { s.wins += 1 }
        stats["\(c)"] = s
        save()
        return unlockedTiers.first { !before.contains($0) }
    }

    /// Lifts one saved stat to `value` (never lowers it): the Upgrade menu's purchase.
    func raise(_ k: VolleyStatKind, to value: Float, character c: Int) {
        var s = stats(character: c)
        s.setValue(k, max(s.value(k), value))
        stats["\(c)"] = s
        save()
    }

    func save() {
        guard persists, let d = try? JSONEncoder().encode(Saved(stats: stats, records: records, chosen: chosen)) else { return }
        defaults.set(d, forKey: Self.key)
    }
}
