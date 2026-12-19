//
//  BlobBrain.swift
//  Bob's autonomous brain. Call `tick` once per fixed sim step (before `sim.step()`); it picks what Bob does
//  (wander, look around, step in place, wave, play) and drives only existing handles of the soft body:
//    - the rigid-pose attractor (position, heading, sway, bob, lean),
//    - per-particle targets on the arm / foot particle chains (SoftBody.targets) with temporarily softened arm tets,
//    - the eye openness of the skinner,
//    - GaitDriver for the hop / roll tricks.
//  The body rest shape is never touched: every drive is released afterwards and the jelly settles back by itself.
//

import Foundation
import QuartzCore
import simd

enum BlobRequest {
    case wave
    case goTo(SIMD2<Float>)
    case eat(at: SIMD2<Float>)
    case drink(at: SIMD2<Float>)
    case come(to: SIMD2<Float>)
    /// Walk to a tray place, square up, and eat there (finger food or fork food, by `dineHooks.fork`): `bites` bites.
    case dine(place: DiningPlace, bites: Int)
    /// Walk to a tray place, square up, tip the whole body until the mouth meets his own straw, and sip: `gulps` gulps.
    case sip(place: DiningPlace, gulps: Int)
}

enum BlobActivity: Equatable {
    case idle, walking, turning, lookingAround, steppingInPlace, waving, playing, eating, drinking, coming
    case touched, recovering
}

final class BlobBrain {
    typealias Activity = BlobActivity

    // MARK: public surface

    /// Master switch: when false `tick` does nothing (the stage runs its old hop-around).
    var enabled = true
    /// The studio stage feeds its orbit camera position into `cameraPosXZ`; the game screen (fixed camera) sets this false.
    var followsStudioCamera = true
    /// Autonomous behaviour (wandering, looking, waving, playing). Requests still run when false.
    var autonomy = true
    var activity: Activity = .idle
    /// Mouth opening 0...1 for the renderer: exactly 0 except while eating / drinking.
    var mouthOpen: Float = 0
    /// Floor position resolver (point, radius) -> corrected point. Default identity; the game passes RoomLayout.resolve.
    var resolve: (SIMD3<Float>, Float) -> SIMD3<Float> = { p, _ in p }
    /// Per-tick keep-out for the root while a step is running (GameCare.wireWorld sets it: the served tray). `resolve` only ever sees a step's END point, so a long step's straight
    /// chord could cut through a keep-out zone between two clear points; this re-checks the root itself every tick. nil = none.
    var rootGuard: ((SIMD2<Float>) -> SIMD2<Float>)?
    /// Wander area (disk) used to pick idle targets and as the default bounds.
    var wanderCenter = SIMD2<Float>(0, 0)
    var wanderRadius: Float = 2.5
    /// Where the player's camera is on the floor plane (xz): he faces it to wave.
    var cameraPosXZ = SIMD2<Float>(0, 10)
    /// Optional rectangular wander area (min, max in x, z); when set it replaces the disk.
    var wanderRect: (min: SIMD2<Float>, max: SIMD2<Float>)?
    /// The ordinary wander pick's box when set (wider than `wanderRect`, which the run / zoomies goals keep).
    var wanderRectWide: (min: SIMD2<Float>, max: SIMD2<Float>)?
    /// Longest wander leg.
    var maxWanderLeg: Float = 2.6
    /// The roaming polygon of the room camera (GameCamera.RoamFloor): goals are sampled by area over it, with zone picks and a spread score. nil = the boxes above.
    var roamProvider: (() -> GameCamera.RoamFloor?)?
    /// How often each 1 u cell of the floor was picked as a goal by this Jelly (the spread score prefers the less visited).
    var roamVisits: [Int: Int] = [:]
    /// When idle he turns to face the player and tilts back a little (`attentionPitch` rad) so his flat brows read
    /// friendly from a camera that looks down on him; relaxed while he walks.
    var facePlayerWhenIdle = false
    var attentionPitch: Float = 0
    /// Footprint radius used with `resolve`.
    var footprint: Float = 0.55
    /// The decor piece (uid) he is about to use and may therefore stand inside (the beanbag he sits in, the mat he hops on); nil = every solid piece is a wall.
    var decorIgnore: Int?
    /// park-hopscotch-r1: seconds he has stood still at the court's edge while a game is on (`hopNoRestCheck`).
    var hopRestT: Float = 0
    /// park-hopscotch-r2: seconds a non-player has stayed in an idle on the court or its margin while a game is on (`hopIdleKeepOut`).
    var hopIdleT: Float = 0
    /// hop-leave-r1: he was already walking on / through the court's margin when the game's wall came up: his walk is exempt from the wall's push (no shove, no sideways slide) until it is out.
    var hopCross = false
    /// Seconds he has stood inside a solid piece's footprint (see `decorExitCheck`).
    var insideDecorT: Float = 0
    /// How long he has been inside a solid piece's footprint without getting out (the walk-out can find no route from inside a piece): after a few seconds `decorExitCheck` eases him out itself.
    var insideStuckT: Float = 0
    /// Where the last walk-out started: `insideStuckT` restarts only once that walk has really moved him (a walk-out that cannot route must not postpone the ease-out forever).
    var walkOutFrom: SIMD2<Float>?
    /// He is on top of a beanbag: his floor is its top (`applyBagFloor`); false everywhere else, so no behaviour can leave him on a phantom floor.
    var bagFloorOn = false
    /// The height of the slide's step / chute under him while he rides it (`applyBagFloor`).
    var slideY: Float = 0
    var slideSkidDone: Float = 0
    var slideTuckW: Float = 0, slideTuckOwn = false
    /// The kick scooter ride in progress (BlobBrain+Scooter.swift).
    var ride = ScooterRide()
    /// Tests: force how a throw ends (0 plain arc, 1 bonk, 2 drop).
    /// Soccer (BlobBrain+Soccer.swift): the plan the stand-spot pick made for the kick about to start, and the tests' forced mode (0 kick, 1 dribble, 2 shoot, 3 rescue).
    var soccerPlan = SoccerIdle()
    var soccerModeForce: Int?
    /// 1 = full motion; lower for reduce-motion.
    var amplitude: Float = 1
    /// Called when a requested job (goTo / eat / drink / come / wave) has finished.
    var onFinished: ((BlobRequest) -> Void)?
    /// Test hook: seeds the random choices.
    var seed: UInt64 { get { rng } set { rng = newValue | 1 } }

    /// Touch play (BlobBrain+Touch.swift): extra lean (rad, forward pitch / roll about his facing axis) and a squash factor, added to the
    /// idle pose while a finger pets him. 0 / 0 / 1 = off (the pose is exactly the brain's own).
    var touchPitch: Float = 0
    var touchRoll: Float = 0
    var touchSquash: Float = 1
    /// "Ears on" (BlobBrain+Ears.swift): the sound-reaction pose channel (dance bounce, giggle, startle, curious tilt), eased in `tick`, added in `drivePose`.
    var ears = EarsPose()
    /// The storm's pose channel (BlobBrain+Weather.swift): the huddle's hunch, the tremble and the flinch at each flash, eased in `tick`, added in `drivePose` next to `ears`.
    var storm = EarsPose()

    var walkSpeed: Float = 0.7          // world units / s (~0.6 body widths per second)
    var turnRate: Float = 1.9             // rad / s while turning with small steps (reference: 110-120 deg/s)
    var turnHopW: Float = 0, hopCount = 0          // BlobBrain+Turn: the running turn step is a hop-turn
    /// His current floor position (xz) and heading as last driven / measured.
    var position: SIMD2<Float> { SIMD2(px, pz) }
    var heading: Float { yaw }

    var gait = GaitDriver()

    // MARK: state

    enum Script {
        case none
        case walk(target: SIMD2<Float>, then: After)
        case turn(to: Float, then: After)
        case look(index: Int, t: Float, base: Float)
        case stepInPlace(t: Float, dur: Float)
        case wave(t: Float, side: Int, then: After)
        case spin(t: Float)
        case hopPlay
        case flipPlay                  // the voice backflip (BlobBrain+Flip.swift)
        case eat(t: Float, bowl: SIMD2<Float>, dur: Float, drink: Bool)
        case dine
        case idle                      // an idle behaviour (BlobBrain+Idle.swift): sit, look, yawn, stumble
        case race                      // Jelly Circuit: one committed gait step at a time (BlobBrain+Race.swift)
    }
    /// Names of every Script case (OnePieceInvariantTests: a new move must be added to its list). The switch is exhaustive: a new case does not compile until it is named here.
    static let scriptKindNames = ["none", "walk", "turn", "look", "stepInPlace", "wave", "spin", "hopPlay", "flipPlay", "eat", "dine", "idle", "race"]
    var scriptKindName: String {
        switch script {
        case .none: return "none"; case .walk: return "walk"; case .turn: return "turn"; case .look: return "look"; case .stepInPlace: return "stepInPlace"
        case .wave: return "wave"; case .spin: return "spin"; case .hopPlay: return "hopPlay"; case .flipPlay: return "flipPlay"
        case .eat: return "eat"; case .dine: return "dine"; case .idle: return "idle"; case .race: return "race"
        }
    }
    enum After { case none, faceCamera, wave, face(SIMD2<Float>), eat(SIMD2<Float>, Bool), doEat(SIMD2<Float>, Bool), dineTurn(DiningPlace), dineGo }

    var script: Script = .none {
        didSet { if board != nil, case .walk = script { publishToBoard(pos: position) } }          // (the walk-board: a walk that begins is on the board at once; nothing reads it, WalkBoard.swift)
    }
    /// The stage's walk board (one per stage, injected beside `peers`; nil = none) and the brain's reusable intent for it.
    var board: WalkBoard?
    var boardIntent = WalkIntent()
    /// Jelly Circuit race state (BlobBrain+Race.swift).
    var race = RaceDrive()
    /// Jelly Volleyball (Volley/BlobBrain+Volley.swift).
    var volley = VolleyDrive()
    /// Idle behaviours (BlobBrain+Idle.swift): run, stumble, jumping jacks, sit, look, yawn-stretch. State, mood source and the run blend.
    var idleState = IdleState()
    /// Pip's tail emotes (BlobBrain+TailPlay.swift).
    var tailPlay = TailPlayState()
    /// The face (BlobBrain+Expression.swift), the mid-walk flourish roll of the current leg and the pending jump for joy (BlobBrain+Flourish.swift), the reactions (BlobBrain+React.swift).
    var expr = ExpressionState()
    var leg = LegState()
    var joyWanted = false, joyAge: Float = 0
    /// The WIN celebration (BlobBrain+Win.swift): set before `.joy` starts, the jump for joy then runs as four tall bounces with the arms held up and a settle. Cleared by `idleEnd`.
    var winCheer = false
    /// The ground spot (x, z) the win bounces over: taken at the first bounce, reused by every later one (a hop re-bases on the centroid otherwise; pinned so no bounce can add a step).
    var winSpot: SIMD2<Float>? = nil
    var winRoot: SIMD2<Float>? = nil          // the standing root (px, pz) when the win began (nil = no standing pose then)
    var winPitch0: Float = 0          // his idle tip-back (pitchBase) when the win began
    var winLean = false          // the win's settle has handed the body to the standing pose
    /// The win at the strongest jiggle level: squash pulses with the feet planted instead of hops (a hop landing there makes the skin leash move a foot piece: RacePullFlowTests).
    var winFlat = false
    var winSettleT: Float = 0
    var hmphWanted = false, hmphAge: Float = 0
    var react = ReactState()
    var startingReaction = false
    weak var bus: ReactionBus?
    /// True while this Jelbie is a hidden preview (the opening story's drop has not burst yet): its own idle voices stay quiet.
    var voiceMuted = false
    var idleMood: IdleMood = .okay
    /// Time of day (DayClock): 0...1 night / morning weights. Night makes him sleepier (naps, yawns), morning makes him stretch and wake.
    var idleNight: Float = 0
    var idleMorning: Float = 0
    /// 1 between ~23:00 and 6:00 (DayClock.deepNight): everybody goes to sleep (on his back, in a pile) unless the player is busy with him.
    var idleDeepNight: Float = 0
    /// The Bedtime button's hours: 17:00 to 07:00 (the button reads "Bedtime" from the evening on, "Naptime" by day). A goodnight then holds until the morning wake even before the night proper (20:22) begins. Set by the stage with the other time-of-day inputs.
    var idleEveningBed = false
    /// The sleep (BlobBrain+Sleep.swift) and the lively room life (new antics, shorter waits) are on: the stage sets these; the headless suites that predate them leave them off.
    var sleepEnabled = false
    /// The app is in front and no menu / close-up is open: the room life keeps something happening (see `idleLively`, SocialTuning.lively).
    var watching = false
    /// The stage says this body lives in the HOME room right now and no meal, drink or bath is on (not on a trip, not at the park). It gates the 11-15 room round
    /// (RoomRoam.swift). Only the stage sets it, so the headless suites and every outing stay on the old paths.
    var homeRoom = false
    /// Where emotes happen (EmoteSpot.swift): a solo emote waiting for its walk to the spot, and the walk time of the emote that just started.
    var emoteSpot = EmoteSpotState()
    /// move-mix-r1 (Melon/MoveMix.swift): what the last pick was, the no-social wait, a stroll that is due.
    var mix = MixBook()
    /// move-crowd-r1 (Melon/MoveCrowd.swift): the waypoint-leg look-ahead clock.
    var crowd = CrowdBook()
    /// move-crowd-r2 (BlobBrain+WalkEnd.swift): the eased hand-off from a walk to the stand.
    var walkEnd = WalkEndState()
    var napWhy = "table"          // (round 2b: which roll started the last sleep: the logger counts nap causes)
    /// Perks (Store/Perks.swift) that change how he behaves; the game sets them from his JellyPerks every step.
    var perkFlags = PerkFlags()
    /// The extra solo antics and the new social kinds are in the tables (the room); the headless suites that predate them leave this off.
    var anticsEnabled = false
    /// Music is playing (the stage sets it from the audio hub): he may sway to it.
    var musicPlaying = false
    /// Per-behaviour cooldowns (seconds left): the same antic does not come round again at once.
    var kindCool: [IdleKind: Float] = [:]
    /// The variety layer's memory (BlobBrain+Variety.swift).
    var variety = VarietyBook()
    /// Toy play: noticing a new toy, the queue for a busy one (BlobBrain+ToyPlay.swift).
    var toy = ToyBrain()
    var flopKicks = 0
    var sleep = SleepState()
    /// Seconds until he may again decide to go and snuggle beside a sleeper (BlobBrain+Sleep.swift).
    var snuggleCool: Float = 0
    /// Seconds he stays up after any wake (no bedtime roll outside deep night): kills the sleep / wake / sleep loop (BlobBrain+Sleep.swift).
    var awakeMin: Float = 0
    /// Seconds until the next bedtime roll while mates sleep (set on every failed or abandoned try: the walk to the pile is not retried in a loop).
    var sleepTryCool: Float = 0
    /// The player has this Jelly picked (the "Play with ...?" selection): nobody who is picked goes to bed (GameCare sets it every tick).
    var selectedNow = false
    /// Seconds until the next forced zoomies / run (the "zoomies urge": a visible burst of energy every few minutes in any ordinary mood).
    var zoomUrge: Float = IdleTuning.zoomUrgeFirst
    /// The current sit is a night nap (long hold, eyes closed). Set when the sit starts, cleared when the behaviour ends.
    var napping = false
    /// Batch-2 treats and player cues (BlobBrain+Emotes2.swift).
    var treat2 = Treat2State()
    /// True while something else owns him (a meal on the tray, focus mode): no idle behaviour starts, a running one yields.
    var idleBlocked = false
    /// Held still only because ANOTHER Jelly's close-up is on (GameCare / the stage set it every frame, with `idleBlocked`). He is free to step aside for the
    /// Jelly who was called (`MelonController.makeRoom`): 2026-10-21 the paused Jellies stood frozen in the called one's path and he could not get through.
    var focusPaused = false
    /// Seconds (eased) he has recently stood or walked within `IdleTuning.centreRadius` of the rug centre: the roam goal score pushes him out (room coverage).
    var centreDwell: Float = 0
    /// A reserved Jelly (a meal is coming for him, GameCare / DiningGroup): he waits where he stands. Unlike `idleBlocked` (rewritten by the stage every frame)
    /// nobody else touches it. Every autonomous starter respects `held`; `pickAutonomous` only allows the wait pose (look at the tray / a neighbour, step in place, a bounce, a blink).
    var reserved = false
    /// Where the waiting Jelly looks first (the tray); nil = at the nearest neighbour or just stays.
    var waitFocus: SIMD2<Float>?
    /// The meal's calm wait (2026-11-17, the owner: "I don't want them turning, extra steps"): while he waits at his place for the tray, his place's facing; he squares up
    /// to it once and stands still (breathing and blinks only). nil = the usual wait. Read only while `reserved` (a stale value is inert); DiningGroup / GameCare set and clear it.
    var mealFaceYaw: Float?
    /// Play mode: the floor point a waiting Jelly keeps turning to (the ball); nil = none. And the controller's hook for the moment a bump's foot lands (BlobBrain+PlayToss.swift).
    var trackPoint: SIMD2<Float>?
    var tossFire: ((BlobBrain) -> Void)?
    /// play-ball-s2: a planned kick's foot may land only when this says the ball is in reach (nil = always, the old stomp).
    var tossFireReady: ((BlobBrain) -> Bool)?
    /// play-ball-s2 refinement: which side the planned kick leans to first (alternates between kicks).
    var tossLeanSide: Float = 1
    /// play-ball-r2: where the play header's hop turns the body to (toward the player), set by the play controller; nil = the hop keeps its heading (bubble wand, emote suites). Cleared once the hop has begun.
    var tossFaceYaw: Float?
    /// play-net-r2: where the play net's cheer hops turn the body to (toward the player); nil = the joy / bounce hop keeps its heading (everything else). Set by PlayNet.swift for the length of a cheer.
    var cheerFaceYaw: Float?
    /// The bubble wand's play area while Play mode with the wand is on (Toys/BubbleWand.swift sets and clears it; BlobBrain+Bubbles.swift acts on it): he stays on his spot in view.
    var bubbleLeash: BubbleLeash?
    /// While he stands under a bubble he is about to hop at, the leash's small idle moves wait (the wand sets and clears it).
    var bubbleHold = false
    var waitBounceT: Float = 0
    /// What the close-up (`idleBlocked`) or a coming meal (`reserved`) holds: the old meaning of `held`.
    var heldBase: Bool { idleBlocked || reserved }
    /// Held still: the autonomous brain (idle picks and emotes, reactions, social sessions, flourishes, decor nudges, bubble play) leaves him alone. A Music Ears
    /// dancer is held like a diner (ears-sway-r1): nothing else starts a walk for him, and a social session he is in yields, while the dance stands him in a row.
    var held: Bool { idleBlocked || reserved || ears.dancing }
    /// Jellies interacting (BlobSocial.swift): the running session and the per-brain bookkeeping.
    var social: SocialSession?
    var socialBook = SocialBook()
    var socialOthers: () -> [BlobBrain] = { [] }
    var onSocial: ((SocialEvent) -> Void)?
    /// Tests / captures: run idle behaviours although `autonomy` is off.
    var idleForced = false
    /// Voice v1: the running idle behaviour was ASKED for by the player. It runs although `autonomy` is off (focus mode) or the stage holds idle back,
    /// and clears itself when the behaviour ends (`idleEnd`).
    var commanded = false
    /// Voice v1: a trick to start on the next tick (the brain owns the skinner, so GameCare only queues it; see `startCommanded`).
    var commandedIdle: IdleKind?
    /// The Jelly Spring's Tricks tab: a tapped move that runs at once, cutting in on whatever he is doing (BlobBrain+PreviewMove.swift).
    var previewMoveReq: PreviewMove?
    /// Where he stood when the first tapped move began: a move that travels (the flutter hop, the bounce) is walked back here when it ends.
    var previewMark: SIMD2<Float>?
    /// The best-friends hug's request / walk / hearts (BlobBrain+BestHug.swift).
    var bestHug = BestHugState()
    /// The dizzy spin trick: the commanded spin (`.tail`) ends in the dizzy wobble every time (BlobBrain+Antics.swift `tailNext`), instead of the usual 35 %.
    var commandedDizzyEnd = false
    /// Voice v1: the backflip trick, queued for the next tick. `flipCompact` = focus mode (lower apex so he stays in frame).
    var commandedFlip = false
    var flipCompact = false
    /// Natural voice command "go sit on the beanbag" / "play with the ball": a decor interaction with THAT kind of piece, queued for the next tick.
    var commandedDecor: (kind: IdleKind, only: DecorKind)?
    var commandedNameHop = false
    /// Voice "goodnight": go to bed now (yawn, gather with the others, roll onto the back, sleep tucked in until morning or a tap).
    var commandedGoodnight = false
    /// Told to go to bed in this very moment without a flag (the away arrival puts every body down in one loop): the others' spot search leaves him out (he yields, `sleepFairAnywhere`).
    var sleepBound = false
    /// A race trip is asked or running: no bedtime for anybody (GameCare sets it on every brain).
    var sleepLocked = false
    /// race-depart-r2: a race is on its way (or on): nobody is put to bed. A separate flag from `sleepLocked`, which also holds back new antics, toys and passes: only the racer is held by that one.
    var bedtimeLocked = false
    /// The park outing is playing: decor, toys, hopscotch and bubbles stay open to this Jelbie although `sleepLocked` holds sleep off (GameCare+Park.swift sets it every step).
    var outingPlay = false
    /// The park's pick roll said no to this piece on the last start attempt (so a notice does not queue him at it).
    var parkGateRejected = -1
    var decorLocked: Bool { sleepLocked && !outingPlay }
    /// Character features (Features/, BlobBrain+FlapHop.swift): what grows on him, whether his wings are folded under a back item (then the flap-hop is
    /// a plain hop), the largest flap the worn items allow (deg), and the running flap-hop. The stage / GameCare set the first three.
    var feature: JellyFeature = .none
    /// A park visitor behaves like a starter (energetic = Pip, calm = Moss, playful = Lavender) whatever he grows; nil = by `feature`.
    var personalityOverride: JellyFeature?
    var personalityKey: JellyFeature { personalityOverride ?? feature }
    var wingsFolded = false
    var wingFlapLimit: Float = 75
    /// A voice lesson is on (GameCare+Features sets it): the wing flap bursts stay small, as in a race.
    var trainingLock = false
    var flapHop = FlapHopState()
    weak var contactSim: SoftBody?          // set every tick: the settle slides this body at once when it warps an airborne one (ContactSettle.swift)
    /// The species flourish's drive of the feature layer (wings / daisy / Teddy's ears; Pip's tail goes through `tailDrive`): BlobBrain+Emotes.swift.
    var sig = SignatureDrive()
    /// Which species this Jelmiko is (JellyRoster.species; -1 = not told): set by the room (GameCare+Features) and the stage every tick. The signature moves of BlobBrain+SigMoves.swift are guarded by it.
    var species = -1
    /// Seconds of idle until this Jelmiko's own signature move happens on its own (BlobBrain+SigMoves2.swift; greatestFiniteMagnitude = not started yet).
    var sigUrge: Float = .greatestFiniteMagnitude {
        didSet { if let k = sigKey, !SigMoves.old, sigUrge < .greatestFiniteMagnitude { SigMoves.carry[k] = sigUrge } }          // (carried across a rebuilt room: SigMoves.carry)
    }
    /// The Jelmiko's own roster id (set by GameCare.tickFeature from its profile; nil for park visitors and bare test rigs).
    var sigKey: Int?
    var sigAwakeT: Float = 0          // (only counted with -SigLog 1: the seconds the countdown has run, for the dev log)
    var hoverHold = false          // (a Matcha called to the Hover circle: no new idle is picked until the gather is over)
    var hoverLast: Double = -1e9          // (SigMoves.clock second of Matcha's last on-its-own Hover: the rare move waits 25 minutes between two)
    var sigTouchedNow = false
    /// The signature move's picture state: `bodyFX` rides to the body shaders (FxSweep.h), `sparkle` is read by SigSparkleView.
    var sigFX = SigFXState()
    var nameHopping = false
    var flipArmA: Float = 0
    /// The flip's smoothed arm angles (rad). `commandedFlipFail` = the queued commanded flip is the funny faceplant.
    var commandedFlipFail = false
    var flipEl: Float = 0, flipSa: Float = 0, flipOut: Float = 0
    private(set) var flipFaceplants = 0
    /// One-shot extra landing impulse for the jelly wobble (JellyJiggle.tick consumes it): the faceplant's thud.
    var jellyKick: Float = 0
    /// Touch events this body announced (sound + haptic, once per touch: BlobBrain+Contact).
    var contactEvents = 0
    /// True while the flip script owns him (the touch get-up must not treat the faceplant as being knocked over).
    var isFlipping: Bool { if case .flipPlay = script { return true }; return false }
    func noteFaceplant() { flipFaceplants += 1 }
    var flipRoot = SIMD3<Float>(0, 0, 0)
    /// Flip beats for haptics (GameCare compares them with its last seen value): take-off count, landing count.
    private(set) var flipTakeoffs = 0
    private(set) var flipLandings = 0
    var flipPhaseSeen: GaitDriver.Phase = .idle
    func noteFlipBeats(_ takeoff: Bool, _ landing: Bool) { if takeoff { flipTakeoffs += 1; AudioHub.shared.play(.jump, jelly: steerID, x: px) }; if landing { flipLandings += 1 } }
    /// Voice v1: one blink on the next tick (the listening pose).
    var blinkRequested = false
    /// Run blend 0...1 (the third gait point built from the walk: stride x1.2, step rate x1.125, 5.5 deg lean, bigger arm sweep). Exactly 0 = the locked walk.
    var runW: Float = 0
    /// Zoomies blend 0...1 on top of the run (a faster dash: cadence +20 % on top of the run; extra bob or sway pulls the planted feet off the belly, so the wobble is all in the stop and the jelly). 0 = the plain run.
    var zoomW: Float = 0
    /// Eased walk boost (BlobBrain.walkBoost for the plain roam walk, 1 while a run / zoomies / slide is on or blending out); see `walkBoostNow`.
    var walkBoostK: Float = 1.1427
    var slideKicks = 0
    /// Capture aid (`-RunMove zoomies|slide|scoot`): the scheduler always picks this move, with a short cooldown.
    var runMoveDemo: IdleKind?
    /// Touch play: he runs (the run blend) back to the focus spot after a throw; cleared on arrival (BlobBrain+Touch `hurryUpdate`).
    var hurry = false
    /// Play mode with a live ball (Play/PlayToss.swift, play-frame-r1): > 0 = his walks (the step under the ball, the walk round behind it) go this many times faster than the
    /// walk they were, by the run blend's own gait points (`idleUpdateRun`); 0 = off, exactly as before.
    var playChase: Float = 0
    /// Idle arm override (render only): per side elevation / sweep (rad) blended in by `armDirW`; 0 = the walking arm untouched.
    var armDirW: Float = 0
    var armDirEl: [Float] = [0, 0]
    var armDirSa: [Float] = [0, 0]
    var armDirOut: Float = 0
    /// glitch-hunt-r2: the nap anchor ease's state (BlobBrain+Sleep.swift `easeSleepAnchor`).
    var sleepAnchorLast: SIMD3<Float>?, sleepAnchorFrom: SIMD3<Float>?, sleepAnchorT: Float = 0, sleepAnchorNear: Float = 0, sleepAnchorSerial = 0
    /// glitch-hunt-r2: the idle arm override as drawn (`armDirEase`) and the pose it fades from.
    var armDirDrawn: Float = 0, armDirLastEl: [Float] = [0, 0], armDirLastSa: [Float] = [0, 0], armDirLastOut: Float = 0
    /// glitch-hunt-r2 (2026-11-24): the idle arm override (`armDirW`: the bounce's flap, jacks, the cheer, the reach ...) is DRAWN following `armDirW` at most 1 per `armDirEaseTime`,
    /// from the last pose it had. Emotes set `armDirW = 0` in one step at their end: both arms jumped up to 21 cm (the end of every bounce; the dev glitch probe's rig).
    /// `-ArmDirEase 0` (env ARMDIREASE_OFF=1) = the snap.
    nonisolated(unsafe) static var armDirEase = ProcessInfo.processInfo.environment["ARMDIREASE_OFF"] != "1" && !(DevArgs.enabled && UserDefaults.standard.object(forKey: "ArmDirEase") != nil && UserDefaults.standard.integer(forKey: "ArmDirEase") == 0)
    static let armDirEaseTime: Float = 0.2
    /// 1 while a social hand reach drives the arm override (BlobSocial+Hands.swift): the arm is capped by the wave's thumb (ArmCap.maximum), not by the rest nub of the body-led moves, and the capsule is drawn with the body standing still.
    var armReachW: Float = 0
    /// Body-led weight 0...1: while a body-led move (jacks, flip, any arm override) runs, the arms stay at or below the rest nub even between their flaps (ArmCap).
    var armShortW: Float = 0
    var job: BlobRequest?           // the request being served (for onFinished)
    var pending: BlobRequest?
    var restTimer: Float = 1.2
    var lastPick = -1
    var sinceWave: Float = 8        // seconds since the last wave
    var sincePlay: Float = 4

    // pose state (what the attractor is told)
    var px: Float = 0, pz: Float = 0
    var yaw: Float = 0
    var roll: Float = 0, pitch: Float = 0, squash: Float = 1, lift: Float = 0
    var runAir: Float = 0            // the run's airborne rise (world units) this tick: the planted bean tucks up with it, so both feet leave the floor
    var runDt: Float = 1.0 / 60, runSpring: Float = 0, runSpringV: Float = 0, runYawPrev: Float = 0, runYawRate: Float = 0
    var runArmS: [Float] = [0, 0], runArmV: [Float] = [0, 0]
    var wp = WalkPolishState()          // walk-polish-r1: the polished walk's own state (BlobBrain+WalkPolish.swift); never the run's
    var runFalling = false           // the run blend is ramping out (the skid-stop)
    var pitchBase: Float = 0
    var chat = ChatOverlay()             // cafe-talk-r1: the café table talk's nod / lean / look / arms / mouth, additive and never moving the feet or `yaw` (BlobBrain+ChatOverlay.swift)
    var twist: Float = 0                 // extra heading (the dining reach turns his body toward the arm; the feet stay where they are)
    var poseW: Float = 0            // 0 = free physics, 1 = fully driven
    var poseOn = false              // whether the current step wants the pose driven
    let kPose: Float = 650
    var poseStiffNow: Float = 1

    var debugFeet = true
    var swayScale: Float = 1
    var footStiffness: Float = 1500000       // world-target stiffness of the foot particles (1/s^2); 20000 only reached ~40 % of a lift per step
    var geom = FootGeom()
    var footSkin = FootSkin()
    var renderRest: [Float] = []
    var renderIndex: [UInt32] = [], bodyIndexLimit = 0          // (the render mesh's index list: the skinner's drawn-space bean guard looks at the egg's triangles near each foot)
    /// The sim foot is a thin slab: its sole targets may lift / swing out at most this far (world units) so no slab tet ever inverts; the
    /// full motion is drawn by the rigid render foot (`Skinner.feetVertices`).
    var simFootCap: Float = 0.03
    // Foot beans (FootBean): grow when any foot leaves its rest spot, stay until both have been still for `beanHoldTime`, then shrink back.
    var beanG: Float = 0                 // 0 = hidden (plain embedded feet) ... 1 = beans out, embedded feet retracted
    var beanCorr: [SIMD3<Float>] = [.zero, .zero]      // the eased post-step correction applied to each world-placed bean (refitBeans)
    var beanFitUsed: BodyPose? = nil     // the fitted body pose the beans were last placed on (nil = placed on the attractor): the post-step refit carries them onto the pose the body reaches after the step
    var beanSplay: Float = 0              // 0...1: how far the legs are splayed in a V (flip flight)
    var beanFitW: Float = 0              // glitch-hunt-r4: the fitted pose's eased share of the rigid feet (`fitGateEase`)
    var beanFitHold = 0                  // steps left of the post-spin hold: feet stay on the fitted pose, keep their shape
    var beanForceLast = false            // the last driveBeansRigid call was a flip's (the post-step refit keeps the foot's shape then)
    var beanForce = false                // a spin move (flip) owns the beans: out for the whole flight, placed on the FITTED pose
    var beanHold: Float = 0              // seconds the beans stay out after the last foot motion
    var beanHoldTime: Float = 0.7
    /// He wears shoes (GameCare.syncPerks sets it): the beans stay out for good so the rendered foot IS the bean the shell is grown from (no soft-skin foot sagging out under the sole).
    var shoesWorn = false
    var beanGrowTime: Float = 0.12
    var beanFirstIdx: [Int] = []
    /// Pip's tail block in the render mesh (-1 = none) and whether it shows now: Pip only, not while he lies on his back / flips (like the spikes).
    var tailFirstIdx = -1
    var retractReady = false
    var beanScratch: [[SIMD3<Float>]] = [[], []]
    /// Planted boot (0) ... lifted ball (1) morph of each foot bean as last drawn (tests / captures).
    var beanMorphLast: [Float] = [0, 0]          // (RestStand saves / plants / restores it: shoes-look-r1)
    /// shoe-look-r1 (`-ShoeFoot boot`, GameCare+Shoes.swift): the boot-shaped foot for the SHOE. A lifted foot morphs from the planted boot into a rounded ball (`beanMorphLast`), and the modelled shoe,
    /// bound to the drawn bean, ballooned with it (its sole hung 10 cm under the rim instead of 2.5). Where the producers below place a morphed bean while shoes are worn they also place the same
    /// bean at morph 0 (same pose, same attach shift, same floor rule) and store `boot - morphed` per vertex here; the shell is then built on `drawn + delta`. Nothing drawn reads it.
    /// `shoeBootStep` = the `stepCounter` of the tick that wrote it (a stale delta is never used).
    var shoeBootDelta: [[SIMD3<Float>]] = [[], []]
    var shoeBootActive = [false, false]
    var shoeBootStep = -1
    /// Per foot: did the last `GameCare.footBeans` build this foot's shell input on the boot-shaped foot? (tests count frames with a morphed foot, shoes worn, and this false)
    var shoeBootApplied = [false, false]
    nonisolated(unsafe) static var shoeFootBoot: Bool = {
        if let v = ProcessInfo.processInfo.environment["SHOEFOOT"] { return v != "drawn" }
        if DevArgs.enabled, let v = UserDefaults.standard.string(forKey: "ShoeFoot") { return v != "drawn" }
        return true
    }()
    var beanStartScratch: [[SIMD3<Float>]] = [[], []]
    var footShift: [SIMD3<Float>] = [.zero, .zero]     // sim foot slab minus body-rigid foot, world (set where the sim soles are targeted)
    var beanSwaps = 0                    // number of grow starts (tests: one swap per action, never per step)
    var beanSwapCount: Int { beanSwaps }
    var beansOut: Bool { beanG > 0 }
    var beanBlend: Float { let k = smooth01(beanG); return k * k }
    var footPlump: Float = 1.6           // a lifted bean is taller than the 0.1 u slab so its rim sinks into the belly (hidden)
    var footDomeY0: Float = 0.040, footDomeY1: Float = 0.112, footDomeMin: Float = 1.0, footDomeRise: Float = 0.0
    var feet = FootGait()
    var feetInit = false             // feet.pos holds valid planted positions
    var feetDrive = true             // the feet follow world targets this tick (false while spinning)
    var nextSwing = 0                // index of the foot that swings next (0 = -x foot)
    var danceDrive: DanceStepDrive?  // the Show's dance round: set while the stage times the steps to the song's beats (Show/ShowDanceSteps.swift)
    var stepLive = false             // a step's root / heading interpolation is running
    var stepRoot0 = SIMD2<Float>(0, 0), stepRootD = SIMD2<Float>(0, 0)
    var stepYaw0: Float = 0, stepYawD: Float = 0
    /// Set only around the planning call of a stance walk's final step: `contactPartnerIDs` then tells the room's peer wall to skip the session partner (encoded as -(id+1)).
    var stanceStepFree = false
    var contactSideFinal = false          // this walker's stance walk is side by side (slower last stride); written only by contactStanceWalk, every tick
    var armCalm: Float = 1          // 1 = the walk's full arm swing; less while a stance walker closes the last metre
    var walkFinal = false            // the step in progress squares his feet and ends the walk
    var pivotSide: Int?              // pivot the pose on this foot (wave: its planted spot; gait: its nominal spot under the root)
    var pivotNominal = false
    var nubTarget: Float = 0         // nub swing wanted this tick (1 while he steps)
    var nubEnv: Float = 0            // eased envelope of the nub swing
    /// Forward (+) / back (-) pendulum phase of each nub (-1...1); the arms swing against the legs.
    private(set) var nubPhi: [Float] = [0, 0]
    var nubOverride = false          // the render override of the nub counter-swing is on
    var armWalkWant: Float = 0           // 1 = walk base pose + full sweep, 0.5 = turning in place, 0 = rest arm
    /// The arm sweep follows the stride phase of the step clock (see `stridePhase`); one gait point (the march / stride of the phone build).
    let gaitW: Float = 1
    /// Gait tuning (motion table, REF2 walk): steps/s, single-step length (world units; speed = stride * rate), swing lift arc (0.11 H).
    // 2026-10-18: the roam walk is x1.143 stride (same cadence) on top of these (BlobBrain.walkBoost, ground speed 1.144 -> ~1.30 u/s); the run is unchanged
    // 2026-10-21: a +10 % speed-up (stride 0.3355, or stride 0.320 x rate 3.93) was tried and backed out: the 2026-10-18 boost had spent the feet-attached margin
    // (FeetAttach worst overlap walk -0.021 / zoomies -0.021 / call -0.020 at the -0.020 bound) and both variants left the LANDING foot's hidden crown 0.002...0.006
    // short of fused (half-way through its ball-to-boot morph, 0.11 u ahead of a body 0.07 u behind its attractor). Needs a deeper hidden crown or a tighter follow first.
    var stepRate: Float = 3.75     // 3.5 -> 3.75 (Build B, user: a little faster: walk 1.016 -> 1.144 u/s, run 1.350 -> 1.435; the ground speed steps in whole frames of step time); was 3.2 before the 20 % speed-up
    /// 2026-10-24: free locomotion (roam / go-to walk, run, zoomies, trot, hurry) is 10 % faster in cadence (so speed); scripted interaction moves (swing, kicks, decor play,
    /// dining, bath ...) keep `stepRate`: the global 4.0 / 4.125 loosened the feet in the swing / kick moves. The gait shape (stride, pose, arms, feet) is unchanged.
    static let locoRate: Float = 1.10
    /// Outing run-out only (GameCare+Outing.swift): +-10 % run pace so the runners reach the front together without waiting at the start. 1 otherwise.
    var outingPace: Float = 1
    var locoRateMul: Float {
        if let k = idleState.kind {
            switch k { case .run, .zoomies, .trot: return Self.locoRate; default: return 1 }
        }
        if hurry { return Self.locoRate * outingPace }
        if case .walk = script { return Self.locoRate }
        return 1
    }
    var stride: Float = 0.305      // was 0.27 (measured ground speed 0.853 -> 1.021 u/s)
    var stepLift: Float = 0.035          // was 0.115: a shuffle, the foot stays in the bottom band under the belly (feet-lab 2026-10-17)
    var turnLift: Float = 0.06           // was 0.20
    /// Swing foot sideways swing (world units) and toe-up tilt (rad) at mid swing; waddle roll toward the stance foot (rad), bob lift
    /// (world units), forward / back rock (rad), arm-nub counter-swing (rad).
    var stepOut: Float = 0.02            // was 0.04
    var stepTilt: Float = 0.05           // was 0.25: no wedge, the sole barely shows
    var stepFwd: Float = 0.06          // was 0.30 (a foot length in front of the belly): the swing foot stays under the body. Step length x rate (ground speed) is unchanged
    var waddleRoll: Float = 0.125
    var bobLift: Float = 0.0
    var hopTipBack: Float = 0.5        // fraction of the idle tip-back kept during a hop (the hop test limits the tilt to 12 deg)
    var rockPitch: Float = 0.02
    var bobScale: Float = 1.9
    /// Wave tuning: rigid roll about the far foot (0.30 rad = 17 deg puts the centre over that foot), arm-side foot swing out / up (0.17 H).
    var waveRoll: Float = 0.45
    var waveFootOut: Float = 0.03
    var waveFootLift: Float = 0.05          // was 0.165 (the arm-side foot rose up on the belly)
    var waveFootFwd: Float = 0.06
    var waveFootTilt: Float = 0.08
    var pivotEdge: Float = 0.15          // outer-edge offset of the wave's pivot on the far foot
    /// Precomputed arm-path keyframes by path name (built in the background by `attach(renderMesh:)`).
    private(set) var armKeyframes: [String: ArmKeyframes] = [:]
    var attached = false
    var armBuilding = false
    var armCostSum = 0.0, armCostN = 0
    var armDelta: [SIMD3<Float>] = []
    var armAO: [Float] = []
    /// Panda only (set by the stage each tick): paint the waving arm's skin by its displacement (see `driveLimbs`, PandaMarks.h `ink`).
    var pandaInk = false
    /// How black the waving Panda paints a skin vertex that the arm moved by `d` (0 = not at all ... 1 = solid): a soft threshold wide enough for the whole fillet collar.
    static func pandaInkWeight(displacement d: Float, covered: Bool) -> Float {
        if covered { return 1 }
        let x = min(max((d - 0.0008) / 0.012, 0), 1)
        return x * x * (3 - 2 * x)
    }
    /// The mat value for it: the vertex's crease AO, or (ink > 0.1) `ao - 4 ink`, a NEGATIVE number the Panda shaders decode (PandaMarks.h pandaInkOfMat: ink = -mat / 4).
    /// Negative on purpose: the locked fsSoftMatte does not decode it and reads it as no occlusion (occ = clamp(mat / 0.4, 0, 1) = 0), never as a fully occluded arm.
    static func pandaInkMat(ao: Float, ink: Float) -> Float { ink > 0.1 ? ao - 4 * ink : ao }
    nonisolated(unsafe) static var pandaInkOn = !(DevArgs.enabled && UserDefaults.standard.object(forKey: "PandaInk") != nil && UserDefaults.standard.integer(forKey: "PandaInk") == 0)          // capture aid: -PandaInk 0 = the arm painted as before
    /// ARM BLEND (panda-wave-r1 spike; Panda + Blue only, set by the stage each tick): hand the fragment shader the posed arm so it can draw the black / join shading per pixel (GfxBodyFast.metal armBlend*).
    var armBlendSpecies = false
    nonisolated(unsafe) static var armBlendOn = !(DevArgs.enabled && UserDefaults.standard.object(forKey: "ArmBlend") != nil && UserDefaults.standard.integer(forKey: "ArmBlend") == 0)          // capture aid: -ArmBlend 0 = exactly the per-vertex paint / shading as before
    var armSide = 1
    var armActive = false
    var armPathName = ArmPath.wave.name      // the keyframe path the active arm override plays (wave, or the dining nubToMouth)
    var armS: Float = 0                      // path parameter for the non-wave paths (set by the dining timeline)
    var armT: Float = 0
    /// The wave's arm-side foot lift is off while a social holds the arm up (the high five).
    var waveFootOff = false
    /// A STAGE setting (never reset by a script): the hello wave keeps both feet planted (no lift, no swing, no tilt, no foot piece asked for by the wave). The arm and the body's lean are
    /// unchanged. Set by `GameCare.plantedWave` on the Jelly Spring's showcase stages (very large view: a lifted foot piece reads as a separate lump); false everywhere else.
    var plantedWave = false
    /// The wave's lean (`waveRoll`) is scaled by this on a planted wave only (1 = the room's lean): with both feet held on the floor the leaning body would drag the near foot away from its own foot and pull the foot piece out.
    /// 0.12 (a 3 degree nod) chosen by a sweep on a standing body: 0.15 keeps the near foot 1.04 cm from its own foot (just under the 1.2 cm bean request), 0.2 and up pull the bean out; 0.12 leaves a margin for the species.
    var plantedWaveRollScale: Float = 0.12
    /// Diagnostics / tests: the wave's foot lift as applied in the last `driveLimbs` pass (0 outside a wave), and the wave's own bean request.
    private(set) var waveLiftApplied: Float = 0
    private(set) var waveAskedBeans = false
    /// Diagnostics / tests: the real bean request of the last `driveLimbs` pass (every reason), and the wave's arm-side foot: wanted-spot distance from the body's own foot (`offFull`, xz, world u) and the sim foot shift (`footShift`).
    private(set) var wantLast = false
    private(set) var waveNearOff: Float = 0
    private(set) var waveNearShift: SIMD3<Float> = .zero
    var armBlend: Float = 0
    var rng: UInt64 = 0xA24BAED4963EE407

    // touch recovery
    var calmT: Float = 0
    var recoverT: Float = 0
    var gaitRecover = false
    var stuckT: Float = 0
    var bestDist: Float = .infinity
    var scriptT: Float = 0

    init() {}
    // Avoids the runtime's isolated-deinit hop (it crashed the iOS 26.2 simulator runtime when a brain was released).
    nonisolated deinit {}

    /// A brain set up for the game screen: fixed camera, GameCamera floor bounds, faces the player when idle.
    static func forGame(randomized: Bool = false) -> BlobBrain {
        let b = BlobBrain()
        b.followsStudioCamera = false
        b.cameraPosXZ = SIMD2(GameCamera.eye.x, GameCamera.eye.z)
        b.resolve = { [weak b] p, r in GameCamera.constrain(p, radius: r, lowPropScale: RoomLayout.lowPropRadiusScale, ignoreDecor: b?.decorIgnore ?? b?.hopPass) }      // the tray is low: only his base keeps off it
        b.footprint = 0.7
        b.wanderRect = GameCamera.roamRect
        b.wanderRectWide = GameCamera.roamRectWide
        b.roamProvider = { GameCamera.roamFloor }
        b.maxWanderLeg = 5.5
        b.facePlayerWhenIdle = true
        b.attentionPitch = 0.28
        if randomized { b.randomizeSeedForLaunch() }
        let d = UserDefaults.standard
        if d.object(forKey: "BlobPitch") != nil { b.attentionPitch = Float(d.double(forKey: "BlobPitch")) }
        if d.integer(forKey: "BlobNoWander") != 0 { b.autonomy = false }
        // capture aid: -BlobGameDemo gwalk|gturn|ghop|gcome|gwave|gstep runs a scripted loop in the game without the care menu
        if let n = d.string(forKey: "RunMove"), let k = IdleKind(rawValue: n), [.zoomies, .slide, .scoot].contains(k) { b.runMoveDemo = k; b.idleState.cooldown = 2 }
        if let name = d.string(forKey: "BlobGameDemo") { b.demo = name; b.autonomy = false; b.restTimer = 2.0 }
        return b
    }

    /// Production brains start from a fresh random stream (the field default is one fixed constant, so every launch, and both Jelbies, made the same first picks).
    /// Under XCTest, or with `-BlobSeed n`, the stream stays fixed / the given one, so tests and captures stay deterministic.
    nonisolated(unsafe) private static var seedCount: UInt64 = 0
    func randomizeSeedForLaunch() {
        let d = UserDefaults.standard
        if d.object(forKey: "BlobSeed") != nil { Self.seedCount &+= 1; seed = UInt64(max(d.integer(forKey: "BlobSeed"), 0)) &+ Self.seedCount &* 0x9E3779B97F4A7C15; return }
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil { return }
        var g = SystemRandomNumberGenerator()
        seed = g.next()
    }

    // MARK: demo (launch argument -BlobDemo <name>, for visual testing in the studio)

    var demo: String?
    var demoStep = 0

    static func fromLaunchArguments() -> BlobBrain? {
        guard let name = UserDefaults.standard.string(forKey: "BlobDemo") else { return nil }
        let b = BlobBrain()
        b.demo = name
        let d = UserDefaults.standard
        if d.object(forKey: "BobScale") != nil { b.bobScale = Float(d.double(forKey: "BobScale")) }       // tuning aids for captures
        if d.object(forKey: "Stride") != nil { b.stride = Float(d.double(forKey: "Stride")) }
        if d.object(forKey: "BobLift") != nil { b.bobLift = Float(d.double(forKey: "BobLift")) }
        if d.object(forKey: "RockPitch") != nil { b.rockPitch = Float(d.double(forKey: "RockPitch")) }
        if d.object(forKey: "WaddleRoll") != nil { b.waddleRoll = Float(d.double(forKey: "WaddleRoll")) }
        b.autonomy = name == "idle" || name == "play"
        b.restTimer = 1.0
        return b
    }

    func demoTick(_ sim: SoftBody) {
        guard let demo, case .none = script, pending == nil else { return }
        restTimer -= 1.0 / 60
        guard restTimer <= 0 else { return }
        demoStep += 1
        restTimer = 1.0
        switch demo {
        case "wave": pending = .wave
        case "walk": pending = .goTo(SIMD2(demoStep % 2 == 0 ? -1.3 : 1.3, 0))
        case "come": pending = .come(to: SIMD2(0, demoStep % 2 == 0 ? 0.3 : 1.5))
        case "eat": pending = .eat(at: SIMD2(0, -1.4))
        case "drink": pending = .drink(at: SIMD2(0, -1.4))
        case "wfront": pending = .goTo(SIMD2(0, demoStep % 2 == 1 ? 3.0 : -0.5))       // long walks toward / away from the studio camera
        case "wfrontL": pending = .goTo(SIMD2(0, demoStep % 2 == 1 ? -4.0 : 3.0))       // capture aid: away, then one long walk (7 u) toward the studio camera
        case "w34": pending = .goTo(SIMD2(0, demoStep % 2 == 1 ? -3.3 : 0.6))                  // short walks along z: seen at 3/4 (-MelonCamYaw 0.85) he stays in frame
        case "wside": pending = .goTo(SIMD2(demoStep % 2 == 1 ? 3.0 : -3.0, 0))      // long walks across the studio view
        case "gwalk": pending = .goTo(SIMD2(demoStep % 2 == 0 ? -1.8 : 1.8, 0.3))
        case "gcome": pending = .come(to: SIMD2(0, demoStep % 2 == 0 ? -0.8 : 1.0))
        case "gwave": pending = .wave
        case "gturn": startTurn(to: yaw + (demoStep % 2 == 0 ? 2.4 : -2.4), sim: sim)
        case "ghop": startHopPlay(sim: sim)
        case "step": currentPose(sim); script = .stepInPlace(t: 0, dur: 4); activity = .steppingInPlace
        case "gstep": currentPose(sim); script = .stepInPlace(t: 0, dur: 2.2); activity = .steppingInPlace
        case "look": currentPose(sim); script = .look(index: 0, t: 0, base: yaw); activity = .lookingAround
        case "irun": idleStart(.run, sim)
        case "istumble": if idleStart(.run, sim) { idleState.stumbleAt = 1.9 }
        case "ijacks": idleStart(.jacks, sim)
        case "izoomies": idleStart(.zoomies, sim)
        case "islide": idleStart(.slide, sim)
        case "iscoot": idleStart(.scoot, sim)
        case "isit": idleStart(.sit, sim)
        case "islump": idleStart(.slump, sim)
        case "ilook": idleStart(.look, sim)
        case "iyawn": idleStart(.yawn, sim)
        default: break
        }
    }

    /// Paths whose keyframes are precomputed on attach (the wave; eating paths later).
    nonisolated static let armPaths: [ArmPath] = [.wave, .nubToMouth]
    /// Launch argument -WaveArmScale <x> (default 1): scales the posed arm's protrusion and radii together (comparison captures).
    static var waveArmScale: Double {
        UserDefaults.standard.object(forKey: "WaveArmScale") != nil ? UserDefaults.standard.double(forKey: "WaveArmScale") : 1
    }

    nonisolated static var armPrecomputeDelay: Double? { UserDefaults.standard.object(forKey: "ArmPrecomputeDelay") != nil ? UserDefaults.standard.double(forKey: "ArmPrecomputeDelay") : nil }
    /// Give the brain the render mesh so the arm paths can be precomputed (off the main thread unless `synchronous`).
    /// A wave is deferred until its keyframes are ready.
    var hasRenderMesh: Bool { attached }
    var armReady: Bool { !armBuilding && !armKeyframes.isEmpty }
    func attach(renderMesh rm: RenderMesh, synchronous: Bool = false) {
        attached = true
        renderRest = rm.rest
        renderIndex = rm.index; bodyIndexLimit = rm.armCapsule?.indexFirst ?? 0
        guard let cap = rm.armCapsule else { return }
        beanFirstIdx = [cap.beanFirst(side: -1), cap.beanFirst(side: 1)]
        tailFirstIdx = cap.tailFirst
        armFirstIdx = [cap.first(side: -1), cap.first(side: 1)]
        let rest = rm.rest, mat = rm.mat, scale = Self.waveArmScale
        let index = rm.index
        if synchronous {
            for kf in ArmKeyframeStore.shared.keyframes(paths: Self.armPaths, rest: rest, mat: mat, capsule: cap, index: index, scale: scale) { armKeyframes[kf.name] = kf }
            return
        }
        armBuilding = true
        let paths = Self.armPaths
        // The store computes each set once per process (the second and third Jelly wait for the first, on a plain queue thread) and
        // loads it from the Caches folder on later launches.
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let result = ArmKeyframeStore.shared.keyframes(paths: paths, rest: rest, mat: mat, capsule: cap, index: index, scale: scale)
            if let d = Self.armPrecomputeDelay { Thread.sleep(forTimeInterval: d) }          // (test only: -ArmPrecomputeDelay <s> makes the phone's slow precompute visible on the simulator)
            Task { @MainActor in
                guard let self else { return }
                for kf in result { self.armKeyframes[kf.name] = kf }
                self.armBuilding = false
            }
        }
    }

    // MARK: scripted hooks (tests, demos, captures)

    /// True while the wave script runs (also during a Call, where `activity` reads .coming).
    var isWaving: Bool { if case .wave = script { return true }; return false }

    /// March on the spot for `seconds` (the "step in place" idle).
    func startStepping(seconds: Float, sim: SoftBody) {
        currentPose(sim); script = .stepInPlace(t: 0, dur: seconds); activity = .steppingInPlace
    }
    /// Turn on the spot to face world heading `yaw` with steps.
    func startTurn(to yaw: Float, sim: SoftBody) {
        currentPose(sim); script = .turn(to: yaw, then: .none); activity = .turning
    }
    /// Test hook: the hop's tuck height and how much of it the sim soles follow.
    func setHopTuck(height: Float, simCap: Float) { gait.tuckHeight = height; gait.simTuckCap = simCap }
    /// One small hop / one tipping roll now.
    func startHopPlay(sim: SoftBody, distance: Float? = nil) { currentPose(sim); startHop(sim, distance: distance) }
    /// Spin on the spot (play).
    func startSpin(sim: SoftBody) { currentPose(sim); script = .spin(t: 0); activity = .playing }
    /// The spin's turn rate (rad/s) and whether it stops exactly at one full turn: 5.5 / false = the play spin; Music Ears sets both for a spin of a whole number of beats.
    var spinRate: Float = 5.5
    var spinExact = false
    /// ears-turn3-r1: with `spinExact`, a turn of this many radians (0 = the one full turn) eased in and out (a clear pivot on the beat, a settle at the end).
    var spinTurn: Float = 0

    // MARK: requests

    func request(_ r: BlobRequest) { pending = r }

    /// Convenience: cancel whatever he is doing right now and serve `r` immediately (used by the care menu).
    func requestNow(_ r: BlobRequest) { if slowWakeCall(r) { return }; pending = r; interruptScript = true }          // (slow wake: a sleeper is not hard-aborted, BlobBrain+SleepForce)
    func requestHard(_ r: BlobRequest) { pending = r; interruptScript = true }          // (today's requestNow: really aborts; the meal's fallbacks)
    var interruptScript = false
    /// beach-aim-r1: the controller wants the header stand on the spot where he is, now: a step on the spot, a look or a walk is stopped in the brain's own tick and the stand starts in the SAME tick (a new waiting pose would otherwise take the free tick first). Never a walk.
    var tossStandReq: (stand: SIMD2<Float>, dir: SIMD2<Float>)?

    // MARK: rng

    func rand() -> Float {
        rng ^= rng << 13; rng ^= rng >> 7; rng ^= rng << 17
        return Float(rng >> 40) / Float(1 << 24)
    }
    func rand(_ a: Float, _ b: Float) -> Float { a + (b - a) * rand() }

    // MARK: tick

    /// A script that takes the body over from a playing hello wave (a hop, a spin, a turn, a flip ... set from outside, the stage or a test) used to leave the wave's arm override, its
    /// `waveBlend` and its foot targets frozen in WORLD space on a body that then moved (the arm hung in the air / sheared, `armT` stood still, and a ghost wave ran on with no script after the
    /// hop: the Jelly Spring's pointed-fin arm). With this on the wave is ended cleanly the tick it is no longer the script. `-WaveInterruptOld 1` = the old behaviour.
    nonisolated(unsafe) static var waveInterruptSafe: Bool = !(UserDefaults.standard.object(forKey: "WaveInterruptOld") != nil && UserDefaults.standard.bool(forKey: "WaveInterruptOld"))
    /// Ends a wave whose script was replaced (see `waveInterruptSafe`). Returns true when it did.
    @discardableResult
    func releaseInterruptedWave(_ sim: SoftBody, _ skinner: Skinner) -> Bool {
        guard Self.waveInterruptSafe else { return false }
        if !armActive { skinner.clearWaveBlend(); return false }          // (an abort ended the wave without zeroing the per-fragment blend; a hop then returns before `driveLimbs` clears it)
        guard armPathName == ArmPath.wave.name else { return false }
        if case .wave = script { return false }
        skinner.setEyeOpenness(1)
        pivotSide = nil
        endWave(sim)          // (armActive off, foot targets and stiffness restored, the skin override released)
        skinner.clearWaveBlend()
        return true
    }

    /// The locked walk / run gait is driving him (tag walk-lock-2026-11-23): a walk or a come-walk, a turn, a step in place, a step in progress or any run weight. The glitch-hunt eases stay out of it.
    var walkGaitNow: Bool {
        switch script { case .walk, .turn, .stepInPlace: return true; default: break }          // (by the script, not the activity: a come-here WAVE reads .coming but is not the walk)
        return feet.active || runW > 0
    }

    func tick(sim: SoftBody, skinner: Skinner, dt: Float, touched touchedIn: Bool) {
        guard enabled else { return }
        releaseInterruptedWave(sim, skinner)
        runDt = dt; simRef = sim
        stepCounter &+= 1; peerClock += dt
        planCool = max(0, planCool - dt)
        var ht = CACurrentMediaTime()
        defer { skinner.collarEdgeAllowed = !walkGaitNow }          // (walk-lock: the glitch-hunt collar fade never touches the locked walk / run; Skinning.swift)
        defer { if EmoteSpot.logOn { emoteSpotLog(dt) }; var et = CACurrentMediaTime(); expressionTick(sim, skinner, dt); HopDiag.lap(.tkExpr, &et); if MoveLog.on { MoveLog.shared.sample(self, dt: dt) }; if StallLedger.on { StallLedger.shared.sample(self, dt: dt) }; storySample(dt) }          // the face layer runs on every path out of the tick (it yields to whatever owns the face)
        applyBagFloor(sim, skinner)
        sinceWave += dt; sincePlay += dt; joyAge += dt; hmphAge += dt
        centreDwellTick(dt); mixOwnTick()
        contactTick(dt)          // (every tick, whatever he is doing: the touch event of the drawn skins, BlobBrain+Contact.swift)
        HopDiag.lap(.tkPre, &ht)
        reactTick(sim, skinner, dt)
        HopDiag.lap(.tkReact, &ht)
        snuggleCool = max(0, snuggleCool - dt)
        awakeMin = max(0, awakeMin - dt); sleepTryCool = max(0, sleepTryCool - dt)
        // a finger on a sleeper: a tap wakes him gently (he rolls back over and stretches, groggy); a long hold is a real pick up (below)
        var touched = touchedIn
        if idleState.kind == .sleep {
            if touched, sleep.stage >= 2, sleep.stage <= 4, sleep.touchT < SleepTuning.tapTime { sleep.touchT += dt; sleepWake(groggy: true); touched = false }
            else if !touched { sleep.touchT = 0 }
        }
        ears.ease(dt: dt); storm.ease(dt: dt)

        if touched {
            if activity != .touched { abortAll(sim, skinner) }
            activity = .touched
            calmT = 0; recoverT = 0
            // hands-off (held, thrown, tumbling): foot beans that are still out must follow the body (they are drawn from world positions, so
            // frozen they would hang in the air where he was picked up); they fold back into the embedded feet. The held dangle (driveExcited,
            // from the touch play) drives them while it runs.
            if !excitedOn && (beanG > 0 || beanHold > 0 || shoesWorn) { driveBeansRigid(sim, skinner, dt) }
            return
        }
        if activity == .touched { activity = .recovering; gaitRecover = false; calmT = 0; recoverT = 0 }
        if activity == .recovering { recover(sim, skinner, dt); return }

        HopDiag.lap(.tkCommands, &ht)
        if volley.active { volleyTick(sim, skinner, dt); return }          // Jelly Volleyball owns the body
        bestHugTick(dt)          // (the hug: the walk to the front, then a flagged hula; before the slow-wake hold so a sleeper's hug waits for the wake)
        slowWakeHoldCommands()          // (slow wake: a voice / trick command met a sleeper: it waits for the staged wake)
        if interruptScript { interruptScript = false; if case .none = script {} else { abortScript(sim, skinner) } }
        if let r = tossStandReq { tossStandReq = nil; if idleState.kind == nil { if case .none = script {} else { abortScript(sim, skinner) }; tossBumpStart(sim, skinner, stand: r.stand, dir: r.dir, header: true) } }          // (beach-aim-r1: BlobBrain+PlayToss.swift)
        if blinkRequested { blinkRequested = false; skinner.blinkNow() }
        if let r = previewMoveReq { previewMoveReq = nil; runPreviewMove(r, sim, skinner) }
        if let k = commandedIdle { commandedIdle = nil; startCommanded(k, sim, skinner) }
        if commandedFlip { commandedFlip = false; startCommandedFlip(sim, skinner) }
        if let d = commandedDecor { commandedDecor = nil; startCommandedDecor(d.kind, only: d.only, sim, skinner) }
        if commandedNameHop { commandedNameHop = false; startNameHop(sim, skinner) }
        if commandedGoodnight { commandedGoodnight = false; if !race.active && !sleepLocked && !bedtimeLocked { startGoodnight(sim, skinner) } }          // (never during a race)
        contactSim = sim
        if let s = social, s.idA == steerID, s.end == nil { contactStanceTick(s) }
        sleepPileTick()          // the stance table (ContactStance.swift): the session's initiator holds the pair, every tick, before any move (hop, bounce, jacks) takes the body
        if flipTick(sim, skinner, dt) { return }
        idleGate(sim, skinner, dt)
        if idleJacksTick(sim, skinner, dt) { return }
        sigTouchedNow = touchedIn          // (a finger on him: the close-up / cuddle: no signature move now)
        sigAutoCount(dt)
        if flapHopTick(sim, skinner, dt) { return }
        if idleBodyMoveTick(sim, skinner, dt) { return }
        if sleepBodyTick(sim, skinner, dt) { return }
        HopDiag.lap(.tkIdle, &ht)
        socialTick(sim, skinner, dt)
        HopDiag.lap(.tkSocial, &ht)

        // gait-driven tricks (hop / roll) own the attractor while they run
        switch script {
        case .hopPlay:
            // keep (most of) the idle tip-back through a hop: upright makes the brows read angry from the camera
            var hopGoal: Float = 0
            if case .hopPlay = script { hopGoal = -hopTipBack * attentionPitch * amplitude }
            pitchBase += max(-1.2 * dt, min(1.2 * dt, hopGoal - pitchBase))
            gait.basePitch = pitchBase
            gait.tick(sim, held: false, reduce: amplitude < 0.7)
            driveBeansRigid(sim, skinner, dt, tuck: gait.tuck)
            // The walking arms are capsules drawn in WORLD space from the fitted body pose of THIS tick (driveArms). A hop used to return before they were driven, so a capsule that was out
            // (racing: the arms are always out) stayed where it was at take-off while the body hopped away under it: both stubs floated off the body for the whole jump (race, 2026-11-06).
            // Driven from the hop's own attractor every tick, the arm roots ride the body through crouch, air and landing, exactly as they do in the walk.
            driveArms(sim, skinner, dt)
            if !gait.isBusy { endHopPose(sim); gait.basePitch = 0; finishScript(sim, after: false) }
            return
        default: break
        }

        if demo != nil { demoTick(sim) }
        if case .none = script {
            if let r = pending { pending = nil; start(request: r, sim) }
            else if autonomy && social == nil {
                restTimer -= dt
                if restTimer <= 0 { HopDiag.lap(.tkIdle, &ht); pickAutonomous(sim); HopDiag.lap(.tkPick, &ht) }
            }
        }

        poseOn = false
        HopDiag.lap(.tkIdle, &ht)
        runScript(sim, skinner, dt)
        if poseW > 0, let g = rootGuard { let q = g(SIMD2(px, pz)); px = q.x; pz = q.y }          // (every root writer: hops, flips, scooter, sleep moves, decor play ... not just a walk's step)
        HopDiag.lap(.tkScript, &ht)
        toyPoseTick()
        HopDiag.lap(.tkToy, &ht)
        drivePose(sim, dt)
        easeSleepAnchor(sim, dt)          // (glitch-hunt-r2: the step back onto his feet after a nap eases)
        HopDiag.lap(.tkDrivePose, &ht)
        driveLimbs(sim, skinner, dt)
        updateActivity()
        HopDiag.lap(.tkDrive, &ht)
    }

    func updateActivity() {
        switch script {
        case .none: activity = .idle
        case .walk: activity = isCome ? .coming : .walking
        case .turn: activity = isCome ? .coming : .turning
        case .look: activity = .lookingAround
        case .stepInPlace: activity = .steppingInPlace
        case .wave: activity = isCome ? .coming : .waving
        case .spin, .hopPlay, .flipPlay: activity = .playing
        case .eat(_, _, _, let drink): activity = drink ? .drinking : .eating
        case .dine: activity = dine.mode == .sip ? .drinking : .eating
        case .idle: activity = idleActivity
        case .race: activity = .walking
        }
    }

    // MARK: choosing

    /// The end of a hop: `currentPose`, and the feet to be planted where the sim soles landed (not re-seeded at the root's nominal spot: a 7-8 cm one-frame jump of both soles).
    func endHopPose(_ sim: SoftBody) {
        let free = poseW <= 0
        currentPose(sim)
        if free && Self.hopSeedFromSoles { hopSeedSoles = true }
    }

    func currentPose(_ sim: SoftBody) {
        if poseW <= 0 {
            let p = sim.bodyPose(iterations: 8)
            px = p.centroid.x; pz = p.centroid.z; yaw = p.yaw
            roll = 0; pitch = 0; squash = 1; lift = 0
            feetInit = false; feet.reset(); stepLive = false; walkFinal = false
        }
    }

    func faceCameraYaw() -> Float {
        #if DEBUG
        // capture aid: -BlobFaceYawOffset <rad> turns him away from the camera by that angle (back 3/4 views of the wave)
        let off = Float(UserDefaults.standard.double(forKey: "BlobFaceYawOffset"))
        #else
        let off: Float = 0
        #endif
        return atan2f(cameraPosXZ.x - px, cameraPosXZ.y - pz) + off
    }

    /// OLD-FLOW FOLLOW-UP: the yaw the meal's straight walk to his stand should end in (the arc into it, `planWalkStep`); nil otherwise. Set by `.dine` / `.sip`, cleared by every new request and at the dine turn.
    var mealFinalYaw: Float?
    /// meal-walk-r1: the largest angle (rad) between his travel direction and the place's yaw (and between his body and travel) at which the walk still turns toward the place's yaw on the way.
    static let mealArcMax: Float = 0.6
    var mealArcOff = false
    /// The yaw of the place the meal group is sending him to (set by `DiningGroup`, nil otherwise): a `.goTo` while he is reserved ends in it.
    var mealYawHint: Float?
    func start(request r: BlobRequest, _ sim: SoftBody) {
        currentPose(sim)
        job = r
        mealFinalYaw = nil
        if case .goTo = r, reserved, DiningGroup.straightWalk { mealFinalYaw = mealYawHint }          // (the meal's approach walk also ends in his place's yaw: the turn is made on the way)
        scriptT = 0; stuckT = 0; bestDist = .infinity; route = []; steerStall = 0
        switch r {
        case .wave:
            script = .turn(to: faceCameraYaw(), then: .wave); activity = .turning
        case .goTo(let p):
            script = .walk(target: fixed(p), then: .none); activity = .walking
        case .eat(let b):
            script = .walk(target: fixed(bowlSpot(b)), then: .eat(b, false)); activity = .walking
        case .drink(let b):
            script = .walk(target: fixed(bowlSpot(b)), then: .eat(b, true)); activity = .walking
        case .come(let p):
            script = .walk(target: fixed(p), then: .faceCamera); activity = .coming
        case .dine(let place, let bites):
            dine = DineState(place: place, bitesLeft: bites, mode: dineHooks?.fork == true ? .fork : .finger)
            dine.wait = dinePlan.startDelay; dine.rng = dinePlan.rngSeed
            if shortDineStep(place) { script = .turn(to: place.yaw, then: .dineGo); activity = .turning }          // (C5: already on his stand: no walk that turns toward a point cm away)
            else { script = .walk(target: fixed(place.stand), then: .dineTurn(place)); activity = .walking; if reserved, DiningGroup.straightWalk, mealYawHint != nil { mealFinalYaw = place.yaw } }
        case .sip(let place, let gulps):
            dine = DineState(place: place, bitesLeft: gulps, mode: .sip)
            dine.wait = dinePlan.startDelay; dine.rng = dinePlan.rngSeed
            if shortDineStep(place, limit: Self.sipStepMin) { script = .turn(to: place.yaw, then: .dineGo); activity = .turning }          // (C5: as above; a sip only below `sipStepMin`)
            else { script = .walk(target: fixed(place.stand), then: .dineTurn(place)); activity = .walking; if reserved, DiningGroup.straightWalk, mealYawHint != nil { mealFinalYaw = place.yaw } }
        }
    }

    /// C5 (2026-11-17, the owner: "I don't want them turning, extra steps"; Main's OK, meal dine walks only): a meal diner (`reserved`) who already stands within
    /// `dineStepMin` of his stand is not walked there: a walk that short starts by turning to face its target, a point a few cm to his side, and the square-up
    /// then turns him back (round C: +10 -> -82 -> 0 deg on the spot). He squares up where he stands instead; the dine reach takes the few cm.
    static let dineStepMin: Float = 0.15
    /// A sip is skipped only below this (round E: a square-up 0.06-0.15 off the stand left the mouth 0.055-0.069 from the straw tip; the straw does not move).
    static let sipStepMin: Float = 0.06
    func shortDineStep(_ place: DiningPlace, limit: Float = BlobBrain.dineStepMin) -> Bool { reserved && simd_distance(SIMD2(px, pz), fixed(place.stand)) < limit }

    func fixed(_ p: SIMD2<Float>) -> SIMD2<Float> {
        let r = resolve(SIMD3(p.x, 0, p.y), footprint)
        return SIMD2(r.x, r.z)
    }

    /// Where he stands to eat: right behind the bowl (away from the camera), facing the player over it, so the bowl's
    /// back rim is just in front of his feet and his mouth is above it.
    func bowlSpot(_ bowl: SIMD2<Float>) -> SIMD2<Float> {
        return bowl + SIMD2(0, -0.66)
    }

    /// A goal search stops at this time and tries again a frame or two later (a stall of 5-20 ms in one fixed step showed as brain-stage p95 on the phone): the
    /// 48 + 40 candidates, each a floor-rules `resolve` and a reachability check, no longer have to fit one step. Infinity outside a pick.
    var pickDeadline: CFTimeInterval = .infinity
    var pickTimedOut = false
    /// Goal searches run / stopped by the budget since the stage last logged them (plain Ints; MelonStage's perf line sums and resets them).
    var pickCount = 0, pickTimeoutCount = 0
    /// Test seam (default unchanged): tests that need a repeatable pick set `.infinity` in setUp and restore `defaultPickBudgetSeconds` in tearDown.
    static let defaultPickBudgetSeconds: CFTimeInterval = 0.0015
    nonisolated(unsafe) static var pickBudgetSeconds: CFTimeInterval = BlobBrain.defaultPickBudgetSeconds
    @inline(__always) var pickOver: Bool { if CACurrentMediaTime() > pickDeadline { pickTimedOut = true; return true }; return false }

    func pickAutonomous(_ sim: SoftBody) {
        let probe = PerfProbe.begin(); defer { PerfProbe.end("pickAutonomous", probe) }
        pickDeadline = CACurrentMediaTime() + Self.pickBudgetSeconds; pickTimedOut = false
        defer { pickCount += 1; if pickTimedOut { pickTimeoutCount += 1 }; pickDeadline = .infinity; pickTimedOut = false }
        planBudget = 12; defer { planBudget = 99 }          // (the per-step probe budget, not this count, now bounds the cost; 2 left Jelly 0 short of the front in testRoomCoveragePortrait)
        currentPose(sim)
        if reserved && !commanded { waitPose(sim); return }
        if hoverHold && !commanded { waitPose(sim); return }          // (called to the Matcha Hover circle: stands where he is until the gather is over)
        if let lz = bubbleLeash, !commanded { if bubbleHold { restTimer = 0.15 } else { bubbleIdle(sim, lz) }; return }          // (the bubble wand is out: stay in view, look up at the wand, hop; never wander off)
        if mix.sess { restTimer = 0.25; return }          // (soccer-room-r1: a member of a soccer session stands where the director put him)
        if toy.waitUID >= 0 || toy.chaseSpot != nil { restTimer = 0.4; return }          // (waiting for a turn at a toy: he stands and watches, he does not wander off)
        if !emoteSpotLive || reserved { emoteSpot.soloKind = nil; emoteMeetEnd(); socialBook.meetHeldBy = -1 }          // (EmoteSpot.swift: a meal, a bath or the park drops what was waiting for a spot)
        if emoteSoloArrived(sim) { mixNoteIdle(); return }          // (EmoteSpot.swift: he has walked to the spot of a solo emote)
        if meetBusy { restTimer = 0.25; return }          // (EmoteSpot.swift: a pair is meeting on its spots)
        var pt = CACurrentMediaTime()
        if slideFootRetry() { return }          // (park-slide-r4: he stands on the slide's foot waiting for his leg to clear)
        let footKeep = onSlideFoot          // (park-slide-r4: on the slide's foot nothing starts there: he walks off it to the lawn, else a wander leg that ends off it)
        if footKeep { Self.slideFootTurnAways += 1 }
        if footKeep, let f = DecorField.shared.foot(ParkToys.slideUID), let out = slideWalkOut(f, ring: true) { slideFootWalkTo = out; request(.goTo(out)); restTimer = 0.3; return }
        if buddyPickDue(sim) { return }          // (best-friend-r1 round 4: a reserved buddy block takes its flag before every other urge)
        if !footKeep, bondUrge(sim) { return }
        if !footKeep, mixSoccerFollowDue(sim) { return }
        if !footKeep, mixAfterRunDue(sim) { return }
        if !footKeep, mixStrollDue(sim) { return }          // (MoveMix.swift: a walk away after a pair / group emote)
        let mixLeg = !footKeep && mixWantsLeg()          // (MoveMix.swift: this pick is a leg, no special: after an in-place pick, after a solo emote, or from under a HUD button; a pair roll still comes first)
        if !footKeep, mixSoccerUrge(sim) { return }
        if !footKeep, socialMaybeStart(sim) { mix.last = .social; return }
        HopDiag.lap(.tkPickSocial, &pt)
        if !footKeep, !mixLeg, idleMaybeStart(sim) { mixNoteIdle(); return }
        HopDiag.lap(.tkPickIdle, &pt)
        defer { HopDiag.lap(.tkPickWander, &pt) }
        var w: [(Int, Float)] = [(0, 7.5), (1, 1.2), (2, 0.8)]          // (was 5 / 2 / 1.5: more legs, fewer stands; 2026-10-21 "they need to move a lot more")
        if sinceWave > 18 { w.append((3, 2)) }
        if sincePlay > 10, !(anticsEnabled && fastOthers() >= 2) { w.append((4, 2)) }
        idleShapeWander(&w)
        w.removeAll { $0.0 == lastPick && $0.0 != 0 }
        let total = w.reduce(0) { $0 + $1.1 }
        var r = rand() * total
        var choice = w[0].0
        for (k, wt) in w { if r < wt { choice = k; break }; r -= wt }
        if footKeep || mixLeg { choice = 0 }
        if MoveMix.on { mix.last = choice == 0 ? .leg : (choice == 1 || choice == 2 ? .inPlace : .solo); if choice == 0 { mix.legKind = mixLeg && !mixStopOK(position) ? "out" : "roam" } }
        lastPick = choice
        scriptT = 0; stuckT = 0; bestDist = .infinity; route = []; steerStall = 0; job = nil
        switch choice {
        case 0:
            let here = SIMD2(px, pz)
            var target = here
            var fallback: SIMD2<Float>?
            var roamed = false
            if let rf = roamProvider?() {          // the whole visible floor: zone picks first (50 %, the edges and corners), else an area sample; spread from the others
                if rand() < 0.5, let g = pickRoamGoal(rf, from: here, zone: Int(rand() * Float(GameCamera.RoamFloor.zoneCount)) % GameCamera.RoamFloor.zoneCount) { target = g; roamed = true }
                else if let g = pickRoamGoal(rf, from: here, zone: nil) { target = g; roamed = true }
            }
            for _ in 0..<(roamed ? 0 : 40) {
                if pickOver { break }
                var cand: SIMD2<Float>
                if let r = wanderRectWide ?? wanderRect { cand = SIMD2(rand(r.min.x, r.max.x), rand(r.min.y, r.max.y)) }
                else {
                    let a = rand() * 2 * .pi, rr = wanderRadius * rand().squareRoot()
                    cand = wanderCenter + SIMD2(sinf(a), cosf(a)) * rr
                }
                let raw = cand
                let rv = resolve(SIMD3(cand.x, 0, cand.y), footprint); cand = SIMD2(rv.x, rv.z)
                let d = simd_length(cand - here)
                guard d > 0.8 && d < idleLegMax(maxWanderLeg) && peerFree(cand) && !hopCourtWithin(cand, footprint * HopscotchTuning.wallReach + HopscotchTuning.noRest) && reachable(here, cand) else { continue }
                // a goal the floor rules had to drag in (off the frame / onto a prop) piles up at the edges: take real floor first, the dragged one only as a fallback
                if wanderRectWide != nil || wanderRect != nil, simd_length(cand - raw) > 0.15 { fallback = fallback ?? cand; continue }
                target = cand; fallback = nil; break
            }
            if simd_length(target - here) < 0.3, let f = fallback { target = f }
            if simd_length(target - here) < 0.3 { restTimer = pickTimedOut ? 0.03 : 0.6; return }          // (out of time: look again in two frames, not after a rest)
            if roamed, MoveMix.on, mixTryRun(to: target, sim) { mix.last = .leg; return }          // (MoveMix.swift: a long leg is sometimes run, with the game's own run gait)
            script = .walk(target: target, then: .none); activity = .walking
        case 1: script = .look(index: 0, t: 0, base: yaw)
        case 2: script = .stepInPlace(t: 0, dur: rand(1.8, 3.0)); activity = .steppingInPlace
        case 3:
            sinceWave = 0
            script = .turn(to: faceCameraYaw(), then: .wave); activity = .turning
        default:
            sincePlay = 0
            let k = rand()
            if k < 0.5 { startHop(sim) } else { script = .spin(t: 0); activity = .playing }
        }
    }

    /// The wait pose of a reserved Jelly (meal coming): never a leg. Looks at the tray or a neighbour, steps in place, or a small bounce and a blink.
    func waitPose(_ sim: SoftBody) {
        scriptT = 0; stuckT = 0; bestDist = .infinity; route = []; steerStall = 0; job = nil
        if let m = mealFaceYaw {          // (the meal's calm wait: square up once, then only a blink)
            if abs(wrapAngle(m - yaw)) > 0.13 { script = .turn(to: m, then: .none); activity = .turning } else { blinkRequested = true; restTimer = rand(1.2, 2.0) }
            return
        }
        let r = rand()
        var aim: Float?
        if let tp = trackPoint, r < 0.8 { aim = yawTo(tp) }
        else if r < 0.35 {
            if let o = socialOthers().filter({ $0 !== self }).min(by: { simd_distance($0.position, position) < simd_distance($1.position, position) }) { aim = yawTo(o.position) }
        } else if r < 0.6, let f = waitFocus { aim = yawTo(f) }
        if let aim, abs(wrapAngle(aim - yaw)) > 0.12 {
            script = .look(index: 2, t: 0, base: aim); activity = .lookingAround
        } else if rand() < 0.6 {
            script = .stepInPlace(t: 0, dur: rand(1.2, 2.2)); activity = .steppingInPlace
        } else {
            blinkRequested = true; jellyKick = max(jellyKick, 0.9)          // a little bounce and a blink, then rest again
            restTimer = rand(0.8, 1.4)
        }
    }

    /// A wander goal on the roaming polygon: `zone` (RoamFloor.sampleZone: the edges and corners, legs of at least 2.5 u) or a uniform sample by area (legs of
    /// at least 1.2 u). Of up to six valid candidates the best wins: far from the other Jellies (and from where they are heading), from the cells he picked
    /// before, a long leg, and away from the rug centre the longer he has just spent there (`centreDwell`; 2026-10-21 "they stay in the centre too much").
    func pickRoamGoal(_ rf: GameCamera.RoamFloor, from here: SIMD2<Float>, zone: Int?) -> SIMD2<Float>? {
        let probe = PerfProbe.begin(); defer { PerfProbe.end("pickRoamGoal", probe) }
        var maxL = idleLegMax(maxWanderLeg)
        if MoveMix.on { maxL = max(maxL, idleMood == .grumpy ? MoveMix.legMaxGrumpy : (outingPlay ? MoveMix.parkLegMax : MoveMix.legMax)) }          // (MoveMix.swift: the floor is ~11 u deep; with legs of 5.5 a body in the back needs two legs to reach the front)
        if EmoteSpot.enabled, homeRoom { maxL = max(maxL, EmoteSpot.roamLegMin) }          // (EmoteSpot.swift: a grumpy walk may still cross to a spot the room has used little: the whole room)
        var lo: Float = zone != nil ? 2.5 : 1.5
        if MoveMix.on { lo = max(lo, MoveMix.legMin) }          // (MoveMix.swift: roam legs of at least 2.5 u when the floor allows; the retry below drops to the old minimum)
        guard maxL > min(lo, zone != nil ? 2.5 : 1.5) else { return nil }
        let rfStop: GameCamera.RoamFloor? = MoveMix.on ? rf : nil
        let others = socialOthers().filter { $0 !== self }
        let live = RoomTraffic.goalAware && roomTraffic          // (the 11-15 room round, T6: RoomRoam+Traffic.swift; read once)
        let loneBack = others.isEmpty && roomLoneBack          // (the 11-15 room round, T8: one alone picks fewer goals in the far back; RoomRoam+Traffic.swift; read once)
        let centreBias = min(1, centreDwell / IdleTuning.centreDwellFull)
        var best: (SIMD2<Float>, Float)?
        var valid = 0
        let crowdGoal = MoveCrowd.goalOn && crowdLive          // (move-crowd-r1; read once)
        var crowdFallback: (SIMD2<Float>, Float)?
        let mixTries = MoveMix.on ? 2 : 1
        for attempt in 0..<mixTries {
        if attempt == 1 { if best != nil { break }; lo = zone != nil ? 2.5 : 1.5; guard maxL > lo else { break }; valid = 0 }
        for _ in 0..<48 {
            if pickOver { break }
            let raw = zone.map { rf.sampleZone($0, rand(), rand(), rand()) } ?? rf.sampleArea(rand(), rand(), rand())
            let rv = resolve(SIMD3(raw.x, 0, raw.y), footprint); let cand = SIMD2(rv.x, rv.z)
            if loneBack, RoomTraffic.loneBackDrop(cand.y, rand()) { continue }          // (T8: `rand()` is drawn only while T8 is live, so every other case keeps its numbers)
            let d = simd_length(cand - here)
            var crowdRefused = false
            if crowdGoal, simd_length(cand - raw) < 0.15, d > lo, d < maxL, !crowdGoalFree(cand) || (attempt == 0 && MoveCrowd.legOn && !crowdLegFree(from: here, to: cand)) { if best != nil || !MoveCrowd.fallbackOn || arrivalLaneBlocks(cand) { continue }; crowdRefused = true }          // (move-crowd-r1 goal / leg: cheap, so before the floor and route checks; nobody stands at or walks to within the gap of it, and the leg keeps the gap from the others' walks)
            guard simd_length(cand - raw) < 0.15, d > lo, d < maxL, peerFree(cand), !slideFootPoint(cand), !hopCourtWithin(cand, footprint * HopscotchTuning.wallReach + HopscotchTuning.noRest), reachable(here, cand) else { continue }          // (r4: not a leg that ends on the park slide's foot)
            if attempt == 0, partActive, !partOK(cand) { continue }          // (best-friend-r1 round 6: the two part after a block)
            if crowdRefused { if MoveCrowd.fallbackOn { let cl = crowdClearance(cand); if crowdFallback == nil || cl > crowdFallback!.1 { crowdFallback = (cand, cl) } }; continue }          // (move-crowd-r4: a refused goal that passes every other rule is remembered: the one with the most clearance is taken if nothing else passes)
            var nearest: Float = 5
            for o in others {
                nearest = min(nearest, simd_distance(o.position, cand))
                if case .walk(let t, _) = o.script { nearest = min(nearest, simd_distance(t, cand)) }
            }
            let central = max(0, 1 - simd_distance(cand, RoomLayout.rugCentre) / (IdleTuning.centreRadius * 1.6))
            // not right in front of another Jelly (nearer the camera, within a body's width of it) or on the spot one is heading for: he would hide it
            var hides: Float = 0
            for o in others {
                var spots = [o.position]
                if case .walk(let t, _) = o.script { spots.append(t) }
                for s in spots where cand.y > s.y + 0.3 && abs(cand.x - s.x) < 1.3 && cand.y - s.y < 3.0 { hides = 1 }
            }
            var score = 0.6 * nearest - 1.2 * hides + 1.5 / Float(1 + roamVisits[roamKey(cand), default: 0]) + 0.3 * rand() + 0.3 * min(d, 4.0) - 2.0 * centreBias * central
            if EmoteSpot.enabled, homeRoom { score += EmoteSpot.roamWeight * EmoteSpot.score(cand, rf) - EmoteSpot.roamCellWeight * EmoteSpot.roamOver(cand, rf) }          // (EmoteSpot.swift: the spots emotes have used least are the better goals)
            if MoveMix.on, mixLegThroughSolid(here, cand) { continue }          // (park: never a leg through a solid piece)
            if MoveMix.on { score -= mixBoardConflict(from: here, to: cand, speed: roomNominalWalk) }
            if MoveMix.on, !(rfStop?.stopOK(cand) ?? true) { score -= MoveMix.underButtonPenalty }          // (a goal under a HUD button is a pass-through spot: allowed, less liked; nothing starts there)
            if live || MoveMix.on { score -= roomLegConflict(from: here, to: cand, speed: roomNominalWalk, others: others, dash: false) }          // (T6: a leg that would meet another's leg in space and time scores lower)
            if MoveMix.on {          // (MoveMix.swift: stale floor is the main term, shared map blended with this body's own; a spot another body has claimed is out)
                if let b = board, b.claimed(near: cand, radius: MoveMix.claimRadius, except: steerID) { continue }
                score += MoveMix.idleWeight * mixIdleness(cand, rf) / WalkBoard.idleCap + MoveMix.thirdWeight * mixThirdNeed(cand.y, rf)
            }
            if best == nil || score > best!.1 { best = (cand, score) }
            valid += 1
            if valid >= (MoveMix.on ? MoveMix.roamCandidates : 6) { break }
        }
        }
        if best == nil, let f = crowdFallback { best = (f.0, 0); MoveCrowd.fallbacks += 1 }          // (move-crowd-r4: never no goal because of the crowd rules: StuckDetectorTests saw a roamer stand 46 s)
        if best != nil { partDone() }
        if let b = best { roamVisits[roamKey(b.0), default: 0] += 1; if EmoteSpot.enabled, homeRoom { EmoteSpot.noteRoam(b.0, rf) }; return b.0 }
        return nil
    }

    /// Every tick: how long he has lately been near the rug centre (grows there, fades twice as slowly away from it; `pickRoamGoal` reads it).
    func centreDwellTick(_ dt: Float) {
        if simd_distance(SIMD2(px, pz), RoomLayout.rugCentre) < IdleTuning.centreRadius { centreDwell = min(IdleTuning.centreDwellFull * 2, centreDwell + dt) }
        else { centreDwell = max(0, centreDwell - dt * 0.5) }
    }
    private func roamKey(_ p: SIMD2<Float>) -> Int { (Int(floorf(p.x)) + 50) * 1000 + Int(floorf(p.y)) + 50 }

    func startHop(_ sim: SoftBody, distance: Float? = nil) {
        AudioHub.shared.play(.jump, jelly: steerID, x: px, volume: 0.8)
        // the stepping feet were held by stiff world targets: release them (and the rigid render feet) before the hop owns the body, or the
        // pinned soles drag it around (that was the hop "face-plant": the old resting spots stayed pinned while he squashed and travelled)
        sim.targets = []; beanHold = 0; feetInit = false; feet.reset(); stepLive = false
        gait.wander = false
        gait.facingYaw = yaw
        gait.home = SIMD2(px, pz)
        // hops go along the way he is facing (no turning on the spot mid-hop, he stays upright and keeps facing the same way)
        let fwd: Float = distance ?? (rand() < 0.5 ? 0.45 : 0)
        var t = SIMD2(px, pz) + SIMD2(sinf(yaw), cosf(yaw)) * (fwd > 0 ? fwd : 0.0001)
        let rv = resolve(SIMD3(t.x, 0, t.y), footprint); t = SIMD2(rv.x, rv.z)
        poseW = 0
        gait.hop(sim, to: t, reduceMotion: amplitude < 0.7)
        script = .hopPlay; activity = .playing
    }

    // MARK: scripts

    func finishScript(_ sim: SoftBody, after served: Bool) {
        script = .none
        restTimer = rand(IdleTuning.restAfterLeg.lowerBound, IdleTuning.restAfterLeg.upperBound) * idleLively * vJit()          // (was 1.5...4.0: 2026-10-21 "they need to move a lot more")
        if bubbleLeash != nil { restTimer *= 0.3 }          // (bubble play: eager, the next little move comes quickly)
        if socialBook.block != nil { restTimer = min(restTimer, 0.3) }          // (best-friend-r1 round 4: a reserved buddy body takes its flag at once)
        if let j = job { job = nil; onFinished?(j) }
        _ = served
    }

    func abortScript(_ sim: SoftBody, _ skinner: Skinner) {
        abortAll(sim, skinner)
        script = .none
        job = nil
    }

    func abortAll(_ sim: SoftBody, _ skinner: Skinner) {
        winCheer = false; winFlat = false; winSettleT = 0          // (a win asked but not yet started goes with everything else: BlobBrain+Win.swift)
        let wasLying = isLying || trickTipped
        if poseW > 0.2 { for i in sim.v.indices { sim.v[i] *= 0.25 } }       // dropped mid-stride: no carried-over momentum (he stays where he was stopped)
        mouthOpen = 0
        route = []
        clearSkinOverride()
        if Self.waveInterruptSafe { skinner.clearWaveBlend() }          // (the aborted wave's per-fragment blend goes with its override, in this very tick)
        sim.targets = []
        sim.restoreStiffness()
        gait.cancel(sim)
        sim.attractor.strength = 0
        skinner.setEyeOpenness(1)
        skinner.browCounterOn = false
        dineAbort()
        mealFaceYaw = nil          // (the meal's calm wait never outlives an abort: picked up, a command, a cancel; the meal sets it again while he is still its diner)
        socialAbort(skinner)
        idleReset(skinner)
        armActive = false; armBlend = 0; armPathName = ArmPath.wave.name; waveFootOff = false
        armWalkWant = 0
        feet.reset(); feetInit = false; stepLive = false; walkFinal = false; pivotSide = nil; nubOverride = false; beanHold = 0; nubEnv = 0; nubTarget = 0; nubPhi = [0, 0]; hopSeedSoles = false
        poseW = 0; poseOn = false
        script = .none
        job = nil
        if wasLying { activity = .recovering; gaitRecover = false; calmT = 0; recoverT = 0 }       // dropped while he lies on his back: the recover path rolls him up onto his feet
    }

    // MARK: gait helpers

    /// The hop is over: the next `ensureFeet` plants the feet where the sim soles are (set by `endHopPose`).
    var hopSeedSoles = false
    nonisolated(unsafe) static var hopSeedFromSoles = true          // (false = the old re-seed at root + offset, a 7-8 cm jump of both soles in one frame at the end of every hop: before / after captures)
    /// The hop's take-off point (the root that stands the upright body over the planted soles): nil unless the feet are world-planted right now.
    func hopTakeoff() -> SIMD2<Float>? {
        guard Self.hopTakeoffOverSoles, feetInit, geom.valid else { return nil }
        return (feet.pos[0] + feet.pos[1]) * 0.5 - rotXZ(geom.midOff, yaw)
    }
    nonisolated(unsafe) static var hopTakeoffOverSoles = true          // (false = the old take-off over the centroid: before / after captures)
    /// Mean xz of each sim foot's lowest particles (the sole that is drawn when no bean is out).
    static func simSoleXZ(_ sim: SoftBody, _ g: FootGeom) -> [SIMD2<Float>]? {
        guard g.valid else { return nil }
        var out: [SIMD2<Float>] = []
        for k in 0..<2 {
            var lo = Float.infinity
            for i in g.particles[k] { lo = min(lo, sim.x[3 * i + 1]) }
            var a = SIMD2<Float>.zero, c: Float = 0
            for i in g.particles[k] where sim.x[3 * i + 1] < lo + 0.03 { a += SIMD2(sim.x[3 * i], sim.x[3 * i + 2]); c += 1 }
            guard c > 0 else { return nil }
            out.append(a / c)
        }
        return out
    }

    /// Seed the planted feet from the current root / heading (his feet stand square under the root).
    func ensureFeet(_ sim: SoftBody) {
        if !geom.valid { geom = FootGeom(sim: sim) }
        guard geom.valid, !feetInit else { return }
        if hopSeedSoles, Self.hopSeedFromSoles, let soles = Self.simSoleXZ(sim, geom) {          // (the end of a hop: the feet are planted where the sim soles stand, not at root + offset)
            for k in 0..<2 { feet.pos[k] = soles[k]; feet.yaw[k] = yaw }
        } else {
            for k in 0..<2 { feet.pos[k] = SIMD2(px, pz) + rotXZ(geom.off[k], yaw); feet.yaw[k] = yaw }
        }
        hopSeedSoles = false
        feet.reset(); stepLive = false
        feetInit = true
    }

    /// Begin a step with the foot `nextSwing`. The root and heading advance over the step; the swing foot lands square under the new root
    /// (plus `reach` ahead of it). `inPlace` re-plants the foot where it was (marching on the spot).
    func startStep(rootD: SIMD2<Float> = .zero, dyaw: Float = 0, reach: SIMD2<Float> = .zero, peak: Float? = nil,
                           rate: Float? = nil, swingFrac: Float = 0.85, inPlace: Bool = false, outScale: Float = 1) {
        let s = nextSwing
        var rootD = rootD
        if !inPlace, rootD == .zero, !contactStanceOwnsTurns, let r = partingRetreat(dyaw: dyaw) { rootD = r }          // (a turn away from a partner at touching distance backs off: BlobSocial+Part.swift)
        stepRoot0 = SIMD2(px, pz); stepRootD = rootD
        stepYaw0 = yaw; stepYawD = dyaw
        let landYaw = yaw + dyaw
        let target = inPlace ? feet.pos[s] : stepRoot0 + rootD + rotXZ(geom.off[s], landYaw) + reach
        feet.begin(side: s, to: target, toYaw: inPlace ? feet.yaw[s] : landYaw, peak: peak ?? stepLift * amplitude * (1 + Self.runTuck * runW),
                   rate: rate ?? stepRate * runRateMul * locoRateMul, swingFrac: swingFrac, out: stepOut * amplitude * outScale, tilt: stepTilt * amplitude, fwd: stepFwd * amplitude)
        nextSwing = 1 - s
        stepLive = true
        let pFS = PerfProbe.begin(); AudioHub.shared.footstep(jelly: steerID, x: px, running: runW > 0.5); PerfProbe.end("rs.footstep", pFS)
    }

    /// Advance the feet and the root / heading interpolation of the running step (called first thing each tick).
    func advanceGait(_ dt: Float) {
        guard feetInit else { return }
        feet.advance(dt)
        if stepLive {
            let u = feet.stepU
            px = stepRoot0.x + stepRootD.x * u; pz = stepRoot0.y + stepRootD.y * u
            if let g = rootGuard { let q = g(SIMD2(px, pz)); px = q.x; pz = q.y }
            yaw = wrapAngle(stepYaw0 + stepYawD * u)
            if !feet.active { stepLive = false }
        }
    }

    /// Turn on the spot toward `goal` with steps (one swing per step, up to turnRate * stepTime of heading each). Returns true while turning.
    func turnSteps(goal: Float, tol: Float) -> Bool {
        if feet.active { return true }
        let err = wrapAngle(goal - yaw)
        guard abs(err) > tol else { return false }
        let tp = turnPlan(err: err, idle: true)
        startStep(dyaw: tp.dyaw, peak: turnLift * amplitude * (turnHopW > 0 ? 1.8 : 1), rate: stepRate * runRateMul * locoRateMul * tp.rate)
        return true
    }

    /// While a step is running: weight shift toward the stance foot (the pose pivots on the stance foot's nominal spot), bob in phase with
    /// the steps (stretch + a little lift while the foot is in the air, settling at contact), forward / back rock, arm nubs counter-swinging.
    func gaitPose(sway amp: Float, bob: Float, rock: Float = 1) {
        guard feet.active else { return }
        let sign: Float = feet.side == 1 ? 1 : -1       // +x foot swinging -> top tips toward the stance (-x) foot
        let a = amplitude
        roll = sign * amp * swayScale * a * sinf(.pi * feet.swingU)
        let w = sinf(.pi * feet.stepU)
        squash = 1 + bob * bobScale * a * w
        lift = bobLift * a * w * (bob / 0.12)
        pitch += rockPitch * a * rock * cosf(2 * .pi * feet.stepU)     // forward at contact, back at mid swing
        runAir = 0
        if runW > 0 { runPose(a) }
        turnFollowThrough()
        pivotSide = 1 - feet.side; pivotNominal = true
        nubTarget = a
    }

    // MARK: steering around obstacles (the tray, other Blobs)

    /// Other Blobs this one must not walk through (id, floor position). Empty in the game (one Blob); tests / previews wire several brains together.
    var peers: () -> [(id: Int, pos: SIMD2<Float>)] = { [] }
    /// Yield rule: a Blob steers around every peer with a HIGHER id (lower ids give way); higher ids walk straight on.
    var steerID = 0
    /// Centre distance two Blobs keep.
    var peerGap: Float = 0.9
    /// Extra clearance beyond the footprint the route keeps from the tray / walls.
    var steerMargin: Float = 0.04
    var route: [SIMD2<Float>] = []              // intermediate waypoints (around an obstacle) before the real target
    var stallRoot = SIMD2<Float>(0, 0)
    var stallYaw: Float = 0
    var steerStall: Float = 0                   // seconds the walker has made no progress (tests / diagnostics)
    var steerStallSeconds: Float { steerStall }
    var steerRoute: [SIMD2<Float>] { route }

    /// The peers the steering sees. A Jelly perched on a seat (the hop up, the sit on top) is the furniture's business - the piece is the
    /// obstacle - not a body on the floor: a leg past the sofa must not wait on the one sitting on it.
    func steerPeers() -> [(id: Int, pos: SIMD2<Float>)] {
        // (the peers are the room's snapshot of this step: read once per step, not once per probe of the route planner - it asks hundreds of times)
        if peerCacheStep == stepCounter { return peerCache }
        let all = peers()
        let perched = socialOthers().filter { $0 !== self && $0.isPerched }.map(\.position)
        var r = perched.isEmpty ? all : all.filter { p in !perched.contains { simd_distance($0, p.pos) < 0.5 } }
        // a choreographed group treat (conga line, ring dance): the crew keep their spacing by the choreography, they do not steer round each other
        if let s = social, s.choreo, s.end == nil {
            let mates = s.members.filter { $0 !== self }.map(\.position)
            if !mates.isEmpty { r = r.filter { p in !mates.contains { simd_distance($0, p.pos) < 0.45 } } }
        }
        peerCache = r; peerCacheStep = stepCounter
        trackPeerVelocities(r)
        return r
    }
    /// The clock of this brain's own steps (s), the last sampled position of each WALKING peer, and his velocity (u/s) over the last ~0.3 s. A standing peer has none.
    /// The steering predicts where a walker will be (BlobBrain+Contact.swift: `lookAhead`) so two walkers curve round each other early instead of meeting.
    var peerClock: Float = 0
    /// (curved walk) `peerClock` of the last planned step that carried the root: a walk is 'moving' for 0.5 s after it.
    var lastTranslateClock: Float = -10
    var lastCurvedClock: Float = -10          // (log only: `peerClock` of the last curved step)
    var spotTurnClock: Float = -10          // (log only: `peerClock` of the last turn-on-the-spot step of a walk)
    var peerSample: [Int: (pos: SIMD2<Float>, t: Float)] = [:]
    var peerVel: [Int: SIMD2<Float>] = [:]
    private func trackPeerVelocities(_ all: [(id: Int, pos: SIMD2<Float>)]) {
        for p in all where p.id < Int.max / 4 {
            guard let s = peerSample[p.id] else { peerSample[p.id] = (p.pos, peerClock); peerVel[p.id] = .zero; continue }
            let el = peerClock - s.t
            if el >= 0.3 {
                peerVel[p.id] = el < 1.2 ? (p.pos - s.pos) / el : .zero          // (a stale sample - he was not looked at for a while - says nothing)
                peerSample[p.id] = (p.pos, peerClock)
            }
        }
    }
    /// The step counter (bumped at the top of every tick) and the peers cached for it.
    var stepCounter = 0
    var peerCacheStep = -1
    var peerCache: [(id: Int, pos: SIMD2<Float>)] = []
    /// Route plans this pick may still spend (a wander / goal pick tries dozens of candidates: only a few may need the planner; the rest must be a clear straight leg).
    var planBudget = 99
    /// Seconds until the walker may run the route planner again after it found no way round (it re-planned every frame while blocked).
    var planCool: Float = 0
    /// Consecutive searches that found no way round: the back-off grows (1 s, then 2 s) so a walker boxed in does not search all the time.
    var planFails = 0
    /// Floor probes (`intrusion` calls) so far; a route search stops at `planLimit` (the search budget) and keeps the best route found so far, if any.
    var probeCount = 0
    var planLimit = Int.max
    /// Probes one search may spend, and all searches of the room together per fixed step (the stage refills `stepProbeBudget` before every step; unlimited when nothing does, e.g. unit rigs).
    /// At ~1.5-2 us a probe, 3000 per step is about 5-6 ms of planning at most (a typical search needs 1500-2500, the old worst case 14500), however many Jelbies are blocked at once.
    nonisolated(unsafe) static var probesPerSearch = 3000          // (a search may use a whole step's budget when it is alone)
    static let probesPerStep = 3000
    nonisolated(unsafe) static var stepProbeBudget = Int.max / 2
    /// Diagnostics for the `[melon] planner` line: searches run, probes spent, searches cut short by their budget, searches skipped for the step's budget, most probes in one search.
    nonisolated(unsafe) static var planStats = (searches: 0, probes: 0, cut: 0, skipped: 0, maxProbes: 0)
    static func takePlanStats() -> String {
        let p = planStats; planStats = (0, 0, 0, 0, 0)
        return "\(p.searches) searches, \(p.probes) probes (max \(p.maxProbes) in one), \(p.cut) cut short, \(p.skipped) skipped by the step budget"
    }

    /// How deep (u) a floor point is inside something he must not stand in, with `margin` extra clearance (0 = free).
    func intrusion(_ p: SIMD2<Float>, margin: Float) -> Float {
        probeCount &+= 1
        let r = resolve(SIMD3(p.x, 0, p.y), footprint + margin)
        var d = simd_length(SIMD2(r.x, r.z) - p)
        for o in steerPeers() where o.id > steerID { d = max(d, socialGap(at: o.pos) + margin * 0.5 - simd_distance(o.pos, p)) }
        return max(d, 0)
    }

    /// The straight leg a -> b keeps its clearance (it may start inside the margin as long as it only leaves it, and end in it).
    func legClear(_ a: SIMD2<Float>, _ b: SIMD2<Float>, margin: Float, spacing: Float = 0.07) -> Bool {
        let probe = PerfProbe.begin(); defer { PerfProbe.end("legClear", probe) }
        let d = b - a, L = simd_length(d)
        if L < 1e-3 { return true }
        let n = max(2, Int(L / spacing)), a0 = intrusion(a, margin: margin)
        for i in 1...n {
            let t = Float(i) / Float(n), p = a + d * t
            if simd_length(b - p) < 0.3 { break }              // the end of the leg may sit in the margin (a stand next to the tray)
            if intrusion(p, margin: margin) > max(0.012, a0 + 0.004) { return false }
        }
        return true
    }

    /// Waypoints from `a` to `b` around whatever blocks the straight line (nil if no route within two corners).
    func planRoute(_ a: SIMD2<Float>, _ b: SIMD2<Float>, depth: Int) -> [SIMD2<Float>]? {
        let probe = depth == 2 ? PerfProbe.begin() : 0; defer { PerfProbe.end("planRoute", probe) }
        let m = steerMargin
        if depth == 2 {          // a new search: its own probe budget, and the room's per-step budget
            let start = probeCount
            planLimit = probeCount + min(Self.probesPerSearch, Self.stepProbeBudget)
            defer {
                let used = probeCount - start
                Self.stepProbeBudget -= used
                Self.planStats.searches += 1; Self.planStats.probes += used; Self.planStats.maxProbes = max(Self.planStats.maxProbes, used)
                if probeCount >= planLimit { Self.planStats.cut += 1 }
                planLimit = .max
            }
            return planRouteBody(a, b, depth: depth, m: m)
        }
        return planRouteBody(a, b, depth: depth, m: m)
    }

    private func planRouteBody(_ a: SIMD2<Float>, _ b: SIMD2<Float>, depth: Int, m: Float) -> [SIMD2<Float>]? {
        let sp: Float = 0.07
        if legClear(a, b, margin: m, spacing: sp) { return [] }
        guard depth > 0 else { return nil }
        let d = b - a, L = simd_length(d)
        let dir = d / max(L, 1e-4), perp = SIMD2(-dir.y, dir.x)
        // first blocked point along the line
        var pb = a + d * 0.5
        let n = max(2, Int(L / sp)), a0 = intrusion(a, margin: m)
        for i in 1...n { let p = a + d * (Float(i) / Float(n)); if intrusion(p, margin: m) > max(0.012, a0 + 0.004) { pb = p; break } }
        var best: (len: Float, pts: [SIMD2<Float>])?
        for side in [Float(1), -1] {
            if probeCount >= planLimit { break }
            // the nearest point sideways of the block that is free (a corner just clear of the obstacle), then a few wider ones
            var off0: Float = 0.02
            while off0 < 3.0 && probeCount < planLimit && intrusion(pb + perp * (off0 * side), margin: m) > 0.004 { off0 += 0.06 }          // (0.06 steps, was 0.02: the sideways scan was the bulk of the probes)
            guard off0 < 3.0, probeCount < planLimit else { continue }
            // (a fine set: beside the tray the floor he can use is a ~0.25 wide lane, and a coarse set can miss it from one start point while finding it from the next)
            for extra: Float in [0.015, 0.03, 0.05, 0.075, 0.1, 0.12, 0.15, 0.2, 0.25, 0.35, 0.5] {
                let c = pb + perp * ((off0 + extra) * side)
                if probeCount >= planLimit { break }
                if let bl = best?.len, simd_distance(a, c) + simd_distance(c, b) >= bl { continue }          // cannot beat the route already found: no probes spent on it
                guard intrusion(c, margin: m) < 0.01, legClear(a, c, margin: m, spacing: 0.1) else { continue }
                guard let rest = planRouteBody(c, b, depth: depth - 1, m: m) else { continue }
                var len = simd_distance(a, c), prev = c
                for q in rest { len += simd_distance(prev, q); prev = q }
                len += simd_distance(prev, b)
                if best == nil || len < best!.len { best = (len, [c] + rest) }
            }
        }
        return best?.pts
    }

    /// Where to walk next: the target itself, or the next waypoint of a route around the obstacle in the way (kept until reached: no jitter).
    func steerTarget(to target: SIMD2<Float>) -> SIMD2<Float>? {
        let probe = PerfProbe.begin(); defer { PerfProbe.end("steerTarget", probe) }
        let root = SIMD2(px, pz)
        heldByPeer = false
        // conga-treat-r1: the moving conga line walks its planned waypoints and nothing else. Its legs were planned on the floor rules and the crew are no obstacles to each other; the general steering (legClear against
        // the one standing / slow just ahead on the same line, a detour round him, the look-ahead) dropped a follower's waypoints, and it then walked straight to its last point across the inside of every turn,
        // through the leader's path (skin gap -9 ... -29 cm).
        if let s = social, s.kind == .congaLine, s.choreo, s.phase == 1, s.end == nil {
            while let w = route.first, simd_distance(root, w) < 0.2 { route.removeFirst() }          // (0.2, not 0.4: every cut corner shortens the gap between two followers by about as much)
            return route.first ?? target
        }
        if curveBody, route.count >= 1, case .walk(let tgt, _) = script {          // (curved walk: a waypoint the body has rounded - it is past it along the next leg - is passed, whatever the distance)
            let w = route[0], nx = route.count > 1 ? route[1] : tgt
            if simd_distance(root, w) < 1.0, simd_dot(root - w, nx - w) > 0 { route.removeFirst() }
        }
        if let w = route.first {
            if simd_distance(root, w) < 0.4 { route.removeFirst() }
            else if roomWaypointWait(root, w) { return nil }          // (the 11-15 room round, T5: nothing looked ahead on a waypoint leg; the one who gets there second stands a beat)
            else if let r = crowdWaypointLook(root, w) { return r }          // (move-crowd-r1 look: a walker on a waypoint leg looks ahead too, MoveCrowd.swift)
            else if legClear(root, w, margin: steerMargin) { return w }
            else { route = [] }
        }
        if let w = route.first { return w }
        switch lookAhead(root, target) {          // (curve round a Jelly early, give way to a crossing one: BlobBrain+Contact.swift)
        case .via(let w): route = [w]; return w
        case .wait: return nil
        case .clear: break
        }
        if legClear(root, target, margin: steerMargin) { return target }
        if planCool <= 0 {
            if Self.stepProbeBudget <= 0 { Self.planStats.skipped += 1; return nil }          // the room's planning budget for this step is spent: stand a step, search next step
            if let r = planRoute(root, target, depth: 2) { route = r; planFails = 0; return r.first ?? target }
            planCool = planFails == 0 ? 0.3 : 0.6          // (no way round: ask again soon, backing off once; the probe budget bounds the cost, a longer back-off left Jellies short of the front in testRoomCoveragePortrait)
            planFails += 1
        }
        // a narrow floor (a phone in portrait): no route clears everybody by the whole gap, but the leg may pass them by 0.8 of it (the steering floor of keepApart): go
        do {
            if softLegClear(root, target, r: peerGap * 0.8) { return target }
        }
        // no way around: if a Blob with a higher id is what is in the way, give way for a moment (the other one walks on), then carry on regardless
        // (a Blob that stands still in the way - the game marks those with a huge id - is waited for longer: it is asked to step aside)
        let standing = steerPeers().contains { $0.id >= Int.max / 4 }
        // Autonomous legs (a wander / run / social walk: no job, no voice command) do not wait for a Jelly that blocks them: after a beat they give the leg up
        // and pick another (`steerGiveUp`, read by the walk). A requested walk (come, the meal) keeps the long patience: the blocker is asked to step aside.
        let requested = job != nil || commanded || pending != nil
        let slideLeg = idleState.kind == .decorSlide && DecorField.shared.foot(idleState.decorUID)?.kind == .slide && idleState.slideStage < 0          // (the way round the park slide: it gives a standing friend 2 s, then the leg is given up and planned the other way round, BlobBrain+Decor.swift)
        var forced = false; if let w = slideFootForceTo, case .goTo(let p)? = job, p == w { forced = true }          // (park-slide-r4: off the slide's foot after his longest wait: on past the friend, as a requested walk did after its 6 s)
        // a LYING body on the leg cannot step aside: a requested walk (the Come here call) did not set off for the whole 6 s of the standing patience (2026-11-21, come-here-r4: the walker stood 2.5 s before anything else moved him)
        let sleeperOnly = Self.sleeperLegWait && requested && standing && !slideLeg && legBlockedOnlyBySleepers(root, target)
        let patience: Float = forced ? 0 : (sleeperOnly ? 0.3 : (requested ? (standing ? (slideLeg ? 2.0 : 6) : 0.7) : (standing ? 1.0 : 0.6)))
        if steerWait < patience, peerOnLeg(root, crowdHoldReach(root, target)) { heldByPeer = true; return nil }          // (move-crowd-r3: a café customer is held only by a body on the next 2.5 u of his leg, MoveCrowd.swift)
        if !requested || (slideLeg && standing), peerOnLeg(root, target) { heldByPeer = true; steerGiveUp = true; return nil }
        return target
    }

    var steerWait: Float = 0
    /// The standing bodies on the straight leg a -> b are all asleep (nobody there who could be asked to step aside). False when none is on the leg. `sleeperLegWait` off = the earlier 6 s patience.
    nonisolated(unsafe) static var sleeperLegWait = true
    func legBlockedOnlyBySleepers(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Bool {
        let others = steerPeers().filter { $0.id > steerID }
        guard !others.isEmpty else { return false }
        let brains = socialOthers().filter { $0 !== self }
        let d = b - a, n = max(2, Int(simd_length(d) / 0.1))
        var any = false
        for o in others {
            var near = false
            for i in 0...n { let p = a + d * (Float(i) / Float(n)); if simd_distance(o.pos, p) < socialGap(at: o.pos) { near = true; break } }
            guard near else { continue }
            any = true
            guard let br = brains.min(by: { simd_distance($0.position, o.pos) < simd_distance($1.position, o.pos) }), simd_distance(br.position, o.pos) < 0.5, br.isSleeping else { return false }
        }
        return any
    }
    /// park-slide-r4 (BlobBrain+SlideFoot.swift): the slide-foot walk he is on (its spot: a walk off the slide's foot, or a step-aside asked of him there), the spot he stands waiting
    /// to walk to (that walk was held by a friend on its leg) and since when (his `peerClock`). `heldByPeer`: this step's `steerTarget` held the walk for a friend on the leg.
    var slideFootWalkTo: SIMD2<Float>?
    var slideFootResume: SIMD2<Float>?
    var slideFootWaitSince: Float?
    var heldByPeer = false
    /// park-slide-r4: the walk off the slide's foot he takes after waiting his longest (`slideFootRetry`): `steerTarget` does not hold it for a friend on the leg.
    var slideFootForceTo: SIMD2<Float>?
    /// Seconds this walker has given way to a crossing walker (reset when nobody is in the way); at `ContactTuning.yieldMax` he goes round instead.
    var yieldT: Float = 0
    /// An autonomous walk found its way blocked for good (see `steerTarget`): the walk ends and a new goal is picked.
    var steerGiveUp = false
    /// Seconds an autonomous walk has made no root progress (turning on the spot included, up to a half turn): the stuck detector.
    var walkStallT: Float = 0
    var walkStallRoot = SIMD2<Float>(0, 0)
    /// How often the leg-level give-ups fired (tests / the soak report).
    var stuckRepicks = 0
    /// A wander goal is no closer than `peerGap` to any other Blob (always true without peers: a lone Blob picks exactly as before).
    func peerFree(_ p: SIMD2<Float>) -> Bool {
        let others = steerPeers()
        if others.isEmpty { return true }
        return !others.contains { simd_distance($0.pos, p) < peerGap }
    }
    /// A goal he can really get to: the straight leg is clear, or a route of at most two corners goes round whatever stands in it (a goal behind a
    /// standing Jelly in a narrow strip of floor is not a goal: he would wait there and give up).
    func reachable(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Bool {
        let probe = PerfProbe.begin(); defer { PerfProbe.end("reachable", probe) }
        if steerPeers().isEmpty { return true }
        if legClear(a, b, margin: steerMargin) { return true }
        guard planBudget > 0, Self.stepProbeBudget > 0 else { return false }
        planBudget -= 1
        return planRoute(a, b, depth: 2) != nil
    }
    /// A Blob with a higher id stands within the gap of the straight leg a -> b.
    func peerOnLeg(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Bool {
        let others = steerPeers().filter { $0.id > steerID }
        if others.isEmpty { return false }
        let d = b - a, n = max(2, Int(simd_length(d) / 0.1))
        for i in 0...n { let p = a + d * (Float(i) / Float(n)); if others.contains(where: { simd_distance($0.pos, p) < socialGap(at: $0.pos) }) { return true } }
        return false
    }

    /// Plan the next walking step toward `target`. Returns 0 = keep going, 1 = arrived, 2 = stuck. `intermediate`: a waypoint on a route, so no final stop.
    func planWalkStep(to targetIn: SIMD2<Float>, intermediate: Bool = false) -> Int {
        let root = SIMD2(px, pz)
        let target = (intermediate && curveBody) ? curveAim(root, targetIn) : targetIn
        let aimSub = target != targetIn          // (curved walk: a routed walk aims at a point ahead on its route, so the corner is rounded)
        let d = target - root
        let D = simd_length(d)
        let hd = D > 1e-4 ? atan2f(d.x, d.y) : yaw
        let err = wrapAngle(hd - yaw)
        let m = turnRate * amplitude.clamped(0.5, 1) * feet.stepTime
        let u = D > 1e-4 ? d / D : SIMD2<Float>(sinf(yaw), cosf(yaw))
        let stance = 1 - nextSwing
        let s = simd_dot(feet.pos[stance] - (root + rotXZ(geom.off[stance], yaw)), u)    // how far the stance foot leads
        let exact = !intermediate && social != nil && ContactTouchMemory.exact.contains(steerID)          // (a stance walk: the destination is the touch spot, 1 cm)
        if D < (exact ? 0.01 : 0.06) && abs(s) < 0.08 && !intermediate { return 1 }
        if scriptT > 14 + D / 0.25 { MoveLog.note(.pinned, who: steerID, at: position, extra: "walkTimeout"); return 1 }          // (MoveLog: a walk that timed out)
        if stuckT > 1.5 { MoveLog.note(.pinned, who: steerID, at: position, extra: "stuckT"); return 2 }
        // A stance walk that ends in a posture other than 'facing the partner' (side by side, facing the camera) turns into it during the last steps - an arc into the pose - so nobody squares up in place at contact
        // (the turn on the spot at touching range sweeps the wide axis through the partner, and the wall / the parting retreat pushes the pair apart again).
        var errF: Float = 0, finalTurn = false
        if let fy = (exact ? ContactTouchMemory.finalYaw[steerID] : nil) ?? mealFinalYaw {          // (a stance walk, or a meal's walk to his stand: the turn into the place's yaw is made on the way; a routed walk counts the rest of its route, so its LAST legs blend the yaw too)
            errF = wrapAngle(fy - yaw)
            // meal-walk-r1: the arc into the place's yaw only when the place's facing is close to the way he is going (no walking backwards / sideways while the body turns to the tray); otherwise he faces his way, walks straight, and turns at the stand (`.dineTurn`)
            if !exact, abs(wrapAngle(fy - hd)) > Self.mealArcMax || abs(err) > Self.mealArcMax { errF = 0; mealArcOff = true } else { mealArcOff = false }
            let n = (abs(errF) / max(m, 0.1)).rounded(.up)
            var rest = D
            if intermediate, exact == false, case .walk(let tgt, _) = script { var prev = target; for w in route.dropFirst() { rest += simd_distance(prev, w); prev = w }; rest += simd_distance(prev, tgt) }
            finalTurn = rest <= (n + ContactTuning.finalTurnExtra) * stride * runStrideMul * amplitude.clamped(0.6, 1)
            if mealArcOff { finalTurn = false }
        }
        // CURVED WALK (BlobBrain+CurvedWalk.swift): a body that is already walking and is re-aimed by 0.5 ... 2.4 rad (a route's corner, a new aim) bends into the new direction at the gait's own turn per step, when the turn lands on free floor
        var bend: (u: SIMD2<Float>, dy: Float)?
        if abs(err) > 0.5, !finalTurn, !exact, abs(err) <= ((aimSub || !intermediate) ? Self.curveMaxErr : 1.2), D > 0.4, !(D < 0.6 && abs(err) > 1.2), curveBody { bend = curvedBend(root, err, dist: D) }
        let arc = bend != nil || (abs(err) <= (mealFinalYaw != nil ? 0.5 : 1.2) && D > 0.4 && !intermediate) || finalTurn          // (meal-walk-r1: a meal walk turns to its way first, then walks straight)         // turn while moving: a short arc into the new direction
        if abs(err) > 0.5 && !arc {                        // not facing the target yet: turn on the spot first
            spotTurnClock = peerClock
            if EmoteSpot.logOn, peerClock - lastTranslateClock < 0.5 { curveLogTurn(err: err, D: D, intermediate: intermediate, exact: exact) }
            lastTranslateClock = -10          // (a turn on the spot is a stop: the walk that follows starts from a stand)
            let tp = turnPlan(err: err, idle: false)
            startStep(dyaw: tp.dyaw, peak: turnLift * amplitude, rate: stepRate * runRateMul * locoRateMul * tp.rate)
            return 0
        }
        turnHopW = 0
        let arcK: Float = (abs(err) > 0.5 && !finalTurn) ? 0.6 : 1
        let L = stride * runStrideMul * amplitude.clamped(0.6, 1) * arcK
        var a: Float, r: Float
        let uS = bend?.u ?? u          // (a curved step travels along the heading it turns through, not straight at the target)
        let sS = bend != nil ? simd_dot(feet.pos[stance] - (root + rotXZ(geom.off[stance], yaw)), uS) : s
        if bend == nil && !intermediate && (abs(D - s) < 0.06 || D < s) { a = exact ? min(D, max(0, s) + 0.06) : max(0, s); r = 0; walkFinal = true }    // final step: root over the stance foot, feet land square
        else if bend != nil || D > s + 1.1 * L || intermediate { r = 0.5 * L; a = sS + r }                        // regular step: lands half a step ahead
        else { r = min(0.6 * L, max(0.06, D / 3)); a = max(0, D - r) }            // two-step finish, the second one is final
        var rootD = uS * a
        let cand = root + rootD
        // THE FINAL STEP OF A STANCE WALK lands on the spot the stance decided (the touch distance for the posture the pair ENDS in). The room's peer wall measures the partner at the walker's CURRENT, mid-turn
        // outline (80 deg off the final yaw: 10 cm wider than the pose he lands in) and used to cut the step 9 cm short, which the lean then closed (stop-turn-lean). So this one planning call does not see the partner.
        stanceStepFree = exact && (walkFinal || D < ContactTuning.wallExemptDistance)
        let pRV = PerfProbe.begin(); let rv = resolve(SIMD3(cand.x, 0, cand.y), footprint); PerfProbe.end("rs.resolve", pRV)
        stanceStepFree = false
        let got = SIMD2(rv.x, rv.z) - root
        if MoveLog.on, simd_distance(SIMD2(rv.x, rv.z), cand) > 0.01 {
            MoveLog.note(.push, who: steerID, at: root)
            if EmoteSpot.logOn {          // (soccer-room-r1 log only: which body, which moment, what pushed it)
                let pe = steerPeers().map { (id: $0.id, d: simd_distance($0.pos, cand)) }.min { $0.d < $1.d }
                NSLog("[push] sess=%d t=%.1f id=%d at=(%.2f,%.2f) moved=%.2f nearestPeer=%d d=%.2f order=%@ st=%d script=%@ idle=%@ target=(%.2f,%.2f)", mix.sess ? 1 : 0, variety.now, steerID, root.x, root.y, simd_distance(SIMD2(rv.x, rv.z), cand), pe?.id ?? -1, pe?.d ?? -1, String(describing: mix.order.kind), mix.order.state, String(describing: script).prefix(14) as CVarArg, String(describing: idleState.kind) as CVarArg, target.x, target.y)
                curveLogPush(got: SIMD2(rv.x, rv.z), cand: cand, curved: bend != nil || aimSub)          // (curved-walk-r1 log: which pushes came on a curved step)
            }
        }          // (MoveLog: the floor rules / the peer spring moved the planned step by more than 1 cm)
        if a > 0.01 { stuckT = simd_length(got) < 0.3 * a ? stuckT + feet.stepTime : max(0, stuckT - feet.stepTime) }
        rootD = got
        let wm = finalTurn ? max(-m, min(m, errF)) : (bend?.dy ?? (abs(err) > 0.5 ? turnPlan(err: err, idle: false).dyaw : max(-m, min(m, err))))
        // the last stride of a stance walk is an unhurried one (people brake into a hug): the soft body keeps the walk's momentum for a few centimetres past the root when the root stops at once
        let brake: Float = (exact && walkFinal) ? ContactTuning.finalStepRate(sideBySide: contactSideFinal) : 1
        if a > 0.01, !walkFinal { lastTranslateClock = peerClock }
        if bend != nil || aimSub { Self.curveCounts[0] += 1; lastCurvedClock = peerClock }
        if EmoteSpot.logOn, bend != nil || aimSub { curveLogStep(err: err, D: D, intermediate: intermediate, dy: wm, bend: bend != nil, travel: rootD) }
        startStep(rootD: rootD, dyaw: wm, reach: uS * r, peak: stepLift * amplitude, rate: stepRate * runRateMul * locoRateMul * brake)
        return 0
    }

    func runScript(_ sim: SoftBody, _ skinner: Skinner, _ dt: Float) {
        let rs0 = PerfProbe.begin(); let rsKind = rs0 != 0 ? scriptKindName : ""; defer { if rs0 != 0 { PerfProbe.end("rs.kind." + rsKind, rs0) } }
        scriptT += dt
        let pIU = PerfProbe.begin(); idleUpdateRun(dt); PerfProbe.end("rs.idleUpdateRun", pIU)
        switch job { case .some(.dine), .some(.sip): skinner.browCounterOn = true; default: break }        // the brows are ready before he leans
        mouthOpen = 0
        roll = 0; pitch = 0; squash = 1; lift = 0; twist = 0
        armWalkWant = 0
        pivotSide = nil; pivotNominal = false; nubTarget = 0
        feetDrive = true
        let pAG = PerfProbe.begin(); advanceGait(dt); PerfProbe.end("rs.advanceGait", pAG)
        var goal: Float = -attentionPitch * amplitude
        switch script {
        case .walk: goal = facePlayerWhenIdle ? -1.0 * attentionPitch * amplitude : 0      // keep the tip-back toward the camera
        case .spin, .eat: goal = 0
        case .idle: if idleState.kind == .stumble { goal = 0 }       // the lurch pitches him forward from upright, not from the tip-back toward the camera
        default: break
        }
        let dp = goal - pitchBase
        pitchBase += max(-1.2 * dt, min(1.2 * dt, dp))
        switch script {
        case .hopPlay, .flipPlay:
            break

        case .none:
            if facePlayerWhenIdle || socialBook.hold || (reserved && mealFaceYaw != nil) {          // (the meal's calm wait squares him up whatever the face-the-player setting)
                poseOn = true; ensureFeet(sim)
                let calm = reserved ? mealFaceYaw : nil          // (the meal's calm wait faces his own place, not the camera)
                _ = turnSteps(goal: socialBook.hold ? (socialBook.faceYaw ?? yaw) : (calm ?? faceCameraYaw()), tol: socialBook.hold ? 0.06 : (calm != nil ? 0.05 : 0.12))
                gaitPose(sway: 0.6 * waddleRoll, bob: 0.03, rock: 0.5)
            }

        case .walk(let target, let then):
            poseOn = true; let pE = PerfProbe.begin(); ensureFeet(sim); PerfProbe.end("rs.ensureFeet", pE)
            if simd_distance(SIMD2(px, pz), stallRoot) > 0.04 || abs(wrapAngle(yaw - stallYaw)) > 0.05 { stallRoot = SIMD2(px, pz); stallYaw = yaw; steerStall = 0 } else { steerStall += dt }
            if scriptT <= dt * 1.5 { walkStallRoot = SIMD2(px, pz); walkStallT = 0; steerWait = 0; steerGiveUp = false; flourishLegStart(target: target) }       // a new leg starts clean (and rolls its flourish)
            // stuck detector: an autonomous walk whose root has not moved 0.12 u in 3 s (a half turn on the spot takes ~1.7 s) is dropped and re-picked
            if simd_distance(SIMD2(px, pz), walkStallRoot) > 0.12 { walkStallRoot = SIMD2(px, pz); walkStallT = 0 } else { walkStallT += dt }
            if walkStallT > 3.0, job == nil, !commanded, pending == nil {
                walkStallT = 0; stuckRepicks += 1; MoveLog.note(.pinned, who: steerID, at: position, extra: "stall3sRepick")
                step(after: .none, sim, giveUp: true); restTimer = 0.25
                return
            }
            // a requested walk (come, the meal, a stand at a piece) that has made no progress for 3 s plans its route afresh (round whatever blocks it)
            // (move-crowd-r1: while a PEER holds the leg (`heldByPeer`) the re-plan keeps `steerWait`: resetting it every 3 s meant the 6 s standing patience of `steerTarget` never ran out and the walker
            //  stood forever beside a body inside the leg's margin; now the patience ends and the walk goes on, the stander asked aside by makeRoom / the spring. `-MoveCrowd 0` = the old reset.)
            if walkStallT > 3.0, job != nil || commanded { walkStallT = 0; route = []; if !(MoveCrowd.on && heldByPeer && crowdStandOffKeep) { steerWait = 0 }; steerGiveUp = false; stuckT = 0; stuckRepicks += 1; if StallLedger.on { StallLedger.event(.replan, who: steerID, why: "stall3sRequested") } }
            if !feet.active {
                if walkFinal { walkFinal = false; step(after: then, sim); return }
                let pF = PerfProbe.begin(); let fl = flourishMaybe(sim, skinner, target: target); PerfProbe.end("rs.flourishMaybe", pF)
                if fl { return }          // (between two steps: a skip, a hop, a spin, a look; the walk resumes after)
                let pS = PerfProbe.begin(); let effOpt = steerTarget(to: target); PerfProbe.end("rs.steerTarget", pS)
                if board != nil { publishToBoard(pos: position) }          // (the walk-board: once per step, after the route is settled; nothing reads it)
                guard let eff = effOpt else {
                    steerWait += dt; gaitPose(sway: waddleRoll, bob: 0.12); if Self.walkPolish != 0 { walkPolishPose(amplitude) }; armWalkWant = 1
                    if steerGiveUp { steerGiveUp = false; steerWait = 0; stuckRepicks += 1; MoveLog.note(.pinned, who: steerID, at: position, extra: "steerGiveUp"); step(after: .none, sim, giveUp: true); restTimer = 0.25 }
                    else if steerWait > 0.25, heldByPeer, slideFootHoldStands { steerWait = 0; slideFootStand(sim) }          // (park-slide-r4: held on the slide's foot, he stands and waits: no walk on the spot)
                    return
                }
                steerWait = max(0, steerWait - dt)
                let inter = eff != target
                let pW = PerfProbe.begin(); let pw = planWalkStep(to: eff, intermediate: inter); PerfProbe.end("rs.planWalkStep", pW)
                switch pw {
                case 1: if inter { route.removeFirst() } else { step(after: then, sim); return }
                case 2: step(after: .none, sim, giveUp: true); return
                default: break
                }
            }
            gaitPose(sway: waddleRoll, bob: 0.12)
            if Self.walkPolish != 0 { walkPolishPose(amplitude) }          // (walk-polish-r1: pose-only, off at level 0)
            armWalkWant = 1

        case .turn(let to, let then):
            poseOn = true; ensureFeet(sim)
            // squaring up to the tray is exact: the last turn step is sized to the remaining angle, so he never settles up to 0.05 rad off (the lean's brow
            // slant and the arm reach to the tray both read that residual); every other turn keeps the loose tolerance
            var tol: Float = 0.05
            if case .dineGo = then { tol = 0.004 }
            let turning = turnSteps(goal: to, tol: tol)
            gaitPose(sway: 0.6 * waddleRoll, bob: 0.03, rock: 0.5)
            armWalkWant = turning ? 0.5 : 0
            if !turning && !feet.active { step(after: then, sim) }

        case .look(let i, let t, let base):
            poseOn = true; ensureFeet(sim)
            let seq: [Float] = [0.7, -0.7, 0.0]
            let turning = turnSteps(goal: base + seq[i], tol: 0.06)
            gaitPose(sway: 0.6 * waddleRoll, bob: 0.03, rock: 0.5)
            if !turning && !feet.active {
                let nt = t + dt
                if nt > (i == 2 ? 0.3 : 0.7) {
                    if i == 2 { finishScript(sim, after: false) } else { script = .look(index: i + 1, t: 0, base: base) }
                } else { script = .look(index: i, t: nt, base: base) }
            } else { script = .look(index: i, t: 0, base: base) }

        case .stepInPlace(let t, let dur):
            poseOn = true; ensureFeet(sim)
            if danceDrive != nil { danceTick(); script = .stepInPlace(t: t + dt, dur: dur); return }          // (the dance round: the stage starts every step on its beat)
            if t < dur && !feet.active {
                startStep(peak: (t < 0.01 ? 0.05 : 0.04) * amplitude, rate: 2.0, swingFrac: 0.8, inPlace: true)
            }
            gaitPose(sway: 0.04, bob: 0.02, rock: 0.3)
            script = .stepInPlace(t: t + dt, dur: dur)
            if t >= dur && !feet.active { finishScript(sim, after: false) }

        case .spin(let t):
            poseOn = true
            feetDrive = false; feetInit = false; feet.reset(); stepLive = false
            let rate: Float = spinRate
            // (ears-dance-r5: `spinExact` turns exactly one full turn in 2 pi / rate and ends at once, so the Music Ears spin lands on its beat and faces front; off = the play spin as it was)
            let total: Float = spinExact && spinTurn > 0 ? spinTurn : 2 * .pi, dur = total / rate
            if spinExact && spinTurn > 0 {          // (ears-turn3-r1: a pivot of `spinTurn` radians, eased in and out, exactly that far)
                func ease(_ x: Float) -> Float { let c = min(1, max(0, x)); return c * c * (3 - 2 * c) }
                yaw = wrapAngle(yaw + total * (ease((t + dt) / dur) - ease(t / dur)))
            } else if !spinExact || t < dur { yaw = wrapAngle(yaw + (spinExact ? min(rate * dt, max(0, 2 * .pi - rate * t)) : rate * dt)) }          // (ears-dance3-r1: the exact spin's last step is clamped, so it turns exactly 2 pi, not up to one tick more)
            let u = min(1, t / dur)
            squash = 1 - 0.05 * sinf(.pi * u) ; lift = 0
            script = .spin(t: t + dt)
            if t > dur + (spinExact ? 0 : 0.1) { finishScript(sim, after: false) }

        case .wave(let t, let side, let then):
            poseOn = true
            if armBuilding { ensureFeet(sim); return }          // keyframes still being precomputed: stand and wait
            ensureFeet(sim)
            if armCapsuleOut || armLift != 0 { armLift = 0; armLiftV = 0; armHold = 0; return }       // swap the walking arm capsules out first (0.12 s)
            if !armActive { armSide = side; beginWave(sim, side: side) }
            script = .wave(t: t + dt, side: side, then: then)
            // lean away from the arm, pivoting on the far foot (it stays planted); the arm-side foot lifts in `driveLimbs`
            pivotSide = side > 0 ? 0 : 1
            roll = Float(side) * waveRoll * (plantedWave ? plantedWaveRollScale : 1) * amplitude * WaveScript.lean(at: t)
            skinner.setEyeOpenness(WaveScript.eyesShut(at: t) ? 0 : 1)
            if t >= WaveScript.duration {
                skinner.setEyeOpenness(1)
                endWave(sim)
                pivotSide = nil
                step(after: then, sim)
            }

        case .dine:
            let p = PerfProbe.begin(); defer { PerfProbe.end("rs.runDine", p) }
            runDine(sim, skinner, dt)

        case .idle:
            let p = PerfProbe.begin(); defer { PerfProbe.end("rs.runIdle", p) }
            runIdle(sim, skinner, dt)

        case .race:
            let p = PerfProbe.begin(); defer { PerfProbe.end("rs.raceRun", p) }
            raceRun(sim, dt)

        case .eat(let t, let bowl, let dur, let drink):
            poseOn = true; ensureFeet(sim)
            let down = smooth01(t / 0.5) * (1 - smooth01((t - (dur - 0.5)) / 0.5))
            pitch = 0.2 * down * amplitude
            let rhythm = sinf(2 * .pi * (drink ? 2.2 : 2.8) * t)
            squash = 1 - 0.05 * down * (0.5 + 0.5 * rhythm)
            // eyes stay open, with a quick happy squint now and then
            let pulse = max(0, sinf(2 * .pi * t / 1.25 - 1.2)) > 0.93 ? Float(1) : 0
            skinner.setEyeOpenness(1 - 0.7 * down * pulse)
            // chomp (eat: 2.8 Hz, 0.25...1) or quick lapping (drink: 4 Hz, 0.2...0.6), eased in and out with the lean
            let m = 0.5 + 0.5 * sinf(2 * .pi * (drink ? 4.0 : 2.8) * t)
            mouthOpen = down * (drink ? 0.2 + 0.4 * m : 0.25 + 0.75 * m)
            script = .eat(t: t + dt, bowl: bowl, dur: dur, drink: drink)
            _ = bowl
            if t >= dur { skinner.setEyeOpenness(1); mouthOpen = 0; finishScript(sim, after: true) }
        }
    }

    /// The picker built under the opening story keeps its hello wave back until the picker is seen (ShowcaseStage `holdGreeting`, AdoptionCenter): the wave that would have played is remembered.
    var holdWave = false, wavePending = false
    func playHeldWave() {
        holdWave = false
        guard wavePending else { return }
        wavePending = false
        guard case .none = script, idleState.kind == nil else { return }
        scriptT = 0; armSide = rand() < 0.5 ? -1 : 1
        script = .wave(t: 0, side: armSide, then: .none)
    }

    func step(after: After, _ sim: SoftBody, giveUp: Bool = false) {
        scriptT = 0
        if giveUp { job = nil; script = .none; restTimer = 1; return }
        switch after {
        case .none: finishScript(sim, after: true)
        case .faceCamera:
            if isCome { script = .turn(to: faceCameraYaw(), then: .wave) }
            else { script = .turn(to: faceCameraYaw(), then: .none) }
        case .wave:
            if holdWave { wavePending = true; finishScript(sim, after: true); return }          // (the picker under the opening story: the hello waits for the reveal, `playHeldWave`)
            armSide = rand() < 0.5 ? -1 : 1
            if UserDefaults.standard.object(forKey: "BlobWaveSide") != nil { armSide = UserDefaults.standard.integer(forKey: "BlobWaveSide") == 0 ? -1 : 1 }   // capture aid: -BlobWaveSide 0 = left (-1), 1 = right (+1)
            script = .wave(t: 0, side: armSide, then: .none)
        case .face(let p):
            script = .turn(to: atan2f(p.x - px, p.y - pz), then: .none)
        case .eat(let bowl, let drink):
            let face = atan2f(bowl.x - px, bowl.y - pz)
            script = .turn(to: face, then: .doEat(bowl, drink))
        case .doEat(let bowl, let drink):
            script = .eat(t: 0, bowl: bowl, dur: drink ? 3.2 : 3.0, drink: drink)
        case .dineTurn(let place):
            mealFinalYaw = nil
            script = .turn(to: place.yaw, then: .dineGo)
        case .dineGo:
            // meal-reach: the stepped turn on his stand can leave him 0.1-0.2 off it (the left end diner once stopped 0.155 farther from the tray than his stand, out of the nub's reach): one short corrective
            // walk to the stand that ends facing the place yaw (no turn left to move him again), then the lean
            if GameCare.mealReach, dine.mode == .finger, !dine.stepped, simd_distance(SIMD2(px, pz), dine.place.stand) > 0.08 {
                dine.stepped = true; mealFinalYaw = dine.place.yaw
                script = .walk(target: fixed(dine.place.stand), then: .dineTurn(dine.place)); activity = .walking
                return
            }
            dine.phase = .lean; dine.t = 0; dine.k = 0; dine.armS = 0; dine.entered = false
            script = .dine
        }
    }
    var isCome: Bool { if case .some(.come) = job { return true }; return false }
    /// The script is still the walk itself (not the turn / wave / stand that follows it).
    var isWalkScript: Bool { if case .walk = script { return true }; return false }

    // MARK: pose

    func drivePose(_ sim: SoftBody, _ dt: Float) {
        if chat.active { chat.tick(dt); if chat.armW > 0.3 { armWalkWant = max(armWalkWant, 1) }; if chat.mouthNow > 0 { mouthOpen = max(mouthOpen, chat.mouthNow) } }          // (cafe-talk-r1)
        if poseOn { poseW = min(1, poseW + dt / 0.25) } else { poseW = max(0, poseW - dt / 0.3) }
        guard poseW > 0 else { if sim.attractor.strength > 0 && !gait.isBusy { sim.attractor.strength = 0 }; return }
        // pitch outermost, roll innermost: rolling no longer turns the face (pitch * roll coupling was -3.9 deg in the game)
        let q = yawQuat(yaw + twist + chat.twist) * simd_quatf(angle: pitch + pitchBase + touchPitch + socialBook.pitch + ears.pitch + storm.pitch + chat.pitch, axis: SIMD3(1, 0, 0)) * simd_quatf(angle: roll + touchRoll + socialBook.roll + expr.roll + ears.roll + storm.roll + chat.roll, axis: SIMD3(0, 0, 1))
        sim.attractor.rotation = q
        var sq = squash * touchSquash * socialBook.squash * ears.squash * storm.squash
        if Self.walkEndSettle { sq = walkEndSquash(sq, dt) }          // (move-crowd-r2: the stand's squash eased in after a walk, BlobBrain+WalkEnd.swift)
        sim.attractor.squash = sq
        if geom.valid {
            // pivot on his feet: the middle of both soles (or one foot, for the wave's lean) stays on the floor at its world spot
            var m: SIMD3<Float>, w: SIMD2<Float>
            if let ps = pivotSide, feetInit {
                m = geom.contact[ps]; w = pivotNominal ? SIMD2(px, pz) + rotXZ(geom.off[ps], yaw) : feet.pos[ps]
                if !pivotNominal {
                    // the wave's lean pivots on the OUTER edge of the far foot's sole (the edge he leans onto), so a 20+ deg lean never pushes the
                    // lower sole corner into the floor and collapses the slab under it
                    let dx: Float = (ps == 0 ? -1 : 1) * pivotEdge
                    m.x += dx; w += rotXZ(SIMD2(dx, 0), yaw)
                }
            }
            else { m = geom.mid; w = SIMD2(px, pz) + rotXZ(geom.midOff, yaw) }
            var a = sim.pivotAnchor(rotation: q, squash: sq, pivot: m, world: SIMD3(w.x, sim.floorY + m.y, w.y))
            a.y += lift
            if Self.walkEndSettle { a = walkEndAnchor(a) }          // (move-crowd-r2: the pivot moves from the stance foot to both feet without a jump)
            sim.attractor.anchor = a
        } else {
            sim.attractor.anchor = SIMD3(px, sim.groundedAnchorY(rotation: q, squash: sq) + lift, pz)
        }
        // (a quick bend: during a food dine's lean / grab / straighten ONLY the attractor is 2.5x stiffer so the body follows the pose within ~0.05 s; it blends back to the locked jelly firmness over ~0.15 s in the chew,
        // and nothing else (idle, walk, sleep, play, ...) sees any change: `poseStiffNow` is 1 outside a dine)
        var stiffTarget: Float = 1
        if case .dine = script, dine.mode == .finger, Self.quick, dine.phase == .lean || dine.phase == .grab || dine.phase == .straighten { stiffTarget = Self.quickStiff }
        poseStiffNow += (stiffTarget - poseStiffNow) * min(1, dt * (stiffTarget > poseStiffNow ? 60 : 8))
        if abs(poseStiffNow - 1) < 0.01 { poseStiffNow = 1 }
        let stiff = poseStiffNow
        sim.attractor.strength = kPose * stiff * smooth01(poseW)
    }

    // MARK: limbs

    func beginWave(_ sim: SoftBody, side: Int) {
        armActive = true; armT = 0; armBlend = 0; armPathName = ArmPath.wave.name
    }

    func endWave(_ sim: SoftBody) {
        if armCostN > 0 {
            NSLog("%@", String(format: "[melon] wave arm runtime: %.1f us per sim step (evaluate + hand-off), %d steps", armCostSum / Double(armCostN) * 1e6, armCostN))
            armCostSum = 0; armCostN = 0
        }
        armActive = false; waveFootOff = false
        sim.targets.removeAll()
        sim.restoreStiffness()
        clearSkinOverride()
    }

    func clearSkinOverride() {
        skinnerRef?.clearOverride()
    }
    weak var skinnerRef: Skinner?
    /// The body this brain drives (set each tick): a lying neighbour's fitted egg for the snuggle (BlobBrain+LieClear).
    weak var simRef: SoftBody?
    /// Teddy's ears + pom as body vertices (TeddyBean): what the feature layer (hat rule, pop, follow-through) wants; driveLimbs hands it to the skinner.
    var antennaBody = false, antennaScale: Float = 1, antennaLift: Float = 0          // the green Jelmiko's antennas (FeatureSet.tick feeds them, driveLimbs copies them onto the skinner)
    var teddyBody = false, teddyEarScale: Float = 1, teddyPomScale: Float = 1, teddySway = SIMD2<Float>.zero

    // MARK: foot beans

    /// Test / tool access: make sure the geometry and the retract set exist (needs the skinner for the embedding).
    func prepareBeans(_ sim: SoftBody, _ skinner: Skinner) {
        if !geom.valid { geom = FootGeom(sim: sim) }
        if !footSkin.valid && geom.valid && !renderRest.isEmpty { footSkin = FootSkin(renderRest: renderRest, skinner: skinner, footParticles: geom.particles) }
        if skinner.beanFirst.isEmpty && beanFirstIdx.count == 2 { skinner.beanFirst = beanFirstIdx }
        skinner.guardExtra = shoesWorn ? 0.012 : 0
        if !skinner.guardReady && !renderRest.isEmpty && bodyIndexLimit > 0 { skinner.configureBeanGuard(rest: renderRest, index: renderIndex, limit: bodyIndexLimit) }
        if !retractReady && footSkin.valid {
            // the embedded foot (slab + fillet ring) retracts onto the FOOTLESS egg, sunk 1 cm so the egg skin hides it: rest-space delta per vertex
            // weighted by its distance to the foot ellipsoid (1 on / in the foot, smooth to 0 across the fillet band)
            var vs: [Int32] = [], ds: [SIMD3<Float>] = [], ws: [Float] = [], sd: [Int8] = []
            for s in 0..<2 {
                for (i, v) in footSkin.verts[s].enumerated() {
                    // never the walking arm capsules / foot beans themselves (they sit in the render mesh too, hidden inside the belly)
                    if beanFirstIdx.count == 2, armFirstIdx.count == 2, (0..<2).contains(where: { Int(v) >= armFirstIdx[$0] && Int(v) < beanFirstIdx[$0] + FootBean.vertexCount }) { continue }
                    let f = footSkin.sdf[s][i]
                    if f >= Self.retractBand && i >= footSkin.coreCount[s] { continue }
                    let r = footSkin.rest[s][i]
                    // the embedded foot's own vertices (the slab skin) always retract fully; the belly skin around it fades with its distance to the foot
                    let w = (f <= 0 || i < footSkin.coreCount[s]) ? Float(1) : 1 - smooth01(f / Self.retractBand)
                    // along the segment from the vertex to a point deep inside the egg, to where the egg's signed distance is -retractSink
                    // (bisection: robust at the rim where the egg's sdf has a ridge, unlike Newton)
                    let q = SIMD3<Double>(Double(abs(r.x)), Double(r.y), Double(r.z))
                    let P = SIMD3<Double>(q.x * 0.35, 0.40, q.z * 0.2)
                    var t = q
                    if BobForm.bodySDF(q) > -Self.retractSink {
                        var lo = 0.0, hi = 1.0
                        for _ in 0..<28 {
                            let m = (lo + hi) / 2
                            if BobForm.bodySDF(q + (P - q) * m) > -Self.retractSink { lo = m } else { hi = m }
                        }
                        t = q + (P - q) * hi
                    }
                    let sx: Float = r.x < 0 ? -1 : 1
                    vs.append(v); ds.append(SIMD3<Float>(sx * Float(t.x) - r.x, Float(t.y) - r.y, Float(t.z) - r.z)); ws.append(w); sd.append(i < footSkin.coreCount[s] ? Int8(s) : -1)
                }
            }
            skinner.retractVertices = vs; skinner.retractRest = ds; skinner.retractWeight = ws; skinner.retractSide = sd
            retractReady = true
        }
    }
    /// 2026-10-31 (one piece): the belly skin under the foot retracted over a 10 cm band = a dent ring around every foot; now full weight only in / at the foot outline, fading over 3 cm (the collar fills the rest).
    nonisolated(unsafe) static var retractBand: Float = 0.03
    /// Sunk 2.5 cm under the footless egg (a 6 mm trial made the skin and the hidden sheet fight: a saw-toothed edge round the foot in the proof captures). The pit this leaves where a lifted foot is not (hop, toe end) is the pre-existing look; OnePieceInvariantTests reports it as `dent`.
    nonisolated(unsafe) static var retractSink: Double = 0.025
    /// The one-time foot set-up (FootGeom, FootSkin, the retract table with its 28-step bisections, the bean guard) that the first walking tick used to do in the middle of play:
    /// 5-6 ms on the Mac, 30-50 ms on the phone, once per Jelbie. The stage calls this for one brain per fixed step from the moment its mesh is attached.
    var feetWarm = false
    func warmFeet(_ sim: SoftBody, _ skinner: Skinner) {
        guard !feetWarm, hasRenderMesh, !renderRest.isEmpty else { return }
        feetWarm = true
        prepareBeans(sim, skinner)
        prepareArms(skinner)          // the arm retract table (a Newton solve per nub vertex) + collar: also built at the first walk otherwise
    }

    /// Body-rigid world position of rest point `r` (the attractor's pose: the position an undisturbed embedded foot would have).
    @inline(__always) private func bodyRigid(_ sim: SoftBody, _ r: SIMD3<Float>) -> SIMD3<Float> {
        let att = sim.attractor
        let sya = att.squash, sxza = 1 / sya.squareRoot(), o = r - sim.restCentroid
        return att.anchor + simd_float3x3(att.rotation) * SIMD3(o.x * sxza, o.y * sya, o.z * sxza)
    }

    /// World point -> rest coordinates under the body-rigid pose (inverse of `bodyRigid`).
    func toRest(_ sim: SoftBody, _ p: SIMD3<Float>) -> SIMD3<Float> {
        let att = sim.attractor, sya = att.squash, sxza = 1 / sya.squareRoot()
        let o = simd_float3x3(att.rotation).transpose * (p - att.anchor)
        return sim.restCentroid + SIMD3(o.x / sxza, o.y / sya, o.z / sxza)
    }

    /// ALWAYS ATTACHED: the bean point nearest the body centre must stay inside the body (sdf < -attachDepth in the body frame). If the swing
    /// path would let the bean leave him, the whole bean is moved along the egg's inward gradient (up / in toward the belly) just enough.
    static let attachDepth: Float = 0.04
    /// 2026-11-01 (feet at the source): the skin's LEASH (Skinner.applyBeanJoin) judges the piece by its TOP (the pole and the two neck rings), not by its vertex nearest the body centre. A foot planted well in front of / beside a low or tilted
    /// body (sit, sway, a decor seat, the slide) has that nearest vertex 4 cm inside while the top is 7-12 cm OUTSIDE, so the leash yanked it 5-15 cm every frame. The brain now asks for the same thing: the deepest of the top points
    /// at least `topDepthWant` (4.5 cm) inside the fitted egg whenever it is under `topDepthTrigger` (3 cm) - leash 2 cm + the margin the drawn (soft) body's own frame can differ by. The walk's feet are already deeper than that.
    nonisolated(unsafe) static var topDepthFix = true          // (false = the placement before 2026-11-01: before / after captures)
    static let topDepthTrigger: Float = 0.03, topDepthWant: Float = 0.045
    /// Deepest (+ inside) of the piece's top points (pole, neck rings 11 and 12, every 4th meridian) shifted by `off`, and the world direction that moves it deeper.
    @inline(__always) static func topDepth(_ v: [SIMD3<Float>], off: SIMD3<Float> = .zero, pose: (centroid: SIMD3<Float>, rotation: simd_quatf, restCentroid: SIMD3<Float>)) -> (Float, SIMD3<Float>) {
        var best = -Float.infinity, dir = SIMD3<Float>(0, 1, 0)
        func probe(_ i: Int) { let (d, g) = Skinner.fittedDepth(v[i] + off, pose); if d > best { best = d; dir = g } }
        probe(FootBean.vertexCount - 1)
        for r in Skinner.joinNeckRings { for j in Swift.stride(from: 0, to: FootBean.around, by: 4) { probe(1 + FootBean.around * r + j) } }
        return (best, dir)
    }
    /// Both feet off the floor (set by commitBeans from the lower foot's clearance): the pieces are tucked INTO the body, the whole closed neck (rings 11 and 12, every other meridian) at least `airNeckDepth` inside the egg,
    /// so no part of the crown stands out of the belly as a flat plate (the run / zoomies flight and the volley block showed 5-8 cm of it).
    var airBothFeet = false
    nonisolated(unsafe) static var airTuck = true          // (false = before the air tuck: before / after captures)
    static let airNeckDepth: Float = 0.04
    /// 2026-11-05: the air tuck is aimed at the pose the body had BEFORE this step; the step then moves / tilts the body under the placed foot (the hurried bath exit run: both feet off the floor, a flung body, ~5 cm of body-frame
    /// drift per step), so a sole the tuck lifted to 0.075 was DRAWN at 0.124 (FeetAttachTests.maxSoleRise 0.12). The tuck therefore never lifts a sole above `airSoleCap` (maxSoleRise less `airStepDrift`) in the placement frame;
    /// only the upward component is limited, the x / z part of the push still moves the piece in. (A foot already above the cap is not lifted further, it is not pulled down.)
    static let airStepDrift: Float = 0.055, airSoleCap: Float = 0.12 - airStepDrift
    /// Shallowest (+ inside) of the piece's neck points (rings 11, 12, every other meridian) shifted by nothing, and the world direction that moves it deeper.
    @inline(__always) static func shallowestNeck(_ v: [SIMD3<Float>], off: SIMD3<Float> = .zero, pose: (centroid: SIMD3<Float>, rotation: simd_quatf, restCentroid: SIMD3<Float>)) -> (Float, SIMD3<Float>) {
        var worst = Float.infinity, dir = SIMD3<Float>(0, 1, 0)
        for r in Skinner.joinNeckRings { for j in Swift.stride(from: 0, to: FootBean.around, by: 2) {
            let (d, g) = Skinner.fittedDepth(v[1 + FootBean.around * r + j] + off, pose)
            if d < worst { worst = d; dir = g }
        } }
        return (worst, dir)
    }
    /// glitch-hunt-r3: where `sendHeld` last drew the held / tossed food piece (dev glitch probe only; nil when nothing is held).
    var heldDrawnPos: SIMD3<Float>?
    func attachBean(_ sim: SoftBody, _ pose: BodyPose, lifted: Bool, _ v: inout [SIMD3<Float>]) {
        let c0 = sim.restCentroid
        let fp = (centroid: pose.centroid, rotation: pose.rotation, restCentroid: c0)
        for _ in 0..<6 {
            var best = 0, bd = Float.infinity
            for i in v.indices { let d = simd_length_squared(v[i] - pose.centroid); if d < bd { bd = d; best = i } }
            let r = c0 + pose.rotation.inverse.act(v[best] - pose.centroid)
            let q = SIMD3<Double>(Double(abs(r.x)), Double(r.y), Double(r.z))
            let f = Float(BobForm.bodySDF(q))
            var dW = SIMD3<Float>.zero, airPush = false
            if f >= -Self.attachDepth {
                let g = BobForm.eggGradient(q)
                let l2 = Float(simd_dot(g, g)); if l2 < 1e-9 { return }
                let sx: Float = r.x < 0 ? -1 : 1
                let k = (f + Self.attachDepth + 0.002) / l2
                dW = pose.rotation.act(SIMD3(sx * Float(g.x), Float(g.y), Float(g.z)) * (-k))
            } else if v.count == FootBean.vertexCount && Self.topDepthFix {
                let (td, dir) = Self.topDepth(v, pose: fp)
                if td < Self.topDepthTrigger {
                    dW = dir * (Self.topDepthWant - td)
                } else if airBothFeet && Self.airTuck {
                    let (sd, sdir) = Self.shallowestNeck(v, pose: fp)
                    if sd >= Self.airNeckDepth { return }
                    dW = sdir * min(Self.airNeckDepth + 0.01 - sd, 0.04)
                    airPush = true
                } else { return }
            } else { return }
            if !lifted { dW.y = min(dW.y, 0) }        // a planted foot stays on the floor (it only slides toward the belly)
            else if airPush {
                let inv = pose.rotation.inverse
                var lo = Float.infinity
                for p in v { lo = min(lo, c0.y + inv.act(p - pose.centroid).y) }
                var db = inv.act(dW)
                let room = max(0, Self.airSoleCap - lo)
                if db.y > room { db.y = room; dW = pose.rotation.act(db) }
            }
            for i in v.indices { v[i] += dW }
        }
    }

    /// 2026-10-27 (feet): the brain places the beans BEFORE the sim step, the body then moves (a flip turns it ~0.1 rad per step, a hitch frame runs
    /// two steps), so the drawn bean trailed the drawn body and its buried part came up out of the belly (only ~0.01 u inside at take-off). Called by the stage after the
    /// steps: the beans placed on the fitted pose are carried rigidly onto the pose the body has NOW, then the always-attached clamp runs again.
    nonisolated(unsafe) static var refitWorldPlaced = true          // (false = the old behaviour: the gait stress test's "before")
    static let refitEase: Float = 1.0 / 3, refitFloorDepth: Float = -0.025
    func refitBeans(_ sim: SoftBody, _ skinner: Skinner) {
        guard skinner.beansActive, skinner.beanPos[0].count == FootBean.vertexCount, skinner.beanPos[1].count == FootBean.vertexCount else { beanCorr = [.zero, .zero]; return }
        if beanFitUsed == nil && !Self.refitWorldPlaced { return }
        let now = sim.bodyPose(iterations: 3)
        do { var lo = Float.infinity; for s in 0..<2 { for p in skinner.beanPos[s] { lo = min(lo, p.y) } }; airBothFeet = lo - sim.floorY > 0.01 }          // (decided before this step's attach, so the very first airborne frame is tucked too)
        skinner.joinTilt = now.tilt
        skinner.joinPose = (now.centroid, now.rotation, sim.restCentroid)
        // Placed on the fitted pose: carried rigidly with the body. Placed on the attractor / a world foot path (walk, run, zoomies, toy play: a planted foot must not skate):
        // not moved with the body, but the always-attached clamp runs again against the pose the body has NOW (it ran before the step against the pose before it).
        let dq: simd_quatf? = beanFitUsed.map { now.rotation * $0.rotation.inverse }
        for s in 0..<2 {
            if let old = beanFitUsed, let dq {
                for i in 0..<FootBean.vertexCount { skinner.beanPos[s][i] = now.centroid + dq.act(skinner.beanPos[s][i] - old.centroid) }
                if shoeBootActive[s], shoeBootDelta[s].count == FootBean.vertexCount { for i in 0..<FootBean.vertexCount { shoeBootDelta[s][i] = dq.act(shoeBootDelta[s][i]) } }          // (the boot offset turns with the bean)
                if skinner.beanStart[s].count == FootBean.vertexCount { for i in 0..<FootBean.vertexCount { skinner.beanStart[s][i] = now.centroid + dq.act(skinner.beanStart[s][i] - old.centroid) } }
                attachBean(sim, now, lifted: now.tilt > 0.3 || (skinner.beanPos[s].map(\.y).min() ?? 0) - sim.floorY > 0.02, &skinner.beanPos[s])
                attachBean(sim, now, lifted: true, &skinner.beanPos[s])
                if (beanForceLast || beanFitHold > 0 || raceHopFitted || volleyFitted || scooterHopFitted) && Self.forceLegsFix { Self.liftOntoFloor(&skinner.beanPos[s], floorY: sim.floorY) } else { for i in 0..<FootBean.vertexCount { skinner.beanPos[s][i].y = max(skinner.beanPos[s][i].y, sim.floorY) } }
                beanCorr[s] = .zero
                continue
            }
            // world-placed: the full correction D (a translation of the whole bean: the clamp slides it toward the belly, and if that cannot bury a planted foot the last
            // millimetres lift it) is EASED IN over ~3 frames instead of snapping (a 2 cm step in one frame at each foot plant was visible against the locked walk), except
            // that the bean is never left shallower than `refitFloorDepth` (the hard floor, 0.005 inside the -0.02 limit): just enough of D is applied at once for that.
            let orig = skinner.beanPos[s]
            var v = orig
            attachBean(sim, now, lifted: now.tilt > 0.3 || (v.map(\.y).min() ?? 0) - sim.floorY > 0.02, &v)
            attachBean(sim, now, lifted: true, &v)
            let full = v[0] - orig[0]
            let cur = beanCorr[s]
            let c0 = sim.restCentroid, inv = now.rotation.inverse
            func depth(_ off: SIMD3<Float>) -> Float {
                var d = Float.infinity
                for p in orig { let q = c0 + inv.act(p + off - now.centroid); d = min(d, Float(BobForm.bodySDF(SIMD3(Double(abs(q.x)), Double(q.y), Double(q.z))))) }
                if orig.count == FootBean.vertexCount && Self.topDepthFix { d = max(d, -Self.topDepth(orig, off: off, pose: (now.centroid, now.rotation, c0)).0) }          // (the skin's leash judges the top of the piece: that must be inside too)
                if orig.count == FootBean.vertexCount && Self.topDepthFix && airBothFeet && Self.airTuck { d = max(d, -Self.shallowestNeck(orig, off: off, pose: (now.centroid, now.rotation, c0)).0 - 0.02) }          // (both feet up: the whole closed neck >= 5 mm inside before the eased step may stop short)
                return d
            }
            var off = cur + (full - cur) * Self.refitEase
            if depth(off) > Self.refitFloorDepth {
                if depth(full) > Self.refitFloorDepth { off = full } else {
                    var lo: Float = 0, hi: Float = 1; let base = off
                    for _ in 0..<7 { let m = (lo + hi) / 2; if depth(base + (full - base) * m) <= Self.refitFloorDepth { hi = m } else { lo = m } }
                    off = base + (full - base) * hi
                }
            }
            beanCorr[s] = off
            for i in 0..<FootBean.vertexCount { skinner.beanPos[s][i] = orig[i] + off; skinner.beanPos[s][i].y = max(skinner.beanPos[s][i].y, sim.floorY) }
        }
        // the final (post-step) clearance decides the air state the skin and the next placement use
        var lowest = Float.infinity
        for s in 0..<2 { for p in skinner.beanPos[s] { lowest = min(lowest, p.y) } }
        skinner.collarFade = 1 - smooth01((lowest - sim.floorY - 0.004) / 0.02)
        if beanFitUsed != nil {
            skinner.retractMatrix = simd_float3x3(now.rotation) * simd_float3x3(diagonal: SIMD3(1 / sim.attractor.squash.squareRoot(), sim.attractor.squash, 1 / sim.attractor.squash.squareRoot()))
            beanFitUsed = now
        }
    }

    /// Hand the bean state to the skinner: hysteresis (stay out until both feet were still for `beanHoldTime`), growth blend, retract matrix.
    func commitBeans(_ sim: SoftBody, _ skinner: Skinner, _ dt: Float, want: Bool) {
        if want {
            if beanG <= 0 && beanHold <= 0 { beanSwaps += 1 }
            beanHold = beanHoldTime
        } else if shoesWorn { beanHold = beanHoldTime } else { beanHold = max(0, beanHold - dt) }
        let target: Float = (want || beanHold > 0) ? 1 : 0
        beanG += max(-dt / beanGrowTime, min(dt / beanGrowTime, target - beanG))
        if beanG <= 0.0001 { beanG = 0; skinner.clearBeans(); return }
        // start shape: the inset bean at the body-rigid foot pose, coincident with (inside) the embedded foot
        if beanStartScratch[0].count != FootBean.vertexCount { beanStartScratch = beanScratch }
        fillBeansRigid(sim, into: &beanStartScratch, tuck: 0, scale: FootBean.startScale)
        skinner.beanPos = beanScratch
        skinner.beanStart = beanStartScratch
        skinner.beanBlend = beanBlend
        // both feet off the floor: the collar fillet would tear into a saw-toothed rim round the leg roots. By the real clearance of the lower foot (a flip caps the ball morph at 0.25, so the morph is no measure of it)
        var lowest = Float.infinity
        for s in 0..<2 { for p in beanScratch[s] { lowest = min(lowest, p.y) } }
        skinner.collarFade = 1 - smooth01((lowest - sim.floorY - 0.004) / 0.02)
        airBothFeet = lowest - sim.floorY > 0.01
        let att = sim.attractor, sya = att.squash, sxza = 1 / sya.squareRoot()
        // (on the FITTED pose when the beans follow it: the attractor's rotation is tens of degrees ahead of the real body in a flip and would push the sunk foot slab the wrong way)
        let RS = simd_float3x3(beanFitUsed?.rotation ?? att.rotation) * simd_float3x3(diagonal: SIMD3(sxza, sya, sxza))
        skinner.retractMatrix = RS
        skinner.retractShift = footShift
        skinnerRef = skinner
    }

    /// Bean vertices at the body-rigid foot pose (plus `tuck` up): used while the feet are not world-driven (hop, spin, idle shrink-back).
    /// 0 = planted (the boot), 1 = lifted (a rounded ball): by how far the sole is off the floor.
    static func beanMorph(clearance c: Float) -> Float { smooth01((c - 0.004) / 0.030) }

    func fillBeansRigid(_ sim: SoftBody, into dst: inout [[SIMD3<Float>]], tuck: Float, scale: Float = 1, recordBoot: Bool = true) {
        let pv = SIMD3<Float>(0, Float(FootBean.pivotLocal.y), 0)
        // The attractor is only the body's pose while the brain drives him. Thrown / launched / held far from it (a bean that lingers 0.7 s after
        // a release) it is stale: the feet would stay where he was. Then the feet follow the body's fitted pose.
        // 2026-10-24 (legs never come off): the soft body LAGS the attractor in a flip / roll / tumble (it can trail by tens of degrees), so a bean
        // placed on the attractor's pose floated off the real surface. Whenever the fitted pose has drifted from the attractor's (any rotation or position), the feet follow the
        // fitted pose; and every bean gets the always-attached clamp below.
        let fit = sim.bodyPose(iterations: 3)
        let attQ = sim.attractor.rotation
        let drift = simd_length(simd_float3x3(fit.rotation).columns.1 - simd_float3x3(attQ).columns.1) + simd_length(simd_float3x3(fit.rotation).columns.2 - simd_float3x3(attQ).columns.2)
        // after a flip the body is still shaking (the settle shake, a hard squash): the feet stay on the fitted pose for a moment (`beanFitHold`) instead of
        // flickering between the fitted and the attractor pose from one frame to the next (0.8 u pops of the leg in the flip's shake)
        let fitNeeded = activity == .touched || activity == .recovering || simd_length(sim.attractor.anchor - fit.centroid) > 0.1 || drift > 0.12
        if scale == 1 && Self.forceLegsFix {
            if beanForce { beanFitHold = 12 }                                  // (0.2 s after the flight at least)
            else if beanFitHold > 0 { if fitNeeded { beanFitHold = max(beanFitHold, 30) } else { beanFitHold -= 1 } }          // (as long as the body keeps shaking, plus half a second)
        }
        // the flight's V of the legs: eased in over ~0.1 s at take-off, out over ~0.15 s at the landing (smooth, no pop)
        var splay = beanSplay
        if scale == 1 && Self.forceLegsFix {
            let target: Float = (beanForce && gait.phase == .air) ? 1 : 0
            splay += max(-Self.splayOut, min(Self.splayIn, target - splay))
            beanSplay = splay
        } else if scale != 1 { splay = 0 }
        let hopping = raceHopFitted || volleyFitted || scooterHopFitted          // the whole race jump (crouch / flight / landing) on the fitted pose: no switch to the attractor pose at the 0.1 m / 0.12 gates (a 4-5 cm flicker of the soles in the landing)
        let useFit = beanForce || beanFitHold > 0 || fitNeeded || hopping
        // glitch-hunt-r4: the 0.1 u / 0.12 gate (`fitNeeded`) flips for single steps at a hop's landing (jacks: fit 0 -> 1 -> 0), and each flip moved the whole foot
        // 6-8 cm in the world in one step. With `fitGateEase` a switch that only the gate asks for is blended over `fitGateSteps` steps; a spin, the post-spin hold and the
        // fitted hops (race, volleyball, scooter) still switch at once. `-FitGateEase 0` (env FITGATE_OFF=1) = as before.
        var fitW: Float = useFit ? 1 : 0
        if scale == 1 {
            let forced = walkGaitNow || beanForce || beanFitHold > 0 || hopping || activity == .touched || activity == .recovering || simd_length(sim.attractor.anchor - fit.centroid) > 0.3          // (held / thrown / far off the attractor: the fitted pose at once, as before)
            if Self.fitGateEase && !forced { beanFitW += max(-1 / Self.fitGateSteps, min(1 / Self.fitGateSteps, fitW - beanFitW)); fitW = beanFitW } else { beanFitW = fitW }
        } else if Self.fitGateEase && !(walkGaitNow || beanForce || beanFitHold > 0 || hopping || activity == .touched || activity == .recovering || simd_length(sim.attractor.anchor - fit.centroid) > 0.3) { fitW = beanFitW }
        let fitted: BodyPose? = fitW > 0 ? fit : nil
        if scale == 1 { beanFitUsed = fitW >= 0.5 ? fit : nil }
        for s in 0..<2 {
            let c = geom.contact[s]
            let sxs: Float = c.x < 0 ? -1 : 1
            func place(_ i: Int, _ m: Float) -> SIMD3<Float> {
                var l = pv + (FootBean.morphed(i, m) - pv) * scale
                if splay > 0.001 {
                    // the flight legs: a V outward in the body plane (the body's x-y plane), about the buried top of the leg, a little longer (stubby still)
                    var d = l - Self.splayHip
                    d.y *= 1 + Self.splayStretch * splay
                    let phi = sxs * Self.splayAngle * splay, cs = cosf(phi), sn = sinf(phi)
                    d = SIMD3(d.x * cs - d.y * sn, d.x * sn + d.y * cs, d.z)
                    l = Self.splayHip + d
                }
                let r = SIMD3(c.x + l.x, c.y + l.y, c.z + l.z)
                guard let f = fitted else { return bodyRigid(sim, r) }
                let pf = f.centroid + f.rotation.act(r - sim.restCentroid)
                if fitW >= 1 { return pf }
                let pa = bodyRigid(sim, r)
                return pa + (pf - pa) * fitW
            }
            // 2026-10-28 (legs stay legs): in a flip (`beanForce`) the foot keeps its boot shape (`forceMorphCap`: no round bun pressed on the body) and a landing
            // squash that drives the fitted bean below the floor LIFTS the whole bean onto the floor instead of clamping every vertex to it (which flattened the foot into a
            // sliver / wedge under the belly: half of its vertices on the floor plane). Every other move keeps the per-vertex clamp, so the walk is untouched.
            let flipShape = (beanForce || beanFitHold > 0) && Self.forceLegsFix && scale == 1
            let keepShape = flipShape || (hopping && Self.forceLegsFix && scale == 1)          // (a hop keeps each bean's shape and lifts it onto the floor, but rounds into the ball in the air as before)
            var lo = Float.infinity
            for i in 0..<FootBean.vertexCount {
                var w = place(i, 0)
                lo = min(lo, w.y + tuck)
                if !keepShape { w.y = max(w.y + tuck, sim.floorY) } else { w.y += tuck }
                dst[s][i] = w
            }
            let wantBoot = recordBoot && scale == 1 && shoesWorn && Self.shoeFootBoot
            let bootPre: [SIMD3<Float>]? = wantBoot ? dst[s] : nil
            // off the floor (hop, jacks, flip, held in the air): the foot rounds into the ball
            var mo = scale == 1 ? Self.beanMorph(clearance: lo - sim.floorY) : 0
            if flipShape { mo = min(mo, Self.forceMorphCap) }
            if scale == 1, Self.beanMorphEase {          // (glitch-hunt-r1: a hop's landing drops the foot 2-3 cm a step: the ball -> boot morph flipped in one step, the toe shot out ~10 cm; now at most `beanMorphStep` a step)
                let m0 = beanMorphLast[s]
                mo = m0 + max(-Self.beanMorphStep, min(Self.beanMorphStep, mo - m0))
                if flipShape { mo = min(mo, Self.forceMorphCap) }          // (a flip's boot cap still wins over the rate limit)
            }
            if scale == 1 { beanMorphLast[s] = mo }
            if mo > 0 {
                for i in 0..<FootBean.vertexCount { var w = place(i, mo); if !keepShape { w.y = max(w.y + tuck, sim.floorY) } else { w.y += tuck }; dst[s][i] = w }
            }
            let morphedPre: [SIMD3<Float>]? = (wantBoot && mo > 0.001) ? dst[s] : nil
            // global safety clamp: the bean's top must stay buried in the real body, in every move (not for the inset start shape)
            if scale == 1 {
                attachBean(sim, fit, lifted: fit.tilt > 0.3 || lo - sim.floorY > 0.02, &dst[s])
                if keepShape { Self.liftOntoFloor(&dst[s], floorY: sim.floorY) } else { for i in 0..<FootBean.vertexCount { dst[s][i].y = max(dst[s][i].y, sim.floorY) } }
            }
            if wantBoot {
                if let bp = bootPre, let mp = morphedPre {
                    var bb = bp
                    let shift = dst[s][FootBean.vertexCount - 1] - mp[FootBean.vertexCount - 1]          // (the attach shift is one translation of the whole bean)
                    for i in bb.indices { bb[i] += shift }
                    if keepShape { Self.liftOntoFloor(&bb, floorY: sim.floorY) } else { for i in bb.indices { bb[i].y = max(bb[i].y, sim.floorY) } }
                    for i in bb.indices { bb[i] -= dst[s][i] }
                    shoeBootDelta[s] = bb; shoeBootActive[s] = true
                } else { shoeBootActive[s] = false }
                shoeBootStep = stepCounter
            } else if recordBoot && scale == 1 { shoeBootActive[s] = false }          // (shoes off / switch off: no offset is kept from an earlier pair)
        }
    }

    /// A hurdle jump that is under way (crouch, flight or landing of the race's hop): its beans ride the fitted pose.
    /// The kick scooter's hops (up onto the deck 1, off it 14 / 15): the body rises with the deck's height while the sim floor changes only at the landing, and the beans placed on the attractor pose
    /// then trailed the body in the air (the skin's leash pulled a piece 0.7-2.3 cm: OnePieceInvariantTests 'toy: scooter'). Like the race jump: the whole hop on the fitted pose.
    nonisolated(unsafe) static var scooterHopFit = true          // (false = the beans on the attractor pose in the scooter's hops: before / after tests)
    var scooterHopFitted: Bool { Self.scooterHopFit && gait.isHopping && idleState.kind == .decorSlide && (idleState.slideStage == 1 || idleState.slideStage == 14 || idleState.slideStage == 15) && scooterFoot != nil }
    var raceHopFitted: Bool { Self.raceHopFeet && race.jumping && gait.isHopping }
    /// Every airborne / landing phase of a volleyball move (crouch, jump, spike, dive, slide, peel, land): the soft body lags the attractor (tens of degrees in a spike or a dive), so the beans
    /// and the arm capsules ride the FITTED pose, whole and for the whole move (no flicker between the two poses, no limb left behind on the attractor's pose).
    var volleyFitted: Bool { Self.onePieceVolley && volley.active && volley.phase != .ground }
    /// glitch-hunt-r1: the body-rigid feet (hops, jacks, emotes; not the walk) change their ball / boot morph by at most `beanMorphStep` per step. `-BeanMorphEase 0` (env BEANMORPH_OFF=1) = as before.
    nonisolated(unsafe) static var beanMorphEase = ProcessInfo.processInfo.environment["BEANMORPH_OFF"] != "1" && !(DevArgs.enabled && UserDefaults.standard.object(forKey: "BeanMorphEase") != nil && UserDefaults.standard.integer(forKey: "BeanMorphEase") == 0)
    static var beanMorphStep: Float { beanMorphSlow ? 0.1 : 0.25 }
    /// glitch-hunt-r4: the rigid feet's ball -> boot morph at most 0.1 a step (was 0.25: the toe still swung 8.6 cm in the step the foot met the floor). `-BeanMorphSlow 0` (env BEANMORPHSLOW_OFF=1) = 0.25.
    nonisolated(unsafe) static var beanMorphSlow = ProcessInfo.processInfo.environment["BEANMORPHSLOW_OFF"] != "1" && !(DevArgs.enabled && UserDefaults.standard.object(forKey: "BeanMorphSlow") != nil && UserDefaults.standard.integer(forKey: "BeanMorphSlow") == 0)
    nonisolated(unsafe) static var fitGateEase = ProcessInfo.processInfo.environment["FITGATE_OFF"] != "1" && !(DevArgs.enabled && UserDefaults.standard.object(forKey: "FitGateEase") != nil && UserDefaults.standard.integer(forKey: "FitGateEase") == 0)
    static let fitGateSteps: Float = 6
    nonisolated(unsafe) static var raceHopFeet = true          // (false = the old race jump feet: before / after captures)
    /// The planted soles' pop at take-off: the drawn beans stood on the world-planted soles (ahead of / behind the body by up to a stride), the hop's first frame draws them body-rigid
    /// under the body. `raceCarry` is that horizontal offset per foot, eased out over the crouch (`raceCarryT` seconds left of `raceCarryTime`).
    var raceCarry: [SIMD3<Float>] = [.zero, .zero]
    var raceCarryT: Float = 0
    /// Where the drawn beans stood the tick before the jump (mean xz per foot); the first body-rigid fill measures the offset against it.
    var raceCarryFrom: [SIMD2<Float>]? = nil
    func carryBeans(_ dt: Float) {
        if let from = raceCarryFrom {
            raceCarryFrom = nil
            for k in 0..<2 {
                var m = SIMD2<Float>.zero
                for p in beanScratch[k] { m += SIMD2(p.x, p.z) }
                m /= Float(max(beanScratch[k].count, 1))
                let d = from[k] - m
                raceCarry[k] = SIMD3(d.x, 0, d.y)
            }
        }
        let w = smooth01(raceCarryT / Self.raceCarryTime)          // 1 -> 0 over the crouch
        for k in 0..<2 { for i in beanScratch[k].indices { beanScratch[k][i] += raceCarry[k] * w } }
        raceCarryT = max(0, raceCarryT - dt)
    }
    static let raceCarryTime: Float = 0.13
    /// The foot of a flip while it is out: boot at the floor, rounded no further than this (0 = boot, 1 = ball).
    static let forceMorphCap: Float = 0.25
    static let splayAngle: Float = 1.15, splayStretch: Float = 0.25, splayIn: Float = 0.17, splayOut: Float = 0.11
    /// The top of the leg (the buried crown) in bean-local coordinates: the hip the V pivots about.
    static let splayHip = SIMD3<Float>(0, FootBean.localF[FootBean.vertexCount - 1].y, 0)
    nonisolated(unsafe) static var onePieceVolley = true          // (false = pads in the volley's airborne / tipped phases: the e4062d6 behaviour, for before / after captures)
    nonisolated(unsafe) static var forceLegsFix = true          // (false = the behaviour before 2026-10-28: tests / before-after captures)
    /// Moves the whole bean up so that none of it is below the floor (its shape is kept).
    static func liftOntoFloor(_ v: inout [SIMD3<Float>], floorY: Float) {
        var lo = Float.infinity
        for p in v { lo = min(lo, p.y) }
        if lo < floorY { let d = floorY - lo; for i in v.indices { v[i].y += d } }
    }

    func driveBeansRigid(_ sim: SoftBody, _ skinner: Skinner, _ dt: Float, tuck: Float = 0, force: Bool = false, hold: Bool = false) {
        // (shoes / the hands-off path drive the beans again in the same tick without `force`: a flip in flight stays forced)
        let force = force || (gait.isSpinMove && (gait.phase == .air || gait.phase == .land))
        beanForce = force; beanForceLast = force
        defer { beanForce = false }
        guard beanFirstIdx.count == 2, geom.valid || { if !geom.valid { geom = FootGeom(sim: sim) }; return geom.valid }() else { return }
        prepareBeans(sim, skinner)
        guard footSkin.valid else { return }
        if beanScratch[0].count != FootBean.vertexCount { beanScratch = [[SIMD3<Float>](repeating: .zero, count: FootBean.vertexCount), [SIMD3<Float>](repeating: .zero, count: FootBean.vertexCount)] }
        footShift = [.zero, .zero]
        fillBeansRigid(sim, into: &beanScratch, tuck: tuck)
        if raceCarryT > 0 { carryBeans(dt) }
        commitBeans(sim, skinner, dt, want: tuck > 0.002 || force || hold)
    }

    /// Test / tool access: the embedded foot's render vertices (the beans' sole contacts come from `Skinner.beanFirst`).
    func footCoreVertices(_ s: Int, sim: SoftBody, skinner: Skinner) -> [Int32] {
        if !geom.valid { geom = FootGeom(sim: sim) }
        if !footSkin.valid && geom.valid && !renderRest.isEmpty { footSkin = FootSkin(renderRest: renderRest, skinner: skinner, footParticles: geom.particles) }
        guard footSkin.valid else { return [] }
        return Array(footSkin.verts[s].prefix(footSkin.coreCount[s]))
    }

    /// Fade of the rigid render foot over a swing: in over the first 20 % (squared, so the first frame is < 2 mm), out over the last 20 % (no pop at lift-off / touch-down).

    /// A teleport (scene change, tub, stage spot, rehome...) moves the body root; the planted feet, their eased corrections and the pieces are where he WAS. Whatever path moved him, the feet restart at rest under him
    /// on the very next tick (`Skinner.update` carries a piece that is still at the old spot over by the same jump in the same frame).
    var lastRootXZ: SIMD2<Float>? = nil
    func noticeTeleport(_ sim: SoftBody) {
        guard sim.x.count >= 3 else { return }
        let p = SIMD2(sim.x[0], sim.x[2])
        defer { lastRootXZ = p }
        guard let q = lastRootXZ, simd_length(p - q) > Skinner.teleportJump else { return }
        feetInit = false; feet.reset(); beanCorr = [.zero, .zero]; beanFitUsed = nil
    }

    func driveLimbs(_ sim: SoftBody, _ skinner: Skinner, _ dt: Float) {
        noticeTeleport(sim)
        skinner.clearWaveBlend()          // (set again below only while the keyframed wave plays)
        skinner.tailOn = feature == .spines && !WornSet.sleepHides(self)          // (hold-wear-r1: NOT hidden for the flip trick any more: the spikes stay drawn there, so the tail they ride must stay too)
        skinner.teddyOn = feature == .ears && TeddyEarsVariant.active.inBody          // (from the character alone: a scene that never ticks the feature layer still shows his ears; the scales default to 1)
        skinner.antennaDrive = [sigFX.antennaA, sigFX.antennaB]
        skinner.antennaOn = feature == .daisy; skinner.antennaScale = antennaScale; skinner.antennaLift = antennaLift
        skinner.teddyEarScale = teddyEarScale; skinner.teddyPomScale = teddyPomScale; skinner.teddySway = teddySway
        skinner.tailHappy = expr.kind == .happy || expr.kind == .excited || expr.kind == .joyArc || idleState.reaction == .cheer
        tailPlayTick(skinner, dt)          // BlobBrain+TailPlay.swift: what the tail is to do this tick (Pip only)
        slideWallTuck(dt)
        var list: [ParticleTarget] = []
        let beanLive = beanG > 0 || beanHold > 0 || shoesWorn
        let footOn = feetInit && geom.valid && feetDrive && (poseW > 0 || beanLive) && debugFeet
        guard footOn || armActive || nubOverride || armWalkWant > 0 || armLift != 0 || armG > 0 else {
            if !sim.targets.isEmpty { sim.targets.removeAll() }
            if beanLive { driveBeansRigid(sim, skinner, dt) } else if skinner.beanBlend > 0 { skinner.clearBeans() }
            driveArms(sim, skinner, dt)
            return
        }
        if armActive, let kf = armKeyframes[armPathName] {
            let pose = sim.bodyPose(iterations: 3)
            armT += dt
            let tt0 = CFAbsoluteTimeGetCurrent()
            defer { armCostSum += CFAbsoluteTimeGetCurrent() - tt0; armCostN += 1 }
            let sKey = armPathName == ArmPath.wave.name ? WaveScript.s(at: armT) : armS
            armSkinS[armSide > 0 ? 1 : 0] = sKey
            kf.evaluate(side: armSide, s: sKey, rotation: pose.rotation, delta: &armDelta, ao: &armAO)
            skinner.overrideVertices = kf.side(armSide).vertices
            skinner.overrideDelta = armDelta
            skinner.overrideMat = armAO
            let blendNow = Self.armBlendOn && armBlendSpecies && armPathName == ArmPath.wave.name
            if blendNow { skinner.setWaveBlend(geom: ArmPath.wave.geom(at: Double(min(max(sKey, 0), 1)), scale: kf.scale), side: armSide, pose: pose, restCentroid: sim.restCentroid) }
            if pandaInk && Self.pandaInkOn {          // PANDA: the raised arm and its join collar are painted black by how far this frame moved them (GfxBodyFast / Bath / Jersey read it from the mat channel)
                var ink = armAO
                let sd = kf.side(armSide)
                for i in 0..<min(ink.count, sd.skinCount) {          // (skin vertices only: the capsule's own are drawn black anyway)
                    let f = min(max(sKey, 0), 1) * Float(kf.intervals)
                    let k = min(Int(f + 0.5), kf.intervals)
                    ink[i] = Self.pandaInkMat(ao: armAO[i], ink: Self.pandaInkWeight(displacement: simd_length(armDelta[i]), covered: sd.cls[k * sd.vertices.count + i] == 1))
                }
                skinner.overrideMat = ink
            }
            skinnerRef = skinner
        }
        if footOn {
            // Every foot follows a world target: planted feet are held where they landed (no skating). The SIM sole only follows the swing
            // path in xz and lifts / swings out by a few centimetres (the slab under a foot is only 0.1 u tall); the full swing (up, forward,
            // outward, toe up so the sole shows) is drawn by the rigid render foot below.
            let k = footStiffness * smooth01(poseW)
            let waving = armActive && { if case .wave = script { return true }; return false }()
            if !footSkin.valid && geom.valid && !renderRest.isEmpty {
                footSkin = FootSkin(renderRest: renderRest, skinner: skinner, footParticles: geom.particles)
            }
            prepareBeans(sim, skinner)
            bubbleWorldBeansHandOver()          // (the wand's hops: their fitted bean pose must not ride into these world-placed feet; BlobBrain+BubblePop)
            if beanScratch[0].count != FootBean.vertexCount { beanScratch = [[SIMD3<Float>](repeating: .zero, count: FootBean.vertexCount), [SIMD3<Float>](repeating: .zero, count: FootBean.vertexCount)] }
            var want = false
            waveLiftApplied = 0; waveAskedBeans = false; wantLast = false; waveNearOff = 0; waveNearShift = .zero
            let fitted = sim.bodyPose(iterations: 3)
            for s in 0..<2 {
                var (xz, fyaw, h, out, tilt, fwd) = feet.state(s)
                if idleState.kind == .moonwalk, idleState.trick.heelUp[s] != 0 { let hu = idleState.trick.heelUp[s]; h += MoonwalkTuning.footLen * sinf(hu); tilt -= hu }          // (the moonwalk's foot up on its toe: raised by the heel and tipped toe-down = turned about the toe; BlobBrain+Moonwalk.swift, nothing else sets it)
                var outV = SIMD2<Float>.zero
                if out != 0 || fwd != 0 { outV = rotXZ(SIMD2((s == 1 ? 1 : -1) * out, fwd), fyaw) }
                var waveLift: Float = 0
                if waving && s == (armSide > 0 ? 1 : 0) {
                    let e = (waveFootOff || plantedWave) ? 0 : WaveScript.footLift(at: armT)          // (the high five holds the arm up with the foot planted: BlobSocial+Friends nubPin)
                    outV += rotXZ(SIMD2(Float(armSide) * waveFootOut, waveFootFwd), yaw) * (e * amplitude)
                    h += waveFootLift * e * amplitude
                    tilt = waveFootTilt * e
                    waveLift = e
                    waveLiftApplied = e
                }
                let c = geom.contact[s]
                // SIM: the sole follows the BODY's rigid pose plus a few centimetres toward the wanted spot (a bigger xz shear or any lift
                // beyond the slab height inverts the prisms); the wanted spot (planted foot pinned in the world, or the swing arc) is drawn by
                // the foot bean.
                let att = sim.attractor
                let RA = simd_float3x3(att.rotation), sya = att.squash, sxza = 1 / sya.squareRoot(), c0 = sim.restCentroid
                @inline(__always) func bodyPos(_ r: SIMD3<Float>) -> SIMD3<Float> {
                    let o = r - c0
                    return att.anchor + RA * SIMD3(o.x * sxza, o.y * sya, o.z * sxza)
                }
                if runAir > 0.003 { h += runAir }       // the run's flight: both feet leave the floor (the bean tucks up under him)
                let wanted = xz + outV
                let bc = bodyPos(c)
                let offFull = wanted - SIMD2(bc.x, bc.z)
                var simD = offFull; let sl = simd_length(simD)
                if sl > simFootCap { simD *= simFootCap / sl }
                let hs = min(h, simFootCap)
                footShift[s] = SIMD3(simD.x, hs, simD.y)
                for (i, p) in geom.particles[s].enumerated() {
                    let r = geom.rest[s][i]
                    let bp = bodyPos(r)
                    list.append(ParticleTarget(index: p, pos: SIMD3(bp.x + simD.x, sim.floorY + r.y + hs, bp.z + simD.y), stiffness: k))
                }
                // BEAN: a foot that is stepping, displaced from the body's own foot, lifted or waving needs the bean; both feet still at their rest
                // spots for beanHoldTime lets the beans go (one swap per action, never per step)
                if (feet.active || simd_length(offFull) > 0.012 || h > 0.006 || waveLift > 0.02) { want = true }
                if waveLift > 0.02 { waveAskedBeans = true }
                if waving && s == (armSide > 0 ? 1 : 0) { waveNearOff = simd_length(offFull); waveNearShift = footShift[s] }
                let ct = cosf(tilt), st = sinf(tilt), hz = geom.heelZ[s] - c.z
                let ys: Float = 1
                let wy = sim.floorY + c.y + h
                var bv = beanScratch[s]
                var mo = Self.beanMorph(clearance: h); if idleState.kind == .moonwalk, idleState.trick.heelUp[s] != 0 { mo = 0 }; beanMorphLast[s] = mo           // planted = the boot, lifted = a rounded ball (user 2026-10-17), smoothly in between
                for i in 0..<FootBean.vertexCount {
                    let l = FootBean.morphed(i, mo)
                    let ly = l.y * ys, zr = l.z - hz           // tilt about the heel
                    let ty = ly * ct + zr * st, tz = -ly * st + zr * ct
                    let w = wanted + rotXZ(SIMD2(l.x, hz + tz), fyaw)
                    bv[i] = SIMD3(w.x, wy + ty, w.y)
                }
                let wantBoot = shoesWorn && Self.shoeFootBoot && mo > 0.001
                let bvPre: [SIMD3<Float>]? = wantBoot ? bv : nil
                attachBean(sim, fitted, lifted: h > 0.02 || fitted.tilt > 0.3, &bv)
                for i in bv.indices { bv[i].y = max(bv[i].y, sim.floorY) }       // a foot never sinks through the floor (the attach shift can only move it in / up)
                if shoesWorn && Self.shoeFootBoot {
                    if let pre = bvPre {
                        // the same foot at morph 0 (shoe-look-r1): same transform, same attach shift, same floor rule; the shoe is built on drawn + (boot - morphed)
                        var bb = [SIMD3<Float>](repeating: .zero, count: FootBean.vertexCount)
                        for i in 0..<FootBean.vertexCount {
                            let l = FootBean.morphed(i, 0)
                            let ly = l.y * ys, zr = l.z - hz
                            let ty = ly * ct + zr * st, tz = -ly * st + zr * ct
                            let w = wanted + rotXZ(SIMD2(l.x, hz + tz), fyaw)
                            bb[i] = SIMD3(w.x, wy + ty, w.y)
                        }
                        let shift = bv[FootBean.vertexCount - 1] - pre[FootBean.vertexCount - 1]
                        for i in bb.indices { bb[i] += shift; bb[i].y = max(bb[i].y, sim.floorY); bb[i] -= bv[i] }
                        shoeBootDelta[s] = bb; shoeBootActive[s] = true
                    } else { shoeBootActive[s] = false }
                    shoeBootStep = stepCounter
                } else { shoeBootActive[s] = false }          // (shoes off / switch off)
                beanScratch[s] = bv
            }
            beanForceLast = false
            wantLast = want
            commitBeans(sim, skinner, dt, want: want)
        } else if beanLive { driveBeansRigid(sim, skinner, dt) } else if skinner.beanBlend > 0 { skinner.clearBeans() }
        driveArms(sim, skinner, dt)
        sim.targets = list
    }

    // MARK: walking arms (closed capsules)

    var armLift: Float = 0, armLiftV: Float = 0       // the LIFT axis: 0 = the rest nub, 1 = the walk pose (its own spring; the sweep S is independent)
    var armG: Float = 0, armHold: Float = 0           // swap blend (capsule out / skin nub retracted) and its 0.7 s hold
    /// The gait weight the arm sweep's phase shift follows: moves only while both arms are in a hold (ArmPath.armShiftStep) so a waddle <-> stride blend does not whip the arms (MotionArmTests).
    var armGaitW: Float = 1
    /// Body-frame capsule drawn last tick (after the cap), +x arm convention, and the tip it asked for before the cap (diagnostics / tests).
    var armLastGeom: [(a: SIMD3<Float>, b: SIMD3<Float>, r1: Float, r2: Float, f: Float)] = [(.zero, .zero, 0, 0, 1), (.zero, .zero, 0, 0, 1)]
    var armLastRawTip: [SIMD3<Float>] = [.zero, .zero]
    /// Path parameter each keyframed skin arm (wave / dining path) is drawn at, per side (0 = -x, 1 = +x), written where `kf.evaluate` runs; `excitedS` the same for the held-up arms.
    /// Wear (`drawnSkinArm`) reads them only while `armActive` / `excitedOn` say that arm is out, so the wristband rides the arm the skin shows.
    var armSkinS: [Float] = [0, 0], excitedS: [Float] = [0, 0]
    private var armRawTip: SIMD3<Float> = .zero
    var armLastS: [Float] = [25, 25]                   // each arm's sweep (deg) frozen at the release
    var armScratch: [[SIMD3<Float>]] = [[], []], armStartScratch: [[SIMD3<Float>]] = [[], []]
    var armFirstIdx: [Int] = []
    var armRetractReady = false
    var armCollar = ArmCollar.Set()
    var armCollarTick = 0
    var armWasOut = false
    var armAOBaked: [Float] = [], armAOEgg: [Float] = []
    private(set) var armSwapCount = 0
    /// The keyframed skin arm drawn on `side` right now (+x convention, body rest frame), or nil when the rest nub / the capsule is the arm: the wave, the dining path (the side it poses) and the held-up arms.
    func skinArmGeom(side: Int) -> ArmGeom? {
        if armActive, (armSide > 0 ? 1 : 0) == side, let kf = armKeyframes[armPathName] {
            let path = armPathName == ArmPath.wave.name ? ArmPath.wave : ArmPath.nubToMouth
            return path.geom(at: Double(min(max(armSkinS[side], 0), 1)), scale: kf.scale)
        }
        if excitedOn, let kf = armKeyframes[ArmPath.wave.name] { return ArmPath.wave.geom(at: Double(min(max(excitedS[side], 0), 1)), scale: kf.scale) }
        return nil
    }
    var armLiftNow: Float { armLift }
    var armCapsuleOut: Bool { armG > 0 }
    var armBlendNow: Float { let k = smooth01(armG); return k * k }

    func prepareArms(_ skinner: Skinner) {
        if skinner.armFirst.isEmpty && armFirstIdx.count == 2 { skinner.armFirst = armFirstIdx }
        guard !armRetractReady, !renderRest.isEmpty, armFirstIdx.count == 2, beanFirstIdx.count == 2 else { return }
        // the rest nub's skin retracts onto the ARMLESS egg, sunk 1 cm (rest-space delta per vertex, weight fading with the distance to the rest cone)
        let F = PosedArmField(ArmGeom.rest)
        let n = renderRest.count / 3
        var vs: [Int32] = [], ds: [SIMD3<Float>] = [], ws: [Float] = [], aoB: [Float] = [], aoE: [Float] = []
        let ranges = (0..<2).map { armFirstIdx[$0]..<(beanFirstIdx[$0] + FootBean.vertexCount) }
        // the mesh surface is not exactly the analytic egg: calibrate the target level on the ring of skin just outside the nub's influence
        var ring: [Double] = []
        for v in 0..<n where !ranges[0].contains(v) && !ranges[1].contains(v) {
            let r = SIMD3(renderRest[3 * v], renderRest[3 * v + 1], renderRest[3 * v + 2])
            if abs(r.x) < 0.25 || r.y < 0.15 || r.y > 1.0 { continue }
            let q = SIMD3<Double>(Double(abs(r.x)), Double(r.y), Double(r.z))
            let d = F.cone(q)
            if d > 0.14 && d < 0.22 { ring.append(BobForm.bodySDF(q)) }
        }
        ring.sort()
        let level = (ring.isEmpty ? 0.0 : ring[ring.count / 2]) + UserDefaults.standard.double(forKey: "ArmRetractLevel")
        for v in 0..<n where !ranges[0].contains(v) && !ranges[1].contains(v) {
            let r = SIMD3(renderRest[3 * v], renderRest[3 * v + 1], renderRest[3 * v + 2])
            if abs(r.x) < 0.25 || r.y < 0.15 || r.y > 1.0 { continue }
            let q = SIMD3<Double>(Double(abs(r.x)), Double(r.y), Double(r.z))
            let d = F.cone(q)
            if d > 0.14 { continue }
            let w = d <= 0.02 ? Float(1) : 1 - smooth01(Float((d - 0.02) / 0.12))
            // nearest point of the armless egg's level surface (Newton along its own gradient): a smooth map, so the retracted skin cannot fold
            var t = q
            for _ in 0..<10 {
                let f = BobForm.bodySDF(t) - level, g = BobForm.eggGradient(t), l2 = simd_dot(g, g)
                if l2 < 1e-12 || abs(f) < 1e-7 { break }
                t -= g * (f / l2)
            }
            let sx: Float = r.x < 0 ? -1 : 1
            vs.append(Int32(v)); ds.append(SIMD3(sx * Float(t.x) - r.x, Float(t.y) - r.y, Float(t.z) - r.z)); ws.append(w)
            // the baked crease occlusion (mat channel) of the nub's skin goes with it: blend it to the armless egg's value at the target point
            let nb = BobForm.normal(q)
            aoB.append(Float(0.4 * BobForm.occlusion(q, nb)))
            let e = 1e-4
            var gr = SIMD3(BobForm.bodySDF(t + SIMD3(e, 0, 0)) - BobForm.bodySDF(t - SIMD3(e, 0, 0)),
                           BobForm.bodySDF(t + SIMD3(0, e, 0)) - BobForm.bodySDF(t - SIMD3(0, e, 0)),
                           BobForm.bodySDF(t + SIMD3(0, 0, e)) - BobForm.bodySDF(t - SIMD3(0, 0, e)))
            let gl = simd_length(gr); gr = gl > 1e-12 ? gr / gl : nb
            var occ = 0.0, wt = 1.0
            for k in 1...5 { let h = 0.05 * Double(k); occ += max(h - BobForm.bodySDF(t + gr * h), 0) / h * wt; wt *= 0.7 }
            aoE.append(Float(0.4 * min(max(occ * 1.1, 0), 1)))
        }
        armAOBaked = aoB; armAOEgg = aoE
        skinner.armRetractVertices = vs; skinner.armRetractRest = ds; skinner.armRetractWeight = ws
        let skipR = [armFirstIdx[0]..<(beanFirstIdx[0] + FootBean.vertexCount), armFirstIdx[1]..<(beanFirstIdx[1] + FootBean.vertexCount)]
        armCollar = ArmCollar.build(rest: renderRest, skip: skipR)
        skinner.armCollarVertices = armCollar.ids
        armRetractReady = true
    }

    /// Body-frame (+x convention) capsule geometry of an arm at sweep `S` (deg) and lift axis value `lift` (0 = the rest nub station line, 1 = the walk pose).
    func armGeometry(S: Float, lift: Float, capped: Bool = true) -> (a: SIMD3<Float>, b: SIMD3<Float>, r1: Float, r2: Float, f: Float) {
        armGeometry(el: ArmPath.armWalkElevation(S), sa: S * .pi / 180, lift: lift, xShift: 0, bodyLed: 0, capped: capped)
    }

    /// The idle override: the arm axis turned `w` of the way from the walk direction toward (`dirEl`, `dirSa`) (rad), the whole stub nudged `out` outward.
    func armGeometry(S: Float, lift: Float, dirEl: Float, dirSa: Float, w: Float, out: Float) -> (a: SIMD3<Float>, b: SIMD3<Float>, r1: Float, r2: Float, f: Float) {
        let el0 = ArmPath.armWalkElevation(S), sa0 = S * .pi / 180
        return armGeometry(el: el0 + (dirEl - el0) * w, sa: sa0 + (dirSa - sa0) * w, lift: lift, xShift: out * w, bodyLed: w * (1 - armReachW))
    }

    func armGeometry(el: Float, sa: Float, lift: Float, xShift: Float, bodyLed: Float = 0, capped: Bool = true) -> (a: SIMD3<Float>, b: SIMD3<Float>, r1: Float, r2: Float, f: Float) {
        let W = ArmPath.armWalkRoot
        let d = SIMD3<Float>(cosf(el) * cosf(sa), sinf(el), cosf(el) * sinf(sa))
        let aw = SIMD3<Float>(Float(W.x) + xShift, Float(W.y), Float(W.z)), bw = aw + d * Float(W.length)      // the shoulder is a fixed interior point of the body (W1c): only the direction turns
        let ar = SIMD3<Float>(Float(BobForm.armTop.x), Float(BobForm.armTop.y), Float(BobForm.armTop.z))
        let br = SIMD3<Float>(Float(BobForm.armTip.x), Float(BobForm.armTip.y), Float(BobForm.armTip.z))
        let l = lift
        var aF = ar + (aw - ar) * l, bF = br + (bw - br) * l
        let r2F = Float(BobForm.armTipR) + (Float(W.r2) - Float(BobForm.armTipR)) * l
        armRawTip = bF
        // THE global arm cap (ArmCap): whatever a move asks for, the arm never stands out further than the wave's thumb
        var bC = bF
        if ArmCap.enabled && capped {
            let f = ArmCap.fuse(a: SIMD3<Double>(aF), b: SIMD3<Double>(bF))
            aF = SIMD3<Float>(f.a)
            bC = SIMD3<Float>(ArmCap.clampTip(a: f.a, b: f.b, r2: Double(r2F), limit: ArmCap.limit(bodyLed: Double(max(bodyLed, armShortW)))))
        }
        return (aF, bC, Float(BobForm.armTopR) + (Float(W.r1) - Float(BobForm.armTopR)) * l,
                r2F, Float(BobForm.armFlatten) + (1 - Float(BobForm.armFlatten)) * l)
    }

    func driveArms(_ sim: SoftBody, _ skinner: Skinner, _ dt: Float) {
        guard beanFirstIdx.count == 2, armFirstIdx.count == 2 else { return }
        // lift axis spring: a smooth lift over ~0.5 s with the sweep at full amplitude from the first step, an under-damped release (2.3 Hz, zeta 0.30)
        let tgt: Float = (armWalkWant > 0 || armReachW > 0) ? 1 : 0
        let om: Float = tgt > 0 ? 9.5 : 2 * .pi * 2.3, ze: Float = tgt > 0 ? 1 : 0.30
        armLiftV += (om * om * (tgt - armLift) - 2 * ze * om * armLiftV) * dt
        armLift += armLiftV * dt
        armLift = min(1.05, max(-0.4, armLift))
        if tgt == 0 && abs(armLift) < 0.004 && abs(armLiftV) < 0.08 { armLift = 0; armLiftV = 0 }
        let want = armWalkWant > 0 || armLift != 0 || armReachW > 0
        if want { if armG <= 0 && armHold <= 0 { armSwapCount += 1 }; armHold = 0.7 } else { armHold = max(0, armHold - dt) }
        let gT: Float = (want || armHold > 0) ? 1 : 0
        armG += max(-dt / 0.12, min(dt / 0.12, gT - armG))
        if armG <= 0.0001 {
            armG = 0
            if armWasOut { skinner.clearArmCapsules(); skinner.clearOverride(); armWasOut = false; nubPhi = [0, 0] }
            armDirDrawn = armDirW          // (no capsules drawn: nothing to ease)
            return
        }
        guard geom.valid else { return }
        let shortGoal: Float = (idleState.kind == .jacks || idleState.kind == .zoomies || idleState.kind == .slide || idleState.kind == .scoot || isFlipping || (armDirW > 0 && armReachW == 0)) ? 1 : 0
        armShortW += max(-dt / 0.25, min(dt / 0.15, shortGoal - armShortW))
        prepareArms(skinner)
        let ph = stridePhase
        armGaitW = ArmPath.armShiftStep(shiftW: armGaitW, target: gaitW, phase: ph, dt: dt)
        // A stance walker's arms quiet down for the last metre (the swing reaches 7 cm toward the partner every stride: it read as the skin sinking -6 cm and made the touch distance a moving target)
        var calmGoal: Float = 1
        if social != nil, ContactTouchMemory.exact.contains(steerID), case .walk(let wt, _) = script, simd_distance(position, wt) < ContactTuning.armCalmDistance { calmGoal = ContactTuning.armCalmSweep }
        armCalm += max(-dt / 0.3, min(dt / 0.3, calmGoal - armCalm))
        let sweep: Float = (armWalkWant >= 1 ? 1 : 0.5) * (1 + Self.runArmGain * runW) * armCalm
        if armScratch[0].count != ArmCapsule.vertexCount {
            armScratch = [[SIMD3<Float>](repeating: .zero, count: ArmCapsule.vertexCount), [SIMD3<Float>](repeating: .zero, count: ArmCapsule.vertexCount)]
            armStartScratch = armScratch
        }
        let att = sim.attractor, sya = att.squash, sxza = 1 / sya.squareRoot(), c0 = sim.restCentroid
        var armQ = att.rotation, armAnchor = att.anchor
        if volleyFitted { let fit = sim.bodyPose(iterations: 3); armQ = fit.rotation; armAnchor = fit.centroid }          // (volleyball: the capsules root in the body that is drawn, not in the attractor it lags)
        let RS = simd_float3x3(armQ) * simd_float3x3(diagonal: SIMD3(sxza, sya, sxza))
        let org = armAnchor - RS * c0
        // the idle arm override as drawn (glitch-hunt-r2): eased, never snapped
        var dirW = armDirW, dirEl = armDirEl, dirSa = armDirSa, dirOut = armDirOut
        if Self.armDirEase {
            if armDirW > 0.001 { armDirLastEl = armDirEl; armDirLastSa = armDirSa; armDirLastOut = armDirOut }
            armDirDrawn += max(-dt / Self.armDirEaseTime, min(dt / Self.armDirEaseTime, armDirW - armDirDrawn))
            if armDirDrawn < 0.0005 { armDirDrawn = 0 }
            dirW = armDirDrawn
            if armDirW <= 0.001 { dirEl = armDirLastEl; dirSa = armDirLastSa; dirOut = armDirLastOut }
        } else { armDirDrawn = armDirW }
        for si in 0..<2 {
            let sg: Float = si == 0 ? -1 : 1
            if armWalkWant > 0 {
                let S = ArmPath.armWalkSweepDeg(phase: ph, side: si == 0 ? -1 : 1, gaitW: armGaitW)
                var tgt = ArmPath.armWalkCentreDeg + (S - ArmPath.armWalkCentreDeg) * sweep
                if runW > 0.01 {        // the arms trail the stride and overshoot a little (underdamped spring), blended in with the run
                    runArmV[si] += ((tgt - runArmS[si]) * 700 - runArmV[si] * 22) * dt
                    runArmS[si] += runArmV[si] * dt
                    tgt += (runArmS[si] - tgt) * min(1, runW)
                } else { runArmS[si] = tgt; runArmV[si] = 0; if Self.walkPolish >= 2 { tgt = walkPolishArm(si, tgt, dt) } }
                armLastS[si] = tgt
            }
            nubPhi[si] = (armLastS[si] - ArmPath.armWalkCentreDeg) / 33
            let g = dirW > 0 ? armGeometry(S: armLastS[si], lift: armLift, dirEl: dirEl[si], dirSa: dirSa[si], w: dirW, out: dirOut) : armGeometry(S: armLastS[si], lift: armLift)
            armLastGeom[si] = g; armLastRawTip[si] = armRawTip
            ArmCapsule.fill(a: g.a, b: g.b, r1: g.r1, r2: g.r2, flatten: g.f, sigma: sg, into: &armScratch[si])
            let r = armGeometry(S: 25, lift: 0, capped: false)
            ArmCapsule.fill(a: r.a, b: r.b, r1: r.r1, r2: r.r2, flatten: r.f, sigma: sg, inflate: -0.002, into: &armStartScratch[si])
            for i in 0..<ArmCapsule.vertexCount { armScratch[si][i] = org + RS * armScratch[si][i]; armStartScratch[si][i] = org + RS * armStartScratch[si][i] }
        }
        skinner.armPos = armScratch; skinner.armStart = armStartScratch
        skinner.armBlend = armBlendNow
        skinner.armRetractMatrix = RS
        if ArmCap.enabled && ArmCap.collar && !armCollar.ids.isEmpty {
            armCollarTick &+= 1       // one side per tick (each side refreshes at 30 Hz): the bump moves a few mm per step
            ArmCollar.fill(armCollar, geoms: armLastGeom, M: RS, side: armCollarTick & 1, into: &skinner.armCollarDelta)
        } else { skinner.armCollarDelta = [] }
        if !armWasOut {
            // crease occlusion on the capsules' vertices (the mat channel, through the same override the wave uses; positions are not moved by it)
            var verts: [Int32] = []
            for s in 0..<2 { for i in 0..<ArmCapsule.vertexCount { verts.append(Int32(armFirstIdx[s] + i)) } }
            verts += skinner.armRetractVertices
            skinner.overrideVertices = verts
            skinner.overrideDelta = [SIMD3<Float>](repeating: .zero, count: verts.count)
            skinner.overrideMat = ArmCapsule.creaseAO + ArmCapsule.creaseAO + armAOBaked
            skinnerRef = skinner
            armWasOut = true
        }
        if armWasOut {
            let bl = armBlendNow, nR = armAOBaked.count, base = 2 * ArmCapsule.vertexCount
            if skinner.overrideMat.count == base + nR {
                for k in 0..<nR { skinner.overrideMat[base + k] = armAOBaked[k] + (armAOEgg[k] - armAOBaked[k]) * skinner.armRetractWeight[k] * bl }
            }
        }
    }

    // MARK: dining (finger food, fork food, sipping)

    enum DineMode { case finger, fork, sip }

    /// Callbacks into the tray (DiningSet) for one meal; set by GameCare. Everything is in world space.
    struct DineHooks {
        var piece: (Int) -> SIMD3<Float>           // world point bite `k` reaches for: the berry it takes (finger) / the food the fork stabs (fork)
        var begin: () -> Bool                      // the next piece leaves the plate / the fork takes a forkful
        var finish: () -> Void                     // swallowed: the piece / forkful is gone
        var cancel: () -> Void                     // dropped (grabbed mid-bite): the piece goes back on the plate
        var hold: (simd_float4x4) -> Void          // world transform of the piece in hand this frame (finger foods)
        // fork foods
        var fork = false
        var forkAppear: (SIMD3<Float>) -> Void = { _ in }          // the fork poofs into his hand at this world point (tines up)
        var holdFork: (simd_float4x4) -> Void = { _ in }           // world transform of the fork in hand (grip at the origin, tines toward +z)
        var releaseFork: () -> Void = {}                           // the fork poofs away
        var launch: () -> Void = {}                                // the toss: the forkful leaves the tines
        var holdBite: (simd_float4x4) -> Void = { _ in }           // world transform of the forkful in flight
        // drinks
        var straw: () -> SIMD3<Float> = { .zero }                  // world position of the tip of his own straw
        var level: (Float) -> Void = { _ in }                      // fraction of his share drunk so far, 0...1
    }
    var dineHooks: DineHooks?
    /// How this sitting goes (GameCare sets it with the hooks, from his hunger / thirst tier): `refuse` = he shakes his head at the tray and eats nothing,
    /// `pace` = beat speed (eager when famished), `levelBase` / `levelSpan` = the part of his drink share this sitting drains (a partial drink never
    /// empties the bottle). Defaults = the whole serving at the shared rate.
    struct DinePlan: Equatable { var refuse = false; var pace: Float = 1; var levelBase: Float = 0; var levelSpan: Float = 1
        /// Meal variance (feeding-old-r1, `DiningGroup.variance`): seconds he waits at his place before his first lean / first gulp, the longest random pause between bites or gulps, and the seed of those pauses. All 0 = lockstep as before.
        var startDelay: Float = 0; var pauseMax: Float = 0; var rngSeed: UInt64 = 0
        /// Motion variance (same switch): `motion` on = each bite / gulp plays a variant (chew, after-bite, finish) picked from `variantSeed`; `style` 0 eager / 1 savouring / 2 chatty; `glanceDir` = +1 / -1: the side of his nearest neighbour (a glance is a twist toward it);
        /// `board` hands out variants so two neighbours never play the same one at the same moment.
        var leanAt: Float = 0          // the group-clock moment his first lean may start (so his first chomp / gulp lands at the group's planned moment, not his lean)
        var motion = false; var style = 0; var variantSeed: UInt64 = 0; var glanceDir: Float = 1; var board: DineVariantBoard? = nil }
    var dinePlan = DinePlan()
    /// True while he shakes his head at a tray (the refusal): GameCare shows the "Not hungry" label for it.
    var isRefusing: Bool { if case .dine = script { return dinePlan.refuse }; return false }

    enum DinePhase { case lean, grab, straighten, chew, happy }
    struct DineState {
        var place = DiningPlace(stand: .zero, yaw: 0, mouth: .zero)
        var bitesLeft = 0
        var total = 0
        var mode = DineMode.finger
        var phase = DinePhase.lean
        var t: Float = 0
        var entered = false                         // the current phase's first tick has run
        var k = 0                                   // bite / gulp index within this meal
        var side = 1
        var reach = ReachPose()
        var from = ReachPose()                      // the pose a lean starts from
        var cur = ReachPose()                       // the pose applied last tick
        var miss: Float = 0
        var armS: Float = 0
        var holding = false
        var forkHeld = false
        var finished = false
        var flying = false                          // the toss: the bite has left the nub / tines and is in the air (or has landed in the mouth)
        var landed = false
        var launch = SIMD3<Float>(0, 0, 0)          // where it left
        var window = false                          // inside a chomp / gulp window (mouth may be open)
        var chewV = 0, afterV = 0, finishV = 0          // this bite's variants (0 = today's)
        var crouch: Float = 0.9
        var refined = 0                                 // closed-loop corrections made for this bite's reach
        var bias = SIMD3<Float>(0, 0, 0)                // the soft body's tip minus the model's, smoothed (kept from bite to bite)
        var biasKnown = false
        var extra: Float = 0                            // seconds the lean was held for the tip to arrive
        var bentOn = false
        var stepped = false                             // the one corrective step to his stand was made
        var bent: Float = 0                             // seconds from the lean's start to the straighten's start (bent at the plate)
        var grabS: Float = Float(ArmPath.nubGrabS)          // this bite's nub swing (meal-reach: solved per bite, a point on the same stub path; the old value 0.30 with -MealReach 0)
        var pauseTotal: Float = 0, pauseLook: Float = 0          // the pause after a bite (s), and the twist (rad) he glances with during it
        var wait: Float = 0                         // seconds still to stand at the place (the plan's start delay, then a pause after each bite / gulp): the lean has not started, so no pose is frozen
        var rng: UInt64 = 0
        init() {}
        init(place: DiningPlace, bitesLeft: Int, mode: DineMode) { self.place = place; self.bitesLeft = bitesLeft; total = bitesLeft; self.mode = mode }
    }
    var dine = DineState()

    // timeline (the shared rate: a bite is two beats of DiningTiming.beatPeriod, a gulp one)
    nonisolated static var dineBeat: Float { DiningTiming.beatPeriod }
    /// The tilted span of a food bite (lean + hold + grab + straighten) was ~0.8 s; the owner (2026-11-18): "they stay like that for like a whole second ... I don't want it that long": now ~0.3 s (`-MealReachFast 0` = the round-1 beats).
    private static var quick: Bool { GameCare.mealReach && GameCare.reachFast && GameCare.quickBend }
    /// The quick bend's beats and the dine-only attractor factor (tunables for `MealReachTests.testQuickSweep`).
    nonisolated static func devBeat(_ key: String, _ d: Float) -> Float { (DevArgs.enabled && UserDefaults.standard.object(forKey: key) != nil) ? Float(UserDefaults.standard.double(forKey: key)) : d }
    nonisolated(unsafe) static var quickLean: Float = devBeat("MealLeanBeat", 0.56), quickGrab: Float = devBeat("MealGrabBeat", 0.08), quickStraighten: Float = devBeat("MealStraightBeat", 0.30), quickStiff: Float = devBeat("MealDineStiff", 4.0)          // (dev args `-MealLeanBeat` `-MealGrabBeat` `-MealStraightBeat` `-MealDineStiff` for the captures)
    private static var tLean: Float { dineBeat * (quick ? quickLean : 0.40) }
    private static var tGrab: Float { dineBeat * (quick ? quickGrab : (GameCare.mealReach && GameCare.reachFast ? 0.12 : 0.15)) }
    private static var tStraighten: Float { dineBeat * (quick ? quickStraighten : 0.45) }
    private static var tHappy: Float { dineBeat * 1.1 }
    private static var tSipLean: Float { dineBeat * 0.6 }

    /// World position of a point given in rest coordinates, carried by the sim body's fitted pose.
    func bodyPointWorld(_ rest: SIMD3<Float>, sim: SoftBody, pose: (centroid: SIMD3<Float>, rotation: simd_quatf)) -> SIMD3<Float> {
        let sy = sim.attractor.squash, sxz = 1 / sy.squareRoot()
        let o = rest - sim.restCentroid
        return pose.centroid + simd_float3x3(pose.rotation) * SIMD3(o.x * sxz, o.y * sy, o.z * sxz)
    }
    func nubHoldRest(s: Float) -> SIMD3<Float> {
        DineGeometry.mirrored(DineGeometry.holdPoint(path: .nubToMouth, s: Double(s)), side: dine.side)
    }

    /// Where the piece sits on the nub right now (world): the nub's hold point on the path, carried by the sim body's fitted pose.
    func nubTipWorld(sim: SoftBody) -> SIMD3<Float> {
        let p = sim.bodyPose(iterations: 3)
        return bodyPointWorld(nubHoldRest(s: dine.armS), sim: sim, pose: (p.centroid, p.rotation))
    }
    /// Where his mouth is right now (world), for the sip.
    func mouthWorld(sim: SoftBody) -> SIMD3<Float> {
        let p = sim.bodyPose(iterations: 3)
        return bodyPointWorld(DineGeometry.mouthRest, sim: sim, pose: (p.centroid, p.rotation))
    }
    /// World transform of the fork in hand: the grip on the nub, the tines along the wrist direction for the current arm parameter.
    func forkMatrixWorld(sim: SoftBody) -> simd_float4x4 {
        let p = sim.bodyPose(iterations: 3)
        return forkMatrix(sim: sim, pose: (p.centroid, p.rotation))
    }
    func forkMatrix(sim: SoftBody, pose: (centroid: SIMD3<Float>, rotation: simd_quatf)) -> simd_float4x4 {
        let nub = bodyPointWorld(nubHoldRest(s: dine.armS), sim: sim, pose: pose)
        let R = simd_float3x3(pose.rotation)
        let z = simd_normalize(R * DineGeometry.forkDir(s: dine.armS, side: dine.side, grabS: Float(ArmPath.nubGrabS)))
        let x = simd_normalize(simd_cross(R * SIMD3<Float>(0, 1, 0), z)), y = simd_cross(z, x)
        let grip = nub
        return simd_float4x4(columns: (SIMD4(x, 0), SIMD4(y, 0), SIMD4(z, 0), SIMD4(grip, 1)))
    }
    var dineBitesLeft: Int { dine.bitesLeft }
    var dineHolding: Bool { dine.holding }
    var dineForkHeld: Bool { dine.forkHeld }
    /// Test hooks: where the dine timeline is, and whether the mouth may be open right now.
    var dinePhaseName: String { "\(dine.phase)" }
    var dineMouthWindow: Bool { dine.window }
    var dineReachMiss: Float { dine.miss }
    var dineArmS: Float { dine.armS }
    var dineFlying: Bool { dine.flying }
    var dineLanded: Bool { dine.landed }
    var dineLaunchWorld: SIMD3<Float> { dine.launch }
    /// The toss timeline (seconds): the nub's flick, and the flight to the mouth (from the end of the flick).
    nonisolated static var tossFlick: Float { dineBeat * 0.18 }
    nonisolated static var tossLand: Float { dineBeat * 0.42 }
    nonisolated static let tossArc: Float = 0.15
    var dineGulpIndex: Int { dine.k }
    var dineIsGrabbing: Bool { dine.phase == .grab }
    var dineIsSipping: Bool { dine.mode == .sip }
    /// True while a keyframe arm path (wave / nubToMouth) drives the skin override; with a walking capsule out this would be a double arm.
    var armPathActive: Bool { armActive }

    func dineAbort() {
        if dine.holding { dineHooks?.cancel(); dine.holding = false }
        if dine.forkHeld { dineHooks?.releaseFork(); dine.forkHeld = false }
        dine.flying = false; dine.landed = false
        armS = 0; dine.armS = 0
    }

    func lerpPose(_ a: ReachPose, _ b: ReachPose, _ u: Float) -> ReachPose {
        ReachPose(twist: a.twist + (b.twist - a.twist) * u, pitch: a.pitch + (b.pitch - a.pitch) * u,
                  roll: a.roll + (b.roll - a.roll) * u, squash: a.squash + (b.squash - a.squash) * u)
    }

    /// Solves the body-led reach for the current bite: `hold` is a point rigid with the body (rest coordinates), `target` a world point.
    func solveDineReach(_ sim: SoftBody, holds: (Int) -> SIMD3<Float>, target: SIMD3<Float>, crouch: Float) {
        var bestMiss = Float.infinity
        let m = geom.mid, w = SIMD2(px, pz) + rotXZ(geom.midOff, yaw)
        for side in (dine.mode == .sip ? [1] : [-1, 1]) {
            let r = DineGeometry.solveReach(hold: holds(side), target: target, m: m, w: SIMD3(w.x, sim.floorY + m.y, w.y), c0: sim.restCentroid,
                                            yaw: yaw, pitchBase: pitchBase, crouch: crouch, side: side)
            if r.miss < bestMiss { bestMiss = r.miss; dine.side = side; dine.reach = r.pose }
        }
        dine.miss = bestMiss
    }

    /// meal-reach-r1: the food reach with a radial freedom. The body-led solve reaches a shell of fixed radius about the planted pivot, so a piece nearer or farther than that shell was missed by up to 18 cm
    /// (the nub tip hung in the air and the piece slid to it). Per bite the nub swing `s` (a point on the same stub path: the arm is never longer) and the crouch (0.8 ... 1.0, as near the drawn
    /// variance depth as it can) are chosen so the tip meets the piece; the lean, twist, pitch and roll are solved as ever.
    /// How much higher (m per unit of lost height) the real body's centroid sits than the model's pinned pivot (measured in `MealReachTests`: 0.066 / 0.105 / 0.079 at crouch 0.85 / 0.75 / 0.80).
    nonisolated static let dineRise: Float = 0.42
    /// The soft body's tip-minus-model bias in the BODY frame (yaw only) from the last settled bite of any diner: the first bite of the next diner starts from it (the sag is the same on every body), so the swing / crouch are chosen for the real tip, not the model's.
    nonisolated(unsafe) static var sharedBiasBody: SIMD3<Float>? = nil
    /// The reach solver's limits (tunables so `MealReachTests` can sweep them): the largest nub swing, the deepest crouch, the largest forward pitch.
    nonisolated(unsafe) static var dineSMax: Float = 0.65, dineCrouchMin: Float = 0.75, dinePitchMax: Float = 0.5
    /// Closed loop for the grab: the model and the soft body differ (the body lags and sags), so from half way through the lean the tip's real position is compared with the model's for the pose being
    /// applied; the (smoothed) difference shifts the target for a warm re-solve of the turn / pitch / roll (the arm parameter, the side and the crouch stay). Returns the real tip-to-piece distance.
    @discardableResult
    func refineDineReach(_ sim: SoftBody, piece: SIMD3<Float>) -> Float {
        let m = geom.mid, w2 = SIMD2(px, pz) + rotXZ(geom.midOff, yaw)
        let cr = dine.reach.squash, side = dine.side
        let w = SIMD3<Float>(w2.x, sim.floorY + m.y + Self.dineRise * (1 - cr), w2.y)
        let holdNow = DineGeometry.mirrored(DineGeometry.holdPoint(path: .nubToMouth, s: Double(dine.armS)), side: side)
        let hold = DineGeometry.mirrored(DineGeometry.holdPoint(path: .nubToMouth, s: Double(dine.grabS)), side: side)
        let cur = dine.cur
        let wCur = SIMD3<Float>(w2.x, sim.floorY + m.y + Self.dineRise * (1 - cur.squash), w2.y)
        let model = DineGeometry.reachTip(hold: holdNow, pose: cur, m: m, w: wCur, c0: sim.restCentroid, yaw: yaw, pitchBase: pitchBase)
        let bp = sim.bodyPose(iterations: 3)
        let actual = bodyPointWorld(holdNow, sim: sim, pose: (bp.centroid, bp.rotation))
        let raw = actual - model
        // the soft body lags the pose while it moves, so the difference only means something once it has nearly arrived (65 % of the lean on): before that the bias of the last bite (the sag is the same
        // at the same place) is used; the bias starts at 0 for a diner's first bite
        if dine.t / Self.tLean >= (Self.quick ? 0.5 : 0.65) || dine.phase == .grab { dine.bias = dine.biasKnown ? dine.bias + (raw - dine.bias) * 0.5 : raw; dine.biasKnown = true; let bxz = rotXZ(SIMD2(dine.bias.x, dine.bias.z), -yaw); Self.sharedBiasBody = SIMD3(bxz.x, dine.bias.y, bxz.y) }
        dine.refined += 1
        if Self.quick, dine.phase == .lean, dine.refined == 3, dine.biasKnown { solveDineReachRadial(sim, target: piece, crouch: dine.reach.squash) }          // (the bias is now measured: re-pick the swing and crouch for the real tip, not only the turn / pitch / roll)
        let err = simd_distance(actual, piece)
        if err > 0.004 {          // (a tip already within 0.4 cm keeps its pose: no re-solve, so the lean and the brows are not disturbed)
            let r = DineGeometry.solveReach(hold: hold, target: piece - dine.bias, m: m, w: w, c0: sim.restCentroid, yaw: yaw, pitchBase: pitchBase, crouch: cr, side: side, start: dine.reach, pitchMax: Self.dinePitchMax, rollMax: 0.18)
            dine.reach = r.pose
        }
        return err
    }

    func solveDineReachRadial(_ sim: SoftBody, target tgt: SIMD3<Float>, crouch pref: Float) {
        var target = tgt
        if Self.quick {
            if dine.biasKnown { target = tgt - dine.bias }
            else if let b = Self.sharedBiasBody { let xz = rotXZ(SIMD2(b.x, b.z), yaw); dine.bias = SIMD3(xz.x, b.y, xz.y); target = tgt - dine.bias }
        }
        let m = geom.mid, w2 = SIMD2(px, pz) + rotXZ(geom.midOff, yaw)
        let std = Float(ArmPath.nubGrabS)
        func solve(_ sg: Float, _ cr: Float, fast: Bool) -> (side: Int, r: (pose: ReachPose, miss: Float)) {
            let w = SIMD3<Float>(w2.x, sim.floorY + m.y + Self.dineRise * (1 - cr), w2.y)          // (the soft body stands this much higher than the pinned model when crouched: measured 0.4 (1 - crouch))
            var best: (side: Int, r: (pose: ReachPose, miss: Float))?
            for side in [-1, 1] {
                let r = DineGeometry.solveReach(hold: DineGeometry.mirrored(DineGeometry.holdPoint(path: .nubToMouth, s: Double(sg)), side: side), target: target, m: m, w: w, c0: sim.restCentroid,
                                                yaw: yaw, pitchBase: pitchBase, crouch: cr, side: side, fast: fast, pitchMax: Self.dinePitchMax, rollMax: 0.18)
                if best == nil || r.miss < best!.r.miss { best = (side, r) }
            }
            return best!
        }
        func cost(_ miss: Float, _ sg: Float, _ cr: Float) -> Float { miss + 0.05 * abs(cr - pref) + 0.03 * abs(sg - std) }
        var bs = std, bc = pref
        var bestM = solve(std, pref, fast: true).r.miss, bestC = cost(bestM, std, pref)
        if bestM > 0.006 {
            // every (swing, crouch) pair on a coarse grid with the cheap solve (the staged search missed the best pair: both too-near and too-far pieces then missed by 4-10 cm)
            let sgs: [Float] = [0.05, 0.15, 0.30, 0.45, Self.dineSMax]
            let crs: [Float] = [pref, Self.dineCrouchMin, 0.5 * (Self.dineCrouchMin + 1), 1.0]
            for sg in sgs { for cr in crs where !(sg == std && cr == pref) {
                let m = solve(sg, cr, fast: true).r.miss, c = cost(m, sg, cr)
                if c < bestC { bestC = c; bs = sg; bc = cr; bestM = m }
            } }
        }
        let fin = solve(bs, bc, fast: false)
        dine.side = fin.side; dine.reach = fin.r.pose; dine.miss = fin.r.miss; dine.grabS = bs; dine.crouch = bc
    }

    func applyDine(_ sim: SoftBody, _ skinner: Skinner, pose: ReachPose, mouth: Float, eyes: Float, pulse: Float) {
        dine.cur = pose
        twist = pose.twist * amplitude
        self.pitch = pose.pitch * amplitude
        self.roll = pose.roll * amplitude
        self.squash = pose.squash * (1 - MotionCurve.pulseDepth * pulse)
        pivotSide = nil
        mouthOpen = mouth
        skinner.setEyeOpenness(eyes)
        updateBrowCounter(sim, skinner)
    }

    /// While he dines the brows must never read angry: the skinner turns any brow that the lean / turn makes slant down (as the game camera sees it) back
    /// up to flat. Only active during dining; the rest face is untouched.
    func updateBrowCounter(_ sim: SoftBody, _ skinner: Skinner) { skinner.browCounterOn = true }

    func runDine(_ sim: SoftBody, _ skinner: Skinner, _ dt: Float) {
        poseOn = true; ensureFeet(sim)
        // hand-off: the walking arm capsules must be swapped out (0.12 s) before anything reaches; nothing starts while one is out
        if armCapsuleOut || armLift != 0 { armLift = 0; armLiftV = 0; armHold = 0; return }
        if dinePlan.refuse { runRefuse(sim, skinner, dt); return }
        if dine.mode == .sip { runSip(sim, skinner, dt); return }
        if armBuilding || armKeyframes[ArmPath.nubToMouth.name] == nil { return }          // path still precomputing: stand and wait
        guard let h = dineHooks else { return }
        if !armActive { armActive = true; armPathName = ArmPath.nubToMouth.name; armT = 0; armBlend = 0 }
        let clockWait = dine.k == 0 && dine.phase == .lean && !dine.entered && (dinePlan.board.map { $0.clock < dinePlan.leanAt } ?? false)
        if dine.bentOn { dine.bent += dt }
        #if targetEnvironment(simulator)
        if dine.bentOn, dine.mode == .finger, let hh = dineHooks, MealTrace.poseOn, dine.entered || dine.phase != .lean { MealTrace.log("tip \(steerID) k\(dine.k) \(dine.phase) bent=\(String(format: "%.3f", dine.bent)) err=\(String(format: "%.1f", simd_distance(nubTipWorld(sim: sim), hh.piece(dine.k)) * 100))") }
        #endif
        let waiting = clockWait || (dine.wait > 0 && dine.phase == .lean)          // (meal variance: he stands at his place, breathing, until his turn to lean)
        if waiting { if !clockWait { dine.wait -= dt } } else { dine.t += dt * dinePlan.pace }
        let grabS = Float(ArmPath.nubGrabS)
        var pose = ReachPose()
        var armTarget: Float = 0, mouth: Float = 0, eyes: Float = 1, pulse: Float = 0
        dine.window = false
        var snap: Float?

        switch dine.phase {
        case .lean:
            if waiting { pose.twist = dinePauseTwist(); break }
            if !dine.entered {                      // first tick of this lean: solve the reach (turn / pitch / roll about the planted feet)
                dine.entered = true
                dine.refined = 0; dine.extra = 0; dine.bent = 0; dine.bentOn = true
                dine.from = ReachPose()
                dine.crouch = dinePlan.motion ? 0.8 + 0.2 * VarianceRNG.unit(&dine.rng) : 0.9
                if dine.mode == .fork {
                    let target = h.piece(dine.k)
                    solveDineReach(sim, holds: { s in
                        DineGeometry.mirrored(DineGeometry.holdPoint(path: .nubToMouth, s: Double(grabS)), side: s)
                            + DineGeometry.forkDir(s: grabS, side: s, grabS: grabS) * DineGeometry.forkLength
                    }, target: target, crouch: dine.crouch)
                } else {
                    let berry = h.piece(dine.k) + (GameCare.mealReach ? .zero : SIMD3(0, 0.02, 0))
                    dine.grabS = grabS
                    if GameCare.mealReach { solveDineReachRadial(sim, target: berry, crouch: dine.crouch) }
                    else { solveDineReach(sim, holds: { DineGeometry.mirrored(DineGeometry.holdPoint(path: .nubToMouth, s: Double(grabS)), side: $0) },
                                          target: berry, crouch: dine.crouch) }
                }
                armSide = dine.side
                if dine.mode == .fork && !dine.forkHeld {            // a small puff at his nub and the fork pops into his hand, tines up
                    dine.forkHeld = true
                    let bp = sim.bodyPose(iterations: 3)
                    h.forkAppear(bodyPointWorld(nubHoldRest(s: 0), sim: sim, pose: (centroid: bp.centroid, rotation: bp.rotation)))
                }
            }
            var tipErr: Float = 0
            if GameCare.mealReach, dine.mode == .finger, dine.t / Self.tLean >= (Self.quick ? 0.25 : 0.4) { tipErr = refineDineReach(sim, piece: h.piece(dine.k)) }
            let u = MotionCurve.spring(dine.t / Self.tLean)
            pose = lerpPose(dine.from, dine.reach, u)
            armTarget = dine.grabS * min(1, dine.t / Self.tLean * 1.2)
            if dine.t >= Self.tLean {
                // (meal-reach: the lean waits, at most 0.25 s, for the tip to be within 0.6 cm of the piece)
                // (a diner's FIRST bite always holds the same 0.2 s: the meal variance's first-chomp gaps (>= 0.25 s) must not depend on how far the tip happened to be)
                let hold = GameCare.mealReach && dine.mode == .finger && !Self.quick && (GameCare.reachFast ? (dine.k == 0 ? dine.extra < 0.2 : (tipErr > 0.010 && dine.extra < 0.15)) : (tipErr > 0.006 && dine.extra < 0.25))
                if hold { dine.extra += dt; dine.t = Self.tLean }
                else { dine.phase = .grab; dine.t = 0; dine.entered = false }
            }
        case .grab:
            if GameCare.mealReach, dine.mode == .finger { refineDineReach(sim, piece: h.piece(dine.k)) }
            pose = dine.reach; armTarget = dine.grabS
            if !dine.entered {
                dine.entered = true
                if dine.mode == .finger { MealTrace.log("reach \(steerID) k\(dine.k) tipToPiece=\(String(format: "%.2f", simd_distance(nubTipWorld(sim: sim), h.piece(dine.k)) * 100))cm miss=\(String(format: "%.2f", dine.miss * 100)) s=\(String(format: "%.2f", dine.grabS)) crouch=\(String(format: "%.2f", dine.crouch)) at=\(String(format: "%.2f,%.2f", px, pz))") }
            }
            if !dine.holding, h.begin() { dine.holding = true }
            if dine.t >= Self.tGrab {
                if dine.mode == .finger { MealTrace.log("bent \(steerID) k\(dine.k) \(String(format: "%.3f", dine.bent))s") }
                dine.phase = .straighten; dine.t = 0; dine.entered = false
            }
        case .straighten:
            let u = MotionCurve.spring(dine.t / Self.tStraighten)
            pose = lerpPose(dine.reach, ReachPose(), u)
            armTarget = dine.t < 0.6 * Self.tStraighten ? dine.grabS : 0.02        // the nub cocks back (still the stub, never longer) for the flick
            if dine.t >= Self.tStraighten {
                if dine.mode == .finger { MealTrace.log("span \(steerID) k\(dine.k) \(String(format: "%.3f", dine.bent))s") }
                dine.bentOn = false; dine.phase = .chew; dine.t = 0; dine.entered = false; dinePickVariants()
            }
        case .chew:
            // THE TOSS: a quick flick of the stub (the nub swings forward, never longer than its rest length) launches the bite in a small arc into his
            // mouth; the mouth opens just before it lands, then a chomp with a squash pulse and a happy wiggle, a second chomp, swallow.
            let b = Self.dineBeat, flickEnd = Self.tossFlick, landT = Self.tossLand
            if dine.t < flickEnd { snap = 0.02 + (grabS - 0.02) * smooth01(dine.t / flickEnd) } else { armTarget = 0 }
            if dine.holding && !dine.flying && dine.t >= flickEnd {
                dine.flying = true; dine.landed = false
                dine.launch = heldPointWorld(sim)
                if dine.mode == .fork { h.launch() }
            }
            if dine.flying && dine.t >= landT { dine.landed = true }
            // chew variants (meal variance; 0 = today): 0 two chomps, 1 three quick small chomps, 2 one slow big "savour" chomp with the eyes closed
            let chomps: [(s: Float, e: Float, a: Float)] = dine.chewV == 1 ? [(0.28, 0.42, 0.65), (0.48, 0.62, 0.65), (0.68, 0.82, 0.65)]
                : dine.chewV == 2 ? [(0.26, 0.86, 1.0)] : [(0.30, 0.50, 0.9), (0.64, 0.82, 0.9)]
            var mo: Float = 0
            for c in chomps { mo = max(mo, smooth01((dine.t - c.s * b) / (0.10 * b)) * (1 - smooth01((dine.t - c.e * b) / (0.08 * b))) * c.a) }
            mouth = min(1, mo)
            dine.window = chomps.contains { dine.t > ($0.s - 0.02) * b && dine.t < ($0.e + 0.10) * b }
            if dine.chewV == 2 { eyes = 1 - 0.85 * smooth01((dine.t - 0.2 * b) / (0.1 * b)) * (1 - smooth01((dine.t - 0.9 * b) / (0.1 * b))) }
            pulse = dine.chewV == 1 ? max(MotionCurve.pulse((dine.t - landT) / (0.22 * b)), MotionCurve.pulse((dine.t - 0.5 * b) / (0.22 * b)), MotionCurve.pulse((dine.t - 0.7 * b) / (0.22 * b))) * 0.7
                : dine.chewV == 2 ? MotionCurve.pulse((dine.t - 0.4 * b) / (0.5 * b)) * 1.1
                : max(MotionCurve.pulse((dine.t - landT) / (0.30 * b)), MotionCurve.pulse((dine.t - 0.66 * b) / (0.30 * b)))
            if dine.t > landT {                         // after the bite: 0 the happy roll wiggle (today), 1 a squash bounce (feet planted), 2 an eyes-closed slow sway, 3 a glance toward a neighbour and back
                let env = smooth01((dine.t - landT) / (0.05 * b)) * (1 - smooth01((dine.t - 0.9 * b) / (0.1 * b)))
                let ph = (dine.t - landT) / max(0.9 * b - landT, 0.1)
                switch dine.afterV {
                case 1: pose.squash = 1 - 0.05 * env * abs(sinf(2 * .pi * 1.5 * ph))
                case 2: pose.roll = 0.05 * sinf(2 * .pi * 0.8 * (dine.t - landT) / (0.9 * b)) * env; eyes = min(eyes, 1 - 0.7 * env)
                case 3: pose.twist = 0.25 * dinePlan.glanceDir * sinf(.pi * min(max(ph, 0), 1)) * env
                default: pose.roll = 0.06 * sinf(2 * .pi * (dine.t - landT) / (0.3 * b)) * env
                }
            }
            if dine.holding && dine.t > 0.56 * b { dine.holding = false; dine.flying = false; dine.landed = false; h.finish(); dine.bitesLeft -= 1 }
            if dine.t >= b {
                if dine.bitesLeft > 0 { dine.k += 1; dine.phase = .lean; dine.t = 0; dine.entered = false; armTarget = 0; dinePlan.board?.release(steerID); dineStartPause() }
                else { dine.phase = .happy; dine.t = 0; dinePlan.board?.release(steerID); dine.finishV = dinePlan.motion ? (dinePlan.style + dine.k) % 3 : 0 }
            }
        case .happy:
            // happy: eyes fully closed (like the wave's closes) and one squash pulse, then he is done
            eyes = 0
            pulse = MotionCurve.pulse(dine.t / Self.tHappy)
            armTarget = 0
            dineFinishMotion(&pose, &eyes)
            if dine.t >= Self.tHappy { dine.finished = true }
        }
        // the arm follows its target with the shared spring-less slew (rates in path units per second), so s never jumps
        let rate: Float = 3.2 * dinePlan.pace
        if let snap { armS = snap } else { armS += max(-rate * dt, min(rate * dt, armTarget - armS)) }
        dine.armS = armS
        applyDine(sim, skinner, pose: pose, mouth: mouth, eyes: eyes, pulse: pulse)
        sendHeld(sim)
        if dine.finished { dineDone(sim, skinner) }
    }

    /// What he holds rides the nub (a piece at the nub's tip, or the fork by its grip); the first frames of a grab blend from the plate / the tray
    /// to the nub so a small reach miss is not a pop. Sent after the brain tick AND again after the frame's last sim step (`refreshHeld`).
    func sendHeld(_ sim: SoftBody) {
        guard let h = dineHooks, dine.holding || dine.forkHeld else { return }
        let bp = sim.bodyPose(iterations: 3)
        let bpp = (centroid: bp.centroid, rotation: bp.rotation)
        if dine.forkHeld { h.holdFork(forkMatrix(sim: sim, pose: bpp)) }
        guard dine.holding else { return }
        var p: SIMD3<Float>
        if dine.flying {
            // the toss: a small arc from where the bite left to his mouth (which moves with the body); it stays in the mouth until it is swallowed
            let u = min(1, max(0, (dine.t - Self.tossFlick) / (Self.tossLand - Self.tossFlick)))
            let target = bodyPointWorld(DineGeometry.mouthRest, sim: sim, pose: bpp)
            p = dine.launch + (target - dine.launch) * u + SIMD3(0, Self.tossArc * 4 * u * (1 - u), 0)
        } else if dine.mode == .fork { return }
        else {
            p = bodyPointWorld(nubHoldRest(s: dine.armS), sim: sim, pose: bpp)
            if dine.phase == .grab { let q = h.piece(dine.k); p = q + (p - q) * smooth01(dine.t / Self.tGrab) }
        }
        // the flying piece shrinks over the last 20% of the arc: it goes INTO his mouth instead of covering his face
        var k: Float = 1
        if dine.flying { let u = min(1, max(0, (dine.t - Self.tossFlick) / (Self.tossLand - Self.tossFlick))); k = 1 - 0.6 * smooth01((u - 0.8) / 0.2) }
        let m = simd_float4x4(columns: (SIMD4(k, 0, 0, 0), SIMD4(0, k, 0, 0), SIMD4(0, 0, k, 0), SIMD4(p.x, p.y, p.z, 1)))
        heldDrawnPos = p          // (glitch-hunt-r3: where the held / tossed piece was drawn, for the dev glitch probe)
        if dine.mode == .fork { h.holdBite(m) } else { h.hold(m) }
    }

    /// World point of what he holds right now: the piece at the nub's tip, or the forkful on the tines.
    func heldPointWorld(_ sim: SoftBody) -> SIMD3<Float> {
        let bp = sim.bodyPose(iterations: 3)
        let pose = (centroid: bp.centroid, rotation: bp.rotation)
        if dine.mode == .fork {
            let m = forkMatrix(sim: sim, pose: pose)
            let g = SIMD3(m.columns.3.x, m.columns.3.y, m.columns.3.z), y = SIMD3(m.columns.1.x, m.columns.1.y, m.columns.1.z), z = SIMD3(m.columns.2.x, m.columns.2.y, m.columns.2.z)
            return g + z * DineGeometry.forkLength + y * DineGeometry.forkBiteLift
        }
        return bodyPointWorld(nubHoldRest(s: dine.armS), sim: sim, pose: pose)
    }

    /// Call after the last sim step of a frame: puts what he holds back on the nub for the pose the body actually has now (the body moves a
    /// few cm per fixed step in the straighten, so the pre-step transform would trail it).
    func refreshHeld(sim: SoftBody) {
        guard case .dine = script, dine.mode != .sip else { return }
        sendHeld(sim)
    }

    /// The sip: he tips his whole body until his mouth meets the tip of his own straw (hands-free), three gulps, a closed-eyes "ahh".
    /// A random pause (0 ... `dinePlan.pauseMax` s) before the next bite / gulp, from the plan's seed (deterministic per meal). 0 with the variance off.
    /// Seconds from the start of the first lean to the first chomp (a bite) / first gulp, at this pace: the group schedules the lean so the CHOMP lands where it planned.
    nonisolated static func dineLead(sip: Bool, pace: Float) -> Float {
        (sip ? tSipLean + 0.15 * dineBeat : tLean + tGrab + tStraighten + tossLand) / max(pace, 0.1)
    }
    func dineNextPause() -> Float {
        guard dinePlan.pauseMax > 0 else { return 0 }
        return dinePlan.pauseMax * VarianceRNG.unit(&dine.rng)
    }
    /// The pause after a bite / gulp: sometimes (motion variance) a short look at his neighbour or at the camera while he waits.
    func dineStartPause() {
        dine.wait = dineNextPause(); dine.pauseTotal = dine.wait; dine.pauseLook = 0
        guard dinePlan.motion, dine.wait > 0.1 else { return }
        let r = VarianceRNG.unit(&dine.rng)
        if r < 0.3 { dine.pauseLook = 0.28 * dinePlan.glanceDir } else if r < 0.5 { dine.pauseLook = max(-0.35, min(0.35, -wrapAngle(yaw) * 0.5)) }
    }
    func dinePauseTwist() -> Float {
        guard dine.pauseLook != 0, dine.pauseTotal > 0 else { return 0 }
        return dine.pauseLook * sinf(.pi * min(max(1 - dine.wait / dine.pauseTotal, 0), 1))
    }
    /// This bite's / gulp's variants, from the plan's shared seed through the group's board (two neighbours never hold the same chew variant, nor the same after-bite one, at the same moment;
    /// his own previous one is avoided too). Food: chew 3 x after-bite 4; a drink: 3 gulp variants.
    func dinePickVariants() {
        guard dinePlan.motion else { dine.chewV = 0; dine.afterV = 0; return }
        var s = dinePlan.variantSeed &+ UInt64(dine.k + 1) &* 0x9E3779B97F4A7C15 &+ UInt64(dinePlan.style + 1) &* 0xD1B54A32D192ED03
        let nC = dine.mode == .sip ? 4 : 3          // (a drink has four gulp variants, so three diners can always differ)
        let wantC = Int(VarianceRNG.next(&s) % UInt64(nC)), wantA = Int(VarianceRNG.next(&s) % 4)
        if let b = dinePlan.board {
            dine.chewV = b.pickChew(id: steerID, want: wantC, last: dine.chewV, k: dine.k, n: nC)
            dine.afterV = dine.mode == .sip ? 0 : b.pickAfter(id: steerID, want: wantA, last: dine.afterV, k: dine.k)
        } else { dine.chewV = wantC; dine.afterV = dine.mode == .sip ? 0 : wantA }
    }
    /// The finish: 0 today's closed-eyes pulse, 1 a roll wiggle, 2 a happy look at a neighbour.
    func dineFinishMotion(_ pose: inout ReachPose, _ eyes: inout Float) {
        let u = min(max(dine.t / Self.tHappy, 0), 1)
        switch dine.finishV {
        case 1: pose.roll = 0.07 * sinf(2 * .pi * 2 * u) * sinf(.pi * u)
        case 2: pose.twist = 0.25 * dinePlan.glanceDir * sinf(.pi * u); eyes = 0.4
        default: break
        }
    }

    func runSip(_ sim: SoftBody, _ skinner: Skinner, _ dt: Float) {
        guard let h = dineHooks else { return }
        let clockWait = dine.k == 0 && dine.phase == .lean && !dine.entered && (dinePlan.board.map { $0.clock < dinePlan.leanAt } ?? false)
        let waiting = clockWait || (dine.wait > 0 && (dine.phase == .lean || dine.phase == .grab || dine.phase == .chew))          // (meal variance: before the first lean, and between gulps)
        if waiting { if !clockWait { dine.wait -= dt } } else { dine.t += dt * dinePlan.pace }
        var pose = ReachPose()
        var mouth: Float = 0, eyes: Float = 1, pulse: Float = 0
        dine.window = false
        let b = Self.dineBeat
        switch dine.phase {
        case .lean, .grab:
            if waiting { pose.twist = dinePauseTwist(); break }
            if !dine.entered {
                dine.entered = true
                solveDineReach(sim, holds: { _ in DineGeometry.mouthRest }, target: h.straw(), crouch: 1.0)
            }
            pose = lerpPose(ReachPose(), dine.reach, MotionCurve.spring(dine.t / Self.tSipLean))
            if dine.t >= Self.tSipLean { dine.phase = .chew; dine.t = 0; dine.k = 0; dinePickVariants() }
        case .chew:                                     // the gulps
            pose = dine.reach
            if waiting { pose.twist += dinePauseTwist(); break }
            // gulp variants (meal variance; 0 = today): 0 quick gulp, 1 one long slurp with the eyes closed, 2 a sip with a little squash "ahh" after it
            let fall: Float = dine.chewV == 1 ? 0.78 : 0.55
            let w = smooth01((dine.t - 0.08 * b) / (0.14 * b)) * (1 - smooth01((dine.t - fall * b) / (0.2 * b)))
            mouth = w * (dine.chewV == 1 ? 0.7 : 0.55)
            if dine.chewV == 3 { mouth = max(w * 0.4, smooth01((dine.t - 0.5 * b) / (0.08 * b)) * (1 - smooth01((dine.t - 0.7 * b) / (0.08 * b))) * 0.35) }          // (a small double sip)
            dine.window = dine.t > 0.04 * b && dine.t < 0.78 * b
            pulse = MotionCurve.pulse((dine.t - 0.45 * b) / (0.5 * b))
            if dine.chewV == 1 { eyes = 1 - 0.85 * smooth01((dine.t - 0.1 * b) / (0.1 * b)) * (1 - smooth01((dine.t - 0.85 * b) / (0.12 * b))) }
            if dine.chewV == 2 { let ahh = smooth01((dine.t - 0.6 * b) / (0.1 * b)) * (1 - smooth01((dine.t - 0.9 * b) / (0.1 * b))); pose.squash = dine.reach.squash * (1 - 0.05 * ahh); eyes = 1 - 0.7 * ahh }
            h.level(dinePlan.levelBase + dinePlan.levelSpan * (Float(dine.k) + smooth01(dine.t / b)) / Float(max(dine.total, 1)))
            if dine.t >= b {
                dine.k += 1; dine.bitesLeft -= 1; dine.t = 0
                if dine.k < dine.total { dinePlan.board?.release(steerID); dineStartPause(); dinePickVariants() }
                if dine.k >= dine.total { h.level(dinePlan.levelBase + dinePlan.levelSpan); dine.phase = .straighten; dinePlan.board?.release(steerID); dine.finishV = dinePlan.motion ? (dinePlan.style + dine.k) % 3 : 0 }
            }
        case .straighten:
            pose = lerpPose(dine.reach, ReachPose(), MotionCurve.spring(dine.t / Self.tStraighten))
            if dine.t >= Self.tStraighten { dine.phase = .happy; dine.t = 0 }
        case .happy:
            eyes = 0
            pulse = MotionCurve.pulse(dine.t / Self.tHappy)
            dineFinishMotion(&pose, &eyes)
            if dine.t >= Self.tHappy { dine.finished = true }
        }
        applyDine(sim, skinner, pose: pose, mouth: mouth, eyes: eyes, pulse: pulse)
        if dine.finished { dineDone(sim, skinner) }
    }

    /// The refusal (Full / Quenched): he stands at the tray and shakes his head "no" (a quick yaw wobble about the planted feet, the same twist channel
    /// the reach uses; arms stay at rest, feet attached), eyes squinted, one small squash at the end. Nothing is held, nothing eaten.
    func runRefuse(_ sim: SoftBody, _ skinner: Skinner, _ dt: Float) {
        dine.t += dt
        let T = Self.refuseDuration
        var pose = ReachPose()
        let env = smooth01((dine.t - 0.25) / 0.15) * (1 - smooth01((dine.t - (T - 0.55)) / 0.35))
        pose.twist = 0.42 * sinf(2 * .pi * 2.4 * max(0, dine.t - 0.25)) * env
        let eyes = 1 - 0.55 * env
        let pulse = MotionCurve.pulse((dine.t - (T - 0.6)) / 0.45)
        applyDine(sim, skinner, pose: pose, mouth: 0, eyes: eyes, pulse: pulse)
        if dine.t >= T { dine.finished = true; dineDone(sim, skinner) }
    }
    static let refuseDuration: Float = 1.9

    func dineDone(_ sim: SoftBody, _ skinner: Skinner) {
        dinePlan.board?.release(steerID)
        dinePlan = DinePlan()
        skinner.setEyeOpenness(1); mouthOpen = 0
        skinner.browCounterOn = false
        if dine.forkHeld { dineHooks?.releaseFork(); dine.forkHeld = false }
        dineEnd(sim)
        postEvent(.ateTreat)          // (a friend may look over, hopeful; nobody leaves a spot)
        wantJoy()                     // a meal finished: a jump for joy once the meal lock is off
        finishScript(sim, after: true)
    }

    func dineEnd(_ sim: SoftBody) {
        armActive = false
        sim.targets.removeAll()
        sim.restoreStiffness()
        clearSkinOverride()
        armS = 0; dine.armS = 0
        armPathName = ArmPath.wave.name
    }


    /// Phase of the STRIDE: 0 at the left foot's contact, 0.5 at the right foot's (continuous across steps), from the step clock.
    var stridePhase: Float {
        let sf = feet.swingFrac * 0.5
        let base: Float = feet.side == 0 ? 1 - sf : 0.5 - sf
        var p = base + 0.5 * feet.stepU
        p -= floorf(p)
        return p
    }

    // MARK: touch play: held-up excitement (BlobBrain+Touch.swift drives it)

    var excitedScratch: [[SIMD3<Float>]] = [[], []]
    var excitedAO: [[Float]] = [[], []]
    private(set) var excitedOn = false

    /// While he is held he is happy: his feet dangle and swing softly (both together, a hair out of step, like legs hanging from one hip) and
    /// his arms lift a little (the wave-path arm override at a low, slowly swaying amount). Render overrides only: no sim targets, the walk
    /// itself is untouched. `level` 0...1, `phase` in radians (about 1 Hz). The feet are the body-rigid beans, so they cannot be left behind
    /// or pulled apart.
    func driveExcited(sim: SoftBody, skinner: Skinner, dt: Float, level L: Float, phase ph: Float) {
        guard attached, beanFirstIdx.count == 2 else { return }
        let pose = sim.bodyPose(iterations: 3)
        sim.attractor.anchor = pose.centroid; sim.attractor.rotation = pose.rotation; sim.attractor.squash = 1
        if !geom.valid { geom = FootGeom(sim: sim) }
        guard geom.valid else { return }
        prepareBeans(sim, skinner)
        if beanScratch[0].count != FootBean.vertexCount {
            beanScratch = [[SIMD3<Float>](repeating: .zero, count: FootBean.vertexCount), [SIMD3<Float>](repeating: .zero, count: FootBean.vertexCount)]
        }
        fillBeansRigid(sim, into: &beanScratch, tuck: 0)
        for s in 0..<2 {
            let w = sinf(ph - (s == 0 ? 0 : 0.5))
            let d = pose.rotation.act(SIMD3<Float>(0, 0.012 * L * w * w, 0.05 * L * w))
            for i in 0..<FootBean.vertexCount { beanScratch[s][i] += d }
        }
        footShift = [.zero, .zero]
        commitBeans(sim, skinner, dt, want: L > 0.02)
        if let kf = armKeyframes[ArmPath.wave.name] {
            var verts: [Int32] = [], dl: [SIMD3<Float>] = [], mat: [Float] = []
            for (i, side) in [-1, 1].enumerated() {
                let s = L * (0.20 + 0.025 * sinf(ph + (i == 0 ? 0 : 0.6)))
                kf.evaluate(side: side, s: s, rotation: pose.rotation, delta: &excitedScratch[i], ao: &excitedAO[i])
                excitedS[i] = s
                verts += kf.side(side).vertices; dl += excitedScratch[i]; mat += excitedAO[i]
            }
            skinner.overrideVertices = verts; skinner.overrideDelta = dl; skinner.overrideMat = mat
            skinnerRef = skinner
        }
        excitedOn = true
    }

    /// The excitement is over: the arms go back to their rest skin (exactly), the beans are left to the walk's own hold-and-shrink.
    func endExcited() {
        guard excitedOn else { return }
        excitedOn = false
        clearSkinOverride()
    }

    // MARK: touch recovery

    func recover(_ sim: SoftBody, _ skinner: Skinner, _ dt: Float) {
        recoverT += dt
        if gaitRecover {
            gait.tick(sim, held: false, reduce: false)
            if !gait.isBusy { settleDone(sim) }
            return
        }
        let pose = sim.bodyPose(iterations: 6)
        let calm = sim.kineticEnergy() / sim.totalMass < 0.03 && sim.minY() < 0.04
        calmT = calm ? calmT + dt : 0
        if calmT > 0.5 || recoverT > 6 {
            gait.home = SIMD2(pose.centroid.x, pose.centroid.z)
            gait.facingYaw = yaw
            if pose.tilt > 0.5 {
                gaitRecover = true
                gait.returnHome(sim)
                if !gait.isBusy { settleDone(sim) }
            } else { settleDone(sim) }
        }
    }

    func settleDone(_ sim: SoftBody) {
        let pose = sim.bodyPose(iterations: 8)
        gait.home = SIMD2(pose.centroid.x, pose.centroid.z)
        gaitRecover = false
        activity = .idle
        script = .none
        poseW = 0
        restTimer = rand(1.0, 2.0)
        currentPose(sim)
    }
}

private extension Float {
    func clamped(_ a: Float, _ b: Float) -> Float { Swift.min(b, Swift.max(a, self)) }
}

/// The behaviour-side perks of one brain (set by GameCare from the Jelly's JellyPerks).
struct PerkFlags: Equatable {
    var bouncy = false, social = false, bedtime = false
}


/// splitmix64: the meal variance's tiny deterministic generator (a seed in, the same numbers out: tests and `-FoodSeed` takes repeat).
nonisolated enum VarianceRNG {
    static func next(_ s: inout UInt64) -> UInt64 {
        s &+= 0x9E3779B97F4A7C15
        var z = s
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
    /// 0 ..< 1
    static func unit(_ s: inout UInt64) -> Float { Float(next(&s) >> 40) / Float(1 << 24) }
}


/// Hands out the bite variants of one sitting (`DiningGroup`): at any moment no two diners hold the same chew variant, nor the same after-bite variant (tests read `chew` / `after`).
@MainActor
final class DineVariantBoard {
    nonisolated deinit {}          // (not an isolated deinit: it aborts on the iOS 26.2 runtime, see RoomSwitchTeardownTests)
    private(set) var chew: [Int: Int] = [:], after: [Int: Int] = [:]
    /// The sitting's clock (DiningGroup sets it every tick, seconds): the plans' `leanAt` is read against it.
    var clock: Float = 0
    nonisolated init() {}
    private func pick(_ d: inout [Int: Int], id: Int, want: Int, last: Int, n: Int, k: Int) -> Int {
        let others = Set(d.filter { $0.key != id }.values)
        var v = want % n
        for avoidLast in [k > 0, false] {
            for _ in 0..<n { if !others.contains(v) && !(avoidLast && v == last) { d[id] = v; return v }; v = (v + 1) % n }
        }
        d[id] = want % n; return want % n
    }
    func pickChew(id: Int, want: Int, last: Int, k: Int, n: Int = 3) -> Int { pick(&chew, id: id, want: want, last: last, n: n, k: k) }
    func pickAfter(id: Int, want: Int, last: Int, k: Int) -> Int { pick(&after, id: id, want: want, last: last, n: 4, k: k) }
    func release(_ id: Int) { chew[id] = nil; after[id] = nil }
}

extension DineVariantBoard: Equatable { nonisolated static func == (a: DineVariantBoard, b: DineVariantBoard) -> Bool { a === b } }
