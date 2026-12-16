//
//  BlobSocial.swift
//  Jellies interact with each other (the user: "I want to see them interact with each other"). A brain-level layer that works with 1...3 brains and
//  does not care how the stage holds them: each brain gets `steerID` and `socialOthers` (the other brains; the steering keeps using `peers` only, whose ids are
//  not identities: a standing Jelly has a huge id); `SocialRoster.link` wires both.
//
//  Only existing moves and gaits: the walk (and the run: zoomies), the hop, the LOOK idle, the jelly kick (JellyJiggle), the pose overlays that
//  the touch play already uses for its annoyed reaction (a small forward pitch + narrowed eyes read as a frown with the flat brows) and squash
//  pulses. Body, face, walk, arms (stubby) and feet (attached) are untouched; a social is a SEQUENCER that sets the same scripts the
//  scheduler sets, so the foot / arm invariants are the existing moves' own.
//
//  Kinds (one session per pair at a time, brain-wide cooldown 12...25 s, pair cooldown 25...45 s, a roll of `pickChance` per autonomous pick):
//    look      the LOOK idle aims at a nearby Jelly; the other glances back a moment later
//    boop      one walks up to the other (stops at `boopGap`, a little under peerGap), a short bump: both squish / jiggle, a heart, a light haptic
//    follow    one follows the other's wander legs at a gap for 6...9 s, then both go on their way
//    zoomies   when one starts zoomies a nearby Jelly may join, running a loop around the point where the first one stops
//    greet     two that meet after being apart a while (20 s) turn to each other and both hop
//    squabble  (more often when one is grumpy) a face-off: puffy jiggle, narrowed eyes, a few small shove-bumps (lean in + recoil, nobody moves);
//              ends by itself after 5...8 s or at once on `stopFighting()`: both stop, step apart, a sheepish look (and, after a stop, a small
//              happy hop + hearts: making up)
//  Never during a meal, bath, focus close-up (`idleBlocked`), voice action (`commanded`...), a pending request or while the player touches him.
//  Voice hooks: `BlobBrain.stopFighting()`, `BlobBrain.stop()` (and the same on `SocialRoster`). Stage hooks: `onSocial` events.
//

import Foundation
import simd

enum SocialKind: String, CaseIterable, Sendable {
    case look, boop, follow, zoomies, greet, squabble
    // more play (2026-10-19), BlobSocial+Play.swift: all sequenced from the existing moves
    case chase          // tag: one runs, the other chases, a tag (a soft bump), the roles swap
    case nuzzle         // side by side, heads leaning together, eyes half shut
    case sitTogether    // side by side on the rug: both sit
    case dance          // synchronised: both do the jumping jacks (or happy bounces)
    case sneak          // one sneaks up behind the other and boops him: a startle hop
    case keepAway       // one keeps dodging (scoot hops) away from the other near the sofa
    case line           // follow the leader, a line of three (or two)
    // 2026-10-20 (more interaction): both from existing moves, BlobSocial+Pass.swift
    case pass           // ball pass: the ball is kicked to the partner, who kicks it back (2...4 passes)
    case bagSit         // sit together on the beanbag / cushion (a second piece each, else one on it and one beside it)
    // 2026-10-20 (batch 2): BlobSocial+Toss.swift
    case cuddle         // two Jellies on the two cushions of the loveseat: both settle, then lean toward each other
    // 2026-10-25 (friends): BlobSocial+Friends.swift
    case chestBump      // face to face: both hop and the bellies meet at the top (a squish, a bounce back), twice
    case highFive       // face to face: the wave arms rise and meet, a clap
    case cheekSquish    // side by side: two gentle presses
    case twirl          // face to face: each spins once, then a bow
    case hopAlong       // side by side: one hops, the other copies half a second later
    // 2026-10-26 (more friends): BlobSocial+Friends2.swift
    case littleRace, tag, leapfrog, peekaboo, bellyBounce, mirrorDance, backToBack, cuddleLean, ringAround
    /// Pairs (BlobSocial+Friends3): a side hug that sways, a take-turns dance-off, a whisper and a giggle, a shy wave from afar then a run to each other
    case swayHug, danceOff, whisperGiggle, shyWave
    /// Groups of 3...5 (BlobSocial+Group): one session, every free Jelly nearby
    case groupHug, groupCheer, conga, circleDance
    /// Rare group treats (2026-11-02, BlobSocial+Emotes.swift): a curved follow-the-leader waddle line, and a round dance on a ring with real steps
    case congaLine, ringDance
    /// Batch 2 (2026-11-02, BlobSocial+Emotes2.swift): a pair presses cheeks and slowly turns once round their shared centre with real steps, then parts with hearts
    case spinHug
    /// pair-distinct-r1 (BlobSocial+Pair2.swift): four clear-gap pair emotes
    case orbit, upDown, jumpTurns, spinTogether
}

enum SocialEnd: Sendable { case done, brokenUp, stopped, aborted }

/// What the stage / care model reacts to (all optional).
enum SocialEvent {
    case began(SocialKind, partner: Int)
    case ended(SocialKind, partner: Int, SocialEnd)       // squabble: `.done` = it wore off, `.brokenUp` = stopFighting (a small attention / mood cost either way)
    case boop(partner: Int)                               // a heart above him + a light haptic if the player has him in focus
    case shove(partner: Int)                              // a squabble bump (light haptic)
    case makeUp(partner: Int)                             // small happy reaction after a stopFighting (hearts)
}

enum SocialTuning {
    /// (tests turn this up to make every pick a social)
    nonisolated(unsafe) static var pickChance: Float = 0.9
    static let brainCooldown: (Float, Float) = (2.5, 5)
    static let pairCooldown: (Float, Float) = (7, 13)
    /// While the player is watching the room (`BlobBrain.watching`): roughly twice the chance and half the waits.
    /// Rounds of tag / keep-away.
    static let chaseRounds = 3, keepAwayRounds = 2
    /// The social floor: a Jelly that has had no social for this long (seconds, drawn per Jelly) asks for one, whatever the pick chance (still never while another session is on).
    static let droughtRange: (Float, Float) = (12, 18)
    /// An invited (wandering) partner has this long to finish his leg.
    static let inviteWait: Float = 3.5
    /// Chance that a nearby free Jelly joins a zoomies, and how far he may be (the zoomies used to be solo most of the time).
    static let zoomJoin: Float = 0.8, zoomJoinRadius: Float = 6
    static let livelyChance: Float = 4.0, livelyWait: Float = 0.25
    static let lookCooldown: Float = 12
    /// The closer gap of the boop / squabble pair only (everybody else keeps `peerGap`).
    static let greetApart: Float = 20
    static let squabbleBase: Float = 0.35, squabbleGrumpy: Float = 3.0
    /// Two on a close social (boop, bump, hug ...) stand this fraction of the usual gap apart (bodies ~1.0 wide: the stubby arm nubs reach nub to nub, the sides touch).
    static let closeGapFactor: Float = 0.74
}

/// Per-brain bookkeeping and the render-side overlay state.
struct SocialBook {
    var enabled = true
    var cooldown: Float = 10                     // brain-wide, until the next social may start
    var pair: [Int: Float] = [:]                 // per partner
    var lookPair: [Int: Float] = [:]
    var apart: [Int: Float] = [:]                // seconds apart (far, or the other one away / busy) -> greeting
    var near: [Int: Float] = [:]
    var lookPeer: Int?                           // consumed by idleStart(.look)
    var lookAway = false
    var lookHold: Float = 0
    var glanceDelay: Float = 0
    var glanceDone = false
    var hold = false                             // stand and face `faceYaw` instead of the camera
    var faceYaw: Float?
    var pitch: Float = 0, roll: Float = 0, squash: Float = 1
    var wantPitch: Float = 0, wantRoll: Float = 0, wantSquash: Float = 1, wantEyes: Float = 1
    var squinting = false
    /// THE HAND REACH (BlobSocial+Hands.swift, user rule 2): what the drive asks of the arms this tick (nil = nothing) and the eased state of the override it drives.
    var handWant: HandReach?, handLast: HandReach?
    var handW: Float = 0, handOn = false, handOut: Float = 0, handPrevD: Float = 0
    var handEl: [Float] = [0.15, 0.15], handSa: [Float] = [0, 0]
    var stopAll = false
    var apartStarted = false, sheepishStarted = false, hopStarted = false, hopStarted2 = false
    /// The pass kick's stomp foot and whether it has come back under him (BlobSocial+Soccer.swift).
    var soccerStompSide = 0, soccerReturned = false
    /// ringAround: this one has walked out to his spot on the ring.
    var ringSpread = false
    var started: [SocialKind: Int] = [:]
    /// How close this Jelly is to each other one (by steerID): 1 = housemates; the Park sets 0.55 (stranger) ... 2.1 (best friend). Close friends do the friendly kinds more often.
    var close: [Int: Float] = [:]
    /// best-friend-r1: the body ids (steerIDs) that are this Jelly's best friend now (Park/ParkModels.swift `ParkBestFriend`; set by the park / guest tick, empty everywhere else). `BondPairing` reads it.
    var bestFriends: Set<Int> = []
    /// best-friend-r1 round 4 (BondPairing.swift): the reserved buddy block this body is part of, the next block's time (game time), blocks' kinds started, when this body took its flag / reached its spot, and the housemate preference after a block.
    var block: BuddyBlock?
    var bondNextAt: Float = 0, bondMoments = 0, buddyAssigned: Float = 0, buddyArrivedAt: Float = -1
    var housemates: Set<Int> = [], housemateBoost = false
    /// Round 6: the parting after a block (BondPairing.swift `partOK`): where the partner stood, the midpoint x, which side this body keeps, until when.
    var bondPartFrom: SIMD2<Float>?, bondPartMidX: Float = 0, bondPartSide: Float = 0, bondPartUntil: Float = 0
    /// Friendship points with each best friend present (by body id), for "the closer friends go first".
    var bestPoints: [Int: Float] = [:]
    var lastKind: SocialKind?
    /// The last 3 pair kinds started with each partner (by steerID), oldest first: the pick drops them (no-repeat per pair).
    var recentWith: [Int: [SocialKind]] = [:]
    var roundSeen = -1
    /// group-emotes-r1 (GroupFix.swift): the coming-apart state after a group hug / circle dance.
    var leave = GroupLeaveBook()
    /// Seconds since this Jelly's last social (counts only while he is awake and free to join): the floor asks for one past `droughtLimit`.
    var drought: Float = 0
    var droughtLimit: Float = 43
    var parkFirst = false          // (park-friend-r2: this body is the player's Jelmiko on a first park visit; SocialMoreTuning.swift)
    var pairRoll: Float = 0, pairRollLimit: Float = 10          // (SocialMoreTuning.swift: the extra pair roll)
    /// A wandering partner was asked to stop; the social starts when his leg is over (or is dropped after `inviteWait`).
    var invite: (kind: SocialKind, id: Int, t: Float)?
    /// EmoteSpot.swift: the pair walks to its meeting spots first (`meet`, on the initiator), the partner waits on his (`meetHeldBy` = the initiator's id).
    var meet: (kind: SocialKind, id: Int, t: Float)?
    var meetHeldBy = -1
    /// PairMix.swift: the room's pair-session count and the count at the last look-alike start, mirrored on every brain of the room (reset when the roster changes).
    var pairTick = 0, familyTick: Int? = nil, roomKey: [Int] = []
    /// Wake-up greeting: a Jelly in the room woke (`greetWho`); after `wakeGreet` seconds this one looks at him and hops (`greetHop`).
    var wakeGreet: Float = -1
    var greetWho = -1
    var greetHop = false
    /// A hop over a partner (leapfrog): the room's peer push does not move this Jelly while it is set.
    var passThrough = false
    /// Parting from this brain's partner (BlobSocial+Part.swift): his id (-1 none) and the brain clock it lapses at.
    var partFrom = -1
    var partUntil: Float = 0
    var closePending = false
    var contactCool: Float = 0
    var contactPrev: [Int: Float] = [:]
    var settleEMA: [Int: Float] = [:]          // per other body: the slow average of the gap (ContactSettle's fine trim)
    var settleGap: [Int: Float] = [:]          // per other body: the error ContactSettle measured last
    /// The settle's rigid warp of an AIRBORNE body, summed over the hop in flight (and the clock of its last push: a push more than 0.2 s after the last one is a new hop): `ContactTuning.hopWarpMax` bounds it (r4-park-fix).
    var airWarp = SIMD2<Float>.zero, airWarpT: Float = -10
    var leanTrim: Float = 0, trimPartner = -1, shuffleReq = 0          // the settle's output for a planted body: lean toward the partner (rad), and a request for one shuffle step
    var shiftPending = SIMD2<Float>.zero          // the settle's root nudges not yet applied to the sim body (ContactSettle.swift)
    var contactAwayT: [Int: Float] = [:]          // per other body: seconds the skins have been > 3 cm apart (the re-arm of the touch sound)
    var glow: [Int: Float] = [:]          // after a session: partner id -> seconds the pair is still kept apart (ContactStance.swift)
    var settleStamp: [Int: Int] = [:]          // per other body: the profile stamps ContactSettle last acted on
    var contactCoolPer: [Int: Float] = [:]          // per other body: seconds before another contact event with him
    var contactArmed: [Int: Bool] = [:]          // per other body: the next touch may fire (the skins were > 3 cm apart since the last one)
    /// Group socials: cooldown, the seconds a crowd of free Jelbies has been together, the wait before one asks for a group move, the last group kind.
    var groupCool: Float = 12, groupIdle: Float = 0, groupLimit: Float = 25, groupBusy: Float = 0
    var lastGroup: SocialKind?
    /// Rare group treats (congaLine / ringDance): this Jelbie's wait before the next one, the seconds spent with company, the wait before he asks, the seconds a busy housemate has been waited for.
    var treatCool: Float = 100, treatIdle: Float = 0, treatLimit: Float = 60, treatBusy: Float = 0
    var lastTreat: SocialKind?
    /// A high five: seconds before this pair may do one again (per partner).
    var fiveCool: [Int: Float] = [:]
}

struct CrewBox { weak var b: BlobBrain? }

final class SocialSession {
    let kind: SocialKind
    weak var a: BlobBrain?                       // the initiator (follow: the follower)
    weak var b: BlobBrain?                       // follow: the leader
    weak var c: BlobBrain?                       // line: the second follower (follows `a`)
    var idC = -1
    /// Group kinds: everybody in the session (the initiator first), and their ids; a / b / c are the first three.
    var crew: [CrewBox] = []
    var crewIDs: [Int] = []
    var slotAng: [Int: Float] = [:], slotSpot: [Int: SIMD2<Float>] = [:], ringR: Float = 0
    var members: [BlobBrain] { crew.compactMap { $0.b } }
    /// group-emotes-r1 (GroupFix.swift): the home-room fixes apply to this group session (every member at home when it began); false in the Park = exactly the old rows.
    var groupFix = false
    let idA: Int, idB: Int
    var phase = 0
    var t: Float = 0, phaseT: Float = 0
    var duration: Float = 0
    var end: SocialEnd?
    var broke = false                            // squabble: stopFighting() was called
    var bumpT: Float = -1, bumper = 0, bumpNext: Float = 1.2, impacted = false, bumps = 0
    var fightT: Float = 0
    var contactTouches = 0          // the gate's touches in this session (ContactStance.swift)
    var leaderWait: Float = 0
    var closeOK: Bool { kind == .boop || kind == .squabble || kind == .sneak || kind == .nuzzle || kind == .sitTogether || kind == .bagSit || kind == .cuddle || kind == .chestBump || kind == .highFive || kind == .cheekSquish || kind == .bellyBounce || kind == .backToBack || kind == .cuddleLean || kind == .mirrorDance || kind == .ringAround || kind == .swayHug || kind == .shyWave || kind == .danceOff || kind == .whisperGiggle || kind == .groupHug || kind == .circleDance || kind == .congaLine || kind == .ringDance || kind == .leapfrog || kind == .tag || kind == .littleRace || kind == .peekaboo || kind == .spinHug }
    var round = 0, roles = 0, fastMoves = 0
    /// Group treats: the leader's planned path (waypoints), whether the crew are choreographed (they do not steer round each other), the time the line started moving.
    var path: [SIMD2<Float>] = [], choreo = false, moveT: Float = 0
    /// Ball pass: the decor piece, the passes made / wanted.
    var uid = -1, passes = 0, passTarget = 3
    /// MoveMix round 3: who follows a finished ball pass with a kick of his own (-2 not decided yet, -1 nobody).
    var mixFollowID = -2
    /// MoveMix round 3b: the receiver's spot of a ball pass (2...3.4 u from the ball along a clear line) and whether he stands on it.
    var mixSpot: SIMD2<Float>?
    var mixReady = false
    var goal = SIMD2<Float>.zero
    /// Friends2: the second runner's goal, the two start spots, the lane / orbit angle, the plan is made.
    var goal2 = SIMD2<Float>.zero, home0 = SIMD2<Float>.zero, home1 = SIMD2<Float>.zero, laneYaw: Float = 0, ready = false
    init(kind: SocialKind, a: BlobBrain, b: BlobBrain) { self.kind = kind; self.a = a; self.b = b; idA = a.steerID; idB = b.steerID }
    nonisolated deinit {}
    func involves(_ id: Int) -> Bool { id == idA || id == idB || id == idC || crewIDs.contains(id) }
    func setPhase(_ p: Int) { phase = p; phaseT = 0 }
    func finish(_ how: SocialEnd) { if end == nil { end = how } }
}

/// Wires N brains together for the social layer (steerID, the others). Positions for steering stay the stage's `peers` closure; the stage can wire `socialOthers` by hand.
final class SocialRoster {
    private struct Box { weak var b: BlobBrain? }
    private var boxes: [Box] = []
    /// The event bus of the room (BlobBrain+React.swift); created on first use.
    var _bus: ReactionBus?
    nonisolated deinit {}
    var brains: [BlobBrain] { boxes.compactMap { $0.b } }

    @discardableResult
    static func link(_ list: [BlobBrain]) -> SocialRoster {
        let r = SocialRoster()
        r.boxes = list.map { Box(b: $0) }
        for (i, b) in list.enumerated() {
            b.steerID = i
            b.socialBook.treatCool = EmoteTuning.treatFirst + 25 * Float(i % 4); b.socialBook.treatLimit = EmoteTuning.treatWait.0 + 20 * Float(i % 4)          // (the first treat: not in the first minute and a half)
            b.socialBook.groupLimit = 12 + 8 * Float(i % 4); b.socialBook.groupCool = 8 + 5 * Float(i % 4)          // (the first group move: staggered)
            b.zoomUrge = IdleTuning.zoomUrgeFirst + 12 * Float(i)          // (the first zoomies urge: staggered, so they do not all go at once)
            b.socialOthers = { [weak r] in r.map { $0.brains.filter { $0 !== b } } ?? [] }
            b.bus = r.eventBus
        }
        let bus = r.eventBus
        DecorField.shared.onTopple = { [weak bus] pos in bus?.post(BusEvent(kind: .towerToppled, source: -1, pos: pos, piece: .blocks)) }
        return r
    }
    /// Voice "stop fighting": true when a squabble was running.
    @discardableResult func stopFighting() -> Bool { brains.reduce(false) { $1.stopFighting() || $0 } }
    /// Voice "stop": every social ends now.
    func stop() { for b in brains { b.stop() } }
}

// MARK: - the brain's side

extension BlobBrain {
    // MARK: state the stage / voice can read
    var isSocial: Bool { social != nil }
    var socialKind: SocialKind? { social?.kind }
    var socialPartnerID: Int? { guard let s = social else { return nil }; return s.idA == steerID ? s.idB : s.idA }
    var isSquabbling: Bool { if let s = social, s.kind == .squabble, s.end == nil, s.phase <= 1 { return true }; return false }
    var socialStarts: [SocialKind: Int] { socialBook.started }

    /// Centre distance this brain keeps from `id` (the closer gap for his boop / squabble partner only).
    func socialGap(at pos: SIMD2<Float>) -> Float {
        if let s = social, s.kind.isGroup, s.closeOK, s.end == nil, s.members.contains(where: { $0 !== self && simd_distance($0.position, pos) < 0.05 }) { return peerGap * 0.6 }
        if let s = social, s.closeOK, s.end == nil, let o = (s.a === self ? s.b : s.a), simd_distance(o.position, pos) < 0.05 { return peerGap * SocialTuning.closeGapFactor }
        return peerGap
    }
    var followGap: Float { max(1.15, peerGap + 0.15) }

    // MARK: voice hooks

    /// Voice "stop fighting": the squabble stops NOW (both stop at once, step apart, a sheepish look, then a small happy reaction). True = one was on.
    @discardableResult
    func stopFighting() -> Bool {
        guard let s = social, s.kind == .squabble, s.end == nil else { return false }
        s.broke = true
        if s.phase < 2 { s.setPhase(2); s.bumpT = -1 }
        return true
    }
    /// Park only (Park/ParkPlayTuning.swift): more play together. False at home and with `-ParkSocial old`, so the room's numbers stay exactly as they were.
    var parkSocialOn: Bool { outingPlay && ParkPlayTuning.socialNew }
    var parkSocialPickMul: Float { parkSocialOn ? ParkPlayTuning.socialPickMul : 1 }
    var parkSocialWaitMul: Float { parkSocialOn ? ParkPlayTuning.socialWaitMul : 1 }
    /// Voice "stop": whatever social is on ends at once (handled on the next tick).
    func stop() { socialBook.stopAll = true }

    // MARK: availability

    var scriptIsNone: Bool { if case .none = script { return true }; return false }

    /// Free to start / join a social: idle, autonomous, nothing else owns him.
    var socialFree: Bool { !mix.sess && socialFreeBase }
    var socialFreeBase: Bool {
        social == nil && socialBook.enabled && attached && (autonomy || idleForced) && !held && !hoverHold && !commanded && pending == nil && job == nil && bubbleLeash == nil
            && commandedIdle == nil && !commandedFlip && !commandedNameHop && !interruptScript && !hurry
            && activity != .touched && activity != .recovering && scriptIsNone && idleState.kind == nil && !onSlideFoot && !onHopCourt          // (park-slide-r4: not on the slide's foot; park-hopscotch-r1: nor on a court with a game on)
    }
    /// park-hopscotch-r1: a hopscotch game is on and his floor spot is on the court or in its margin: nothing starts with him there (`decorExitCheck` walks him off).
    var onHopCourt: Bool {
        guard HopscotchTuning.walled, let f = DecorField.shared.foot(ParkToys.hopscotchUID) else { return false }
        return f.distance(position) < footprint * HopscotchTuning.wallReach
    }
    /// park-hopscotch-r1: the straight line a -> b (two bodies of a pair, sampled every 0.2) touches the court's wall while a game is on. No pair emote is started across it.
    func hopCourtBetween(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Bool {
        guard HopscotchTuning.walled, let f = DecorField.shared.foot(ParkToys.hopscotchUID) else { return false }
        let m = footprint * HopscotchTuning.wallReach, n = max(1, Int(simd_distance(a, b) / 0.2))
        for i in 0...n where f.distance(a + (b - a) * (Float(i) / Float(n))) < m { return true }
        return false
    }
    /// Out on an ordinary wander leg: autonomous, nothing owns him, no behaviour running. He can be invited to a social (his leg is ended at the next stretch of the walk).
    var socialWandering: Bool {
        guard social == nil, !mix.sess, bubbleLeash == nil, socialBook.enabled, attached, autonomy || idleForced, !held, !hoverHold, !commanded, pending == nil, job == nil, commandedIdle == nil,
              !commandedFlip, !commandedNameHop, !interruptScript, !hurry, !race.active, idleState.kind == nil, activity == .walking, !onSlideFoot, !meetBusy else { return false }
        if case .walk = script { return true }
        return false
    }
    /// Invited: the wander leg ends a few steps on, straight ahead (a new target on the line he is already walking: no curve, no mid-stride re-aim of the feet).
    @discardableResult
    func socialBeckonStop() -> Bool {
        if restInvitable { restGetUp(); return true }          // (rest-more-r1: a slot rester gets up first, softly; the move starts when he is free)
        if restWaking { return true }
        guard case .walk(let t0, _) = script else { return false }
        let here = position
        let w = route.first ?? t0
        let d = simd_distance(w, here)
        guard d > 0.5 else { return true }          // (nearly there: the leg ends by itself)
        let t = here + (w - here) / d * 0.4
        let q = fixed(t)
        guard simd_distance(q, t) < 0.08, peerFree(q) else { return false }          // (a stop spot the floor rules or a neighbour would move: leave the leg alone, no invite)
        route = []
        script = .walk(target: q, then: .none)
        return true
    }
    /// Something took one of the pair away (touch, meal, bath, focus, voice, a request).
    var socialTaken: Bool {
        pending != nil || held || commanded || commandedIdle != nil || commandedFlip || commandedNameHop || interruptScript || job != nil
            || activity == .touched || activity == .recovering
    }

    func socialBrain(_ id: Int) -> BlobBrain? { socialOthers().first { $0.steerID == id } }

    func yawTo(_ p: SIMD2<Float>) -> Float { atan2f(p.x - px, p.y - pz) }

    func socialWalk(to t: SIMD2<Float>, _ sim: SoftBody) {
        currentPose(sim)
        scriptT = 0; stuckT = 0; bestDist = .infinity; route = []; steerStall = 0; job = nil
        script = .walk(target: t, then: .none); activity = .walking
    }

    // MARK: starting

    func newSession(_ kind: SocialKind, with o: BlobBrain, duration: Float, third: BlobBrain? = nil) -> SocialSession {
        let s = SocialSession(kind: kind, a: self, b: o)
        s.duration = duration
        social = s; o.social = s
        if let c = third { s.c = c; s.idC = c.steerID; c.social = s; c.socialBook.glanceDone = false }
        socialBook.started[kind, default: 0] += 1
        if third == nil { pairMixNoteStart(kind) }          // (PairMix.swift: counts the room's pair sessions for the look-alike limit)
        socialBook.drought = 0; o.socialBook.drought = 0; socialBook.invite = nil; o.socialBook.invite = nil
        socialBook.droughtLimit = rand(SocialTuning.droughtRange.0, SocialTuning.droughtRange.1) * parkSocialWaitMul; o.socialBook.droughtLimit = rand(SocialTuning.droughtRange.0, SocialTuning.droughtRange.1) * o.parkSocialWaitMul
        socialBook.wakeGreet = -1; o.socialBook.wakeGreet = -1
        s.fastMoves = 0
        socialBook.glanceDone = false; o.socialBook.glanceDone = false
        socialBook.apartStarted = false; o.socialBook.apartStarted = false
        socialBook.sheepishStarted = false; o.socialBook.sheepishStarted = false
        socialBook.hopStarted = false; o.socialBook.hopStarted = false
        onSocial?(.began(kind, partner: o.steerID)); o.onSocial?(.began(kind, partner: steerID))
        roomCue(.social(kind))
        if MeetLog.on { MeetLog.began(s, [self, o] + (third.map { [$0] } ?? [])) }
        return s
    }

    /// Start `kind` with `o` now (the scheduler's autonomous pick calls this; tests call it directly). False = not possible right now
    /// (either one is busy / blocked, too far or too near for this kind, no room).
    @discardableResult
    func socialStartCore(_ kind: SocialKind, with o: BlobBrain, _ sim: SoftBody) -> Bool {
        guard socialFree, o.socialFree, o !== self else { return false }
        currentPose(sim)          // (his own body only: the partner has a sim of his own, and re-seeding HIS root from THIS sim teleported him onto the initiator)
        let me = position, you = o.position
        guard !hopCourtBetween(me, you) else { return false }          // (park-hopscotch-r1: no pair emote across or on the court while a game is on)
        let d = simd_distance(me, you)
        switch kind {
        case .boop, .squabble:
            guard d > 0.5, d < 5.5 else { return false }
            let gap = peerGap
            let away = (me - you) / max(d, 1e-3)
            var spot = fixed(you + away * standGap(o, along: away, gap))
            if kind == .boop {          // (user rule 2: the boop stands SIDE BY SIDE at hand reach - the walk-up comes in along the pair's lateral axis, ContactStance .boop / BlobSocial+Hands.swift)
                guard let side = sideSpot(of: o, gap: gap) else { return false }
                spot = side
            }
            guard simd_distance(spot, you) < gap + 0.3 || kind == .boop else { return false }
            let s = newSession(kind, with: o, duration: kind == .squabble ? rand(5, 8) : 0)
            if kind == .boop { s.goal = spot; o.socialBook.hold = true; o.socialBook.faceYaw = o.faceCameraYaw() }
            else { o.socialBook.hold = true; o.socialBook.faceYaw = o.yawTo(me) }
            if simd_distance(me, spot) > 0.12 { socialWalk(to: spot, sim) } else { s.setPhase(1) }
        case .follow:
            guard d > peerGap * 0.8, d < 5.5 else { return false }
            let s = newSession(.follow, with: o, duration: anticsEnabled ? rand(4.5, 7) : rand(6, 9))
            s.leaderWait = 0.2
        case .greet:
            guard d < 2.6 else { return false }
            if anticsEnabled, fastOthers(except: [o]) > 0 { return false }          // (the greeting hop is two fast movers: never a third)
            _ = newSession(.greet, with: o, duration: 0)
            for x in [self, o] { x.socialBook.hold = true }
            socialBook.faceYaw = yawTo(you); o.socialBook.faceYaw = o.yawTo(me)
        case .look:
            guard d < 5.5 else { return false }
            let s = newSession(.look, with: o, duration: 12)
            _ = s
            socialBook.lookPeer = o.steerID
            socialBook.lookHold = rand(1.4, 2.2)
            o.socialBook.glanceDelay = rand(0.5, 1.1)
            if !idleStart(.look, sim) { social = nil; o.social = nil; return false }
        case .chase, .nuzzle, .sitTogether, .dance, .sneak, .keepAway, .line, .pass, .bagSit, .cuddle:
            return socialStartPlay(kind, with: o, sim)
        case .chestBump, .highFive, .cheekSquish, .twirl, .hopAlong:
            return socialStartFriends(kind, with: o, sim)
        case .littleRace, .tag, .leapfrog, .peekaboo, .bellyBounce, .mirrorDance, .backToBack, .cuddleLean, .ringAround:
            return socialStartMore(kind, with: o, sim)
        case .swayHug, .danceOff, .whisperGiggle, .shyWave:
            return socialStartFriends3(kind, with: o, sim)
        case .spinHug:
            return socialStartSpinHug(with: o, sim)
        case .orbit, .upDown, .jumpTurns, .spinTogether:
            return socialStartPair2(kind, with: o, sim)
        case .groupHug, .groupCheer, .conga, .circleDance, .congaLine, .ringDance:
            return socialStartGroup(kind, with: [o], sim)          // (the others near by join; a pair is not enough)
        case .zoomies:
            guard d < 6 else { return false }
            guard idleState.kind == nil else { return false }
            guard idleStart(.zoomies, sim) else { return false }
            guard let pts = o.zoomLoop(around: idleState.target) else { return false }       // (he runs alone)
            _ = newSession(.zoomies, with: o, duration: 22)
            _ = o.socialRunLoop(pts, sim)
        }
        return true
    }

    /// The scheduler's roll (top of pickAutonomous). True = a social started.
    func socialMaybeStart(_ sim: SoftBody) -> Bool {
        let probe = PerfProbe.begin(); defer { PerfProbe.end("socialMaybeStart", probe) }
        guard socialBook.enabled, social == nil, socialBook.cooldown <= 0, socialFree, idleDeepNight < 0.5 else { return false }
        if MoveMix.on, mixQuiet || !mixStopOK(position) { return false }          // (MoveMix.swift: no chaining; nothing starts under a HUD button)
        if socialBook.invite != nil || socialBook.meet != nil || socialMeetHeld { return true }          // waiting for the invited partner's leg to end
        let ps = socialOthers().map { (id: $0.steerID, pos: $0.position, b: $0) }
        if ps.isEmpty { return false }
        // the social floor: nobody has had one for ~45 s and none is on now -> ask for one (never stacked on a running session)
        let starved = anticsEnabled && socialBook.drought > socialBook.droughtLimit && ps.allSatisfy { $0.b.social == nil }
        var cands: [(BlobBrain, Float)] = []
        for p in ps {
            let o = p.b
            guard !o.meetBusy, o.socialFree || (anticsEnabled && (o.socialWandering || o.restInvitable)), (socialBook.pair[p.id] ?? 0) <= 0, (o.socialBook.pair[steerID] ?? 0) <= 0, o.socialBook.cooldown <= 6 else { continue }
            if HopscotchTuning.walled, hopCourtBetween(position, p.pos) { continue }          // (park-hopscotch-r1)
            let d = simd_distance(p.pos, position)
            if MoveMix.on, o.mixQuiet || !mixStopOK(p.pos) { continue }          // (MoveMix.swift)
            if d > max(peerGap * 0.8, MoveMix.on ? MoveMix.pairMinDist : 0) && d < (MoveMix.on ? MoveMix.pairMaxDist : 4.8) { cands.append((o, d)) }          // (MoveMix: a pair begins with a walk-up: at least 1.4 u apart)
        }
        if cands.isEmpty { return false }
        guard starved || rand() < SocialTuning.pickChance * (watching ? (MoveMix.on ? MoveMix.watchPairMul : SocialTuning.livelyChance) : 1) * (perkFlags.social ? PerkTuning.socialBoost : 1) * varietySocialMul * friendPickMul(cands.map { $0.0 }) * parkSocialPickMul else { return false }
        let o = BondPairing.pick(cands.map { $0.0 }, chooser: self, roll: rand())          // (best-friend-r1: a best friend counts 2.4x; every weight 1 = the old uniform index)
        if emotePairDefer(with: o) { return false }          // (EmoteSpot.swift: they stand on a much-used spot: they roam on, the roll comes round again)
        let grumpy = idleMood == .grumpy || o.idleMood == .grumpy
        // 2026-11-06: boop 3 -> 1.5. The user: "they do the hand holding emote a little too much ... not as often" (the standing side-by-side hand-on-arm boop): halved, not replaced.
        var w: [(SocialKind, Float)] = [(.boop, 0.6), (.follow, 2), (.squabble, grumpy ? SocialTuning.squabbleGrumpy : SocialTuning.squabbleBase)]
        if anticsEnabled { w = socialPlayWeights(base: w, partner: o, others: cands.map { $0.0 }, grumpy: grumpy) }
        if parkSocialOn { for i in w.indices { if ParkPlayTuning.calmKinds.contains(w[i].0) { w[i].1 *= ParkPlayTuning.calmKindMul } else if w[i].0 == .boop { w[i].1 *= ParkPlayTuning.boopMul } } }          // (park only: the calm pair kinds likelier, the hand-holding boop less)
        do {          // pair no-repeat: drop the last 3 kinds this pair did; if fewer than 4 would be left, drop only the most recent
            let recent = Set((socialBook.recentWith[o.steerID] ?? []) + (o.socialBook.recentWith[steerID] ?? []))
            let kept = w.filter { !recent.contains($0.0) }
            if kept.count >= 4 { w = kept } else if let last = socialBook.lastKind { w.removeAll { $0.0 == last } }
        }
        varietyScaleSocial(&w, partner: o)
        if anticsEnabled { pairMixLimit(&w) }          // (PairMix.swift: a look-alike kind at most once in 6 pair sessions of the room)
        let total = w.reduce(0) { $0 + $1.1 }
        var x = rand() * total
        var kind = w[0].0
        for (k, wt) in w { if x < wt { kind = k; break }; x -= wt }
        if anticsEnabled { socialBook.lastKind = kind }
        if PairMix.logOn { NSLog("[pairmix] picked kind=%@ by=%d", kind.rawValue, steerID) }
        for (a, b) in [(self, o), (o, self)] { var r = a.socialBook.recentWith[b.steerID] ?? []; r.append(kind); a.socialBook.recentWith[b.steerID] = Array(r.suffix(3)) }
        if MeetLog.on { MeetLog.pick(self, o, kind, how: o.socialFree ? "free" : "invite") }
        if emoteMeetPlan(kind, with: o) { varietyNoteSocial(kind, with: o); return true }          // (EmoteSpot.swift: both walk to a spot first, the pair starts there)
        if !o.socialFree {          // he is out on a wander leg: ask him to stop; the social starts when he has (socialInviteTick)
            guard o.socialBeckonStop() else { socialBook.cooldown = max(socialBook.cooldown, 3); return false }
            socialBook.invite = (kind, o.steerID, 0)
            varietyNoteSocial(kind, with: o)
            return true
        }
        let started = socialStart(kind, with: o, sim)
        if started { varietyNoteSocial(kind, with: o) }
        return started
    }

    /// idleMaybeStart picked LOOK: sometimes at a nearby Jelly (who glances back).
    func socialPrepareLook(_ sim: SoftBody) {
        guard socialBook.enabled, socialFree else { return }
        let ps = socialOthers().map { (id: $0.steerID, pos: $0.position, b: $0) }
        if ps.isEmpty { return }
        var cands: [BlobBrain] = []
        for p in ps {
            let o = p.b
            guard o.socialFree, (socialBook.lookPair[p.id] ?? 0) <= 0 else { continue }
            if simd_distance(p.pos, position) < 4.2 { cands.append(o) }
        }
        if cands.isEmpty || rand() > 0.6 {
            // nobody to glance back: tiptoe a look at a sleeper instead
            if let z = socialOthers().filter({ $0.idleState.kind == .sleep && simd_distance($0.position, position) < 5.5 }).min(by: { simd_distance($0.position, position) < simd_distance($1.position, position) }), rand() < 0.6 {
                socialBook.lookPeer = z.steerID; socialBook.lookHold = rand(1.6, 2.6)
            }
            return
        }
        let o = cands[min(cands.count - 1, Int(rand() * Float(cands.count)))]
        let s = newSession(.look, with: o, duration: 12)
        _ = s
        socialBook.lookPeer = o.steerID
        socialBook.lookHold = rand(1.4, 2.2)
        o.socialBook.glanceDelay = rand(0.5, 1.1)
    }

    /// idleStart(.look) reads this: aim at the Jelly (or, sheepish, a little away from him).
    func socialLookAim() -> (yaw: Float, hold: Float)? {
        guard let id = socialBook.lookPeer else { return nil }
        socialBook.lookPeer = nil
        guard let o = socialBrain(id) else { return nil }
        let to = yawTo(o.position)
        if socialBook.lookAway {
            socialBook.lookAway = false
            return (wrapAngle(to + idleState.sign * 1.1), 1.5)
        }
        return (to, socialBook.lookHold > 0 ? socialBook.lookHold : 1.6)
    }

    /// idleMaybeStart started zoomies: a nearby Jelly may join, running a loop around where this one stops.
    func socialOfferZoomies(_ sim: SoftBody) {
        guard socialBook.enabled, social == nil, !commanded, runMoveDemo == nil else { return }
        if anticsEnabled, fastOthers() > 0 { return }          // (a joiner is a second fast mover: never a third)
        let ps = socialOthers().map { (id: $0.steerID, pos: $0.position, b: $0) }
        if ps.isEmpty { return }
        var cands: [BlobBrain] = []
        for p in ps {
            let o = p.b
            guard o.socialFree, (socialBook.pair[p.id] ?? 0) <= 0, simd_distance(p.pos, position) < SocialTuning.zoomJoinRadius else { continue }
            cands.append(o)
        }
        if cands.isEmpty || rand() > SocialTuning.zoomJoin { return }
        let o = BondPairing.pick(cands, chooser: self, roll: rand())
        guard let pts = o.zoomLoop(around: idleState.target) else { return }
        _ = newSession(.zoomies, with: o, duration: 22)
        _ = o.socialRunLoop(pts, sim)
    }

    /// The loop for a joiner: waypoints on a circle (r 1.15, or 1.0) around `c`, the arc inside the room that is nearest to him. A full lap when
    /// the whole octagon fits, else the longest arc that does (>= 135 degrees: the room is small and the leader often stops near a wall). nil = no room.
    func zoomLoop(around c: SimdF2) -> [SimdF2]? {
        let here = position
        let n = 8          // an octagon: the corners are 45 degrees, so the walker turns on the spot there (a validated move) and runs straight sides; a smooth circle would make a curving walk, whose feet detach
        let theta0 = atan2f(here.x - c.x, here.y - c.y)
        for r: Float in [peerGap + 0.15, peerGap + 0.05] {
            var pt = [SimdF2](), ok = [Bool]()
            for k in 0..<n {
                let th = theta0 + Float(k) * 2 * .pi / Float(n)
                let p = c + SIMD2(sinf(th), cosf(th)) * r
                let q = fixed(p)
                pt.append(q); ok.append(simd_distance(p, q) < 0.25)
            }
            let dir: Float = rand() < 0.5 ? 1 : -1
            if ok.allSatisfy({ $0 }) {
                // the whole circle: one lap and a bit, from the point nearest to him (index 0), either way round
                return (0...n).map { pt[(($0 * (dir > 0 ? 1 : -1)) % n + n) % n] }
            }
            // longest run of valid points (circular), walked in the direction `dir`
            var best: [Int] = [], k = 0
            while k < n {
                guard ok[k] else { k += 1; continue }
                var run = [Int](), m = k
                while ok[m % n] && run.count < n { run.append(m % n); m += 1 }
                if run.count > best.count { best = run }
                k = max(k + 1, m)
            }
            if best.count >= 4 {
                if dir < 0 { best.reverse() }
                // start at the end nearer to him
                if simd_distance(pt[best.first!], here) > simd_distance(pt[best.last!], here) { best.reverse() }
                return best.map { pt[$0] }
            }
        }
        return nil
    }

    /// Run the loop (the run gait: its turns keep the feet attached, the zoomies' cadence does not) through the waypoints (the route), ending at the last one.
    func socialRunLoop(_ pts: [SimdF2], _ sim: SoftBody) -> Bool {
        currentPose(sim)
        socialWalk(to: pts.last!, sim)
        route = Array(pts.dropLast())
        return true
    }

    // MARK: per tick

    /// Every tick (after the idle gate, before the scripts run): cooldowns, greeting watch, the running session, the overlay easing.
    func socialTick(_ sim: SoftBody, _ skinner: Skinner, _ dt: Float) {
        let blocked = held || !autonomy
        if !blocked { socialBook.cooldown -= dt; socialBook.groupCool -= dt; socialBook.treatCool -= dt }
        if !socialBook.fiveCool.isEmpty { for k in socialBook.fiveCool.keys { socialBook.fiveCool[k]! -= dt } }
        if !socialBook.pair.isEmpty { for k in socialBook.pair.keys { socialBook.pair[k]! -= dt } }
        if !socialBook.lookPair.isEmpty { for k in socialBook.lookPair.keys { socialBook.lookPair[k]! -= dt } }
        socialBook.wantPitch = 0; socialBook.wantRoll = 0; socialBook.wantSquash = 1; socialBook.wantEyes = 1
        socialBook.handWant = nil
        if MeetLog.on { MeetLog.sample(self) }
        SoccerSession.shared.tick(by: self, dt)          // (soccer-room-r1: inert without a soccer ball in the room)
        if mix.sess || mix.order.kind != .none { mixSessionTick(sim) }

        if socialBook.stopAll {
            socialBook.stopAll = false
            if let s = social { s.finish(.stopped); abortAll(sim, skinner) }
        }
        if idleState.kind == .sleep { socialBook.drought = 0 } else if !blocked && social == nil { socialBook.drought += dt }
        if let s = social {
            socialDrive(s, sim, skinner, dt)
            peakGuard()
            contactApplyLean()
        } else {
            socialInviteTick(sim, dt)
            socialMeetTick(sim, dt)
            contactGlowTick(dt)
            groupLeaveTick(dt)          // (group-emotes-r1: GroupLeave.swift)
            if social == nil { socialWakeGreetTick(sim, dt) }
            if social == nil { socialWatch(sim, dt) }
            if social == nil, !meetBusy { socialGroupWatch(sim, dt) }
            if social == nil, !meetBusy { socialTreatWatch(sim, dt) }
            if social == nil, !meetBusy { socialPairWatch(sim, dt) }
        }
        socialHandsTick(sim, dt)
        // ease the overlays (exactly neutral when nothing asks for them)
        let k = min(1, 16 * dt), b = socialBook
        socialBook.pitch += (b.wantPitch - b.pitch) * k
        socialBook.roll += (b.wantRoll - b.roll) * k
        socialBook.squash += (b.wantSquash - b.squash) * k
        if abs(socialBook.pitch) < 1e-4 && b.wantPitch == 0 { socialBook.pitch = 0 }
        if abs(socialBook.roll) < 1e-4 && b.wantRoll == 0 { socialBook.roll = 0 }
        if abs(socialBook.squash - 1) < 1e-4 && b.wantSquash == 1 { socialBook.squash = 1 }
        if b.wantEyes < 1 { skinner.setEyeOpenness(b.wantEyes); socialBook.squinting = true }
        else if socialBook.squinting { socialBook.squinting = false; skinner.setEyeOpenness(1) }
    }

    /// Hard stop of this brain's side (abortAll, touch, request): nothing of the social is left on him.
    func socialAbort(_ skinner: Skinner?) {
        socialBook.invite = nil; socialBook.wakeGreet = -1; socialBook.greetHop = false
        emoteMeetEnd(); socialBook.meetHeldBy = -1
        guard social != nil || socialBook.hold || socialBook.pitch != 0 || socialBook.roll != 0 || socialBook.squash != 1 || socialBook.squinting else { return }
        if let s = social { s.finish(.aborted) }
        socialRelease(skinner, hard: true)
    }

    private func socialRelease(_ skinner: Skinner?, hard: Bool) {
        let s = social
        socialBook.hold = false; socialBook.faceYaw = nil; socialBook.passThrough = false; leapGaitOff(); waveFootOff = false
        socialBook.wantPitch = 0; socialBook.wantRoll = 0; socialBook.wantSquash = 1; socialBook.wantEyes = 1
        if hard { socialBook.pitch = 0; socialBook.roll = 0; socialBook.squash = 1; socialBook.handW = 0 }
        if socialBook.squinting { socialBook.squinting = false; skinner?.setEyeOpenness(1) }
        socialBook.lookPeer = nil; socialBook.lookAway = false
        // (leaving a close partner: the first turns away must not swing the skin into him)
        if let s, s.closeOK, !s.kind.isGroup, let o = (s.a === self ? s.b : s.a) { startParting(from: o) }
        social = nil
        socialBook.drought = 0
        guard let s else { return }
        if s.kind == .pass, s.uid >= 0 {          // (the ball is free again)
            if DecorField.shared.occupant[s.uid] == s.idA || DecorField.shared.occupant[s.uid] == s.idB { DecorField.shared.occupant[s.uid] = nil }
        }
        let pid = s.idA == steerID ? s.idB : s.idA
        if let st = ContactStance.entry(s.kind, s), st.cls != .none { for id in (s.kind.isGroup ? s.crewIDs : [pid]) where id != steerID { socialBook.glow[id] = 1.5 } }
        if s.kind == .look { socialBook.lookPair[pid] = SocialTuning.lookCooldown; socialBook.cooldown = max(socialBook.cooldown, 4) }
        else {
            let wait = (watching && !MoveMix.on ? SocialTuning.livelyWait : 1) * (perkFlags.social ? 0.6 : 1) * parkSocialWaitMul * morePairWaitMul * firstPairMul(s)          // (social-more-r1: the wait after a group is the short pair wait too, so a group adds on top of pairs; SocialMoreTuning.swift)
            socialBook.cooldown = rand(SocialTuning.brainCooldown.0, SocialTuning.brainCooldown.1) * wait
            socialBook.pair[pid] = rand(SocialTuning.pairCooldown.0, SocialTuning.pairCooldown.1) * (s.kind == .squabble ? 1.4 : 1) * wait
            if s.idC >= 0, s.idC != steerID, let c = socialBrain(s.idC) { _ = c; socialBook.pair[s.idC] = socialBook.pair[pid] }
            if s.kind.isGroup {
                for id in s.crewIDs where id != steerID { socialBook.pair[id] = socialBook.pair[pid] }
                socialBook.groupCool = rand(GroupTuning.cooldown.0, GroupTuning.cooldown.1) * parkSocialWaitMul * moreGroupWaitMul; socialBook.groupIdle = 0; socialBook.lastGroup = s.kind
                if s.kind.isTreat { socialBook.treatCool = rand(EmoteTuning.treatCooldown.0, EmoteTuning.treatCooldown.1); socialBook.treatIdle = 0; socialBook.treatBusy = 0; socialBook.lastTreat = s.kind }
            }
            if MoveMix.on {          // (MoveMix.swift: after a PAIR the same two do not pair again for 30...45 s; after a group no new group for 110...170 s at home, half at the park)
                if !s.kind.isGroup {
                    let again = rand(MoveMix.pairAgain.lowerBound, MoveMix.pairAgain.upperBound) * (outingPlay && ParkPlayTuning.friendlierNew ? ParkPlayTuning.pairAgain : 1) * firstPairMul(s)          // (parkfriend-r1: the real limiter of park pairs)
                    socialBook.pair[pid] = again
                    if s.idC >= 0, s.idC != steerID { socialBook.pair[s.idC] = again }
                } else {
                    socialBook.groupCool = rand(MoveMix.groupCoolHome.lowerBound, MoveMix.groupCoolHome.upperBound) * (outingPlay ? MoveMix.groupCoolParkMul : 1)
                }
            }
            if s.kind == .highFive { socialBook.fiveCool[pid] = rand(EmoteTuning.fiveCooldown.0, EmoteTuning.fiveCooldown.1) }
        }
        if scriptIsNone { restTimer = max(restTimer, rand(1.0, 2.5)) }
        if socialBook.block != nil { restTimer = min(restTimer, 0.2) }          // (best-friend-r1: a buddy block chains its next kind at the very next pick)
        if EmoteSpot.logOn, s.kind == .pass { NSLog("[pass] end t=%.1f ids %d,%d kicks=%d how=%@", variety.now, s.idA, s.idB, s.passes, String(describing: s.end)) }
        mixPassEnded(s)
        mixSessionEnded(s, hard: hard || s.end == .aborted || s.end == .stopped)          // (MoveMix.swift: quiet period + a stroll away)
        if s.kind == .squabble { wantHmph() }          // a huff after a squabble
        if s.end != .aborted, s.end != .stopped, s.kind != .squabble, rand() < 0.35 { wantJoy(); blushBump(hold: 2.2, peak: 0.5) }          // a social ended happily
        if MoveLog.on { MoveLog.sessionEnded(s, me: steerID) }          // (room-watch-r1: the log notes how a session ended)
        onSocial?(.ended(s.kind, partner: pid, s.end ?? .aborted))
        groupLeaveBegin(s, hard: hard)          // (group-emotes-r1: GroupLeave.swift)
    }

    /// An invited partner (he was out on a wander leg): the social starts the moment his leg is over; dropped when he is taken or the wait runs out.
    private func socialInviteTick(_ sim: SoftBody, _ dt: Float) {
        guard var inv = socialBook.invite else { return }
        inv.t += dt
        socialBook.invite = inv
        guard let o = socialBrain(inv.id), socialFree else { socialBook.invite = nil; return }
        if o.socialFree {
            socialBook.invite = nil
            if !socialStart(inv.kind, with: o, sim) { socialBook.cooldown = max(socialBook.cooldown, 5) }
        } else if inv.t > SocialTuning.inviteWait || !(o.socialWandering || o.restWaking) {
            socialBook.invite = nil
            socialBook.cooldown = max(socialBook.cooldown, 5)
        }
    }

    /// A Jelly in the room woke up (BlobBrain+Sleep `sleepStand`): this one looks at him and hops, a beat later (a cheerful "good morning").
    func socialWakeGreetStart(from waker: BlobBrain) {
        guard socialBook.enabled, social == nil, socialBook.wakeGreet < 0, !waker.sleepLocked, !race.active, idleDeepNight < 0.5 else { return }
        socialBook.wakeGreet = rand(0.3, 0.9); socialBook.greetWho = waker.steerID
    }
    private func socialWakeGreetTick(_ sim: SoftBody, _ dt: Float) {
        if socialBook.greetHop, idleState.kind == nil, scriptIsNone, !feet.active, socialFree {
            socialBook.greetHop = false
            startHopPlay(sim: sim, distance: 0.0001)
            jellyKick = max(jellyKick, 1.2)
        }
        guard socialBook.wakeGreet >= 0 else { return }
        socialBook.wakeGreet -= dt
        guard socialBook.wakeGreet < 0 else { return }
        socialBook.wakeGreet = -1
        guard socialFree, let w = socialBrain(socialBook.greetWho), w.idleState.kind == .sleep, simd_distance(w.position, position) < 6 else { return }
        socialBook.lookPeer = w.steerID; socialBook.lookHold = 1.5
        if idleStart(.look, sim) { socialBook.greetHop = true } else { socialBook.lookPeer = nil }
    }

    /// Greeting watch + the glance back, while no session is on him.
    private func socialWatch(_ sim: SoftBody, _ dt: Float) {
        let ps = socialOthers().map { (id: $0.steerID, pos: $0.position, b: $0) }
        if ps.isEmpty { return }
        for p in ps {
            let o = p.b
            let d = simd_distance(p.pos, position)
            if d > peerGap + 0.8 || o.held || (!o.autonomy && !o.idleForced) { socialBook.apart[p.id, default: 0] += dt; socialBook.near[p.id] = 0 }
            else if d < peerGap + 0.4 {
                let n = (socialBook.near[p.id] ?? 0) + dt
                socialBook.near[p.id] = n
                if steerID < p.id, (socialBook.apart[p.id] ?? 0) >= SocialTuning.greetApart, socialFree, o.socialFree, !blockedForGreet(o) {
                    socialBook.apart[p.id] = 0
                    if socialStart(.greet, with: o, sim) { return }
                }
                if n > 3 { socialBook.apart[p.id] = 0 }
            }
        }
    }
    private func blockedForGreet(_ o: BlobBrain) -> Bool { (socialBook.pair[o.steerID] ?? 0) > 0 }

    // MARK: the running session

    private func socialDrive(_ s: SocialSession, _ sim: SoftBody, _ skinner: Skinner, _ dt: Float) {
        let isA = s.idA == steerID
        let o = isA ? s.b : s.a
        // over (by the other side, a stop, a touch): let go
        if s.end != nil {
            let how = s.end!
            socialRelease(skinner, hard: false)
            if how == .stopped, !(scriptIsNone && idleState.kind == nil) { abortAll(sim, skinner) }
            return
        }
        if s.kind.isGroup {
            let mem = s.members
            if mem.count < s.crewIDs.count || mem.contains(where: { $0.socialTaken }) || s.t > 90 { s.finish(.aborted); socialRelease(skinner, hard: false); return }
            if isA { s.t += dt; s.phaseT += dt }
            driveGroup(s, mem, isA, sim, dt)
            return
        }
        guard let o else { s.finish(.aborted); socialRelease(skinner, hard: true); return }
        if socialTaken || o.socialTaken || (s.c?.socialTaken ?? false) || s.t > 90 { s.finish(.aborted); socialRelease(skinner, hard: false); return }
        if isA { s.t += dt; s.phaseT += dt }          // the initiator keeps the session clock (one tick per frame)
        switch s.kind {
        case .boop: driveBoop(s, o, isA, sim, skinner, dt)
        case .squabble: driveSquabble(s, o, isA, sim, skinner, dt)
        case .follow: driveFollow(s, o, isA, sim, dt)
        case .zoomies: driveZoomies(s, o, isA)
        case .greet: driveGreet(s, o, isA, sim, dt)
        case .look: driveLook(s, o, isA, sim, dt)
        case .chase, .nuzzle, .sitTogether, .dance, .sneak, .keepAway, .line, .pass, .bagSit, .cuddle: drivePlay(s, o, isA, sim, skinner, dt)
        case .chestBump, .highFive, .cheekSquish, .twirl, .hopAlong: driveFriends(s, o, isA, sim, dt)
        case .littleRace, .tag, .leapfrog, .peekaboo, .bellyBounce, .mirrorDance, .backToBack, .cuddleLean, .ringAround: driveMore(s, o, isA, sim, dt)
        case .swayHug, .danceOff, .whisperGiggle, .shyWave: driveFriends3(s, o, isA, sim, dt)
        case .spinHug: driveSpinHug(s, o, isA, sim, dt)
        case .orbit, .upDown, .jumpTurns, .spinTogether: driveSocialPair2(s, o, isA, sim)
        case .groupHug, .groupCheer, .conga, .circleDance, .congaLine, .ringDance: break          // (handled above)
        }
        if let e = s.end, isA { _ = e }
    }

    /// 0...1...0 pulse: rises over `up`, falls over `down`.
    func pulse(_ t: Float, up: Float, down: Float) -> Float {
        if t <= 0 { return 0 }
        if t < up { return smooth01(t / up) }
        return 1 - smooth01((t - up) / down)
    }

    func faceEach(_ o: BlobBrain) { socialBook.hold = true; socialBook.faceYaw = yawTo(o.position) }

    // MARK: boop

    private func driveBoop(_ s: SocialSession, _ o: BlobBrain, _ isA: Bool, _ sim: SoftBody, _ skinner: Skinner, _ dt: Float) {
        // 2026-11-05 (user rule 2): the pair stands SIDE BY SIDE at hand reach (ContactStance .boop: the walk-up lands the HAND on the partner's arm) and the booper's arm comes up and reaches across the gap; the
        // hand ends ON the partner's flank (BlobSocial+Hands.swift solves the elevation so the pole of the hand sits on his skin). The bodies never press: the hand is the contact.
        if openSideBySide(s, o, isA, settle: 0.6) {
            // (the arm is up from the first step in its canonical pose: the walk-up's outline already has the hand, and the last steps land the HAND on the partner's arm)
            if isA { socialBook.handWant = HandReach(side: handSide(toward: o), w: 1, el: HandReach.elBoop, seek: true, partner: o.steerID) }
            return
        }
        let t = s.phaseT
        socialBook.hold = true; socialBook.faceYaw = faceCameraYaw()
        let tap = pulse(t - 0.10, up: 0.08, down: 0.30)
        socialBook.wantSquash = 1 - 0.025 * tap          // (a squashed body is wider: 3.5 % of 0.7 m is the 2.5 cm that put the partner's arm into the hand)
        if isA {
            let w: Float = 1          // (the arm goes back down when the session ends: BlobSocial+Hands.swift eases it out)
            socialBook.handWant = HandReach(side: handSide(toward: o), w: w, el: HandReach.elBoop, seek: true, partner: o.steerID)
            if !s.impacted && t >= 0.12 {
                s.impacted = true
                jellyKick = max(jellyKick, 0.7); o.jellyKick = max(o.jellyKick, 0.9)          // (softer than the old bump: the booped one is an arm's length away and a hard kick swings his arm nub into the hand)
                contactCueFallback(o, .squish, 0.5)          // (boop had no contact sound: the default squish, at the touch via contactTick, here only where no profile exists)
                contactBoopFallback(o)
            }
            if t > 1.2 { s.finish(.done) }
        }
    }

    // MARK: squabble

    private func driveSquabble(_ s: SocialSession, _ o: BlobBrain, _ isA: Bool, _ sim: SoftBody, _ skinner: Skinner, _ dt: Float) {
        let d = simd_distance(position, o.position)
        switch s.phase {
        case 0: // marching up, narrowed
            socialBook.wantEyes = 0.7
            if !isA { socialBook.hold = true; socialBook.faceYaw = yawTo(o.position); return }
            if scriptIsNone { faceEach(o) }
            if s.t > 16 { s.finish(.aborted); return }
            if scriptIsNone && s.phaseT > 0.3 {
                if d < max(peerGap + 0.4, Self.walkUpFar) { s.setPhase(1); s.fightT = 0 } else { s.finish(.aborted) }
            }
        case 1: // the face-off + shove-bumps
            faceEach(o)
            if isA { s.fightT += dt }
            let ft = s.fightT
            let puff = smooth01(ft / 0.5)
            let w = 2 * Float.pi
            socialBook.wantEyes = 1 - 0.45 * puff
            socialBook.wantPitch = 0.09 * puff
            socialBook.wantRoll = 0.04 * puff * sinf(w * 2.3 * ft + (isA ? 0 : 1.7))
            socialBook.wantSquash = 1 + 0.05 * puff * sinf(w * 3.6 * ft + (isA ? 0 : 1.1))
            if isA {
                // a little jelly kick now and then, and the shove-bumps (nobody's root moves: a lean in + a recoil)
                s.bumpNext -= dt
                if s.bumpT < 0 && ft > 1.0 && s.bumpNext <= 0 { s.bumpT = 0; s.bumper = s.bumps % 2; s.impacted = false; s.bumps += 1 }
                if s.bumpT >= 0 {
                    s.bumpT += dt
                    if !s.impacted && s.bumpT >= 0.12 {
                        s.impacted = true
                        jellyKick = max(jellyKick, 1.4); o.jellyKick = max(o.jellyKick, 2.4)
                        contactCueFallback(o, .squish, 0.5)
                        contactBoopFallback(o, shove: true)
                    }
                    if s.bumpT > 0.7 { s.bumpT = -1; s.bumpNext = rand(0.8, 1.4) }
                }
                if ft > s.duration { s.setPhase(2) }
            }
            if s.bumpT >= 0 {
                let bt = s.bumpT
                let mine = (s.bumper == 0) == isA
                if mine { socialBook.wantPitch += 0.16 * pulse(bt, up: 0.12, down: 0.30) }
                else {
                    let r = pulse(bt - 0.12, up: 0.08, down: 0.35)
                    socialBook.wantPitch -= 0.12 * r
                    socialBook.wantRoll += (isA ? 0.1 : -0.1) * r
                }
            }
        case 2: // stop, step apart
            if !socialBook.apartStarted {
                socialBook.apartStarted = true
                s.bumpT = -1
                socialBook.hold = false; socialBook.faceYaw = nil
                let away = d > 1e-3 ? (position - o.position) / d : SIMD2(sinf(yaw + .pi), cosf(yaw + .pi))
                startParting(from: o)          // (the turn away backs off first: BlobSocial+Part.swift; the walk's target allows for that retreat)
                socialWalk(to: fixed(position + away * (0.4 + PartTuning.maxStep)), sim)
            }
            socialBook.wantEyes = 0.85
            if isA, s.phaseT > 0.4, scriptIsNone, o.scriptIsNone || s.phaseT > 5, d >= peerGap + 0.05 || s.phaseT > 7 { s.setPhase(3) }
        case 3: // sheepish
            if !socialBook.sheepishStarted {
                socialBook.sheepishStarted = true
                socialBook.lookPeer = o.steerID; socialBook.lookAway = true
                if !(scriptIsNone && idleState.kind == nil && idleStart(.look, sim)) { socialBook.lookPeer = nil; socialBook.lookAway = false }
            }
            if idleState.kind == .look { socialBook.wantEyes = 0.7; socialBook.wantPitch = 0.05 }
            if isA && s.phaseT > 0.5 && idleState.kind == nil && o.idleState.kind == nil {
                if s.broke { s.setPhase(4) } else { s.finish(.done) }
            } else if isA && s.phaseT > 8 { s.finish(.done) }
        default: // making up: a small happy hop each (b a beat later) and hearts
            if !socialBook.hopStarted && idleState.kind == nil && scriptIsNone && (isA || s.phaseT >= 0.18) {
                socialBook.hopStarted = true
                socialBook.hold = false
                startHopPlay(sim: sim, distance: 0.0001)
                jellyKick = max(jellyKick, 1.6)
                onSocial?(.makeUp(partner: o.steerID))
            }
            if isA && s.phaseT > 0.5 && socialBook.hopStarted && o.socialBook.hopStarted && scriptIsNone && o.scriptIsNone { s.finish(.done) }
            else if isA && s.phaseT > 5 { s.finish(.done) }
        }
    }

    // MARK: follow

    private func driveFollow(_ s: SocialSession, _ o: BlobBrain, _ isA: Bool, _ sim: SoftBody, _ dt: Float) {
        if isA && s.t > s.duration { s.finish(.done); return }
        if isA { // the follower
            let L = o.position, me = position
            let d = simd_distance(L, me)
            if d > followGap + 0.3 {
                socialBook.hold = false
                let u = (L - me) / d
                let target = fixed(L - u * followGap)
                // straight legs only (a new leg when the last one ended): re-aiming a walk in mid-stride makes a curving walk whose feet come off the belly
                if scriptIsNone && idleState.kind == nil { socialWalk(to: target, sim) }
            } else if scriptIsNone { socialBook.hold = true; socialBook.faceYaw = yawTo(L) }
        } else { // the leader wanders on
            if scriptIsNone && idleState.kind == nil {
                s.leaderWait -= dt
                if s.leaderWait <= 0 {
                    if let g = pickRunGoal(from: position, minD: 1.3, maxD: 2.6) { socialWalk(to: g, sim); s.leaderWait = rand(0.3, 0.9) }
                    else { s.finish(.done) }
                }
            }
        }
    }

    // MARK: zoomies

    private func driveZoomies(_ s: SocialSession, _ o: BlobBrain, _ isA: Bool) {
        guard isA else { return }
        if s.t > 0.8 && idleState.kind == nil && o.idleState.kind == nil && scriptIsNone && o.scriptIsNone { s.finish(.done) }
        else if s.t > s.duration { s.finish(.aborted) }
    }

    // MARK: greet

    private func driveGreet(_ s: SocialSession, _ o: BlobBrain, _ isA: Bool, _ sim: SoftBody, _ dt: Float) {
        switch s.phase {
        case 0:
            faceEach(o)
            if isA && s.phaseT > 0.5 && !feet.active && !o.feet.active { s.setPhase(1) }
            else if isA && s.phaseT > 3 { s.setPhase(1) }
        case 1: // both hop (b a beat later)
            if !socialBook.hopStarted && (isA || s.phaseT >= 0.2) && scriptIsNone {
                socialBook.hopStarted = true
                socialBook.hold = false; socialBook.faceYaw = nil
                startHopPlay(sim: sim, distance: 0.0001)
            }
            if isA && socialBook.hopStarted && o.socialBook.hopStarted && s.phaseT > 0.4 && scriptIsNone && o.scriptIsNone { s.setPhase(2); jellyKick = max(jellyKick, 1.5); o.jellyKick = max(o.jellyKick, 1.5) }
            else if isA && s.phaseT > 6 { s.finish(.done) }
        default:
            if isA && s.phaseT > 0.4 { s.finish(.done) }
        }
    }

    // MARK: look

    private func driveLook(_ s: SocialSession, _ o: BlobBrain, _ isA: Bool, _ sim: SoftBody, _ dt: Float) {
        if !isA {
            // the glance back, a moment after he looked
            if !socialBook.glanceDone {
                socialBook.glanceDelay -= dt
                if socialBook.glanceDelay <= 0 {
                    if scriptIsNone && idleState.kind == nil && !feet.active {
                        socialBook.glanceDone = true
                        socialBook.lookPeer = o.steerID
                        socialBook.lookHold = rand(0.9, 1.5)
                        if !idleStart(.look, sim) { socialBook.lookPeer = nil }
                    } else if s.t > 7 { socialBook.glanceDone = true }
                }
            }
            return
        }
        if s.t > 0.4 && idleState.kind == nil && (o.socialBook.glanceDone && o.idleState.kind == nil || s.t > 9) { s.finish(.done) }
        else if s.t > s.duration { s.finish(.done) }
    }
}

typealias SimdF2 = SIMD2<Float>
