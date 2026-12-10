//
//  BlobBrain+Idle.swift
//  Room life (I1): the random things Bob does while he roams. Five behaviours on top of the locked walk:
//    RUN      a short dash across the rug (the walk's stride x1.2, step rate x1.125 = speed x1.35, a 5.5 deg forward lean, a bigger arm sweep);
//             about one run in three ends in a STUMBLE (a trip that keeps one foot down: lurch, arms flung out, a wobble, a catch, an embarrassed
//             shake, then he carries on walking);
//    JACKS    4...6 jumping jacks in place (the hop is the only thing that takes both feet off the floor; the stub arms swing up over the sides, the
//             feet go apart and together, a squash on landing, then a satisfied little bounce);
//    SIT      he settles into a sitting blob (squash, feet forward, half-closed eyes, slow breathing, an occasional content sway) and gets up;
//             the grumpy version is a slump facing a little away;
//    LOOK     turns to look at something with a curious lean;
//    YAWN     a stretch up (body elongates, stub arms up) with a yawn (the mouth opens for the yawn only).
//  Build B (2026-10-17, body-led running actions, all with stub arms and the feet under him): ZOOMIES = a fast low dash (run + stride 5 %, cadence 15 %,
//  more lean / bob / sway) ending in a dead stop with a big jelly wobble; SLIDE = a run into a belly slide (dive, slide ~0.9 u decelerating, pop up with a
//  wobble; `GaitDriver.slide`); SCOOT = 3...5 quick little bunny hops forward. `-RunMove zoomies|slide|scoot` makes the scheduler pick that one for captures.
//  The scheduler hook is `idleMaybeStart` (top of `pickAutonomous`); behaviours are weighted by mood (`IdleTable`), at most one special every
//  15...30 s, never the same one twice in a row. They never run during focus mode, a meal, Come here or a touch / throw get-up, and they yield
//  to those within 0.3 s (`idleGate`). Everything is a render-side or pose-side drive that is released at the end: the walk, the hop and the arm
//  capsules are the existing machinery.
//

import Foundation
import QuartzCore
import simd

typealias IdleMood = BlobMood

/// The zoomies urge and the okay table's share of fast moves.
enum IdleTuning {
    static let okayZoomies: Float = 2.8, okayRun: Float = 3.4          // (2026-10-20, "too bland": was 0.8 / 0.6)
    /// Seconds between forced zoomies / runs while awake in the daytime and not grumpy (a visible burst every few minutes). Vars so the suites can shorten it.
    nonisolated(unsafe) static var zoomUrge: ClosedRange<Float> = 30...55
    /// Seconds between the solo emotes (the treat slot, 2026-11-02): about one per 3 minutes per Jelbie.
    /// 2026-11-06 "play more often": 200...380 s divided by `treatSpeedUp` (the solo emotes carry vocals: hic, spin-hug, star-sigh...). A test sets the old range for its "before".
    static let treatSpeedUp: Float = 1.3
    nonisolated(unsafe) static var treatGap: ClosedRange<Float> = (200 / treatSpeedUp)...(380 / treatSpeedUp)
    /// The first urge, seconds after he starts roaming (a Jelly that is not first waits longer: `zoomUrge` = this + 35 s per Jelly id once he is wired).
    nonisolated(unsafe) static var zoomUrgeFirst: Float = 10
    /// Room coverage (2026-10-21, "they stay in the centre too much"): the rug-centre circle counted as "the centre", the seconds near it after which the
    /// roam goal score pushes him fully to the edges, the stand after a leg (x `idleLively`), and the wait after a wander pick that started no special.
    static let centreRadius: Float = 1.5
    static let centreDwellFull: Float = 15
    static let restAfterLeg: ClosedRange<Float> = 1.5...3.5
    static let wanderPickWait: ClosedRange<Float> = 3...6
    /// A friend who just began a move blocks the same move (and its family) for this long (seconds): no copycats a moment after the friend.
    static let echoWindow: Float = 5
}

enum IdleKind: String, CaseIterable, Sendable {
    case wander, run, stumble, jacks, sit, slump, look, yawn, zoomies, slide, scoot, sleep
    // solo antics (2026-10-19), all built from the existing moves: BlobBrain+Antics.swift
    case tail          // spin in place 1...3 turns after his own tail, then a dizzy wobble
    case flop          // plops down flat (squash, a lean over) and wobbles back up
    case window        // walks nowhere: turns to the back wall and looks out of the nearest window
    case peek          // goes to the end of the sofa, ducks and peeks out
    case stretch       // the yawn's stretch without the yawn
    case bounce        // 3...5 happy hops on the spot
    case sway          // sits and sways to the music
    // decor (2026-10-19): things he does with the store's decor, built from the existing moves: BlobBrain+Decor.swift
    case decorSit      // walks onto a beanbag / cushion and settles into it (the sit, a little lower), then gets up
    case decorBoop     // walks up to the potted plant and boops it (a lean in, a nudge; the leaves wiggle)
    case decorKick     // walks into the ball: it rolls away (once or twice)
    case decorHop      // walks onto the bouncy mat and bounces on it (the happy bounce)
    case decorPeek     // goes to the toy box and leans over to peek in
    case decorSlide    // (batch 2) climbs the slide's steps, sits on the platform, rides down and exits with a squash
    case decorHopscotch  // (Park) hops square to square along the hopscotch court, a wiggle at the end; friends queue and follow (BlobBrain+Hopscotch.swift)
    // mid-walk flourishes + the jump for joy + two reaction moves (2026-10-20): BlobBrain+Flourish.swift
    case skipHop, hopscotch, legSpin, trot, stopLook, joy, giggle, startle
    case sigh          // a slow inhale, a long exhale and a slump, sleepy / worried face
    case hmph          // grumpy puff: squash widens, angry brows, a quick turn-away and a small stomp
    // characters (2026-10-20): Lavender's chicken-like flap-hop (BlobBrain+FlapHop.swift); the others' features only move with the body
    case flapHop
    // Pip's tail emotes (2026-10-28, Pip only): BlobBrain+TailPlay.swift
    case tailThump     // lifts the tail and thumps it on the floor 2...3 times
    case tailHug       // curls the tail round to his side and hugs the tip with his stubby arms
    // liveliness round (W2, 2026-10-22): BlobBrain+Lively.swift
    case shake         // wet-dog shake: a fast body wiggle, standing
    case lieDown       // flops flat on the floor, lies there a few seconds, pushes back up
    case chirp         // a little perk-up and a chirp
    case soccerKick    // (soccer) walks up behind the soccer ball and stomp-kicks it; dribbles it; shoots at the mini goal and celebrates: BlobBrain+Soccer.swift
    // solo emotes (2026-11-02, g-emotes1): standing pose emotes, feet planted, stubby arms: BlobBrain+Emotes.swift
    case hiccup        // a surprised "hic!" squash-bounce straight up, then an embarrassed look around (a second tiny hic)
    case dizzyWobble   // a woozy circular sway with dazed eyes, then a shake-off wiggle (also follows the spin antic now and then)
    case politeBow     // a sweet bow: forward ~0.35 rad, a slight head dip, a hold, then up
    case bellyDrum     // pats the belly with both stubby arms alternately, the body jiggling with each pat
    case tailWag             // Pip's "Tail wag": stays put, faces the way he faces, sways the tail slowly (1.6 Hz, body leaning with it) for ~3.2 s with a happy face, then rests (no turn, no spin)
    case signatureFlourish   // the species' own: Pip wags the tail, wings flutter, Moss spins the daisy, Teddy wiggles ears + pom, Bob a proud jiggle
    // Play mode (2026-11-02, g-playtoss): BlobBrain+PlayToss.swift
    case tossHeader    // a hop on the spot, the ball meets the crown at the top
    case tossBump      // walks round behind the ball, turns onto the line and stomp-bumps it toward the player
    // batch 2 (2026-11-02, g-emotes3): BlobBrain+Emotes2.swift. Treats registered in EmoteTreats.batch2 (NOT in the idle weight tables); the last three answer the player.
    case stargazing    // NIGHT: waddles to a window, looks up with starry eyes, a slow happy sway, a little sigh
    case proudStrut    // chest-out high-knee march on the spot with a head-high bounce, then a happy hop (after a win, or rarely when very happy)
    case floorNapFlop  // really sleepy: flops flat on his belly (sploot), eyes closed for 3...6 s, then up (or straight into bed at bedtime)
    case tapTilt       // (player) a tap on the glass near him: he turns and tilts his head toward it with a curious "hm?"
    case welcomeWiggle // (player) the app is opened again after a short break: an excited welcome wiggle
    case checkIn       // (player) nobody has touched the screen for a while: he turns to you and asks "hello?"
    // Shop tricks that are new moves (trick plan, stage 1): trick-only, never picked by the scheduler: BlobBrain+Tricks.swift
    case sing          // turns to the camera, a breath, a short tune (mouth on each note, head up, a sway), the last note held, a small bow
    // Stage 2 of the trick plan (BlobBrain+Tricks.swift, +TrickHops.swift): trick-only too
    case superSpring   // crouches very low (held, trembling), launches about twice a normal hop with the arms up, a big landing squash and jiggle, a small rebound
    case corkscrew     // the flip's machinery with the turn about the vertical axis: a high jump with one full twist, a squishy landing, a held ta-da
    case oneLegSpin    // up on one foot (the other lifted out to the side), a full pirouette, a wobble, a landing
    case hula          // the hips circle round and round with the feet planted, faster and faster; the head stays over the spot, the arms sway, a ta-da
    // Stage 3 of the trick plan (prototypes: BlobBrain+Moonwalk.swift, TrickAcro.swift): trick-only too
    case moonwalk      // three-quarter on: glides smoothly BACKWARD while the feet alternate as if stepping forward (one heel up, the other sliding back flat), a point, a walk back
    case backBounce    // side on: sits back, tips onto his back, bounces on it like a ball with the feet kicking, springs back onto his feet
    case headstand     // side on: tips forward onto his head, the feet kick in the air, a held beat, pops over upright
    // the bears' own (2026-12-02, Teddy + Panda only, refused for every other species): BlobBrain+Roar.swift
    // wave 1 of the species signature moves (2026-12-02, one species each, refused for every other: BlobBrain+SigMoves.swift)
    case pearlyWings   // Pearl: stands tall, the wings fan wide open and flutter slowly while a sparkle burst rises (no hop)
    case rainbowGlow   // Opal: a rainbow band sweeps up through the body (twice) while Opal does a happy bounce-turn on the spot
    case puddingJiggle // Moomoo: a big wobbly squash-stretch jiggle of the whole body like a shaken pudding, feet planted
    case goldenGleam   // Goldie: chest puffed, chin up, a bright gleam sweeps across the body and a sparkle "ting"
    case moonlitSway   // Stargazer: looks up, arms reach up, a slow dreamy standing sway while small stars twinkle round the head
    case alienHover    // Matcha: the antenna tips glow green and blink twice (beep-boop) with radio rings, then the whole body floats a few cm up on a pale-green light, a slow bob, a soft landing
    case antennaShake  // Matcha: a small tilt and wind-up, both antennas shiver fast and springy, the tips wobble and settle with an overshoot, a tiny happy shimmy
    // wave 2 + Berry (the held-back specials, ready for release: BlobBrain+SigMoves2.swift)
    case cosySnuggle, rosyBlush, sunsetGlow, tideSway, lagoonGlow, ribbonSwirl, mirrorShine, rubyGlow, zestyBounce, cloverLuck, sapphireGlow, daydreamFloat, pennyShine, berryBloom, blueFlash
    case roseGleam, titaniumShine   // Rose Gold 27 / Titanium 28 (12-10): Goldie's gleam and Silver's mirror shine under their own kind (the same animation and the same clip, BlobBrain+SigMoves.swift)
    case candySwirl    // Sugar Cloud: one slow soft spin in place with a helix of tiny pastel sparkles spiralling round the body
    case roar          // a small crouch, rears up leaning a little forward, arms up like claws, a wide rawr with a bear thought bubble, a small shake, settles
}

/// Mood -> which behaviours he picks from. `.wander` = no special this time (the existing wander table, slow and small when grumpy).
enum IdleTable {
    static func weights(_ m: IdleMood) -> [(kind: IdleKind, weight: Float)] {
        switch m {
        case .happy: return [(.run, 4.5), (.jacks, 3), (.zoomies, 5.0), (.slide, 1.4), (.scoot, 1.6), (.look, 0.8), (.joy, 3), (.wander, 2)]
        case .okay: return [(.sit, 1.5), (.look, 2), (.yawn, 0.8), (.joy, 0.8), (.scoot, 0.8), (.zoomies, IdleTuning.okayZoomies), (.run, IdleTuning.okayRun), (.wander, 2)]          // (zoomies + runs in okay too: the happy table alone almost never came up)
        case .grumpy: return [(.slump, 3), (.wander, 2)]
        }
    }
    /// Time of day on top of the mood table: at night the lively moves fade and sit (nap) / yawn grow; in the morning yawn (stretch and wake) grows.
    /// With night = morning = 0 this is exactly `weights(m)`.
    static func weights(_ m: IdleMood, night: Float, morning: Float, sleep: Bool = false, antics: Bool = false, music: Bool = false, anticMul: Float = 1, decor: Set<IdleKind> = []) -> [(kind: IdleKind, weight: Float)] {
        var w = weights(m)
        if antics { w = anticWeights(m, base: w, music: music, mul: anticMul) }
        if !decor.isEmpty { w += decorWeights(m, offers: decor) }
        guard night > 0.001 || morning > 0.001 else { return w }
        func add(_ k: IdleKind, _ x: Float) {
            if let i = w.firstIndex(where: { $0.kind == k }) { w[i].weight += x } else { w.insert((k, x), at: 0) }
        }
        for i in w.indices where w[i].kind != .wander && w[i].kind != .sit && w[i].kind != .yawn && w[i].kind != .slump && w[i].kind != .sleep
            && w[i].kind != .stretch && w[i].kind != .window && w[i].kind != .sway && w[i].kind != .decorSit && w[i].kind != .sigh && w[i].kind != .hmph && w[i].kind != .tailHug { w[i].weight *= BlobBrain.fastKinds.contains(w[i].kind) ? 1 - 0.75 * night : max(0.5, 1 - 0.75 * night) }          // (the calm ones keep half their weight: the one who is still up at night keeps doing things; the fast ones still fade)
        add(.sit, (sleep ? 1.5 : 4) * night)
        add(.yawn, 2.5 * night + 3 * morning)
        if antics { add(.stretch, 1.5 * morning) }
        return w
    }
    /// The extra solo antics on top of a mood's table (the room life; the headless suites that predate them do not ask for them). The wander share shrinks
    /// so something visible happens more often.
    static func anticWeights(_ m: IdleMood, base: [(kind: IdleKind, weight: Float)], music: Bool, mul: Float = 1) -> [(kind: IdleKind, weight: Float)] {
        var w = base
        let extra: [(IdleKind, Float)]
        switch m {
        case .happy: extra = [(.bounce, 2.6), (.tail, 1.8), (.stretch, 1.0), (.window, 1.4), (.flop, 1.2), (.peek, 0.9), (.sway, music ? 2.0 : 0),
                              (.skipHop, 1.6), (.hopscotch, 0.9), (.legSpin, 1.0), (.trot, 1.2),
                              (.shake, 1.2), (.lieDown, 0.9), (.chirp, 1.6), (.tailThump, 1.4), (.tailHug, 0.4)]          // (2026-10-20: the skip / hopscotch / spin / trot flourishes also start from standing; the 2026-11-02 solo emotes are NOT in this table: `treatWeights`, their own slot)
        case .okay: extra = [(.window, 1.8), (.stretch, 1.6), (.tail, 0.8), (.peek, 0.8), (.flop, 0.6), (.bounce, 0.8), (.sway, music ? 2.0 : 0),
                             (.skipHop, 1.0), (.hopscotch, 0.5), (.legSpin, 0.6), (.trot, 0.8), (.sigh, 0.8),
                             (.shake, 1.2), (.lieDown, 1.4), (.chirp, 1.2), (.tailThump, 0.5), (.tailHug, 1.3)]
        case .grumpy: extra = [(.window, 1.0), (.stretch, 0.6), (.hmph, 2.4), (.sigh, 1.2), (.shake, 0.6), (.lieDown, 0.8)]
        }
        for (k, x) in extra where x > 0 { w.append((k, x * mul)) }
        if let i = w.firstIndex(where: { $0.kind == .wander }) { w[i].weight = 0.6 }
        return w
    }
    /// The solo emotes (2026-11-02) are ADDITIONS on top of the r1053 table, never part of it: a separate slot (`IdleState.treat` clock, BlobBrain+Idle `idleMaybeStart`) so the
    /// old moves keep every pick they had (r1053 -> r1055 had folded them into the weighted table and every old kind lost ~10-15 % of its picks).
    static func treatWeights(_ m: IdleMood) -> [(kind: IdleKind, weight: Float)] {
        switch m {
        case .happy: return [(.hiccup, 0.6), (.dizzyWobble, 0.35), (.politeBow, 0.7), (.bellyDrum, 0.8), (.signatureFlourish, 1.1)]
        case .okay: return [(.hiccup, 0.6), (.dizzyWobble, 0.3), (.politeBow, 0.5), (.bellyDrum, 0.4), (.signatureFlourish, 0.6)]
        case .grumpy: return []
        }
    }
    /// The special (non-wander) behaviours of a mood.
    static func set(_ m: IdleMood) -> Set<IdleKind> { Set(weights(m).map { $0.kind }.filter { $0 != .wander }) }
    /// Weighted pick, never `last`. `r` in 0..<1.
    static func pick(_ m: IdleMood, last: IdleKind?, r: Float, night: Float = 0, morning: Float = 0, sleep: Bool = false, antics: Bool = false, music: Bool = false,
                     cooling: Set<IdleKind> = [], anticMul: Float = 1, decor: Set<IdleKind> = [], recent: Set<IdleKind> = [], scale: ((IdleKind) -> Float)? = nil, family: VarietyFamily? = nil) -> IdleKind {
        // never the same special twice in a row (unless the mood has only one), and none that is still on its own cooldown
        var w = weights(m, night: night, morning: morning, sleep: sleep, antics: antics, music: music, anticMul: anticMul, decor: decor).filter { $0.kind != last || $0.kind == .wander || set(m).count < 2 }
        if let family { let f = w.filter { BlobBrain.varietyFamily($0.kind) == family }; if !f.isEmpty { w = f } }          // (the shuffle-bag's family, when the table has one)
        if let scale { for i in w.indices { w[i].weight *= scale(w[i].kind) } }
        if !cooling.isEmpty { let f = w.filter { !cooling.contains($0.kind) }; if !f.isEmpty { w = f } }
        if !recent.isEmpty { let f = w.filter { $0.kind == .wander || !recent.contains($0.kind) }; if f.contains(where: { $0.kind != .wander }) { w = f } }          // (his own last three picks stay out while there is anything else)
        let total = w.reduce(0) { $0 + $1.weight }
        var x = r * total
        for e in w { if x < e.weight { return e.kind }; x -= e.weight }
        return w.last!.kind
    }
}

struct IdleState {
    var dizzyEnd = false                        // the dizzy spin trick: the spin (.tail) must end in the dizzy wobble (reset by `idleBegin`)
    var kind: IdleKind?                         // the running behaviour (nil = none)
    var last: IdleKind?
    var cooldown: Float = 9                     // seconds until the next special may start
    var restSlot = false                        // rest-more-r1: this sit / lie came from the rest slot (RestMore.swift), not from the table
    var restArmed = false, restUrge: Float = 0   // the slot's own clock (s until the next urge)
    var treat: Float = 90                       // seconds until the next solo emote may start (its own clock: they come on top of the cooldown cycle, they do not take its picks)
    var t: Float = 0                            // seconds since the behaviour began
    var phase = 0
    var phaseT: Float = 0
    var k: Float = 0                            // posture blend 0...1 (sit / slump / look / yawn)
    var hold: Float = 0                         // seconds of the held phase
    var sign: Float = 1
    var yielding = false
    var yieldT: Float = 0
    var target = SIMD2<Float>.zero              // the run's goal
    var stumbleAt: Float = 0                    // distance to the goal at which the run trips (0 = no trip)
    var steps = 0
    var baseYaw: Float = 0
    var goalYaw: Float = 0
    // jumping jacks
    var reps = 0, hop = 0, landT: Float = 0, jackA: Float = 0, jackRoll: Float = 0
    var counts: [IdleKind: Int] = [:]
    var tooFar = false
    // decor
    var decorUID = -1
    var decorGo = false                         // walking to the piece (false once he is at it)
    var decorKicked = false
    var decorBooped = false
    /// The beanbag sit (hop on, rest on top, hop off): 0 turn to the bag, 1 hopping on, 2 on top, 3 hopping off.
    var bagStage = 0
    /// Walks to a seat re-planned after a given-up leg (BlobBrain+Decor decorArrived).
    var decorRetry = 0
    /// Which seat of a multi-seat piece he is on, and how far the rocking seat has carried him (so he follows it by the difference).
    var seat = 0
    var seatShift = SIMD2<Float>.zero
    var cuddle: Float = 0
    /// The slide: 0 climb, 1 sit on the platform, 2 ride, 3 exit; the distance ridden along the path.
    var slideStage = 0
    var slideS: Float = 0
    var slideStep = 0
    /// A flourish: the goal of the walk it interrupted (nil = it started from standing).
    var resume: SIMD2<Float>?
    /// A reaction in progress (BlobBrain+React.swift): what it is and who it is about.
    var reaction: ReactionKind?
    /// Soccer (BlobBrain+Soccer.swift): the mode, stage, kick line and target of the running kick / dribble / shot.
    var soccer = SoccerIdle()
    /// Play mode's bump (BlobBrain+PlayToss.swift).
    var toss = TossIdle()
    /// The lie-down's snuggle: where he eases to (the last measured gap to a lying neighbour) and the seconds to the next measurement (BlobBrain+LieClear).
    var snugGoal: SIMD2<Float>?
    var snugNext: Float = 0, snugRuns = 0
    /// The window antic: walking to the window (true) before the look (W2).
    var windowGo = false
    /// Moves begun by this Jelly lately (seconds left): a friend may not echo them (kindCooling).
    var echo: [IdleKind: Float] = [:]
    /// His last three own (non-flourish) picks, newest last.
    var recent: [IdleKind] = []
    /// The Shop tricks of stage 2 (BlobBrain+Tricks.swift): the running move's own state, and "fail the next one" (the Jelly Show sets it before a trick it means to flop;
    /// the move reads it once when it starts).
    var trick = TrickIdle()
    var trickFailNext = false
}

extension BlobBrain {
    static let runLean: Float = 12 * .pi / 180        // a real run leans 10-15 deg (was 5.5)
    static let runArmGain: Float = 1.1
    static let runTuck: Float = 1.6                    // swing-foot lift x(1 + this) at full run: the feet tuck up under him
    static let runBound: Float = 0.085                 // airborne rise per stride (world units)
    /// Per-character run feel from the personality data (Pip energetic: quicker, bouncier; Moss calm: smoother; Lavender floaty: long hang).
    var runChar: (rate: Float, bounce: Float, hang: Float, flutter: Float) {
        switch personalityKey {
        case .spines: return (1.06, 1.0, 0.0, 0)          // (bounce was 1.25: Pip's head bobbed visibly more than the others')
        case .daisy: return (0.96, 0.8, 0.0, 0)
        case .wings: return (0.98, 1.1, 0.12, 1)
        default: return (1, 1, 0, 0)
        }
    }
    /// The run's body: forward lean that builds with speed (eased) and banks into turns, an eased bound each stride (anticipation dip, ease-out rise,
    /// a hang at the top, an ease-in snappy landing), touch-down squash, a lagged follow-through spring (body + head-top wobble), the crouch-launch and the skid-stop.
    func runPose(_ a: Float) {
        let u = feet.stepU, w = runW, dt = max(runDt, 1e-3), ch = runChar
        let ws = w * w * (3 - 2 * w)                                             // lean builds smoothly
        pitch += Self.runLean * ws
        let top = 0.46 + ch.hang
        let h: Float
        if u < top { let s = u / top; h = 1 - (1 - s) * (1 - s) } else { let s = (u - top) / (1 - top); h = 1 - s * s * (1 + 0.35 * s) }
        runAir = max(0, Self.runBound * ch.bounce * a * w * h)
        lift += runAir
        let land = powf(max(0, 1 - u / 0.2), 1.6), land2 = max(0, (u - 0.82) / 0.18)      // snappy touch-down squash; the anticipation before push-off
        let target = w * (0.07 * sinf(.pi * u) - 0.12 * ch.bounce * max(land, land2))
        squash += target
        lift -= 0.012 * w * land2 * a                                             // anticipation: a tiny sink before the push
        // follow-through: a damped spring chasing the bounce's squash, so the body lags a few frames and overshoots on landings
        runSpringV += ((target - runSpring) * 260 - runSpringV * 11) * dt
        runSpring += runSpringV * dt
        let lag = runSpring - target
        squash += lag * 0.8
        pitch += lag * 1.4                                                         // the head-top wobble on landings
        // banking: lean into the turn (smoothed yaw rate)
        let dy = wrapAngle(yaw - runYawPrev); runYawPrev = yaw
        runYawRate += (dy / dt - runYawRate) * min(1, dt * 8)
        roll += max(-0.06, min(0.06, runYawRate * 0.035)) * w
        // crouch-launch: the first of the blend sinks and pitches in; skid-stop: lean back, squash, then the spring settles
        if runFalling {
            let sk = sinf(.pi * min(1, w)) * 0.5 + 0.5 * w
            pitch -= (0.05 + 0.2 * sk) * w
            squash -= 0.07 * sk
        } else if w < 0.7 {
            let cr = sinf(.pi * w / 0.7)
            lift -= 0.02 * cr; squash -= 0.05 * cr; pitch += 0.04 * cr
        }
    }
    /// 2026-10-18: the roaming walk is ~14 % faster (stride x1.143, cadence unchanged, so speed = stride x rate stays slip-free; a faster cadence made the turn-in-place steps of the zoomies loop come off the belly); the boost is off whenever a run / zoomies / slide (or its
    /// blend-out) is on, so the run / zoomies / slide keep their tuned, feet-attached gait exactly (`runW` = 1 gives the old numbers).
    static let walkBoost: Float = 1.1427
    var walkBoostNow: Float { walkBoostK }
    /// Waits between behaviours: half while the player is watching (the stage turns `watching` on in the room; the headless suites leave it off).
    var idleLively: Float { (watching ? 0.35 : 1) * (perkFlags.bouncy ? 0.7 : 1) }
    var runStrideMul: Float { (1 + 0.24 * runW + 0.0 * zoomW) * walkBoostNow }
    var runRateMul: Float { 1 + 0.17 * runW * runChar.rate + 0.20 * zoomW }

    var idleActivity: Activity {
        switch idleState.kind {
        case .run, .stumble, .zoomies, .decorKick, .soccerKick, .tossBump: return .walking
        case .shake, .jacks, .slide, .scoot, .bounce, .tail, .flop, .skipHop, .hopscotch, .legSpin, .joy, .giggle, .startle, .flapHop, .tailThump, .hiccup, .dizzyWobble, .bellyDrum, .signatureFlourish, .tailWag, .tossHeader, .sing, .hula, .superSpring, .corkscrew, .oneLegSpin, .moonwalk, .backBounce, .headstand: return .playing
        case .roar, .pearlyWings, .rainbowGlow, .puddingJiggle, .goldenGleam, .moonlitSway, .candySwirl, .antennaShake, .alienHover, .cosySnuggle, .rosyBlush, .sunsetGlow, .tideSway, .lagoonGlow, .ribbonSwirl, .mirrorShine, .rubyGlow, .zestyBounce, .cloverLuck, .sapphireGlow, .daydreamFloat, .pennyShine, .berryBloom, .blueFlash, .roseGleam, .titaniumShine: return .playing
        case .trot: return .walking
        default: return .lookingAround
        }
    }

    // MARK: scheduler

    /// Called from `pickAutonomous` (a pick is due, script .none): starts a special when the cooldown is over. True = a behaviour started.
    func idleMaybeStart(_ sim: SoftBody) -> Bool {
        let probe = PerfProbe.begin(); defer { PerfProbe.end("idleMaybeStart", probe) }
        if hoverHold { return false }
        if sleepEnabled, runMoveDemo == nil, idleState.kind == nil, !held, attached, sleepWanted(), idleStart(.sleep, sim) { return true }
        if hmphMaybeStart(sim) { return true }
        if treat2MaybeStart(sim) { return true }          // (batch-2 treats: BlobBrain+Emotes2.swift; EmoteTreats.selfSchedule = false hands them to the treat slot)
        if idleState.kind == nil, !held, attached, sigAutoMaybeStart(sim) { return true }          // every species' own signature move now and then (home + park: BlobBrain+SigMoves2.swift)
        if idleState.kind == nil, !held, attached, flapHopMaybeStart(sim) { return true }          // Lavender's flap-hop urge (its own 25...40 s clock, BlobBrain+FlapHop.swift)
        guard idleState.kind == nil, !held, attached else { return false }
        // (W2: a due urge does not wait out the cooldown of the special before it: measured at 13 solo dashes per 10 min in the okay room with the cooldown in the way)
        // the zoomies urge: a burst of energy every few minutes (not at night, never grumpy, one of the two fast Jellies at a time)
        if (sleepEnabled || anticsEnabled), runMoveDemo == nil, zoomUrge <= 0, idleMood != .grumpy, idleNight < 0.5, idleDeepNight < 0.5, !race.active, fastOthers() < 2 {
            let ur = rand()
            var k: IdleKind = ur < 0.5 ? .zoomies : (ur < 0.85 ? .run : .slide)
            if idleState.recent.contains(k) || kindCooling.contains(k), let alt = [IdleKind.zoomies, .run, .slide].first(where: { !idleState.recent.contains($0) && !kindCooling.contains($0) }) { k = alt }          // (not his own last pick again, nor what a friend just did)
            let blockedByFriend = anticsEnabled && kindCooling.contains(k)          // (no dash is free: a friend is in one right now - wait a moment, never start the same moment's twin)
            let started = !blockedByFriend && idleStart(k, sim)
            zoomUrge = started ? rand(IdleTuning.zoomUrge.lowerBound, IdleTuning.zoomUrge.upperBound) : (blockedByFriend ? rand(1.5, 3) : 20)
            if started {
                if anticsEnabled { kindCooldownStart(k) }
                if k == .zoomies { socialOfferZoomies(sim) }
                return true
            }
        }
        // rest-more-r1: the occasional sit / lie in place. Only in the dead time of the special cooldown (a body whose next pick is due keeps it): the rest never takes an emote's pick, it fills the walking
        if RestMore.on, idleState.cooldown > RestMore.minCooldown || idleState.restUrge < -RestMore.lateAfter, restSlotMaybeStart(sim) { return true }          // (a rest that has waited `lateAfter` s for a dead window takes the next pick: otherwise the share stays at half)
        guard idleState.cooldown <= 0 else { return false }
        if anticsEnabled, runMoveDemo == nil, idleState.treat <= 0, treatMaybeStart(sim) { return true }
        let decorOffers: Set<IdleKind> = anticsEnabled && !decorLocked ? Self.decorOffers() : []
        // a toy is out: a direct chance (ToyTuning.directChance) to go and play with one, before the bag; not the toy he used last, at least directGap s between his sessions
        if anticsEnabled, runMoveDemo == nil, !decorOffers.isEmpty, idleNight < 0.6, variety.now - toy.lastDirect >= (outingPlay ? ParkPlayTuning.directGap : ToyTuning.directGap), rand() < (outingPlay ? ParkPlayTuning.directChance : ToyTuning.directChance) * (idleMood == .grumpy ? ToyTuning.grumpyShare : 1) {          // (toy-audit-r1: a grumpy one plays too, the kick / hop toys, at about half the rate; he never refuses a toy outright)
            var kinds = Array(decorOffers)
            if idleMood == .grumpy { kinds = kinds.filter { $0 == .decorKick || $0 == .decorHop } }
            for i in kinds.indices.reversed() where i > 0 { kinds.swapAt(i, min(i, Int(rand() * Float(i + 1)))) }
            for k in kinds where !varietyPeerJustStarted(k) && !(MoveMix.on && k == .soccerKick && rand() < MoveMix.soccerSoloSkip) && decorStart(k, sim) {          // (MoveMix round 3b: the scheduler's own solo soccer kicks come half as often: the soccer urge and the follow-ups make the moments, with passes)
                toy.lastDirect = variety.now; idleState.cooldown = max(idleState.cooldown, 3)
                kindCooldownStart(k)
                return true
            }
        }
        var vFamily: VarietyFamily?
        if anticsEnabled, runMoveDemo == nil, let f = varietyDrawFamily(decorOffered: !decorOffers.isEmpty) {
            if f == .social { variety.socialUntil = variety.now + VarietyTuning.socialBoostFor; idleState.cooldown = rand(2, 4) * vJit(); return false }          // (the bag's turn for company: a plain wander, and the social roll is boosted for a while)
            vFamily = f
        }
        var kind = runMoveDemo ?? IdleTable.pick(idleMood, last: idleState.last, r: rand(), night: idleNight, morning: idleMorning, sleep: sleepEnabled, antics: anticsEnabled, music: musicPlaying,
                                                 cooling: (anticsEnabled ? kindCooling : []).union(bedtimeUnderway ? [.yawn] : []), anticMul: perkFlags.bouncy ? PerkTuning.anticBoost : 1,
                                                 decor: decorOffers, recent: anticsEnabled ? Set(idleState.recent) : [],
                                                 scale: anticsEnabled ? { [unowned self] in self.varietyScale($0) } : nil, family: vFamily)
        if sleepEnabled, runMoveDemo == nil, kind != .wander, kind != .sleep, idleNight < 0.2, rand() < 0.012 { kind = .sleep; napWhy = "daytime-roll" }       // a daytime nap now and then
        if MoveMix.on, kind == .window { if variety.now < mix.windowUntil { kind = .wander } else { mix.windowUntil = variety.now + MoveMix.windowGap } }          // (MoveMix.swift: the back-wall window trip at most once per 90 s per body: grumpy leaned to the back)
        if varietyPeerJustStarted(kind) { kind = .wander }          // (never two of the same special within 10 s)
        if kind == .wander, RoamVoiceBoost.enabled, !voiceMuted, AudioHub.shared.atHome, let c = JellyVoiceSet.contextVoice(forIdle: .wander, mood: idleMood) {          // (2026-11-09: a walking Jelbie hums along: lala / pfft, home only)
            AudioHub.shared.contextVoice(jelly: steerID, c.voice, chance: RoamVoiceBoost.wanderChance, x: px)
        }
        if kind == .wander { idleState.cooldown = rand(IdleTuning.wanderPickWait.lowerBound, IdleTuning.wanderPickWait.upperBound) * idleLively * vJit(); return false }          // (was 5...9)
        if kind == .look { socialPrepareLook(sim) }          // sometimes at a nearby Jelly, who glances back
        if anticsEnabled, Self.fastKinds.contains(kind), fastOthers() >= 2 { idleState.cooldown = rand(1.2, 2.5); return false }          // at most two Jellies in fast moves at once
        let started = emoteSoloGate(kind, sim) || idleStart(kind, sim)          // (EmoteSpot.swift: a standing emote walks to a better spot first, then starts)
        if started, kind == .run || kind == .zoomies { zoomUrge = max(zoomUrge, rand(IdleTuning.zoomUrge.lowerBound, IdleTuning.zoomUrge.upperBound) * 0.6) }          // (a burst of energy just happened: the urge starts over)
        if started, anticsEnabled { kindCooldownStart(kind) }
        if started && kind == .zoomies { socialOfferZoomies(sim) }
        return started
    }

    /// The solo emote slot: when its own clock is due (and it is a quiet moment), one emote by the mood's treat table. It leaves the cooldown cycle alone (see `idleEnd`).
    func treatMaybeStart(_ sim: SoftBody) -> Bool {
        let cooling = kindCooling
        var w = IdleTable.treatWeights(idleMood).filter { !cooling.contains($0.kind) && !varietyPeerJustStarted($0.kind) }
        if canRoar, homeRoom, idleMood != .grumpy, !cooling.contains(.roar) { w.append((.roar, idleMood == .happy ? 0.45 : 0.25)) }          // (the bears' own, rare: a signature idle at home; nobody else ever has it in the pool)
        for i in w.indices { w[i].weight *= varietyScale(w[i].kind) }
        let total = w.reduce(0) { $0 + $1.weight }
        guard total > 0, idleNight < 0.6 else { idleState.treat = rand(8, 15); return false }
        // batch 2 (BlobBrain+Emotes2.swift) shares the slot: its eligible entries are drawn against the batch-1 table by weight
        let t2 = treat2Free ? treat2Pool.reduce(0) { $0 + $1.weight } : 0
        var x = rand() * (total + t2)
        if x >= total {
            let started = treat2Pick(sim)
            idleState.treat = started ? rand(IdleTuning.treatGap.lowerBound, IdleTuning.treatGap.upperBound) * idleLively * vJit() : rand(6, 12)
            return started
        }
        var kind = w.last!.kind
        for e in w { if x < e.weight { kind = e.kind; break }; x -= e.weight }
        let started = emoteSoloGate(kind, sim) || idleStart(kind, sim)
        idleState.treat = started ? rand(IdleTuning.treatGap.lowerBound, IdleTuning.treatGap.upperBound) * idleLively * vJit() : rand(6, 12)
        if started { kindCooldownStart(kind) }
        return started
    }

    /// Mood shapes the ordinary wander table too: grumpy skips waves and play, and idles longer.
    func idleShapeWander(_ w: inout [(Int, Float)]) {
        if idleMood == .grumpy { w.removeAll { $0.0 == 3 || $0.0 == 4 } }
        if anticsEnabled { for i in w.indices where w[i].0 == 1 || w[i].0 == 2 { w[i].1 *= 0.5 } }          // (the lively room stands and looks about less: the "look" and the step on the spot are the plain stops)
    }
    func idleLegMax(_ m: Float) -> Float { idleMood == .grumpy ? min(m, 1.8) : m }

    /// Every tick before the gait: counts the cooldown, yields to anything else, notices the end of a run.
    func idleGate(_ sim: SoftBody, _ skinner: Skinner, _ dt: Float) {
        varietyTick(dt)
        if RestMore.on, autonomy, !held { idleState.restUrge -= dt }          // (rest-more-r1: the slot's clock runs while he walks about; it is only looked at from a quiet pick)
        if !kindCool.isEmpty { for k in Array(kindCool.keys) { let v = kindCool[k]! - dt; if v <= 0 { kindCool[k] = nil } else { kindCool[k] = v } } }
        if !idleState.echo.isEmpty { for k in Array(idleState.echo.keys) { let v = idleState.echo[k]! - dt; if v <= 0 { idleState.echo[k] = nil } else { idleState.echo[k] = v } } }
        let boostWant: Float = (runW == 0 && zoomW == 0 && idleState.kind == nil && !hurry) ? Self.walkBoost : 1
        // a run / zoomies / slide drops the boost at once (their gait is tuned without it); it comes back eased (~0.5 s) so the stride never jumps mid-step
        if boostWant < walkBoostK { walkBoostK = boostWant } else { walkBoostK = min(boostWant, walkBoostK + dt * 0.3) }
        guard let kind = idleState.kind else {
            commanded = false
            if decorIgnore != nil || !DecorField.shared.feet.isEmpty { decorExitCheck(dt: dt) }
            toyTick(sim)
            if autonomy && !held { idleState.cooldown -= dt; zoomUrge -= dt; idleState.treat -= dt }
            return
        }
        if hopIdleKeepOut(sim, skinner, dt) { return }          // (park-hopscotch-r2: an idle is no reason to stand on a court with a game on)
        idleState.t += dt
        if idleState.restSlot, autonomy, !held { idleState.cooldown -= dt; zoomUrge -= dt; idleState.treat -= dt }          // (rest-more-r1: the emote clocks keep counting during a slot rest: the time comes out of walking, not out of the emotes)
        // a script that is not ours any more (the care menu started a hop, ...)
        var mine = false
        switch script {
        case .idle: mine = true
        case .spin: mine = kind == .tail || kind == .legSpin
        case .walk: mine = (kind == .tossBump && idleState.toss.walking) || (Self.decorKinds.contains(kind) && idleState.decorGo) || kind == .run || kind == .stumble || kind == .zoomies || (kind == .slide && idleState.phase == 0) || (kind == .sleep && sleep.stage == 0) || (kind == .peek && idleState.phase == 0) || kind == .trot || (kind == .moonwalk && idleState.phase == MoonwalkTuning.walkBackPhase) || (idleState.windowGo && Self.walksFirst(kind))
        case .none:
            // the zoomies' dash is over (the walk planted him): the dead stop and the big wobble
            if kind == .zoomies && idleState.phase == 0 {
                mine = true
                idleState.phase = 1; idleState.phaseT = 0; idleState.t = 0
                script = .idle; activity = .walking
                jellyKick = 3.2
            }
            else if kind == .tossBump && idleState.toss.walking { mine = true; tossBumpArrived() }
            else if kind == .moonwalk && idleState.phase == MoonwalkTuning.walkBackPhase { mine = true; moonwalkHome(skinner); return }          // (the walk back to his spot is over)
            else if kind == .sleep && sleep.stage == 0 { mine = true; sleepArrived(sim, skinner) }
            else if kind == .peek && idleState.phase == 0 { mine = true; peekArrived() }
            else if idleState.windowGo && Self.walksFirst(kind) { mine = true; idleState.windowGo = false; idleState.phase = 0; idleState.phaseT = 0; idleState.t = 0; idleState.baseYaw = yaw; script = .idle; activity = .lookingAround }
            else if Self.decorKinds.contains(kind) && idleState.decorGo { mine = true; decorArrived(sim, skinner); return }
            else if kind == .tail { mine = true; tailNext(sim, skinner); return }
            else if kind == .legSpin { mine = true; mouthOpen = 0; flourishEnd(skinner); return }
        default: mine = false
        }
        if mine, travelGate, kind == .run || kind == .zoomies || (kind == .slide && idleState.phase == 0) || kind == .scoot, case .walk = script, scriptT > MoveCrowd.travelMaxWalkT {          // (travel-goals-r1: a dash walks for 3 s; one that is still walking after `travelMaxWalkT` s (a run begun inside a chase that ran on for 15 s) ends at once into the normal idle pick, not 3 s of timeout notes in the run pose)
            MoveCrowd.noteTravelAbort(MoveLog.shared.now, steerID, kind.rawValue); abortScript(sim, skinner); idleReset(skinner); return
        }
        if !mine { idleReset(skinner); return }
        if kind == .trot { trotCheck(skinner); if idleState.kind == nil { return } }
        // woken (a tap / the selection / a request) before he lay down: the walk to bed or the yawn just ends (nothing else read `yielding` for stages 0 / 1: he used to lie down anyway)
        if kind == .sleep, idleState.yielding, sleep.stage <= 1 { abortAll(sim, skinner); return }
        if Self.decorKinds.contains(kind) { decorTick(sim, skinner, dt) }
        // a sleeper in the lying stages yields ONLY to a request meant for him (another Jelly's bath, meal or close-up never wakes him)
        if kind == .sleep, sleep.stage >= 2, sleep.stage <= 4 {
            if pending != nil && !idleState.yielding { idleState.yielding = true; sleepWake(groggy: false, fast: true, slow: true) }          // (a request meant for him: slow with `slowWakeEverywhere`, else today's quick wake)
        } else if (pending != nil || (!autonomy && demo == nil && !idleForced && !commanded) || (held && !commanded)) && !idleState.yielding {
            switch kind {
            case .window where idleState.windowGo, .lieDown where idleState.windowGo, .flop where idleState.windowGo, .stargazing where idleState.windowGo: abortAll(sim, skinner); return          // (still walking there)
            case .sit, .slump, .look, .yawn, .stretch, .window, .sway, .stopLook, .lieDown: idleState.yielding = true; idleState.yieldT = 0; feet.reset(); stepLive = false
            case .decorSit where isBagSit && !idleState.decorGo:
                // on the bag he hops off (the hold ends now); a turn on the floor just stops; a hop in progress is finished first
                if idleState.bagStage == 2 { idleState.hold = 0 } else if idleState.bagStage == 0 { abortAll(sim, skinner); return }
            case .decorSit where !idleState.decorGo, .decorBoop where !idleState.decorGo, .decorPeek where !idleState.decorGo: idleState.yielding = true; idleState.yieldT = 0; feet.reset(); stepLive = false
            case .decorSlide where !idleState.decorGo && idleState.slideStage == 0: abortAll(sim, skinner); return          // (still turning on the floor: just stop)
            case .decorSlide where !idleState.decorGo, .soccerKick where !idleState.decorGo: idleState.yielding = true          // (they finish: the slide hurries its ride, the kick its stomp)
            case .sleep where sleep.stage >= 2 && sleep.stage <= 4: idleState.yielding = true; sleepWake(groggy: false, fast: true, slow: true)
            default: abortAll(sim, skinner); return
            }
        }
        if case .walk(let target, _) = script, kind == .slide, idleState.phase == 0, runW > 0.9, idleState.stumbleAt > 0,
           simd_length(target - SIMD2(px, pz)) < idleState.stumbleAt {
            idleBeginSlide(sim, skinner)
            return
        }
        if case .walk(let target, _) = script, kind == .run, idleState.stumbleAt > 0, runW > 0.9,
           simd_length(target - SIMD2(px, pz)) < idleState.stumbleAt {
            idleState.kind = .stumble; idleState.phase = 0; idleState.phaseT = 0; idleState.t = 0
            if !voiceMuted { AudioHub.shared.contextVoice(jelly: steerID, .uhoh, chance: 0.6, x: px) }
            postEvent(.tripped)
            route = []; walkFinal = false
            script = .idle
        }
    }

    /// The run blend whose walk covers the ground `gain` times as fast as the walk he walks now (the boosted roam walk when he is on no idle move, the plain one inside a move):
    /// stride x(1 + 0.24 w), step rate x(1 + 0.17 w rate), against the boost the run drops (`idleGate`).
    func runBlend(forGain gain: Float) -> Float {
        let base: Float = idleState.kind == nil ? Self.walkBoost : 1
        let a = 0.24 * 0.17 * runChar.rate, b = 0.24 + 0.17 * runChar.rate, c = 1 - gain * base
        guard c < 0 else { return 0 }
        return min(max((-b + (b * b - 4 * a * c).squareRoot()) / (2 * a), 0), 1)
    }

    /// Ease the run blend: 1 while a run is under way and more than ~1.1 u from the goal, else back to 0 (exactly 0 once small).
    func idleUpdateRun(_ dt: Float) {
        var want: Float = 0
        if idleState.kind == .run, case .walk(let target, _) = script, simd_length(target - SIMD2(px, pz)) > 1.1 { want = 1 }
        if idleState.kind == .slide, idleState.phase == 0, case .walk = script { want = 1 }
        if idleState.kind == .trot, case .walk = script { want = 0.4 }          // the bounce-trot: a fraction of the run blend, no stop
        // zoomies: full tilt until the last few steps, then a dead stop (the zoom / run blends drop quickly)
        var zoomWant: Float = 0
        if idleState.kind == .zoomies, idleState.phase == 0, case .walk(let target, _) = script {
            if simd_length(target - SIMD2(px, pz)) > 0.5 { want = 1; zoomWant = 1 }
        }
        zoomW += max(-dt / 0.25, min(dt / 0.45, zoomWant - zoomW))
        if zoomWant == 0 && zoomW < 1e-3 { zoomW = 0 }
        if idleState.kind == .zoomies { runW += max(-dt / 0.2, min(dt / 0.45, want - runW)); if want == 0 && runW < 1e-3 { runW = 0 }; return }
        if hurry, case .walk(let target, _) = script, simd_length(target - SIMD2(px, pz)) > 0.35 { want = 1 }       // touch play: running back after a throw
        if playChase > 0, want == 0, case .walk(let target, _) = script, simd_length(target - SIMD2(px, pz)) > 0.35 { want = runBlend(forGain: playChase) }          // a live ball in Play mode: a little faster
        if runW == want { return }
        runFalling = want < runW
        runW += max(-dt / 0.3, min(dt / 0.2, want - runW))              // blend in over 0.2 s, out over 0.3 s (the skid)
        if want == 0 && runW < 1e-3 { runW = 0 }
    }

    func idleEnd(_ skinner: Skinner?, cooldown: Bool = true) {
        bagFloorOn = false          // (the floor goes back to the room's at the next step, whatever cut the behaviour short)
        decorRelease()
        if let k = idleState.kind {
            if k == .sleep { awakeMin = rand(SleepTuning.awakeMin.lowerBound, SleepTuning.awakeMin.upperBound); if Self.slowWakeOn, let c = sleep.mealCall { if pending == nil { pending = c }; sleep.mealCall = nil } }          // (a wake cut short, e.g. by a pick-up: the call kept for it is handed back, not lost)          // he stays up a while after any wake (no sleep / wake / sleep loop)
            let treat = Self.emoteKinds.contains(k) && idleState.resume == nil && idleState.reaction == nil && social == nil          // (a solo emote from the treat slot: not his pick, no last / recent, no cooldown of its own - the old cycle goes on as if he had only paused)
            let flourish = (Self.flourishKinds.contains(k) && (idleState.resume != nil || idleState.reaction != nil)) || treat || idleState.restSlot          // (a slot rest too: RestMore.swift; a flourish inserted in a walk / a reaction is not his own pick of a special: no "last", no special cooldown; one the scheduler picked from standing is)
            if social == nil && !flourish { idleState.last = k == .stumble ? .run : k; if k != .wander { idleState.recent.append(k == .stumble ? .run : k); if idleState.recent.count > 3 { idleState.recent.removeFirst() } } }          // (the moves a social session starts - a bump's bounces, a dance - are not his own pick: they must not hide his last solo one)
            idleState.counts[k, default: 0] += 1
            if treat || idleState.restSlot { idleState.cooldown = max(idleState.cooldown, 0.5) }
            if cooldown && !flourish { idleState.cooldown = runMoveDemo != nil ? 2.5 : max((watching ? 3 : 3.5) * idleLively, rand(6, 12) * idleLively * vJit() - idleState.t) * (MoveMix.on && social == nil ? MoveMix.soloGapMul : 1) }
        }
        idleState.kind = nil; idleState.yielding = false; idleState.k = 0; idleState.restSlot = false
        sig = SignatureDrive(); runAir = 0; sigFX = SigFXState()          // (an emote's feature drive and its hop go with it; so does a signature move's glow and sparkles)
        napping = false
        zoomW = 0
        gait.basePitch = 0
        commanded = false
        armDirW = 0; armDirOut = 0
        idleState.jackRoll = 0
        if winCheer { winFaceEnd() }          // (his own faces come back after the celebration)
        winCheer = false; winFlat = false; winSettleT = 0; winSpot = nil; winRoot = nil; winLean = false
        if !nameHopping { gait.hopApex = 0.10; gait.hopDuration = 0.26 }       // the jacks' higher hop ends with them
        gait.flipTwist = 0; gait.crouchDepth = 0.18; gait.crouchHold = 0; gait.airStretch = 0.12; gait.landDepth = 0.2          // (the trick hops' knobs go with them)
        skinner?.setEyeOpenness(1)
    }

    /// Hard stop (abort, touch, request): the render overrides go, the eyes open, nothing of the behaviour is left.
    func idleReset(_ skinner: Skinner?) {
        guard idleState.kind != nil || armDirW != 0 || runW != 0 else { return }
        let wasRun = runW != 0 || zoomW != 0
        if trickTipped, let sim = simRef { acroAbortHold(sim) }          // (a stop while a trick has him on his back / his head: held still for the recover path: TrickAcro.swift)
        idleEnd(skinner, cooldown: idleState.kind != nil)
        idleState.phase = 0
        if wasRun { runW = 0; zoomW = 0 }
        mouthOpen = 0
    }

    /// Voice v1: he does `kind` now because the player said so. Whatever he was doing is stopped first (a wander leg, a running behaviour); the
    /// behaviour then runs even in focus mode (`commanded`). A failed start (a run with no room) leaves him standing.
    func startCommanded(_ kind: IdleKind, _ sim: SoftBody, _ skinner: Skinner) {
        var busy = idleState.kind != nil
        if case .none = script {} else { busy = true }
        if busy { abortAll(sim, skinner) }
        pending = nil
        commanded = true
        if idleStart(kind, sim) {
            restTimer = max(restTimer, 1)
            if kind == .tail, commandedDizzyEnd { idleState.dizzyEnd = true; idleState.reps = max(idleState.reps, 1) }          // (the dizzy spin trick: two or three turns, then the wobble)
        } else { commanded = false }
        commandedDizzyEnd = false
    }

    /// Voice: a decor interaction with a named kind of piece ("go sit on the beanbag"), like a commanded trick: aborts what he was doing, runs
    /// although autonomy is off, and `decorStart` picks the nearest free piece of that kind (false = none free / reachable: the caller shows "?").
    @discardableResult
    func startCommandedDecor(_ kind: IdleKind, only: DecorKind, _ sim: SoftBody, _ skinner: Skinner) -> Bool {
        var busy = idleState.kind != nil
        if case .none = script {} else { busy = true }
        if busy { abortAll(sim, skinner) }
        pending = nil
        commanded = true
        if decorStart(kind, sim, only: only) { restTimer = max(restTimer, 1); return true }
        commanded = false
        return false
    }

    // MARK: starting

    nonisolated static let idleLog = UserDefaults.standard.bool(forKey: "VoiceLog")
    func idleBegin(_ kind: IdleKind) {
        varietyNote(kind)
        if Self.idleLog { NSLog("[melon] idle begin %@ (commanded %@, dizzyEnd %@)", kind.rawValue, commanded ? "yes" : "no", idleState.dizzyEnd ? "yes" : "no") }          // capture aid: -VoiceLog 1
        if !voiceMuted, let c = JellyVoiceSet.contextVoice(forIdle: kind, mood: idleMood) { AudioHub.shared.contextVoice(jelly: steerID, c.voice, chance: c.chance, x: px) }          // (the home room's context voices: add variety on top of the chirps)
        if MoveLog.eventLines, Self.travelKinds.contains(kind) { MoveLog.travelStart(id: steerID, at: position, kind: kind.rawValue) }          // (-MoveLogEvents 1 only: the look-check's list of travel moves)
        if kind != .wander { roomCue(.idle(kind)) }          // (its own haptic: Haptics+Emotes.swift)
        idleState.kind = kind; walkBoostK = 1
        idleState.t = 0; idleState.phase = 0; idleState.phaseT = 0; idleState.k = 0; idleState.yielding = false; idleState.yieldT = 0
        idleState.steps = 0; idleState.stumbleAt = 0; flopKicks = 0; idleState.resume = nil; idleState.reaction = nil
        idleState.sign = rand() < 0.5 ? -1 : 1
        idleState.windowGo = false
        idleState.dizzyEnd = false
        idleState.echo[kind] = IdleTuning.echoWindow
        scriptT = 0; stuckT = 0; bestDist = .infinity; route = []; steerStall = 0; job = nil
    }

    /// Start `kind` now (the scheduler, tests and the capture demos). False = no room / not possible.
    @discardableResult
    func idleStart(_ kind: IdleKind, _ sim: SoftBody, goal: SIMD2<Float>? = nil) -> Bool {
        if idleState.kind != nil { return false }
        currentPose(sim)
        let here = SIMD2(px, pz)
        if let g = goal, kind == .zoomies || kind == .slide || kind == .run || kind == .scoot, travelGate, !crowdTravelStartFree(here) || !crowdTravelLegFree(from: here, to: g) { return false }          // (travel-goals-r1: a goal picked earlier is looked at again as the move starts)
        switch kind {
        case .wander, .stumble: return false
        case .zoomies, .slide:
            // a dash across the rug like the run (slide: the last ~0.9 u is the belly slide, so the goal is the end of the slide)
            guard let g = (goal ?? pickRunGoal(from: here, minD: kind == .slide ? 2.6 : 2.6, maxD: kind == .slide ? 4.4 : 4.2)).map({ ParkClearSpot.clear($0, radius: footprint) }) else { return false }          // (park only: a goal inside a solid piece comes out clear, see ParkClearSpot)
            idleBegin(kind)
            idleState.target = g
            AudioHub.shared.play(.zoomies, jelly: steerID, x: px)
            if kind == .zoomies { postEvent(.zoomies) }
            if kind == .slide { idleState.stumbleAt = GaitDriver.slideDist + 0.12 }
            script = .walk(target: g, then: .none); activity = .walking
        case .scoot:
            // 3...5 quick bunny hops toward a spot ~1.2...1.9 u away (the hops themselves run in `idleBodyMoveTick`)
            guard let g = goal ?? pickRunGoal(from: here, minD: 1.3, maxD: 2.0) else { return false }
            idleBegin(.scoot)
            idleState.target = g
            idleState.reps = 3 + Int(rand() * 3)
            idleState.hop = 0; idleState.landT = 0
            script = .idle; activity = .playing
            idleState.phase = 1; idleState.phaseT = 0
            postEvent(.joyJump)          // bunny hops are happy hops
            idleScootHop(sim)
        case .run:
            guard let g = goal ?? pickRunGoal(from: here, minD: 2.5, maxD: 4.4) else { return false }
            idleBegin(.run)
            idleState.target = g
            // about one run in three ends in a trip (needs room: the trip happens 1.9 u before the goal)
            if rand() < 0.34 && goal == nil && simd_length(g - here) >= 3.2 { idleState.stumbleAt = 1.9 }
            script = .walk(target: g, then: .none); activity = .walking
            postEvent(.zoomies)          // (a dash starts: the others may look, cheer or run along)
        case .jacks:
            idleBegin(.jacks)
            idleState.reps = 4 + Int(rand() * 3)             // 4...6
            postEvent(.joyJump)          // jumping jacks are jumping for joy
            idleState.hop = 0; idleState.landT = 0; idleState.jackA = 0
            idleState.baseYaw = yaw
            script = .idle; activity = .playing
        case .sit, .slump, .sway:
            idleBegin(kind)
            idleState.hold = (kind == .sit && idleNight < 0.3) ? rand(3, 6) : rand(6, 12)          // (a daytime sit is short: 3...6 s)
            // face the camera, or a little away from it (a content sit is turned a touch, the slump faces away)
            let off: Float = kind == .slump ? 0.6 : 0.3
            idleState.goalYaw = faceCameraYaw() + idleState.sign * off * (kind == .slump ? 1 : rand(0.4, 1))
            script = .idle; activity = .lookingAround
        case .look:
            idleBegin(.look)
            idleState.baseYaw = yaw
            idleState.hold = rand(1.6, 2.6)
            idleState.goalYaw = faceCameraYaw() + idleState.sign * rand(0.8, 1.3)
            if let aim = socialLookAim() { idleState.goalYaw = aim.yaw; idleState.hold = aim.hold }
            script = .idle; activity = .lookingAround
        case .window:
            // turn to the back wall and look out of the nearest window (the LOOK posture, held longer)
            if let w = windowSpot(from: here) {
                idleBegin(.window)
                idleState.windowGo = true
                idleState.target = w.spot
                idleState.hold = rand(4, 6)
                idleState.reps = rand() < 0.35 ? 1 : 0          // (1 = a chirp at the glass)
                idleState.goalYaw = atan2f(w.wx - w.spot.x, RoomLayout.minZ - w.spot.y)
                script = .walk(target: w.spot, then: .none); activity = .walking
                return true
            }
            idleBegin(.window)
            idleState.baseYaw = yaw
            idleState.hold = rand(4, 6)
            idleState.reps = 0
            let wx = Self.windowXs().min { abs($0 - px) < abs($1 - px) } ?? 0
            idleState.goalYaw = atan2f(wx - px, RoomLayout.minZ - pz)
            script = .idle; activity = .lookingAround
        case .yawn, .stretch:
            idleBegin(kind)
            script = .idle; activity = .lookingAround
        case .tail:
            idleBegin(.tail)
            idleState.reps = Int(rand() * 3)          // 0...2 more turns after the first
            startSpin(sim: sim)
            AudioHub.shared.play(.wobble, jelly: steerID, x: px, volume: 0.5)
        case .bounce:
            idleBegin(.bounce)
            postEvent(.joyJump)          // a happy bounce
            idleState.target = here
            idleState.reps = 3 + Int(rand() * 3)
            idleState.hop = 0; idleState.landT = 0
            script = .idle; activity = .playing
            idleState.phase = 1; idleState.phaseT = 0
            idleScootHop(sim)
        case .tailThump, .tailHug:
            guard tailEmoteBegin(kind, sim) else { return false }
        case .flapHop:
            guard feature == .wings else { return false }
            if wingsFolded {                                 // folded wings (a back item): the plain happy bounce, one hop
                idleBegin(.bounce); idleState.target = here; idleState.reps = 1; idleState.hop = 0; idleState.landT = 0
                script = .idle; activity = .playing; idleState.phase = 1; idleState.phaseT = 0
                idleScootHop(sim); return true
            }
            return flapHopBegin(sim)
        case .flop:
            guard let spot = lieSpot(from: here, yaw: yaw) else { return false }          // (BlobBrain+LieClear: a flat body is wider; not next to a friend)
            idleBegin(.flop)
            script = .idle; activity = .playing
            lieWalk(to: spot, from: here); lieTipToward(spot, lieYaw: yaw)
        case .peek:
            guard let spot = peekSpot(from: here) else { return false }
            idleBegin(.peek)
            idleState.target = spot
            script = .walk(target: spot, then: .none); activity = .walking
        case .sleep:
            return sleepBegin(sim, night: idleNight > SleepTuning.nightEdge || idleDeepNight > 0.5)
        case .decorSit, .decorBoop, .decorKick, .decorHop, .decorPeek, .decorSlide, .decorHopscotch, .soccerKick:
            return decorStart(kind, sim)
        case .skipHop, .hopscotch, .legSpin, .trot, .stopLook:
            return flourishStart(kind, resume: nil, sim, nil)
        case .shake, .lieDown, .chirp:
            return livelyStart(kind, sim, resume: nil)
        case .sigh, .hmph:
            idleBegin(kind)
            script = .idle; activity = .lookingAround
        case .hiccup, .dizzyWobble, .politeBow, .bellyDrum, .signatureFlourish, .tailWag:
            return emoteBegin(kind, sim)
        case .roar: return roarBegin(sim)
        case .pearlyWings, .rainbowGlow, .puddingJiggle, .goldenGleam, .moonlitSway, .candySwirl, .antennaShake, .alienHover, .cosySnuggle, .rosyBlush, .sunsetGlow, .tideSway, .lagoonGlow, .ribbonSwirl, .mirrorShine, .rubyGlow, .zestyBounce, .cloverLuck, .sapphireGlow, .daydreamFloat, .pennyShine, .berryBloom, .blueFlash, .roseGleam, .titaniumShine: return sigBegin(kind, sim)
        case .tossHeader: return tossHeaderStart(sim)
        case .tossBump: return tossBumpStart(sim, stand: here, dir: SIMD2(0, 1))
        case .stargazing, .proudStrut, .floorNapFlop, .tapTilt, .welcomeWiggle, .checkIn:
            return emote2Begin(kind, sim)
        case .sing: return singBegin(sim)
        case .hula, .superSpring, .corkscrew, .oneLegSpin, .moonwalk, .backBounce, .headstand: return trickBegin(kind, sim)
        case .joy:
            idleBegin(.joy)
            idleState.target = here
            idleState.reps = 1
            idleState.hop = 0; idleState.landT = 0
            script = .idle; activity = .playing
            idleState.phase = 1; idleState.phaseT = 0
            if winCheer { winBegin() }          // (a first place: four tall bounces, arms up, a cheer: BlobBrain+Win.swift)
            if winFlat { idleState.phase = 0 } else { idleScootHop(sim) }          // (flat: no hops, `runWinFlat` runs from `runIdle`)
        case .giggle:
            idleBegin(.giggle)
            script = .idle; activity = .playing
        case .startle:
            idleBegin(.startle)
            idleState.target = goal ?? here
            idleState.reps = 1
            idleState.hop = 0; idleState.landT = 0
            script = .idle; activity = .playing
            idleState.phase = 1; idleState.phaseT = 0
            idleScootHop(sim)
        }
        return true
    }

    /// A random spot inside the roaming area `minD...maxD` from `here` that is reachable in a straight line (nil = no room).
    func pickRunGoal(from here: SIMD2<Float>, minD: Float, maxD: Float) -> SIMD2<Float>? {
        let probe = PerfProbe.begin(); defer { PerfProbe.end("pickRunGoal", probe) }
        let deadline = CACurrentMediaTime() + Self.pickBudgetSeconds * 2          // (out of time = "no room" this step; the caller tries again later)
        pickCount += 1
        let live = RoomTraffic.goalAware && roomTraffic, roomOthers = live ? socialOthers().filter({ $0 !== self }) : []          // (the 11-15 room round, T6)
        let crowdRun = MoveCrowd.spotOn && crowdLive          // (move-crowd-r1; read once)
        let travelRun = travelGate          // (travel-goals-r1: a free body's travel move only starts on a clear leg; no fallback to the old rules)
        if travelRun {
            MoveCrowd.travelStats.picks += 1
            if !crowdTravelStartFree(here) { MoveCrowd.travelStats.refusedStart += 1; return nil }          // (someone stands right at the start: another idle)
        }
        for k in 0..<160 {
            if travelRun { MoveCrowd.travelStats.tries += 1 }
            if k & 7 == 7, CACurrentMediaTime() > deadline { pickTimeoutCount += 1; break }
            var cand: SIMD2<Float>
            if let rf = roamProvider?() { cand = rf.sampleArea(rand(), rand(), rand()) }
            else if let r = wanderRect { cand = SIMD2(rand(r.min.x, r.max.x), rand(r.min.y, r.max.y)) }
            else {
                let a = rand() * 2 * .pi, rr = wanderRadius * rand().squareRoot()
                cand = wanderCenter + SIMD2(sinf(a), cosf(a)) * rr
            }
            let rv = resolve(SIMD3(cand.x, 0, cand.y), footprint)
            let c2 = SIMD2(rv.x, rv.z)
            let d = simd_length(c2 - here)
            if live, k < RoomTraffic.dashTries, d >= minD, d <= maxD, roomLegConflict(from: here, to: c2, speed: roomNominalWalk * RoomTraffic.dashMul, others: roomOthers, dash: true) > 0 { continue }          // (T6: not a dash that would meet a walker; after `dashTries` tries any free spot is taken as before)
            if crowdRun, k < 80, d >= minD, d <= maxD, !crowdGoalFree(c2) || !crowdLegFree(from: here, to: c2) { continue }          // (move-crowd-r1 spot: a run / dash goal keeps the gap from the others' walks too; after 80 tries the old rules)
            if travelRun, d >= minD, d <= maxD, !crowdTravelLegFree(from: here, to: c2) { continue }          // (travel-goals-r1: standers and walkers keep gap + margin from the whole leg, for every try)
            if d >= minD && d <= maxD && simd_length(c2 - cand) < 0.05 && peerFree(c2) && !hopGoalOnCourt(c2) && legClear(here, c2, margin: steerMargin) { return c2 }          // (park-hopscotch-r2: a run / dash / social-line goal is never on a court with a game on)
        }
        if travelRun { MoveCrowd.travelStats.noGoal += 1 }
        return nil
    }

    // MARK: running the .idle script

    /// New foot step with the planted feet's reach (used by sit / get up: the feet go forward and come back under him).
    func idleFootStep(reach: Float, rate: Float = 2.6, peak: Float = 0.055) {
        let u = SIMD2(sinf(yaw), cosf(yaw))
        startStep(reach: u * reach, peak: peak * amplitude, rate: rate, swingFrac: 0.8)
    }

    func runIdle(_ sim: SoftBody, _ skinner: Skinner, _ dt: Float) {
        guard let kind = idleState.kind else { script = .none; return }
        poseOn = true; ensureFeet(sim)
        idleState.phaseT += dt
        let hf = amplitude
        switch kind {
        case .stumble: runStumble(sim, skinner, dt)
        case .zoomies: runZoomStop(sim, skinner, dt)
        case .decorSit where isBagSit: runBagSit(sim, skinner, dt)
        case .sit, .slump, .sway, .decorSit: runSit(sim, skinner, dt, slump: kind == .slump)
        case .look, .window, .decorBoop, .decorPeek, .stopLook: runLook(sim, skinner, dt)
        case .giggle: runGiggle(sim, skinner, dt)
        case .joy where winCheer && winFlat: runWinFlat(sim, skinner, dt)
        case .sigh: runSigh(sim, skinner, dt)
        case .hmph: runHmph(sim, skinner, dt)
        case .tailThump: runTailThump(sim, skinner, dt)
        case .tailHug: runTailHug(sim, skinner, dt)
        case .hiccup, .dizzyWobble, .politeBow, .bellyDrum, .signatureFlourish, .tailWag: runEmote(sim, skinner, dt)
        case .stargazing, .proudStrut, .floorNapFlop, .tapTilt, .welcomeWiggle, .checkIn: runEmote2(sim, skinner, dt)
        case .roar: runRoar(sim, skinner, dt)
        case .pearlyWings, .rainbowGlow, .puddingJiggle, .goldenGleam, .moonlitSway, .candySwirl, .antennaShake, .alienHover, .cosySnuggle, .rosyBlush, .sunsetGlow, .tideSway, .lagoonGlow, .ribbonSwirl, .mirrorShine, .rubyGlow, .zestyBounce, .cloverLuck, .sapphireGlow, .daydreamFloat, .pennyShine, .berryBloom, .blueFlash, .roseGleam, .titaniumShine: runSig(sim, skinner, dt)
        case .sing: runSing(sim, skinner, dt)
        case .hula: runHula(sim, skinner, dt)
        case .superSpring: runTrickHopTurn(sim, skinner, dt)
        case .oneLegSpin: runOneLegTurn(sim, skinner, dt)
        case .moonwalk: runMoonwalk(sim, skinner, dt)
        case .backBounce, .headstand: runAcroTurn(sim, skinner, dt)
        case .corkscrew: if idleState.phase == 0 { runTrickHopTurn(sim, skinner, dt) } else if idleState.phase == 2 { runCorkscrewTada(sim, skinner, dt) }
        case .decorKick: runDecorKick(sim, skinner, dt)
        case .decorSlide: runSlide(sim, skinner, dt)
        case .decorHopscotch: runHopscotch(sim, skinner, dt)
        case .soccerKick: runSoccer(sim, skinner, dt)
        case .tossBump: runTossBump(sim, skinner, dt)
        case .yawn, .stretch: runYawn(sim, skinner, dt)
        case .flop, .peek: runPosePlay(sim, skinner, dt)
        case .shake: runShake(sim, skinner, dt)
        case .lieDown: runLieDown(sim, skinner, dt)
        case .chirp: runChirp(sim, skinner, dt)
        case .sleep: runSleep(sim, skinner, dt)
        case .jacks:
            // phase 0 only: stand square toward the camera and lift the arms; the hops themselves run in `idleJacksTick`
            _ = turnSteps(goal: idleState.baseYaw, tol: 0.05)
            gaitPose(sway: 0.04, bob: 0.02, rock: 0.3)
            armWalkWant = 1
            if idleState.phaseT > 0.55 && !feet.active && armLift > 0.9 {
                idleState.phase = 1; idleState.phaseT = 0; idleState.landT = 0
                idleStartHop(sim, final: false)
            }
        default: break
        }
        _ = hf
    }

    // MARK: stumble

    /// The trip: every step keeps one foot planted. Timeline: a short stubbed step, a long lurching step (forward lean up to 0.30 rad, arms flung out),
    /// two quick catching steps (a wobble), a square step, the embarrassed shake, then the walk to the goal resumes.
    private func runStumble(_ sim: SoftBody, _ skinner: Skinner, _ dt: Float) {
        let ph = idleState.phase
        let ts = idleState.t
        let u = SIMD2(sinf(yaw), cosf(yaw))
        armWalkWant = 1
        func clipRoot(_ d: Float) -> SIMD2<Float> {
            let cand = SIMD2(px, pz) + u * d
            let rv = resolve(SIMD3(cand.x, 0, cand.y), footprint)
            return SIMD2(rv.x, rv.z) - SIMD2(px, pz)
        }
        if !feet.active {
            switch ph {
            case 0: startStep(rootD: clipRoot(0.07), reach: u * 0.01, peak: 0.035 * amplitude, rate: 5.0, swingFrac: 0.75); idleState.phase = 1; idleState.phaseT = 0
            case 1: startStep(rootD: clipRoot(0.36), reach: u * 0.20, peak: 0.06 * amplitude, rate: 3.6, swingFrac: 0.8); idleState.phase = 2; idleState.phaseT = 0
            case 2: startStep(rootD: clipRoot(0.15), reach: u * 0.05, peak: 0.06 * amplitude, rate: 4.4, swingFrac: 0.8); idleState.phase = 3; idleState.phaseT = 0
            case 3: startStep(rootD: clipRoot(0.07), reach: u * 0.02, peak: 0.05 * amplitude, rate: 4.2, swingFrac: 0.8); idleState.phase = 4; idleState.phaseT = 0
            case 4: startStep(peak: 0.05 * amplitude, rate: 3.2); idleState.phase = 5; idleState.phaseT = 0; idleState.t = 0
            default: break
            }
        }
        // the lurch (pitch forward, rad) and the wobble
        var lurch: Float = 0
        var wob: Float = 1
        if ph < 5 {
            let a = ts
            lurch = 0.30 * smooth01(a / 0.45) * (1 - 0.8 * smooth01((a - 0.9) / 0.9))
            wob = 1.0 + 1.4 * smooth01(a / 0.5)
        }
        gaitPose(sway: waddleRoll * wob, bob: ph < 5 ? 0.08 : 0.04)
        pitch += lurch
        if ph == 5 && !feet.active {
            // the embarrassed shake: a quick yaw wobble and squash pulses, eyes squinted, then back to walking
            let s = idleState.phaseT
            let env = expf(-s / 0.35)
            twist = 0.20 * env * sinf(2 * .pi * 6.5 * s)
            squash *= 1 - 0.07 * env * (0.5 - 0.5 * cosf(2 * .pi * 6.5 * s))
            skinner.setEyeOpenness(1 - 0.45 * smooth01(s / 0.15) * (1 - smooth01((s - 0.6) / 0.25)))
            armWalkWant = 1
            if s > 0.95 {
                skinner.setEyeOpenness(1)
                idleState.phase = 6
                route = []; walkFinal = false; scriptT = 0; stuckT = 0; bestDist = .infinity
                script = .walk(target: idleState.target, then: .none)
                activity = .walking
            }
        }
        // arms flung out for the lurch, flapping through the wobble, down again at the catch
        var aw: Float = 0
        if ph < 5 { aw = smooth01(ts / 0.30) * (1 - smooth01((ts - 1.5) / 0.5)) }
        idleState.k += (aw - idleState.k) * min(1, 18 * dt)
        armDirW = idleState.k
        let flap = 0.12 * sinf(2 * .pi * 3.2 * ts)
        armDirEl = [0.55 + flap, 0.55 - flap]
        armDirSa = [0.10, 0.10]
        armDirOut = 0.06
    }

    // MARK: zoomies stop

    /// The dead stop after the dash: feet planted square; a big jelly wobble (squash pulses, a side-to-side rock, a quick twist, a small lean back that
    /// settles forward) that dies out in ~0.8 s. Body-led: the arms stay thumbs (armShortW).
    private func runZoomStop(_ sim: SoftBody, _ skinner: Skinner, _ dt: Float) {
        let s = idleState.phaseT
        let env = expf(-s / 0.30)
        gaitPose(sway: 0.04, bob: 0.0, rock: 0.2)
        squash *= 1 + 0.10 * env * cosf(2 * .pi * 5.5 * s)
        roll += 0.06 * env * sinf(2 * .pi * 4.2 * s)
        twist = 0.10 * env * sinf(2 * .pi * 6.0 * s)
        pitch += 0.05 * env * sinf(2 * .pi * 3.5 * s)
        armWalkWant = 1
        if s > 0.85 && !feet.active { twist = 0; idleFinish(skinner) }
    }

    // MARK: sit / slump

    private func runSit(_ sim: SoftBody, _ skinner: Skinner, _ dt: Float, slump: Bool) {
        var k = idleState.k
        let phT = idleState.phaseT
        if idleState.yielding {
            idleState.yieldT += dt
            k = max(0, k - dt / 0.2)
            for s in 0..<2 {
                let nominal = SIMD2(px, pz) + rotXZ(geom.off[s], yaw)
                feet.pos[s] += (nominal - feet.pos[s]) * min(1, dt / 0.07)
            }
            if k <= 0.001 { idleState.k = 0; sitPose(skinner, 0, slump: slump); idleFinish(skinner); return }
        } else {
            switch idleState.phase {
            case 0:     // turn to the sitting direction
                let turning = turnSteps(goal: idleState.goalYaw, tol: 0.06)
                if !turning && !feet.active { idleState.phase = 1; idleState.phaseT = 0; idleState.steps = 0 }
            case 1:     // sit down: two feet step forward while the body lowers
                k = smooth01(phT / 1.15)
                if !feet.active && idleState.steps < 2 && phT > Float(idleState.steps) * 0.35 { idleFootStep(reach: slump ? 0.17 : 0.22); idleState.steps += 1 }
                if phT >= 1.15 && !feet.active { idleState.phase = 2; idleState.phaseT = 0 }
            case 2:     // hold
                k = 1
                // teaching: while the "say a word" prompt is up a commanded sit stays down, so the mic can still be pressed while he does it
                let teachingHold = trainingLock && idleState.kind == .sit && !idleState.yielding
                if phT >= idleState.hold && !teachingHold { idleState.phase = 3; idleState.phaseT = 0; idleState.steps = 0 }
            case 3:     // get up: the body rises while the feet step back under him
                k = 1 - smooth01(phT / 1.0)
                if !feet.active && idleState.steps < 2 && phT > Float(idleState.steps) * 0.3 { idleFootStep(reach: 0); idleState.steps += 1 }
                if phT >= 1.0 && !feet.active && idleState.steps >= 2 { k = 0; idleState.k = 0; sitPose(skinner, 0, slump: slump); idleFinish(skinner); return }
            default: break
            }
        }
        idleState.k = k
        gaitPose(sway: 0.04, bob: 0.0, rock: 0.2)
        sitPose(skinner, k, slump: slump)
    }

    /// The posture at blend `k` (squash, lean back / slump forward, half-closed eyes, breathing, a content sway).
    func sitPose(_ skinner: Skinner, _ k: Float, slump: Bool) {
        let t = idleState.t
        let breath = sinf(2 * .pi * t * 0.30)
        squash *= 1 - (slump ? 0.27 : 0.32) * k + (slump ? 0.008 : 0.016) * breath * k
        pitch += (slump ? 0.34 : -0.06) * k
        if idleState.kind == .sway { roll += 0.10 * k * sinf(2 * .pi * t / 1.7) }          // sways to the music
        else if !slump {
            let win = max(0, sinf(2 * .pi * t / 8.0)); roll += 0.055 * k * win * win * sinf(2 * .pi * t / 3.2)
        }
        skinner.setEyeOpenness(1 - (slump ? 0.62 : (napping ? 0.93 : 0.5)) * k)
        if idleState.kind == .decorSit { decorPose(skinner, k: k) }
    }

    // MARK: look

    private func runLook(_ sim: SoftBody, _ skinner: Skinner, _ dt: Float) {
        var k = idleState.k
        let phT = idleState.phaseT
        if idleState.yielding {
            idleState.yieldT += dt
            k = max(0, k - dt / 0.2)
            if k <= 0.001 { idleState.k = 0; idleFinish(skinner); return }
        } else {
            switch idleState.phase {
            case 0:
                let turning = turnSteps(goal: idleState.goalYaw, tol: 0.06)
                k = min(1, k + dt / 0.5)
                if !turning && !feet.active { idleState.phase = 1; idleState.phaseT = 0 }
            case 1:     // look: a small nod / tilt
                k = 1
                if phT >= idleState.hold && !(trainingLock && idleState.kind == .look && !idleState.yielding) { idleState.phase = 2; idleState.phaseT = 0 }
            default:    // look back: lean off, turn back to the camera (or the heading he had)
                k = max(0, k - dt / 0.5)
                let home = (facePlayerWhenIdle && idleState.kind != .stopLook) ? faceCameraYaw() : idleState.baseYaw
                let turning = turnSteps(goal: home, tol: 0.08)
                if !turning && !feet.active && k <= 0.001 { idleState.k = 0; idleFinish(skinner); return }
            }
        }
        idleState.k = k
        gaitPose(sway: 0.05, bob: 0.0, rock: 0.2)
        let t = idleState.t
        roll += idleState.sign * 0.10 * k + 0.012 * k * sinf(2 * .pi * t * 0.9)
        pitch += (idleState.kind == .window ? -0.10 : 0.05) * k + 0.02 * k * sinf(2 * .pi * t * 1.3)
        if idleState.kind == .window { roll += 0.03 * k * sinf(2 * .pi * t / 2.4) }
        if idleState.kind == .window, idleState.reps == 1, idleState.phase == 1, idleState.phaseT > idleState.hold * 0.5 { idleState.reps = 0; AudioHub.shared.chirp(jelly: steerID, .happy, x: px, src: "window") }
        if idleState.kind == .decorBoop || idleState.kind == .decorPeek { decorPose(skinner, k: k) }
    }

    // MARK: yawn / stretch

    private func runYawn(_ sim: SoftBody, _ skinner: Skinner, _ dt: Float) {
        var k = idleState.k
        let phT = idleState.phaseT
        var mouth: Float = 0
        armWalkWant = 1
        if idleState.yielding {
            idleState.yieldT += dt
            k = max(0, k - dt / 0.2)
            if k <= 0.001 { idleState.k = 0; idleFinish(skinner); return }
        } else {
            switch idleState.phase {
            case 0:     // stretch up: arms up, body elongates, eyes squeeze
                if armLift < 0.9 && phT < 0.7 { break }
                k = min(1, k + dt / 0.9)
                if k >= 1 { idleState.phase = 1; idleState.phaseT = 0 }
            case 1:     // the yawn: the mouth opens wide, holds, closes
                k = 1
                if phT < dt && idleState.kind == .yawn { postEvent(.yawned) }          // (a yawn is catching)
                let m = smooth01(phT / 0.55) * (1 - smooth01((phT - 1.05) / 0.45))
                mouth = 0.95 * m
                if phT >= 1.6 { idleState.phase = 2; idleState.phaseT = 0 }
            case 2:     // let go: arms down, a little slump
                k = max(0, k - dt / 0.6)
                if k <= 0.001 { idleState.k = 0; idleState.phase = 3; idleState.phaseT = 0 }
            default:    // a slow blink and a settle
                skinner.setEyeOpenness(1)
                if idleState.phaseT > 0.5 { idleFinish(skinner); return }
            }
        }
        idleState.k = k
        gaitPose(sway: 0.04, bob: 0.0, rock: 0.2)
        let t = idleState.t
        let shake = idleState.phase == 1 ? 0.012 * sinf(2 * .pi * 7 * t) : 0
        squash *= 1 + 0.15 * smooth01(k) + shake
        pitch += -0.06 * smooth01(k)
        if idleState.phase == 2 { squash *= 1 - 0.05 * sinf(.pi * min(1, idleState.phaseT / 0.6)) }       // the let-go sag
        armDirW = smooth01(k)
        armDirEl = [0.95, 0.95]; armDirSa = [0.12, 0.12]; armDirOut = 0.07
        skinner.setEyeOpenness(1 - 0.85 * smooth01(k))
        mouthOpen = idleState.kind == .stretch ? 0 : mouth
    }

    // MARK: finishing

    /// The behaviour is over: back to rest through the normal idle path.
    func idleFinish(_ skinner: Skinner) {
        if let k = idleState.kind, Self.flourishKinds.contains(k) { mouthOpen = 0; flourishEnd(skinner); return }
        idleEnd(skinner)
        mouthOpen = 0
        armWalkWant = 0
        script = .none
        restTimer = rand(1.0, 2.5) * idleLively
        if MoveMix.on, mix.afterRun != nil { restTimer = 0.04 }          // (a run that ends short of its goal: the walk to the goal follows at once)
    }

    // MARK: belly slide + scoot (the hop machinery owns the body, like the jacks)

    /// The run reached the slide's mark: hand the body to the gait driver's belly slide (feet and root re-seeded from the body afterwards).
    func idleBeginSlide(_ sim: SoftBody, _ skinner: Skinner) {
        let u = SIMD2(sinf(yaw), cosf(yaw))
        let pose = sim.bodyPose(iterations: 6)
        let from = SIMD2(pose.centroid.x, pose.centroid.z)
        let rv = resolve(SIMD3(from.x + u.x * GaitDriver.slideDist, 0, from.y + u.y * GaitDriver.slideDist), footprint)
        sim.targets = []; beanHold = 0; feetInit = false; feet.reset(); stepLive = false; walkFinal = false; route = []
        gait.wander = false; gait.facingYaw = yaw; gait.home = from
        poseW = 0; poseOn = false
        pitchBase = 0
        gait.basePitch = 0
        gait.slide(sim, to: SIMD2(rv.x, rv.z), yaw: yaw)
        postEvent(.slid)
        script = .idle; activity = .playing
        idleState.phase = 1; idleState.phaseT = 0; idleState.t = 0; idleState.landT = 0
        slideKicks = 0
    }

    /// One bunny hop of the scoot: a small low hop toward the goal.
    func idleScootHop(_ sim: SoftBody) {
        AudioHub.shared.play(.jump, jelly: steerID, x: px, volume: 0.6)
        sim.targets = []; beanHold = 0; feetInit = false; feet.reset(); stepLive = false
        gait.wander = false
        let pose = sim.bodyPose(iterations: 6)
        var here = SIMD2(pose.centroid.x, pose.centroid.z)
        let winBounce = idleState.kind == .joy && winCheer
        if winBounce { if winSpot == nil { winSpot = here }; here = winSpot! }          // (the win: every bounce takes off from and lands on the first one's spot)
        let d = idleState.target - here
        let dl = simd_length(d)
        var step = (idleState.kind == .bounce || idleState.kind == .joy || idleState.kind == .tossHeader) ? 0 : min(Self.scootHop, dl)
        var u = dl > 1e-3 ? d / dl : SIMD2(sinf(yaw), cosf(yaw))
        if idleState.kind == .tossHeader, let f = tossFaceYaw { u = SIMD2(sinf(f), cosf(f)); step = Self.tossHopStep }          // (play-ball-r2: the header's hop turns the body toward the player in the air; a 1 cm hop in that direction gives the hop its heading. nil = as before)
        if idleState.kind == .hopscotch {          // 0.34 u ahead along the leg, alternating 0.12 u to either side
            let f = SIMD2(sinf(idleState.baseYaw), cosf(idleState.baseYaw)), right = SIMD2(f.y, -f.x)
            let v = f * Self.scootHop + right * (idleState.hop % 2 == 0 ? 0.12 : -0.12)
            step = simd_length(v); u = v / step
        }
        if (idleState.kind == .joy || idleState.kind == .bounce), let f = cheerFaceYaw { u = SIMD2(sinf(f), cosf(f)); step = 0.012 }          // (play-net-r2: the play net's cheer hops turn toward the player in the air, as the header's does; nil = as before)
        let rv = ((idleState.kind == .tossHeader && tossFaceYaw != nil) || ((idleState.kind == .joy || idleState.kind == .bounce) && cheerFaceYaw != nil)) ? SIMD3(here.x + u.x * step, 0, here.y + u.y * step) : resolve(SIMD3(here.x + u.x * step, 0, here.y + u.y * step), footprint)          // (the 1 cm turning hop is not pushed about by the collision resolve: its direction IS the heading)
        gait.facingYaw = idleState.kind == .startle ? yaw : (idleState.kind == .joy && winCheer) ? idleState.baseYaw : atan2f(u.x, u.y)          // (the win bounces on the spot facing the way he stood: a zero-length hop has no direction of its own)
        gait.home = here
        poseW = 0; poseOn = false
        let apex: Float = idleState.kind == .tossHeader ? Self.tossApex : (idleState.kind == .joy && winCheer) ? winApexNow() : (idleState.kind == .bounce || idleState.kind == .joy) ? Self.bounceApex : (idleState.kind == .startle ? 0.09 : Self.scootApex)
        gait.hopApex = apex
        gait.hopDuration = 0.26 * sqrtf(apex / 0.10)
        gait.hop(sim, to: winBounce ? here : SIMD2(rv.x, rv.z), reduceMotion: amplitude < 0.7, chained: false, takeoff: winBounce ? here : nil)
        idleState.landT = 0
    }
    static let scootHop: Float = 0.34, scootApex: Float = 0.07, bounceApex: Float = 0.12

    /// Belly slide and scoot, ticked each step while they run (true = this tick is fully handled).
    func idleBodyMoveTick(_ sim: SoftBody, _ skinner: Skinner, _ dt: Float) -> Bool {
        if trickBodyTick(sim, skinner, dt) { return true }          // (stage-2 tricks: BlobBrain+TrickHops.swift)
        if bagBodyTick(sim, skinner, dt) { return true }
        if slideBodyTick(sim, skinner, dt) { return true }
        if hopscotchBodyTick(sim, skinner, dt) { return true }
        guard let kind = idleState.kind, kind == .slide || kind == .scoot || kind == .bounce || kind == .tossHeader || kind == .skipHop || kind == .hopscotch || kind == .joy || kind == .startle, idleState.phase >= 1, case .idle = script else { return false }
        activity = .playing
        mouthOpen = 0
        idleState.phaseT += dt
        if kind == .bounce, idleState.steps & SigMoveSound.armedBit != 0 { sigClipTick(.zestyBounce, idleState.phaseT) }          // (Fizzy's own bounce only: zestyBegin armed it)
        let hopGoal: Float = kind != .slide ? -hopTipBack * attentionPitch * amplitude : 0
        pitchBase += max(-1.2 * dt, min(1.2 * dt, hopGoal - pitchBase))
        gait.basePitch = pitchBase
        gait.tick(sim, held: false, reduce: amplitude < 0.7)
        if kind == .joy, winCheer, let spot = winSpot, let root = winRoot, idleState.hop >= idleState.reps, gait.phase == .idle {          // (the win's settle: the hops are over; he is handed back to his idle stance NOW, while the arms still ease down, so nothing moves when the move ends)
            // His idle stance is tipped back about its soles: its centre is ~16 cm from the root. The hops stand him UPRIGHT at the centre, so the hand-off puts the root back where it was before the win
            // (the feet are planted at root + their offsets as before) and tips him back over 0.45 s while the target root eases from the hop spot to it: the centre stays where he stood and the soles do not move.
            if !winLean { winLean = true; px = root.x; pz = root.y; yaw = idleState.baseYaw; roll = 0; pitch = 0; squash = 1; lift = 0; feetInit = false; feet.reset(); stepLive = false; walkFinal = false; poseW = 1 }
            let u = smooth01(winSettleT / 0.45)
            pitchBase = winPitch0 * u
            ensureFeet(sim)          // (feet at root + offsets, once, with the root at the stance's)
            px = spot.x + (root.x - spot.x) * u; pz = spot.y + (root.y - spot.y) * u
            poseOn = true; drivePose(sim, dt)
        }
        if kind == .slide {
            // the jelly kicks: the dive's impact and the pop-up landing
            let st = gait.slideT
            if slideKicks == 0 && st >= GaitDriver.slideDive { slideKicks = 1; jellyKick = 2.0 }
            if slideKicks == 1 && st >= GaitDriver.slidePopEnd { slideKicks = 2; jellyKick = 3.0 }
            armWalkWant = 1
            armDirW = 1; armDirEl = [0.25, 0.25]; armDirSa = [-0.25, -0.25]; armDirOut = 0.05
        } else {
            if gait.phase == .land { idleState.landT += dt } else { idleState.landT = 0 }
            if idleState.decorUID >= 0, gait.phase == .land, idleState.landT > 0, idleState.landT <= dt * 1.5 { DecorField.shared.kick(idleState.decorUID, 1) }
            let total = idleState.reps
            if idleState.hop < total && gait.phase == .land && idleState.landT >= (winCheer ? Self.winLandHold : 0.05) {
                idleState.hop += 1
                if idleState.hop < total { idleScootHop(sim) }
            }
            let flap = sinf(2 * .pi * 5 * idleState.phaseT)
            armWalkWant = 1
            if kind == .joy {          // the jacks' arms-up pose, one rep
                if winCheer, idleState.hop >= idleState.reps, !gait.isBusy { winSettleT += dt }          // (the win: after the last bounce the arms ease down over `winSettle`)
                armDirW = smooth01(min(1, idleState.phaseT / 0.12)) * (winCheer ? 1 - smooth01(winSettleT / Self.winSettle) : 1); armDirEl = [0.95, 0.95]; armDirSa = [0.10, 0.10]; armDirOut = 0.07
                if winCheer {          // the win: both arms held UP (higher than the jacks), a little wiggle
                    let wig = 0.06 * sinf(2 * .pi * 2.5 * idleState.phaseT)
                    armDirEl = [WinTuning.armEl + wig, WinTuning.armEl - wig]; armDirSa = [WinTuning.armSa, WinTuning.armSa]; armDirOut = WinTuning.armOut
                }
            } else {
                armDirW = 1; armDirEl = [0.45 + 0.1 * flap, 0.45 - 0.1 * flap]; armDirSa = [0.1, 0.1]; armDirOut = 0.05
            }
        }
        driveBeansRigid(sim, skinner, dt, tuck: gait.tuck)
        driveArms(sim, skinner, dt)
        let done = kind == .slide ? !gait.isBusy : (idleState.hop >= idleState.reps && !gait.isBusy && (!winCheer || winSettleT >= Self.winSettle))
        if done {
            gait.basePitch = 0
            gait.hopApex = 0.10; gait.hopDuration = 0.26
            currentPose(sim)
            armDirW = 0; armDirOut = 0
            idleFinish(skinner)
        }
        return true
    }

    // MARK: jumping jacks

    /// Apex (u) of a jacks hop: 0.14 u (about 0.10 H), the idle hop's 0.10 u with a bit more air.
    static let jacksApex: Float = 0.14

    private func idleStartHop(_ sim: SoftBody, final: Bool) {
        AudioHub.shared.play(.jump, jelly: steerID, x: px, volume: 0.7)
        sim.targets = []; beanHold = 0; feetInit = false; feet.reset(); stepLive = false
        gait.wander = false
        gait.facingYaw = yaw
        let pose = sim.bodyPose(iterations: 6)
        gait.home = SIMD2(pose.centroid.x, pose.centroid.z)
        poseW = 0; poseOn = false
        // BODY-LED: the jacks' hop is higher (the body does the work; the arms are only little thumbs that flap), ballistic duration for the apex
        gait.hopApex = Self.jacksApex
        gait.hopDuration = 0.26 * sqrtf(Self.jacksApex / 0.10)
        gait.hop(sim, to: SIMD2(pose.centroid.x, pose.centroid.z), reduceMotion: final || amplitude < 0.7)
        idleState.landT = 0
    }

    /// Hops 1... of the jacks (the hop machinery owns the body like a hop play): 2 hops per rep (arms up + feet apart, arms down + feet together),
    /// then one small satisfied bounce. True = this tick is fully handled.
    func idleJacksTick(_ sim: SoftBody, _ skinner: Skinner, _ dt: Float) -> Bool {
        guard idleState.kind == .jacks, idleState.phase >= 1, case .idle = script else { return false }
        let total = idleState.reps * 2 + 1
        activity = .playing
        mouthOpen = 0
        idleState.phaseT += dt
        // the hop machinery
        let hopGoal = -hopTipBack * attentionPitch * amplitude
        pitchBase += max(-1.2 * dt, min(1.2 * dt, hopGoal - pitchBase))
        gait.basePitch = pitchBase
        gait.tick(sim, held: false, reduce: amplitude < 0.7)
        // next hop once the landing has shown its squash
        if gait.phase == .land { idleState.landT += dt } else { idleState.landT = 0 }
        let h = idleState.hop
        let finishing = h >= total
        if !finishing && (gait.phase == .land && idleState.landT >= 0.13) {
            idleState.hop += 1
            if idleState.hop < total { idleStartHop(sim, final: idleState.hop == total - 1) }
        }
        if idleState.hop >= total && !gait.isBusy {
            gait.basePitch = 0
            currentPose(sim)
            armDirW = 0; armDirOut = 0
            idleState.jackA = 0
            idleFinish(skinner)
            return true
        }
        // arms + feet: out on even hops (not the last bounce), together on odd
        let out: Float = (idleState.hop < total - 1 && idleState.hop % 2 == 0) ? 1 : 0
        idleState.jackA += max(-dt / 0.26, min(dt / 0.26, out - idleState.jackA))
        let a = smooth01(idleState.jackA)
        armWalkWant = 1
        armDirW = a
        armDirEl = [0.95, 0.95]; armDirSa = [0.10, 0.10]; armDirOut = 0.07
        // a small side-to-side sway: the body leans toward the side of the hop's parity and swings over in the air (render-only via the attractor's rotation)
        let swayGoal: Float = (idleState.hop % 2 == 0 ? 1 : -1) * (gait.phase == .air ? 0.09 : 0.03) * (idleState.hop < total - 1 ? 1 : 0)
        idleState.jackRoll += (swayGoal - idleState.jackRoll) * min(1, 9 * dt)
        if idleState.jackRoll != 0 { sim.attractor.rotation = simd_quatf(angle: idleState.jackRoll, axis: SIMD3<Float>(0, 0, 1)) * sim.attractor.rotation }
        driveBeansSpread(sim, skinner, dt, tuck: gait.tuck, spread: 0.12 * a)
        driveArms(sim, skinner, dt)
        return true
    }

    /// `driveBeansRigid` with the feet moved sideways (body frame) by `spread` each: apart for the jack, together at 0.
    private func driveBeansSpread(_ sim: SoftBody, _ skinner: Skinner, _ dt: Float, tuck: Float, spread: Float) {
        guard beanFirstIdx.count == 2, geom.valid || { if !geom.valid { geom = FootGeom(sim: sim) }; return geom.valid }() else { return }
        prepareBeans(sim, skinner)
        guard footSkin.valid else { return }
        if beanScratch[0].count != FootBean.vertexCount { beanScratch = [[SIMD3<Float>](repeating: .zero, count: FootBean.vertexCount), [SIMD3<Float>](repeating: .zero, count: FootBean.vertexCount)] }
        footShift = [.zero, .zero]
        fillBeansRigid(sim, into: &beanScratch, tuck: tuck)
        if spread != 0 {
            for s in 0..<2 {
                let d = sim.attractor.rotation.act(SIMD3<Float>((s == 0 ? -1 : 1) * spread, 0, 0))
                for i in 0..<FootBean.vertexCount { beanScratch[s][i] += d }
            }
        }
        commitBeans(sim, skinner, dt, want: tuck > 0.002 || spread > 0.002)
    }
}
