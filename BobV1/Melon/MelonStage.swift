//
//  MelonStage.swift
//  Metal stage: MTKView subclass with touch handling, the controller that owns simulation + renderer
//  and drives the frame loop (port of the pointer / frame logic of main.js).
//

import SwiftUI
import MetalKit
import QuartzCore
import simd

// MARK: - SwiftUI wrapper

struct MelonStage: UIViewRepresentable {
    let model: MelonModel

    func makeCoordinator() -> MelonController { MelonController(model: model) }

    func makeUIView(context: Context) -> MelonStageView {
        let controller = context.coordinator
        let view = MelonStageView(frame: .zero, device: controller.device)
        controller.attach(to: view)
        if model.cutout {          // transparent: the SwiftUI backdrop shows through where nothing is drawn
            view.isOpaque = false; view.layer.isOpaque = false
            view.backgroundColor = .clear
            view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        }
        return view
    }

    func updateUIView(_ uiView: MelonStageView, context: Context) {}
}

// MARK: - View

let bobScaleCm: Float = 6      // 1 sim unit ~ 6 cm
let bobDensity: Float = 1.1    // gummy, g/cm^3

final class MelonStageView: MTKView, UIGestureRecognizerDelegate {
    weak var controller: MelonController?
    private(set) var activeTouches = 0
    private weak var heldScrollView: UIScrollView?

    override init(frame: CGRect, device: MTLDevice?) {
        super.init(frame: frame, device: device)
        colorPixelFormat = .bgra8Unorm
        framebufferOnly = true
        preferredFramesPerSecond = 60      // RateGovernor raises this to 120 on ProMotion when the GPU has headroom
        isMultipleTouchEnabled = true
        accessibilityIgnoresInvertColors = true          // Smart Invert must not invert the 3D scene
        isOpaque = true
        backgroundColor = UIColor(red: 0xE2 / 255, green: 0xDF / 255, blue: 0xDA / 255, alpha: 1)
        clearColor = MTLClearColor(red: 0.886, green: 0.875, blue: 0.855, alpha: 1)
        accessibilityLabel = "Interactive 3D Jelmiko. Drag it to squish, stretch and twist."
        accessibilityHint = "Drag the Jelmiko to stretch it, drag empty space to orbit, pinch to zoom, double tap to reset the view."
        accessibilityIdentifier = "melon-stage"

        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinched(_:)))
        pinch.cancelsTouchesInView = false
        pinch.delaysTouchesBegan = false
        pinch.delaysTouchesEnded = false
        pinch.delegate = self
        addGestureRecognizer(pinch)
        let dbl = UITapGestureRecognizer(target: self, action: #selector(doubleTapped(_:)))
        dbl.numberOfTapsRequired = 2
        dbl.cancelsTouchesInView = false
        dbl.delaysTouchesBegan = false
        dbl.delaysTouchesEnded = false
        dbl.delegate = self
        addGestureRecognizer(dbl)
        let single = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))     // game: a tap on the floor cancels a pending Blob selection
        single.cancelsTouchesInView = false
        single.delaysTouchesBegan = false
        single.delaysTouchesEnded = false
        single.delegate = self
        single.require(toFail: dbl)
        addGestureRecognizer(single)
        let pan = UIPanGestureRecognizer(target: self, action: #selector(photoPanned(_:)))          // Photo mode only: one finger orbits, two pan
        pan.minimumNumberOfTouches = 1; pan.maximumNumberOfTouches = 2
        pan.cancelsTouchesInView = false; pan.delaysTouchesBegan = false; pan.delaysTouchesEnded = false
        pan.delegate = self
        addGestureRecognizer(pan)
    }

    required init(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// The room's stage (Photo mode captures this view; the SwiftUI HUD is not part of it).
    nonisolated(unsafe) static weak var gameStage: MelonStageView?

    @objc private func photoPanned(_ g: UIPanGestureRecognizer) {
        guard PhotoCam.active, g.state == .changed else { return }
        let d = g.translation(in: self); g.setTranslation(.zero, in: self)
        if g.numberOfTouches >= 2 { PhotoCam.drag(dx: Float(d.x), dy: Float(d.y)) } else { PhotoCam.orbit(dx: Float(d.x), dy: Float(d.y)) }
    }

    override func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool { g is UIPanGestureRecognizer ? PhotoCam.active : super.gestureRecognizerShouldBegin(g) }

    // a11y (round-1023): in the game the stage is a CONTAINER of the room + one element per Jelbie (Accessibility/JelbieAccessibility.swift); the studio keeps one element.
    override var isAccessibilityElement: Bool { get { controller?.game != true } set {} }
    override var accessibilityElements: [Any]? {
        get { controller?.game == true ? controller?.a11y.allElements() : nil }
        set {}
    }
    override var accessibilityCustomRotors: [UIAccessibilityCustomRotor]? {
        get { controller?.game == true ? controller?.a11y.rotors() : nil }
        set {}
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        // Start at the screen's native scale; adaptScale (RenderScaler) steps it down under GPU load.
        let s = window?.screen.scale ?? traitCollection.displayScale
        contentScaleFactor = s
        // Deliver touches immediately even inside a ScrollView.
        var v: UIView? = superview
        while let cur = v {
            if let sv = cur as? UIScrollView { sv.delaysContentTouches = false; break }
            v = cur.superview
        }
    }

    // MARK: Scroll ownership

    private func enclosingScrollView() -> UIScrollView? {
        var v: UIView? = superview
        while let cur = v {
            if let sv = cur as? UIScrollView { return sv }
            v = cur.superview
        }
        return nil
    }

    private func claim() {
        guard activeTouches == 0 else { return }
        if let sv = enclosingScrollView(), sv.isScrollEnabled {
            heldScrollView = sv
            sv.isScrollEnabled = false
        }
    }

    private func release() {
        if let sv = heldScrollView { sv.isScrollEnabled = true }
        heldScrollView = nil
    }

    // MARK: Touches (UITouch identity = pointer id)

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        controller?.gfxWake()          // leave the 30 fps idle rest at once (the next draw may be 33 ms away)
        controller?.noteUserTouch()          // any finger restarts the night-idle bedtime clock
        PlayerPresence.touch()
        claim()
        RoomSwipe.touched(now: CACurrentMediaTime())          // any finger restarts the room swipe's 4 s idle clock
        controller?.swipeDown(touches: touches, first: activeTouches == 0, in: self)
        activeTouches += touches.count
        if PhotoCam.active { return }          // Photo mode: fingers move the camera, they never touch a Jelbie
        for t in touches {
            controller?.pointerDown(id: ObjectIdentifier(t), point: t.location(in: self), size: bounds.size, time: sane(t.timestamp))
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        controller?.swipeMove(touches: touches, in: self)
        if PhotoCam.active { return }
        for t in touches {
            controller?.pointerMove(id: ObjectIdentifier(t), point: t.location(in: self), size: bounds.size)
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { finish(touches) }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { finish(touches) }

    /// The touch's own timestamp (same uptime clock as CACurrentMediaTime) so delivery lag cannot eat the double-tap window; a stamp that is
    /// not on that clock (synthesized events) falls back to the delivery time.
    private func sane(_ ts: TimeInterval) -> Double? { abs(CACurrentMediaTime() - ts) < 1.0 ? ts : nil }

    private func finish(_ touches: Set<UITouch>) {
        controller?.swipeUp(touches: touches)
        for t in touches { controller?.pointerUp(id: ObjectIdentifier(t), time: sane(t.timestamp)) }
        activeTouches = max(0, activeTouches - touches.count)
        if activeTouches == 0 { release() }
    }

    // MARK: Gestures

    @objc private func pinched(_ g: UIPinchGestureRecognizer) {
        PlayerPresence.touch()
        guard g.state == .changed, g.scale > 0 else { return }
        if PhotoCam.active { PhotoCam.zoom(by: Float(g.scale)); g.scale = 1; return }
        controller?.pinch(scale: Float(g.scale))
        g.scale = 1
    }

    @objc private func doubleTapped(_ g: UITapGestureRecognizer) {
        PlayerPresence.touch()
        guard g.state == .ended else { return }
        if controller?.game == true { controller?.gameDoubleTap(g.location(in: self)) }     // game: a double tap on a Blob selects it (no camera reset)
        else { controller?.resetCamera() }
    }

    @objc private func tapped(_ g: UITapGestureRecognizer) {
        PlayerPresence.touch()
        if g.state == .ended, controller?.game == true { controller?.gameSingleTap(g.location(in: self)) }
    }

    func gestureRecognizer(_ a: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith b: UIGestureRecognizer) -> Bool { true }

    deinit {
        // The enclosing scroll view must never stay locked if the stage disappears mid-touch.
        MainActor.assumeIsolated { release() }
    }
}

// MARK: - Controller

private enum DragMode { case none, grab, orbit, pet, pending, cheeks }

/// Sub-part timers inside hopTick's big callees (brain / jelly / care sections): mean and LONGEST single call per window, printed on `[melon] hop parts`.
/// One array write per section (no allocation); the main thread only.
@MainActor enum HopDiag {
    enum Part: Int, CaseIterable { case bobBrain, bobJelly, bobCare, careFocus, careNeeds, careWidget, careNight, careSelect, otherBrain, otherJelly, tkPre, tkReact, tkCommands, tkIdle, tkSocial, tkPickSocial, tkPickIdle, tkPickWander, tkPick, tkScript, tkToy, tkDrivePose, tkDrive, tkExpr
        var label: String { ["bob brain.tick", "bob jelly.tick", "care.tick total", "care focus", "care needs", "care widget", "care nightrest+skip", "care select", "other brain.tick", "other jelly.tick", "tick: bag+timers", "tick: reactTick", "tick: commanded starts", "tick: idle gates+bodyMove+sleep", "tick: socialTick", "pick: socialMaybeStart", "pick: idleMaybeStart", "pick: wander goal", "tick: pickAutonomous total", "tick: runScript", "tick: toyPoseTick", "tick: drivePose", "tick: driveLimbs+activity", "tick: expression"][rawValue] } }
    static var sum = [Double](repeating: 0, count: Part.allCases.count)
    static var mx = [Double](repeating: 0, count: Part.allCases.count)
    static var wmx = [Double](repeating: 0, count: Part.allCases.count)          // longest call per PerfMeter window (brainTop)
    @inline(__always) static func lap(_ p: Part, _ t0: inout Double) {
        let t = CACurrentMediaTime(), d = t - t0; sum[p.rawValue] += d; if d > mx[p.rawValue] { mx[p.rawValue] = d }; if d > wmx[p.rawValue] { wmx[p.rawValue] = d }; t0 = t
    }
    static func take(steps: Int) -> String {
        let n = Double(max(steps, 1))
        let out = Part.allCases.map { String(format: "%@ %.2f/%.1f", $0.label, sum[$0.rawValue] / n * 1000, mx[$0.rawValue] * 1000) }.joined(separator: ", ")
        for i in sum.indices { sum[i] = 0; mx[i] = 0 }
        return out
    }
}

final class MelonController: NSObject, MTKViewDelegate {
    let model: MelonModel
    let device: MTLDevice?
    /// Game screen: living room backdrop, fixed camera, no orbit / zoom.
    let game: Bool

    let simMesh: SimMesh
    let renderMesh: RenderMesh
    let embedding: (tetOf: [UInt32], w: [Float])
    /// Every Jelly in the room (1 in the studio; 1...3 in the game). `actors[0]` is Bob: the touch play, meals, Clean, voice and the close-up are his.
    private(set) var actors: [JellyActor] = []
    /// The park's visitor bodies (Park/MelonController+Park.swift): ids continue after the roster's; empty outside the park. Stepped, skinned and drawn with the rest.
    var parkActors: [JellyActor] = []
    /// The per-Jelly bundle by id (same array as `actors`): brain, sim, skinner, profile / needs / grime / look / words, appearance, selected.
    var jellies: [JellyActor] { actors }
    private var sim: SoftBody { actors[0].sim }
    private var skinner: Skinner { actors[0].skinner }
    /// The Jelly in the tub when it is not Bob (nil otherwise).
    private var washer: JellyActor? {
        let b = model.care.bath
        return game && b.active && b.targetID > 0 ? actors.first { $0.id == b.targetID } : nil
    }
    /// The Jelly being touched in the close-up (Bob in the studio, in roaming and in the bath; the focused one otherwise): his sim, skinner, brain.
    /// `care.focusGroup.touchID` is the one source, so the hearts, the pet credit and the camera clamps agree with the stage.
    private var touchID: Int {
        get {
            guard game else { return 0 }
            if washer != nil { return washer!.id }                                  // the clean-up of another Jelly: the finger scrubs HIM
            return min(model.care.focusGroup.touchID, actors.count - 1)
        }
        set { if game { model.care.focusGroup.touchID = newValue } }
    }
    private var tSim: SoftBody { actors[touchID].sim }
    private var tSkinner: Skinner { actors[touchID].skinner }
    private var tBrain: BlobBrain? { actors[touchID].brain }
    /// A finger has him (grab, throw flight, getting back up): his brain stands aside. Only the touched Jelly.
    private func touchHolds(_ id: Int) -> Bool {
        id == touchID && (mode == .grab || actors[id].sim.grabbing || throwHold > 0 || model.touch.holdsBrain)
    }
    /// The Jelbies as accessibility elements, and the scripted fingers of their custom actions (Accessibility/).
    let a11y = JelbieA11yContainer()
    private var scriptedRun: ScriptedTouchRun?
    private let scriptPointers = [NSObject(), NSObject()]
    var renderer: MelonRenderer?
    private var rig = CameraRig()
    private weak var stageView: MelonStageView?

    // frame state
    private var lastTime: CFTimeInterval = 0
    private var acc: Float = 0
    private var simTime: Float = 0
    private var readoutT: Float = 0
    private var firstFrameDone = false
    /// The aspect the roaming polygon was built for (GameCamera.refreshRoam); rebuilt when it changes, and every sim's safety arena follows it.
    private var roamAspect: Float = 0
    private var roamHUDRevision = -1          // (HUDLayout.measuredRevision the floor's button cut-outs were built for)
    private func syncRoam(aspect: Float) {
        guard actors.count > 1 || !parkActors.isEmpty || (RoomTraffic.loneFloorLive && !model.preview && !model.care.tripActive && !model.care.raceBusy), (abs(aspect - roamAspect) > 0.005 || roamHUDRevision != HUDLayout.measuredRevision), !(game && model.care.volley.inScene), !PhotoCam.active else { return }          // (the 11-15 room round, T7: one alone at home gets the whole floor too; never a showcase stage, never while he is out; RoomRoam+Traffic.swift) (never through the photo / picker camera's pose: the Jelly Spring page releases `PhotoCam` only after the new room stage's first draws, and the floor built through that pose reached 2.75 u past the screen's bottom edge; `roamAspect` is not written before this guard passes, so the first draw after the release builds the floor)
        roamAspect = aspect; roamHUDRevision = HUDLayout.measuredRevision
        guard GameCamera.refreshRoam(aspect: aspect) != nil else { return }
        Self.applyRoomArena(actors: actors, parkActors: parkActors, bathFenceLifted: model.care.bath.fenceLifted)
        BlobBrain.roomWalkIn(actors.map(\.brain) + parkActors.map(\.brain))          // (remedy D1, RoomRoam+Traffic.swift: a free home body the new floor leaves outside walks back in)
    }
    /// Capture aid: -VisitorArenaGuard 0 = the old unguarded visitor loop (before / after from one build).
    nonisolated(unsafe) static var visitorArenaGuard = !(DevArgs.enabled && UserDefaults.standard.object(forKey: "VisitorArenaGuard") != nil && UserDefaults.standard.integer(forKey: "VisitorArenaGuard") == 0)
    /// The room's round wall goes back on every body that has one. A body whose wall is lifted (a racer, a show / café / guest-run body, the clean-up exit) keeps it lifted: for the
    /// roster that is the finite-wall rule, and visitors (the park's bodies, also the temporary race rivals) follow the same rule.
    static func applyRoomArena(actors: [JellyActor], parkActors: [JellyActor], bathFenceLifted: Bool) {
        for a in actors where a.sim.arenaRadius.isFinite && !(a.brain?.race.active ?? false) && !bathFenceLifted {
            a.sim.arenaCenter = GameCamera.arenaCenter; a.sim.arenaRadius = GameCamera.arenaRadius
        }
        for a in parkActors where !visitorArenaGuard || (a.sim.arenaRadius.isFinite && !(a.brain?.race.active ?? false)) {
            a.sim.arenaCenter = GameCamera.arenaCenter; a.sim.arenaRadius = GameCamera.arenaRadius
        }
    }
    private var lastNudge: Int
    private var lastReset: Int
    private var lastPaused = false
    private var lastCover = false
    var lastCam = CameraState()
    var haveCam = false
    private var aspectChecked = false                 // the drawable-vs-bounds aspect log, once
    private let massG: Float

    // drag state
    private var mode: DragMode = .none
    private var dragID: ObjectIdentifier?
    private var planeP = SIMD3<Float>(0, 0, 0)
    private var planeN = SIMD3<Float>(0, 0, -1)
    private var twist: Float = 0
    private var twist0: Float = 0
    private var second: (id: ObjectIdentifier, p: CGPoint)?
    private var last = CGPoint.zero

    // perf counters (all configurations; logged once per second)
    private var dbgFrames = 0
    private var dbgStart: CFTimeInterval = 0
    private var matCost = 0.0, matN = 0
    private var dbgCPU: Double = 0
    private var lastCPUFrameMs = 0.0          // the previous frame's own CPU time (no GPU wait)
    private var lastCPUMs = 0.0          // the last second's main-thread frame time (no GPU wait): the RateGovernor's CPU headroom check
    private var dbgWait: Double = 0
    private var dbgSim: Double = 0
    private var dbgSteps = 0
    private var dbgSkin: Double = 0
    /// Main-thread time per part of the frame, summed over the last second (printed as ms per frame on the `[melon] parts:` line).
    private enum Lap: Int, CaseIterable { case peers, makeRoom, watchdog, bob, audio, ears, others, careOthers, race, cafe, volley, park, groom, show, masks, decor, sleep, step, refit, skin, shoes, wear, mat, camera, encode
        var label: String { ["peers", "makeRoom", "watchdog", "bob brain", "audio", "ears", "other brains", "tickOthers", "race", "cafe", "volley", "park", "groom", "show", "masks+wear", "decor", "sleep check", "bodies step", "refit+held", "skin", "shoes", "wear", "mat writes", "camera+light", "encode"][rawValue] } }
    private var lap = [Double](repeating: 0, count: Lap.allCases.count)
    private var lapWinMax = [Double](repeating: 0, count: Lap.allCases.count)          // per PerfMeter window (brainTop)
    private var lapMax = [Double](repeating: 0, count: Lap.allCases.count)          // the longest single call of each part in the window: a stall shows here, not in the mean
    @inline(__always) private func lapEnd(_ l: Lap, _ t0: inout Double) { let t = CACurrentMediaTime(), d = t - t0; lap[l.rawValue] += d; if d > lapMax[l.rawValue] { lapMax[l.rawValue] = d }; if d > lapWinMax[l.rawValue] { lapWinMax[l.rawValue] = d }; t0 = t }
    private var dbgBrain: Double = 0, dbgStepOnly: Double = 0, dbgTouch: Double = 0, dbgHaptic: Double = 0
    // touch play (focus mode): the pet finger
    private var petPoint = CGPoint.zero
    private var restSurface: RestSurface?
    // the gesture decides the action (TouchGesture.swift): pet / tap / pick up / throw / cheeks pinch
    private var gesture = TouchGesture()
    private var pickArm = PickUpArm()          // double-tap-then-hold ON him = pick up
    private var gestureHit: SIMD3<Float>?
    private var cheekFingers: [(id: ObjectIdentifier, p: CGPoint)] = []
    private var tapUntil: CFTimeInterval = 0
    private var grabSamples: [(t: CFTimeInterval, q: SIMD3<Float>)] = []
    private var liftHeight: Float = 0
    private var throwHold: Float = 0
    private var touchSize = CGSize.zero
    /// Two-finger petting (PetLanes.swift): the pet-only lanes of the fingers after the primary one.
    private let lanes = PetLanes()

    #if DEBUG
    private var autoDrag = false
    private var autoT0: CFTimeInterval = 0
    private var autoStart = CGPoint.zero
    private var autoEnd = CGPoint.zero
    private var autoPhase = 0
    private var demo = false
    private var demoT0: CFTimeInterval = 0
    private var demoStep = 0
    private var demoStepT0: Double = 0
    private var demoFresh = false
    private var demoAnchor = CGPoint.zero
    private var demoUp = CGVector(dx: 0, dy: -1)    // screen-space px per world unit (camera up)
    private var demoRight = CGVector(dx: 1, dy: 0)  // screen-space px per world unit (camera right)
    #endif

    // Hopping (fixed-step time, so it honours pause and quarter speed)
    private var hopper = GaitDriver()
    private var wasHopping = false

    // BEGIN brain hook
    /// Capture aid: -BlobIdleMood happy|okay|grumpy pins the mood the idle behaviours read.
    private static let idleMoodOverride: BlobMood? = UserDefaults.standard.string(forKey: "BlobIdleMood").flatMap(BlobMood.init(rawValue:))
    /// Bob's autonomous brain (BlobBrain.swift). nil = the old hop-around. The game screen sets it (or flips `brain.enabled`);
    /// launching with `-BlobDemo wave|walk|idle|play|eat|drink|come|step|look` creates one with that scripted demo.
    var brain: BlobBrain? {
        get { actors[0].brain }
        set { actors[0].brain = newValue; if let b = newValue { wireRoster(b, id: 0); b.currentPose(sim) } }
    }

    /// The room's event bus (BlobBrain+React.swift): the brains post what they do, the others may react.
    lazy var eventBus: ReactionBus = {
        let bus = ReactionBus()
        bus.brains = { [weak self] in self?.socialBrains() ?? [] }
        DecorField.shared.onTopple = { [weak bus] pos in bus?.post(BusEvent(kind: .towerToppled, source: -1, pos: pos, piece: .blocks)) }
        SoccerEvents.sink = { [weak bus] e in bus?.handleSoccer(e) }          // soccer: goals cheered, fumbles giggled at, a ball rolling past startles (BlobBrain+React.swift)
        return bus
    }()

    /// Centre distance the Jellies keep from each other in the room (a body is ~1.4 wide; they may touch a little, never sit inside each other).
    static let jellyGap: Float = 1.4
    /// Positions of every Jelly at the start of the fixed step (the others steer by last step's positions, so the order they tick in does not matter).
    var peerSnapshot: [(pos: SIMD2<Float>, walking: Bool)] = []
    /// The walk board (move-board-r1): every brain publishes its movement intent here; nothing reads it yet. One per stage, handed to each brain in `wireRoster`.
    let walkBoard = WalkBoard()
    /// When each Jelbie last got a social heart (`socialHeart`).
    var socialHeartAt: [Int: Double] = [:]

    /// A heart over a Jelbie after a warm moment with another one (hug, bump, spin-hug, play, greeting ...): the selected one's through the touch hearts (his anchor), every other one's over his own head
    /// (the greeting hearts' layer). Subtle: at most one per Jelbie every 2.2 s, none in the close-up / a game.
    func socialHeart(_ id: Int, now: Double) {
        guard id < actors.count, now - (socialHeartAt[id] ?? -10) > 2.2 else { return }
        let care = model.care
        guard !care.race.active, !care.volley.active, !care.bath.active else { return }
        socialHeartAt[id] = now
        if actors[id].selected { model.touch.spawnHeart(now: now) }
        else if !care.focus.isActive { care.bubbleHub.spawnHeart(for: id, now: now) }
    }

    /// Wires one brain into the room: it steers around the other Jellies (a standing Jelly is an obstacle to everybody; between two walkers the
    /// lower id gives way) and walks by the room's floor rules.
    func wireRoster(_ b: BlobBrain, id: Int) {
        b.feature = JellyRoster.feature(slot: id)
        guard actors.count > 1 || !parkActors.isEmpty else { return }
        b.steerID = id
        b.board = walkBoard
        StoryHabitStore.shared.resolve = { [weak self] slot in self?.model.care.jelly(slot)?.character }          // (Story/: the slot of a body -> its Jelmiko, for the habit sampler)
        b.bus = eventBus
        b.peerGap = Self.jellyGap
        if id < actors.count { model.care.voice.ai.register(b, id: id) }            // AI hub: his naps / socials for the diary, and "go to sleep" for him
        // Jellies interacting (BlobSocial.swift): the other brains, and what a social does outside the brain (a heart, a light haptic for the one the player has)
        b.socialOthers = { [weak self, weak b] in self?.socialBrains().filter { $0 !== b } ?? [] }
        b.onSocial = { [weak self] e in
            guard let self, id < self.actors.count else { return }
            let now = CACurrentMediaTime()
            let selected = self.actors[id].selected
            switch e {
            case .boop:
                self.socialHeart(id, now: now)
                if selected, self.model.care.focus.isActive { self.model.touch.haptics.transient(now: now, intensity: 0.3, sharpness: 0.25) }
            case .makeUp: self.socialHeart(id, now: now)
            case .ended(let kind, _, let how):
                self.model.care.socialSessionCompleted(id: id, kind: kind, end: how)          // (+0.03 love for each of the player's own, up to 0.8: GameCare+SocialLove.swift)
                if how == .done, kind.isWarm { self.socialHeart(id, now: now) }          // (every warm session ends with a heart for each of them, even one that had no bump)
            case .shove: if selected, self.model.care.focus.isActive { self.model.touch.haptics.transient(now: now, intensity: 0.22, sharpness: 0.3) }
            default: break
            }
        }
        b.peers = { [weak self] in
            guard let self else { return [] }
            return self.peerSnapshot.enumerated().filter { $0.offset != id }.map { (id: $0.element.walking ? $0.offset : Int.max / 2, pos: $0.element.pos) }
        }
        let floorRules = b.resolve
        b.resolve = { [weak self, weak b] p, r in
            guard let self, !self.peerSnapshot.isEmpty, b?.socialBook.passThrough != true else { return floorRules(p, r) }          // (a leapfrog hop goes over its partner)
            return floorRules(Self.keepApart(floorRules(p, r), id: id, peers: self.peerSnapshot, gap: self.model.care.groupGap ?? (b?.inCloseSocial == true ? Self.jellyGap * SocialTuning.closeGapFactor : nil), partners: b?.contactPartnerIDs() ?? [], quiet: self.model.care.group.quietPeers(of: id)), r)
        }
    }

    /// Voice -> the social brains: "stop fighting" ends squabbles on every brain; stop / praise / scold for Jellies other than Bob drive their brains.
    private func wireVoiceSocial() {
        guard actors.count > 1 else { return }
        let voice = model.care.voice
        voice.onStopFighting = { [weak self] _ in
            guard let self else { return }
            for b in self.actors.compactMap(\.brain) { b.stopFighting() }
        }
        voice.onRemote = { [weak self] r, ids in
            guard let self, case .social(let s) = r else { return }
            for id in ids where id > 0 && id < self.actors.count {
                guard let b = self.actors[id].brain else { continue }
                switch s {
                case .stop: b.stop(); b.interruptScript = true
                case .stopFighting: b.stopFighting()
                case .praise, .play:
                    self.model.touch.spawnHeart(now: CACurrentMediaTime())
                    b.commandedNameHop = true
                case .scold: b.commandedIdle = .slump
                case .goodnight: if !self.model.care.raceBusy { b.commandedGoodnight = true }
                case .wave: b.requestNow(.wave)
                case .wakeUp: break          // (GameCare wakes them: care.wakeAll / wakeSleeper)
                }
            }
        }
    }

    /// How much of the overlap a pressed Jelly gives back (a spring, not a wall), and how deep two bodies may squash into each other at the most (a fraction of the gap).
    static let softPush: Float = 0.6, softFloor: Float = 0.78

    /// The rule under the steering: a root position is pushed out of the circle (the gap) around every other Jelly, softly. The push returns `softPush` of the
    /// overlap (a continuous map: no pop at the edge of the circle, no flip-flopping when two stand close), down to a floor (`softFloor` of the gap) where two
    /// bodies are squashed together and no deeper, so they never sit inside each other even when the planner finds no way around (the soft bodies themselves
    /// do not collide: the contact squish is BlobBrain+Contact).
    ///
    /// `partners` (2026-11-04): the ids of the peers this body is in a touching-class SESSION with (`BlobBrain.contactPartnerIDs`). For those, when both bodies have a contact profile, the circle spring is
    /// skipped and the skin wall alone holds them apart (gap >= 0, features counted): the spring stops two skins that touch at ~0.75 m at ~0.92 m, 16 cm short of any touch. A missing / invalid profile falls
    /// back to the spring, never to "no floor"; everybody else (third parties, non-session peers) keeps the spring exactly as before.
    static func keepApart(_ p: SIMD3<Float>, id: Int, peers: [(pos: SIMD2<Float>, walking: Bool)], gap: Float? = nil, partners: Set<Int> = [], quiet: Set<Int> = []) -> SIMD3<Float> {
        var q = p
        let g = gap ?? (GameCamera.focusSpots.count > 1 ? GameCamera.focusRowGap : jellyGap)        // the cosy group close-up stands closer; diners round one drink closer still
        for (j, o) in peers.enumerated() where j != id {
            if !quiet.isEmpty, quiet.contains(j) { continue }          // (two diners standing at their own places at the tray: DiningGroup.quietPlaces)
            if !partners.isEmpty, partners.contains(-(j + 1)) { continue }          // (a stance walk's final step: the spot is decided, the wall measures the mid-turn outline - ContactStance.contactPartnerIDs)
            let d = SIMD2(q.x, q.z) - o.pos, L = simd_length(d)
            let u = L > 1e-4 ? d / L : SIMD2<Float>(id < j ? -1 : 1, 0)
            var to = L
            let skinOnly = !partners.isEmpty && partners.contains(j) && ContactField.enabled && ContactField.isValid(id) && ContactField.isValid(j)
            if L < g, !skinOnly { to = max(L + (g - L) * softPush, g * softFloor) }
            // THE WALL (ContactProfile.swift): never closer than the two DRAWN skins touch (the exact footprint gap of the pair along this axis: lying / leaning / limbs / ears / tail included). A max of two continuous maps: no pop.
            if ContactField.enabled, L > 1e-4, let est = ContactField.touch(id, j, dir: -u, features: true), L < est + 0.5,
               let g = ContactField.gap(id, at: SIMD2(q.x, q.z), j, at: o.pos, features: true, support: skinOnly), g < 0 { to = max(to, L - g) }          // (only a pair that is near: the exact footprint gap, 3 us)
            if to > L { q.x = o.pos.x + u.x * to; q.z = o.pos.y + u.y * to }
        }
        return q
    }

    /// Seconds before a Jelly may be asked to step aside again.
    static let stepAsideCooldown: Float = 2.5

    /// Two Jellies that stand closer than the gap (one walked up and stopped, or an idle move carried him over): the free one with the higher id
    /// walks to a spot a little over the gap away. Never a Jelly that is walking, commanded, blocked by a meal / close-up / bath, or busy with a move.
    /// Call a few times a second; `cooldown` holds one timer per Jelly.
    static func makeRoom(snapshot: [(pos: SIMD2<Float>, walking: Bool)], brains inBrains: [BlobBrain?], cooldown: inout [Float], dt: Float) {
        // a guest / park visitor makes the snapshot longer than the roster-sized arrays (2026-10-31 crash: cooldown[3] with 4 bodies): pad, never trap
        if cooldown.count < snapshot.count { cooldown.append(contentsOf: [Float](repeating: 0, count: snapshot.count - cooldown.count)) }
        let brains: [BlobBrain?] = inBrains.count >= snapshot.count ? inBrains : inBrains + [BlobBrain?](repeating: nil, count: snapshot.count - inBrains.count)
        for i in cooldown.indices { cooldown[i] = max(0, cooldown[i] - dt) }
        // a Jelly held still only by another Jelly's close-up (`focusPaused`) is free to step aside too: frozen in the called one's path he blocked it (2026-10-21)
        let freeBrain: (Int) -> Bool = { i in
            guard let b = brains[i], b.enabled, b.autonomy || b.focusPaused, !b.commanded, !b.held || (b.focusPaused && !b.reserved), b.pending == nil, !b.isSocial, b.idleState.kind == nil, !b.race.active, !b.slideFootWaiting else { return false }          // (park-slide-r4: one waiting on the slide's foot for his leg is walked by his own pick)
            switch b.script { case .none, .look, .stepInPlace: break; default: return false }
            return b.activity == .idle || b.activity == .lookingAround || b.activity == .steppingInPlace
        }
        func free(_ i: Int) -> Bool { cooldown[i] <= 0 && freeBrain(i) }
        clearWay(snapshot: snapshot, brains: brains, cooldown: &cooldown, free: freeBrain)
        for i in 0..<snapshot.count {
            for j in (i + 1)..<snapshot.count where simd_distance(snapshot[i].pos, snapshot[j].pos) < jellyGap * 0.93 && !snapshot[i].walking && !snapshot[j].walking {
                let mover = free(j) ? j : (free(i) ? i : -1)
                guard mover >= 0, let b = brains[mover] else { continue }
                let other = mover == i ? j : i
                let me = snapshot[mover].pos, from = snapshot[other].pos
                let away = simd_normalize(me - from + SIMD2<Float>(1e-4, 0))
                var best: (cost: Float, p: SIMD2<Float>)?
                for k in 0..<12 {
                    let a = Float(k) * (.pi / 6)
                    let dir = SIMD2<Float>(sinf(a), cosf(a))
                    for r: Float in [jellyGap * 1.15, jellyGap * 1.45] {
                        let c = from + dir * r
                        let rc = b.resolve(SIMD3(c.x, 0, c.y), b.footprint)
                        let q = SIMD2(rc.x, rc.z)
                        guard simd_distance(q, c) < 0.05, snapshot.enumerated().allSatisfy({ $0.offset == mover || simd_distance($0.element.pos, q) >= jellyGap * 1.05 }) else { continue }
                        let cost = simd_distance(me, q) - 0.4 * simd_dot(dir, away)
                        if best == nil || cost < best!.cost { best = (cost, q) }
                    }
                }
                if let spot = best?.p { b.stepAside(to: spot); cooldown[mover] = stepAsideCooldown }
            }
        }
    }
    /// A Jelly on a REQUESTED walk (come here, a meal, a step-aside: `job` set) whose straight way to his next waypoint runs through a standing Jelly: that
    /// Jelly steps out of the lane, sideways, to a spot over the gap from the lane and from everybody else (and off the walker's goal). Standing Jellies
    /// used to be waited for (6 s) and then walked into, and the paused ones of a close-up never moved (2026-10-21: "they are stuck blocking him").
    static func clearWay(snapshot: [(pos: SIMD2<Float>, walking: Bool)], brains: [BlobBrain?], cooldown: inout [Float], free: (Int) -> Bool) {
        if cooldown.count < snapshot.count { cooldown.append(contentsOf: [Float](repeating: 0, count: snapshot.count - cooldown.count)) }
        let brains: [BlobBrain?] = brains.count >= snapshot.count ? brains : brains + [BlobBrain?](repeating: nil, count: snapshot.count - brains.count)
        for w in 0..<snapshot.count {
            guard let wb = brains[w], wb.enabled, wb.job != nil, case .walk(let scriptGoal, _) = wb.script else { continue }
            // the goal he was ASKED for: the walk's own target is the spot after the floor rules, and keepApart drags it over the gap away from a Jelly who stands
            // on the spot, so the walk ends short of it (the call spot with someone on it: the close-up never started, 2026-10-21). The stander near the real spot
            // is in the way too.
            let goal: SIMD2<Float>
            switch wb.job { case .come(let p), .goTo(let p): goal = p; default: goal = scriptGoal }
            let a = snapshot[w].pos, target = wb.route.first ?? scriptGoal
            let legTo = simd_distance(target, goal) > 0.3 ? target : goal
            let leg = legTo - a, L = simd_length(leg)
            guard L > 0.3 else { continue }
            let dir = leg / L, perp = SIMD2<Float>(-dir.y, dir.x)
            let clear = jellyGap * 1.05
            // out of the walker's corridor: over the gap beside the lane, or over the gap past its end (and never behind the walker, across his body)
            func outOfTheWay(_ q: SIMD2<Float>) -> Bool {
                let tq = simd_dot(q - a, dir), sq = abs(simd_dot(q - a, perp))
                return (sq >= clear || tq >= L + clear) && tq > -clear * 0.5 && simd_distance(q, goal) >= clear && simd_distance(q, scriptGoal) >= clear
            }
            for j in 0..<snapshot.count where j != w && !snapshot[j].walking {
                let p = snapshot[j].pos
                let t = simd_dot(p - a, dir)
                let side = simd_dot(p - a, perp)
                let inLane = t > -0.2 && t < L + jellyGap * 0.5 && abs(side) < jellyGap
                guard inLane || simd_distance(p, goal) < jellyGap, cooldown[j] <= 0, free(j), let b = brains[j] else { continue }           // beside or behind the walker: not in the way
                let foot = inLane ? a + dir * max(0, min(L, t)) : goal
                var best: (cost: Float, p: SIMD2<Float>)?
                for k in 0..<12 {
                    let ang = Float(k) * (.pi / 6)
                    let d = perp * cosf(ang) * (side >= 0 ? 1 : -1) + dir * sinf(ang)          // k = 0: straight out on the side he already leans to
                    for r: Float in [1.15, 1.45, 1.8] {
                        let c = foot + d * (jellyGap * r)
                        let rc = b.resolve(SIMD3(c.x, 0, c.y), b.footprint)
                        let q = SIMD2(rc.x, rc.z)
                        guard simd_distance(q, c) < 0.05, outOfTheWay(q),
                              snapshot.enumerated().allSatisfy({ $0.offset == j || $0.offset == w || simd_distance($0.element.pos, q) >= clear }) else { continue }
                        let crosses = (simd_dot(q - a, perp) >= 0) != (side >= 0)
                        let cost = simd_distance(p, q) + (crosses ? 0.6 : 0)
                        if best == nil || cost < best!.cost { best = (cost, q) }
                    }
                }
                if let spot = best?.p { b.stepAside(to: spot); cooldown[j] = stepAsideCooldown }
            }
        }
    }
    private var asideCooldown = [Float](repeating: 0, count: JellyRoster.maxCount)
    private var asideClock: Float = 0
    private let watchdog = StuckWatchdog()
    private var watchBrains: [BlobBrain?] = []

    /// Reused each fixed step (no per-step array).
    private var stepSims: [SoftBody] = []
    private var skinJobs: [JellyParallel.SkinJob] = []
    private var lastSlept = 0, lastWakes = 0

    /// Things that keep a Jelly awake besides his own brain and body: a finger on the screen, a hold, and the close-ups (focus, meal, Clean, selection).
    private func sleepForced(_ a: JellyActor) -> Bool {
        if (stageView?.activeTouches ?? 0) > 0 || touchHolds(a.id) || mode != .none { return true }
        if game {
            let c = model.care
            if c.focus.isActive || c.trayOut || (c.bath.active && a.id == c.bath.targetID) || (c.tripActive && !c.parkHides(a.id)) || c.select.isSelecting || c.select.confirmed == a.id { return true }
        }
        return false
    }

    private func publishPeers() {
        guard actors.count > 1 || !parkActors.isEmpty else { return }
        if !parkActors.isEmpty || peerSnapshot.count > actors.count { publishParkPeers(); return }          // the park: the visitors are peers too, the Jelbies who stayed home are far away
        if peerSnapshot.count != actors.count { peerSnapshot = actors.map { (pos: $0.floor, walking: $0.isWalking) }; return }
        for i in 0..<actors.count { peerSnapshot[i] = (pos: actors[i].floor, walking: actors[i].isWalking) }          // in place: no array per step
    }

    /// The walk board's regular publish (move-board-r1): after the peer snapshot, every body on the stage (the roster less the ones who stayed home while the park is on, and the visitors).
    private func publishWalkBoard() {
        guard WalkBoard.publishOn, actors.count > 1 || !parkActors.isEmpty else { return }
        walkBoard.advance(dt: sim.stepDt)
        let n = actors.count + parkActors.count
        guard peerSnapshot.count == n else { return }
        for i in 0..<n {
            let a = i < actors.count ? actors[i] : parkActors[i - actors.count]
            guard let b = a.brain, b.board === walkBoard, peerSnapshot[i].pos.x < 800 else { walkBoard.remove(i < actors.count ? actors[i].id : parkActors[i - actors.count].id); continue }
            walkBoard.tickBody(b, pos: peerSnapshot[i].pos)
        }
    }

    /// Called once before each fixed sim step.
    private func hopTick(reduce: Bool) {
        // the one-time foot set-up of each brain, one brain per step, before it has to walk (see BlobBrain.warmFeet)
        if let a = actors.first(where: { !($0.brain?.feetWarm ?? true) && ($0.brain?.hasRenderMesh ?? false) }) ?? parkActors.first(where: { !($0.brain?.feetWarm ?? true) && ($0.brain?.hasRenderMesh ?? false) }) { a.brain?.warmFeet(a.sim, a.skinner) }
        BlobBrain.stepProbeBudget = BlobBrain.probesPerStep          // all the brains' route searches together stay within this many floor probes per fixed step
        var lt = CACurrentMediaTime()
        publishPeers()
        publishWalkBoard()
        lapEnd(.peers, &lt)
        let racing = game && model.care.tripActive
        if actors.count > 1, !racing {
            asideClock += sim.stepDt
            if asideClock >= 0.25 { Self.makeRoom(snapshot: peerSnapshot, brains: actors.map(\.brain) + parkActors.map(\.brain), cooldown: &asideCooldown, dt: asideClock); asideClock = 0 }
        }
        lapEnd(.makeRoom, &lt)
        if !racing, peerSnapshot.count > 1 {          // the no-getting-stuck guarantee (StuckWatchdog): home, park, guests
            watchBrains.removeAll(keepingCapacity: true)
            for a in actors { watchBrains.append(a.brain) }
            for a in parkActors { watchBrains.append(a.brain) }
            if watchBrains.count == peerSnapshot.count { watchdog.tick(pos: peerSnapshot, brains: watchBrains, dt: sim.stepDt) }
        }
        lapEnd(.watchdog, &lt)
        bobTick(reduce: reduce)
        lapEnd(.bob, &lt)
        let pa = PerfProbe.begin()
        audioSituation()
        PerfProbe.end("audioSituation", pa)
        lapEnd(.audio, &lt)
        let pe = PerfProbe.begin()
        if game, !model.preview { Ears.shared.tick(actors: actors, care: model.care, dt: sim.stepDt) }          // (a showcase does not listen: the real room's ears stay)
        if game, model.preview, let r = model.heroDancer {          // the Full Game page's hero: the Ears two-step on a private reactor, a fixed 96 bpm beat, in place
            let js = actors.compactMap { a in a.brain.map { EarsReactor.Jelly(id: a.id, brain: $0, sim: a.sim) } }
            let now = CACurrentMediaTime()
            if !r.isDancing, !model.heroCelebrate { r.handle(.musicStarted(EarBeat(bpm: 96, anchor: now, strength: 2)), jellies: js, now: now) }
            r.tick(jellies: js, dt: sim.stepDt, now: now)
        }
        if game, model.preview, model.heroCelebrate {          // the Full Game page's party: the two-step is let go (the dance ends at once, the reactor keeps ticking until the feet have closed up), then each Jelmiko starts the win move (retried each step until his feet are free)
            if let r = model.heroDancer {
                if !model.heroStopSent { model.heroStopSent = true; r.endDanceNow(now: CACurrentMediaTime()) }
                if r.isSettled { model.heroDancer = nil }
            } else if !reduce { for a in actors where !model.heroWon.contains(a.id) { if let b = a.brain, b.winStart(a.sim) { model.heroWon.insert(a.id) } } }
        }
        PerfProbe.end("ears.tick", pe)      // sound reactions (Audio/EarsListener.swift)
        if game, BubbleWand.shared.active {          // the bubble wand toy (Toys/BubbleWand.swift): bubbles float, the Jelbies watch / chase / pop them
            let pb = PerfProbe.begin()
            let js = actors.filter { !model.care.parkHides($0.id) }.compactMap { a in a.brain.map { BubbleJelly(id: a.id, brain: $0, sim: a.sim) } } + (model.care.park.inScene ? parkActors.compactMap { a in a.brain.map { BubbleJelly(id: a.id, brain: $0, sim: a.sim, free: true) } } : [])
                + (model.care.park.inScene ? [] : (model.care.guestBook.phase == .here ? model.care.guestBook.actor.flatMap { a in a.brain.map { [BubbleJelly(id: a.id, brain: $0, sim: a.sim, free: true)] } } ?? [] : []))          // (sleepover-msg-r1: a friend over watches, chases and pops the bubbles too)
            BubbleWand.shared.tick(jellies: js, dt: sim.stepDt, haptics: model.touch.haptics)
            PerfProbe.end("bubbleWand", pb)
        }
        lapEnd(.ears, &lt)
        stormTick(reduce: reduce)          // the weather: a storm's clock, thunder, the huddle (Melon/Weather.swift, BlobBrain+Weather.swift)
        if actors.count > 1 {
            for a in actors.dropFirst() { otherTick(a, reduce: reduce) }
            lapEnd(.others, &lt)
            if game { model.care.tickOthers(actors, dt: sim.stepDt) }
            lapEnd(.careOthers, &lt)
        }
        if game, DevArgs.enabled { model.care.cardKeepOutLog(actors, dt: sim.stepDt) }          // (dev-args proof line for the tour / tip card's keep-out; one nil check per step otherwise)
        for a in parkActors { otherTick(a, reduce: reduce) }          // the park's visitors (their looks and friendships: tickPark)
        lapEnd(.others, &lt)
        if game { model.care.tickRace(actors, dt: sim.stepDt) }          // Jelly Circuit: the trip to the track and the race (every Jelly is ticked by now)
        lapEnd(.race, &lt)
        if game { model.care.tickCafe(actors, dt: sim.stepDt) }          // the café outing: the fade, the swaps, the serving, the cheer
        lapEnd(.cafe, &lt)
        if game { model.care.tickVolley(actors, dt: sim.stepDt) }          // Jelly Volleyball: the trip to the beach, the match or drill (Volley/GameCare+Volley.swift)
        lapEnd(.volley, &lt)
        if game { model.care.tickPark(actors, dt: sim.stepDt) }          // the park outing: the picker, the fade, the swaps, the visitors, friendships and love
        lapEnd(.park, &lt)
        if game { model.care.tickGroom(actors, dt: sim.stepDt) }          // the Groomer: the fade, the swap, the reveal line-up and cheer
        lapEnd(.groom, &lt)
        if game { model.care.tickShow(actors, dt: sim.stepDt) }          // Jelly Show: the trip to the stage, the rounds, the Studio's dance drill
        lapEnd(.show, &lt)
        if game { model.care.tickMasks(actors, dt: sim.stepDt); model.care.tickWear(actors, dt: sim.stepDt) }         // sleep eye masks: on when he settles on his back, poof away when he wakes
        lapEnd(.masks, &lt)
        if game { model.care.tickDecor(dt: sim.stepDt) }                 // decor: the sat-in beanbag, the booped plant, the rolling ball
        if game { model.care.tickPlay(actors, dt: sim.stepDt) }          // Play mode: the thrown ball, the headers and bumps (Play/PlayToss.swift)
        lapEnd(.decor, &lt)
    }

    /// Tucked in: everybody is asleep and at least one was put to bed by voice ("goodnight"): the lamp dims and a quilt lies over the pile.
    private var tuckAmount: Float = 0
    /// The storm's post exposure for this frame (MelonStage+Weather.swift).
    private var weatherExposure: Float = 1
    private func updateTuck(_ renderer: MelonRenderer, dt: Float) {
        let brains = actors.compactMap(\.brain)
        let down = !brains.isEmpty && brains.allSatisfy { $0.isNapping } && brains.contains { $0.sleep.tucked }
        if LaunchGate.shared.visible { tuckAmount = down ? 1 : 0 }          // under the launch curtain the room is already tucked in (no ramp)
        else { tuckAmount += max(-dt / 1.5, min(dt / 2.5, (down ? 1 : 0) - tuckAmount)) }
        if !down, tuckAmount < 0.01 { tuckAmount = 0 }
        renderer.tuckAmount = tuckAmount
        if down, let q = Self.quiltSpot(for: brains.map(\.position)) { renderer.quiltSpot = q }
    }
    /// The quilt over the sleepers' feet: their bounding box, a little bigger.
    static func quiltSpot(for ps: [SIMD2<Float>]) -> (centre: SIMD2<Float>, half: SIMD2<Float>)? {
        guard !ps.isEmpty else { return nil }
        var lo = ps[0], hi = ps[0]
        for p in ps { lo = simd_min(lo, p); hi = simd_max(hi, p) }
        return ((lo + hi) * 0.5 + SIMD2(0, 0.62), SIMD2((hi.x - lo.x) * 0.5 + 1.0, (hi.y - lo.y) * 0.5 + 0.34))
    }

    /// The player is looking at the room: the app is in front and no close-up / menu is open (the room life then keeps something happening).
    private var roomWatched: Bool {
        guard game else { return false }
        let c = model.care
        return !model.paused && !c.focus.isActive && !c.trayOut && !c.bath.active && !c.select.isSelecting
    }

    /// Feeds the audio hub (music mood, snores, mood chirps) from the Jellies, about 10 times a second. A no-op while muted (tests).
    private var audioClock = 0
    private func audioSituation() {
        guard game, !model.preview, !AudioHub.shared.muted else { return }          // (a showcase must not steer the room's music / snores / ambient hook)
        audioClock += 1
        guard audioClock % 6 == 0 else { return }
        let brains = actors.map(\.brain)
        var playing = false
        for b in brains {
            guard let b else { continue }
            switch b.idleState.kind { case .zoomies?, .jacks?, .slide?, .scoot?: playing = true; default: break }
            if b.activity == .playing { playing = true }
            if let s = b.social, ![.squabble, .look, .nuzzle, .sitTogether, .sneak, .bagSit, .cuddle].contains(s.kind) { playing = true }          // (chase / tag, dances, bumps ... start the play music)
        }
        if model.touch.thrown { playing = true }          // a toy thrown / bounced in the close-up
        let napping = brains.map { $0?.isSnoring ?? false }
        let moods = actors.indices.map { model.care.jelly($0)?.needs.mood ?? .okay }
        AudioHub.shared.raceCrowd(model.care.race.active && model.care.race.trackVisible)
        let raceScene = model.care.race.musicScene
        // the home room only: not a trip (race / show / cafe / park / groomer / volley), not the bath; the silence filler also needs the Jelbie free (AmbientVoice.swift)
        let c = model.care
        let home = !c.tripActive && !c.bath.active
        let freeRoom = home && !model.paused && !c.focus.isActive && c.meal == nil
        let ambient = actors.indices.map { freeRoom && (brains[$0]?.enabled ?? false) && (brains[$0]?.ambientVoiceOK ?? false) }
        if !ambientHookSet {          // this controller owns the hook; replaces any stale weak closure from a previous controller, once
            ambientHookSet = true
            AudioHub.shared.onAmbient = { [weak self] i in guard let self, self.actors.indices.contains(i) else { return }; self.actors[i].brain?.ambientPulse() }
        }
        AudioHub.shared.situation(napping: napping, playing: playing, xs: brains.map { $0?.px ?? 0 }, moods: moods, scene: raceScene != .none ? raceScene : model.care.show.musicScene,
                                  home: home, ambient: ambient, walking: actors.map(\.isWalking), night: Double(brains.compactMap { $0?.idleNight }.max() ?? 0),
                                  guest: model.care.guestBook.actor.flatMap { a in a.brain.map { (slot: a.id, napping: $0.isSnoring, x: $0.px) } })
    }

    /// park-props-r1 capture aid (simulator, dev arguments): `-EveningBedOld 1` puts the evening Bedtime back as it was (a 240 s nap before 20:22), for a before / after in one build.
    #if targetEnvironment(simulator)
    nonisolated(unsafe) static let eveningBedOld: Bool = DevArgs.enabled && UserDefaults.standard.integer(forKey: "EveningBedOld") != 0
    #else
    static let eveningBedOld = false
    #endif
    /// The other Jellies' brain, jelly follow-through and mouth (their needs, mood and greeting are GameCare.tickOthers).
    private func otherTick(_ a: JellyActor, reduce: Bool) {
        guard let brain = a.brain, brain.enabled else { return }
        if game, model.care.tripFrozen(a.id) { return }          // (race-depart-r2: a housemate away while the track is up is frozen exactly as he was: no brain tick, no jelly tick)
        if !brain.hasRenderMesh { brain.attach(renderMesh: renderMesh) }
        brain.amplitude = reduce ? 0.55 : 1
        let pv = model.preview          // a showcase Jelbie: noon, never sleepy, never in bed (like bobTick)
        brain.idleNight = pv ? 0 : DayClock.shared.nightFactor; brain.idleMorning = pv ? 0 : DayClock.shared.morningFactor; brain.idleDeepNight = pv ? 0 : DayClock.shared.deepNightFactor; brain.idleEveningBed = !pv && DayClock.shared.skipOffered && !Self.eveningBedOld
        let roomLife = game && !(model.care.raceBusy && model.care.raceRacing(a.id)) && !brain.race.active && !model.care.parkHides(a.id)          // room life is OFF for every Jelly while a race trip is on (racer or rival body), and for the ones at home while the park is on
        brain.sleepEnabled = roomLife && !pv; brain.anticsEnabled = roomLife && !pv; brain.watching = roomLife && roomWatched; brain.musicPlaying = AudioHub.shared.musicAudible
        brain.homeRoom = roomLife && !pv && !(model.care.otherTripActive || (model.care.race.active && model.care.raceRacing(a.id))) && !model.care.trayOut && !model.care.bath.active          // (the 11-15 room round, RoomRoam.swift: the home room only, and never while a meal, a drink or the bath is on)
        if let o = Self.idleMoodOverride { brain.idleMood = o }
        var ht = CACurrentMediaTime()
        brain.tick(sim: a.sim, skinner: a.skinner, dt: a.sim.stepDt, touched: touchHolds(a.id))
        HopDiag.lap(.otherBrain, &ht)
        a.skinner.jelly.tick(brain: brain, sim: a.sim, dt: a.sim.stepDt)
        HopDiag.lap(.otherJelly, &ht)
        renderer?.setMouth(brain.mouthShown, body: a.id)
        renderer?.setBlush(brain.blushNow, body: a.id)
        renderer?.setBodyFX(brain.sigFX.body, body: a.id)
    }

    private func bobTick(reduce: Bool) {
        if game && brain == nil { brain = BlobBrain.forGame(randomized: true) }
        if let brain, brain.enabled {
            wasHopping = false
            if !brain.hasRenderMesh { brain.attach(renderMesh: renderMesh) }
            brain.amplitude = reduce ? 0.55 : 1
            let pv = model.preview          // a showcase Jelbie: noon, never sleepy, never in bed
            brain.idleNight = pv ? 0 : DayClock.shared.nightFactor; brain.idleMorning = pv ? 0 : DayClock.shared.morningFactor; brain.idleDeepNight = pv ? 0 : DayClock.shared.deepNightFactor; brain.idleEveningBed = !pv && DayClock.shared.skipOffered && !Self.eveningBedOld
            let roomLife = game && !(model.care.raceBusy && model.care.raceRacing(0)) && !brain.race.active && !model.care.parkHides(0)          // room life is OFF for every Jelly while a race trip is on (racer or rival body), and for the ones at home while the park is on
            brain.sleepEnabled = roomLife && !pv; brain.anticsEnabled = roomLife; brain.watching = roomLife && roomWatched; brain.musicPlaying = AudioHub.shared.musicAudible
            brain.homeRoom = roomLife && !pv && !(model.care.otherTripActive || (model.care.race.active && model.care.raceRacing(0))) && !model.care.trayOut && !model.care.bath.active          // (the 11-15 room round, RoomRoam.swift: the home room only, and never while a meal, a drink or the bath is on)
            if game {      // room life (BlobBrain+Idle.swift): mood picks the idle behaviours; focus mode and a meal on the tray hold them back
                brain.idleMood = Self.idleMoodOverride ?? model.care.mood
                brain.idleBlocked = ((model.care.focus.isActive && model.care.focusGroup.includes(0)) || model.care.trayOut || model.care.bath.active || model.care.play.ballGame) && !brain.commanded          // (a close-up on someone else leaves Bob roaming, out of the camera's wedge)
                brain.focusPaused = false
            }
            if brain.followsStudioCamera { brain.cameraPosXZ = SIMD2(rig.target.x, rig.target.z) + SIMD2(sinf(rig.azimuth), cosf(rig.azimuth)) * 10 }
            let b0 = CACurrentMediaTime()
            var ht = b0
            throwHold = max(0, throwHold - sim.stepDt)
            let bobAway = game && model.care.tripFrozen(0)          // (race-depart-r2: Bob at home while somebody else races: frozen exactly as he was; the care tick below still runs)
            if !bobAway { brain.tick(sim: sim, skinner: skinner, dt: sim.stepDt, touched: touchHolds(0)) }
            dbgBrain += CACurrentMediaTime() - b0
            HopDiag.lap(.bobBrain, &ht)
            if !bobAway { skinner.jelly.tick(brain: brain, sim: sim, dt: sim.stepDt) }   // jelly follow-through (JellyJiggle.swift)
            HopDiag.lap(.bobJelly, &ht)
            renderer?.mouthOpen = brain.mouthShown
            renderer?.setBlush(brain.blushNow, body: 0)
            renderer?.setBodyFX(brain.sigFX.body, body: 0)
            if game { model.care.tick(brain: brain, renderer: renderer, dt: sim.stepDt, sim: sim) }
            HopDiag.lap(.bobCare, &ht)
            return
        }
        renderer?.mouthOpen = 0
        if !model.hopping { wasHopping = false; hopper.cancel(sim); return }
        if !wasHopping { wasHopping = true; hopper.wander = true; hopper.start(sim) }
        hopper.tick(sim, held: mode == .grab || sim.grabbing, reduce: reduce)
    }
    // END brain hook

    #if DEBUG
    /// Launch arguments for viewing individuals: -MelonBreed berry|mint|honey, -MelonMarking 0...6, -MelonFeatureScale 0.8...1.25,
    /// -MelonFeatureCount n, -MelonFeatureSeed n, -MelonSize 0.95...1.05, -MelonShade -0.15...0.15
    static func debugAppearance(_ base: BlobAppearance) -> BlobAppearance {
        let d = UserDefaults.standard
        var a = base
        if let b = d.string(forKey: "MelonBreed") {
            switch b { case "mint": a = .mint; case "honey": a = .honey; case "berry": a = .berry; default: break }
        }
        if d.object(forKey: "MelonMarking") != nil, let m = BlobAppearance.Marking(rawValue: d.integer(forKey: "MelonMarking")) { a.marking = m }
        if d.object(forKey: "MelonFeatureScale") != nil { a.featureScale = Float(d.double(forKey: "MelonFeatureScale")) }
        if d.object(forKey: "MelonFeatureCount") != nil { a.featureCount = d.integer(forKey: "MelonFeatureCount") }
        if d.object(forKey: "MelonFeatureSeed") != nil { a.featureSeed = UInt32(truncatingIfNeeded: d.integer(forKey: "MelonFeatureSeed")) }
        if d.object(forKey: "MelonSize") != nil { a.sizeScale = Float(d.double(forKey: "MelonSize")) }
        if d.object(forKey: "MelonShade") != nil { a.shade = Float(d.double(forKey: "MelonShade")) }
        return a
    }
    #endif

    // Not isolated: Swift 6.2's implicit isolated deinit (swift_task_deinitOnExecutor) aborts on the iOS 26.2 runtime; see MelonModel.
    nonisolated deinit {}

    init(model: MelonModel) {
        self.model = model
        self.game = model.gameMode
        #if DEBUG
        model.appearance = MelonController.debugAppearance(model.appearance)
        #endif
        let ap = model.appearance
        let sm = LaunchTiming.span("buildSimMesh") { buildSimMesh(appearance: ap) }
        let rm = LaunchTiming.span("buildRenderMesh") { buildRenderMesh(appearance: ap) }
        let emb = LaunchTiming.span("embed") { ap.breed == .berry ? BobMeshCache.embedding : embed(simRest: sm.rest, tets: sm.tets, verts: rm.rest) }
        let count = model.gameMode ? min(max(model.care.jellyCount, 1), JellyRoster.maxCount) : 1
        if model.gameMode, ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil { GameCamera.configureRoom(count: count) }          // 2-3 Jellies: the wider roaming camera and floor (one Jelly: the exact old pose; skipped in the test host, whose suites assume the base pose)
        let preview = model.gameMode && model.preview
        var spots = JellyRoster.spawnSpots(count: count)
        if preview { spots = GameCamera.pickRowSpots(count: count) }          // a showcase Jelbie is born on the close-up spot (no walk to it: `ShowcaseStage` is ready within a second); a group (the pick page) is born on its row
        simMesh = sm
        renderMesh = rm
        ContactField.configure(eggLimit: rm.armCapsule?.firstVertex.min() ?? rm.vertexCount, tail: rm.armCapsule.flatMap { $0.tailFirst >= 0 ? $0.tailFirst..<($0.tailFirst + TailBean.vertexCount) : nil }, index: rm.index)          // the contact profile samples the egg more sparsely than the limb blocks
        embedding = emb
        LaunchTiming.span("WearBody.install") { WearBody.install(rm) }
        actors = LaunchTiming.span("actors") { (0..<count).map {
            JellyActor(id: $0, name: model.care.jelly($0)?.name ?? JellyRoster.name(slot: $0), simMesh: sm, renderMesh: rm, embedding: emb, appearance: ap,
                       firmness: Float(model.firmness), damping: Float(model.damping), spawn: spots[$0])
        } }
        for a in actors { a.profile = model.care.jelly(a.id); a.care = model.care; a.appearance = JellyRoster.palette(a.profile?.character ?? JellyRoster.character(a.id)) }
        let body = actors[0].sim
        massG = body.totalRestVolume * powf(bobScaleCm, 3) * bobDensity
        lastNudge = model.nudgeTick
        lastReset = model.resetTick
        device = MTLCreateSystemDefaultDevice()
        super.init()
        actors[0].brain = BlobBrain.fromLaunchArguments()
        if game {
            model.care.voice.wake = { [weak self] in self?.gfxWake() }          // a mic-button press (not a Metal-view touch) leaves the idle rest too
            for a in actors {
                a.sim.arenaCenter = GameCamera.arenaCenter
                a.sim.arenaRadius = GameCamera.arenaRadius
            }
            // the other Jellies: the game brain (floor rules, roaming, attention pitch) with the tray as an obstacle, steering around everybody
            for a in actors.dropFirst() {
                let b = BlobBrain.forGame(randomized: true)
                b.demo = nil; b.runMoveDemo = nil
                b.autonomy = UserDefaults.standard.integer(forKey: "BlobNoWander") == 0
                model.care.wireWorld(b, isBob: false)
                a.brain = b
                wireRoster(b, id: a.id)
                b.currentPose(a.sim)
            }
            wireVoiceSocial()
            model.care.voice.onGoodnight = { [weak self] ids in
                guard let self, !self.model.care.raceBusy else { return }
                // the first in the list goes to bed first (the others gather beside him)
                for id in ids.sorted() where id < self.actors.count { self.actors[id].brain?.commandedGoodnight = true }
            }
        }
        for a in actors { a.reset(drop: model.reduceMotion ? 0 : 0.35, shift: count > 1 || preview) }
        for a in actors { a.brain?.feature = a.profile?.feature ?? JellyRoster.feature(slot: a.id) }
        model.particles = body.n
        model.tets = body.nT
        model.seeds = rm.seedCount
        model.mass = Double(massG)
        #if DEBUG
        autoDrag = UserDefaults.standard.integer(forKey: "MelonAutoDrag") != 0
        demo = UserDefaults.standard.integer(forKey: "MelonDemo") != 0
        if UserDefaults.standard.integer(forKey: "MelonHop") != 0 { model.hopping = true }
        #endif
    }

    /// What the stage is showing (PerfMeter's `scene`, FootLog's `scene`).
    private var sceneName: String {
        guard game else { return "studio" }
        let k = model.care
        return k.race.active ? "race" : k.show.active ? "show" : k.cafe.active ? "cafe" : k.park.active ? "park" : k.groom.active ? "groom" : k.volley.active ? "volley" : k.bath.active ? "bath" : k.focus.isActive ? "focus" : "room"
    }

    /// PerfMeter's per-line context (read every 5 s only).
    private func perfContext(_ view: MelonStageView?) -> PerfContext {
        var c = PerfContext()
        c.scene = sceneName
        c.jelbies = actors.count + parkActors.count
        c.preferredFPS = view?.preferredFramesPerSecond ?? 0
        c.maxFPS = view?.window?.screen.maximumFramesPerSecond ?? 0
        c.renderScale = Double(view?.contentScaleFactor ?? 0)
        if Self.metalFXFlag && !model.cutout { c.renderScale = fxScale }
        c.note = [renderer?.perfNote ?? "", PerfOverlay.current].filter { !$0.isEmpty }.joined(separator: "+")
        if let v = view { c.drawable = "\(Int(v.drawableSize.width))x\(Int(v.drawableSize.height))" }
        c.ctx = [renderer?.takePerfContext() ?? "", brainTop(), FootLog.on ? FootLog.shared.summary : "", MoveLog.on ? MoveLog.shared.summary : ""].filter { !$0.isEmpty }.joined(separator: " ")
        c.tier = String(format: "adaptive %@ level %d, MetalFX %@, fastMatte %d, roomCache %@, idleRest %@%@", Self.adaptiveEnabled ? "on" : "off", scaler?.level ?? 0,
                        Self.metalFXFlag ? "on" : "off", Self.gfxOptFlags.fastMatteTier, Self.roomCacheFlag ? "on" : "off", idleRest.resting ? "RESTING" : "awake", lastAppliedFPS == 0 ? "" : " (gov \(lastAppliedFPS) Hz)")
        return c
    }

    /// PerfMeter ctx: the three worst single calls inside the brain stage this window (hop parts, stage laps, PerfProbe sub-timers), then reset.
    private func brainTop() -> String {
        var all: [(String, Double)] = []
        for p in HopDiag.Part.allCases { all.append((p.label, HopDiag.wmx[p.rawValue] * 1000)) }
        for l in Lap.allCases where l.rawValue <= Lap.decor.rawValue { all.append((l.label, lapWinMax[l.rawValue] * 1000)) }
        for (k, v) in PerfProbe.table { all.append((k, v.max)) }
        for i in HopDiag.wmx.indices { HopDiag.wmx[i] = 0 }
        for i in lapWinMax.indices { lapWinMax[i] = 0 }
        PerfProbe.reset()
        let top = all.sorted { $0.1 > $1.1 }.prefix(7).filter { $0.1 >= 0.2 }
        return top.isEmpty ? "" : "brainTop[" + top.map { String(format: "%@ %.1f", $0.0, $0.1) }.joined(separator: ", ") + "]"
    }

    func attach(to view: MelonStageView) {
        stageView = view
        if game { MelonStageView.gameStage = view }
        if PerfMeter.on { PerfProbe.on = true; PerfMeter.context = { [weak self, weak view] in self?.perfContext(view) ?? PerfContext() } }
        view.controller = self
        a11y.controller = self; a11y.view = view
        guard let device else { fail("This device has no Metal GPU, so there is nothing to render with."); return }
        guard let r = LaunchTiming.span("MelonRenderer (pipelines)", { MelonRenderer(device: device, colorPixelFormat: .bgra8Unorm, mesh: renderMesh,
                                    simEdges: sim.edges, particleCount: sim.n, game: game, bodyCount: actors.count) }) else {
            fail("The Metal renderer could not be created (shader library or pipeline failure).")
            return
        }
        renderer = r
        if model.gameMode {
            model.care.fittingProvider = { [weak self] look, id in self?.fittingSnapshot(look: look, jelly: id) }
            model.care.portraitProvider = { [weak self] id in self?.fittingSnapshot(look: nil, jelly: id) }
            model.care.headProvider = { [weak self] key in self?.headSnapshot(key) }
            model.care.parkBook.spawn = { [weak self] specs, spots in self?.parkSpawn(specs, spots: spots) ?? [] }          // the park's visitor bodies (Park/MelonController+Park.swift)
            model.care.parkBook.clear = { [weak self] in self?.parkClear() }
            CampBook.shared.spawn = { [weak self] list, spots in self?.campSpawn(list, spots: spots) ?? [] }          // the Camp yard's bodies (Park/MelonController+Park.swift)
        }
        for a in actors { if let p = a.appearance { r.setPalette(p, body: a.id) } }          // slot 0 too: a non-Bob character there wears his own colours
        view.delegate = self
    }

    private func fail(_ reason: String) {
        let m = model
        Task { @MainActor in m.metalUnavailableReason = reason }
    }

    // MARK: MTKViewDelegate

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    // Adaptive render resolution + frame-rate request (RenderScaler.swift). Only the drawable size changes: never the sim.
    // Off in the simulator and under XCTest (render goldens are full scale) unless launched with -AdaptiveScale 1; -AdaptiveScale 0 forces it off.
    private static let adaptiveEnabled: Bool = {
        let d = UserDefaults.standard
        if d.object(forKey: "AdaptiveScale") != nil { return d.bool(forKey: "AdaptiveScale") }
        #if targetEnvironment(simulator)
        return false
        #else
        return ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil
        #endif
    }()
    private var scaler: RenderScaler?
    private var rateGov: RateGovernor?
    private var lastAppliedFPS = 60
    private var scaleChanges = 0

    // MetalFX (GfxUpscaler.swift): the drawable stays native, the 3D scene renders at `fxScale` x and is upscaled. Off unless -MetalFX 1.
    private static let metalFXFlag = GfxFlags.metalFX && GfxUpscaler.compiledIn
    private var fxScale = 0.0                       // render scale in native multiples (0 = not set yet)
    // Idle rest (IdleRestGovernor): 30 fps once everything has been still for 2 s.
    private static let idleRestFlag = GfxFlags.idleRest
    private var idleRest = IdleRestGovernor()
    private var restFrames = 0, activeFrames = 0, restWakes = 0, lastEnergy: Float = 0
    private static let roomCacheFlag = GfxFlags.roomCache
    private static let gfxOptFlags = GfxFlags.gfxOpt

    /// `-ThermalFirst 0` goes back to the old "whatever fits in 16.7 ms" budget (diagnostics).
    private static let noThermalFirst = UserDefaults.standard.object(forKey: "ThermalFirst") != nil && !UserDefaults.standard.bool(forKey: "ThermalFirst")
    private let launchClock = CACurrentMediaTime()
    private var ambientHookSet = false
    /// The `[melon]` diagnostic lines (per-second perf/env, scale, thermal, frame-rate) are written only in Debug, with `-PerfLog 1`, `-AudioLog 1` or `-Perf 1`.
    static let diagLogOn: Bool = {
        #if DEBUG
        return true
        #else
        guard DevArgs.enabled else { return false }          // (store build: a saved PerfLog / Perf / AudioLog value never turns the per-second block on; the saved value is left alone)
        return (PerfMeter.on && !PerfMeter.measuring) || AudioHub.audioLog || UserDefaults.standard.bool(forKey: "Perf") || (UserDefaults.standard.bool(forKey: "PerfLog") && !PerfMeter.measuring)          // (a stored true from an earlier `-PerfLog 1` launch does not bring the per-second block back in the measuring build)
        #endif
    }()
    private var lastThermalLogged = ProcessInfo.ThermalState.nominal
    private func adaptScale(_ stage: MelonStageView, dt: Double) {
        guard Self.adaptiveEnabled else { return }
        if scaler == nil {
            let native = Double(stage.window?.screen.scale ?? stage.contentScaleFactor)
            // with MetalFX the ladder starts at the MetalFX render scale (never above native); without it, at native
            scaler = RenderScaler(native: native, metalFX: Self.metalFXFlag, thermalFirst: !Self.noThermalFirst)          // -MetalFX: native, then 2.5 / 2.19 / 1.5 upscaled; otherwise the raw ladder
            rateGov = RateGovernor(maxFPS: stage.window?.screen.maximumFramesPerSecond ?? 60)
            if let s = scaler?.scale, s < native - 0.01 {          // thermal-first: the scaler starts at its calm rung, not at native
                if Self.metalFXFlag { fxScale = s } else { stage.contentScaleFactor = CGFloat(s) }
                if Self.diagLogOn { NSLog("%@", String(format: "[melon] scale: start at %.2fx (native %.0fx, thermal-first budget %.1f ms)", s, native, scaler?.budgetMs ?? 0)) }
            }
        }
        let gpu = renderer?.lastGPUMs
        let thermal = ProcessInfo.processInfo.thermalState
        if thermal != lastThermalLogged {
            if Self.diagLogOn { NSLog("%@", String(format: "[melon] thermal: %@ -> %@ at +%.0f s (scale %.2fx, gpu %.1f ms, cpu %.1f ms, lowPower %@)", Self.thermalName(lastThermalLogged), Self.thermalName(thermal), CACurrentMediaTime() - launchClock, scaler?.scale ?? 0, gpu ?? 0, lastCPUMs, ProcessInfo.processInfo.isLowPowerModeEnabled ? "ON" : "off")) }
            lastThermalLogged = thermal
        }
        if let s = scaler?.update(dt: dt, gpuMs: gpu, thermal: thermal) {
            if Self.metalFXFlag { fxScale = s } else { stage.contentScaleFactor = CGFloat(s) }
            scaleChanges += 1
            if Self.diagLogOn { NSLog("%@", String(format: "[melon] scale: -> %.2fx (gpu %.1f ms, budget %.1f ms, thermal %d%@)", s, gpu ?? 0, scaler?.budgetMs ?? 0, thermal.rawValue, Self.metalFXFlag ? ", MetalFX" : "")) }
        }
        let atNative = (scaler?.level ?? 0) == 0
        if let f = rateGov?.update(dt: dt, gpuMs: gpu, thermal: thermal, lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled, atNative: atNative, cpuMs: lastCPUMs), f != lastAppliedFPS {
            lastAppliedFPS = f
            applyFrameRate(stage)
            if Self.diagLogOn { NSLog("[melon] frame rate request -> %d Hz", f) }
        }
    }

    /// One-second gfx report for the `[melon] env:` line: room cache hit rate / misses / room pixels shaded, MetalFX state, idle rest share.
    private func gfxSummary(_ r: MelonRenderer, frames: Double, rw: Int, rh: Int) -> String {
        let shaded = r.roomPixelsBaseline > 0 ? r.roomPixelsShaded / r.roomPixelsBaseline * 100 : 100
        let tot = Double(max(restFrames + activeFrames, 1))
        let out = String(format: "room cache %@ %@, room px shaded %.0f%% of old path, render %dx%d, MetalFX %@, memoryless %@, order %@, fastMatte %d, idle rest %@ (%.0f%% of frames at 30 fps, %d wakes, KE %.5f)",
                         Self.roomCacheFlag ? "on" : "off", r.roomCacheSummary, shaded, rw, rh, r.metalFXState,
                         r.targetsMemoryless ? "on" : "off", r.gfxOpt.frontToBack ? "near-first" : "slot", r.gfxOpt.fastMatteTier,
                         Self.idleRestFlag ? (idleRest.resting ? "RESTING" : "awake") : "off", Double(restFrames) / tot * 100, restWakes, Double(lastEnergy))
        r.resetRoomCacheCounters(); restFrames = 0; activeFrames = 0
        return out
    }

    /// preferredFramesPerSecond = the governor's 60 / 120, or 30 while resting.
    private func applyFrameRate(_ stage: MelonStageView) {
        let want = SmoothDraw.forceFPS ?? (model.coverUp ? 5 : idleRest.resting ? 30 : lastAppliedFPS)          // (covered by a full-screen screen: nobody sees the room)
        if stage.preferredFramesPerSecond != want { stage.preferredFramesPerSecond = want }
    }

    /// Called from touchesBegan (and any other instant wake source): back to full rate without waiting for the next draw.
    func noteUserTouch() { if game { model.care.noteInteraction() } }

    func gfxWake() {
        if idleRest.wake() {
            restWakes += 1
            if let stage = stageView { applyFrameRate(stage) }
            NSLog("[melon] idle rest: woken by touch")
        }
    }

    /// Feeds the idle-rest governor: Bob counts as still with no touch, script, walk, request, focus blend, tray or selection, and low kinetic energy.
    private func updateIdleRest(_ stage: MelonStageView, dt: Double) {
        guard Self.idleRestFlag, Self.adaptiveEnabled || UserDefaults.standard.bool(forKey: "IdleRest") else { return }
        var active = stage.activeTouches > 0 || RoomSwipe.yaw != 0 || RoomSwipe.pitch != 0 || mode != .none || sim.grabbing || throwHold > 0 || model.touch.holdsBrain
        for a in actors {            // every Jelly has to be still
            if let brain = a.brain, brain.enabled {
                active = active || brain.activity != .idle || brain.commanded || brain.pending != nil
                if case .none = brain.script {} else { active = true }
            }
        }
        if game {
            let b = model.care.focus.blend
            active = active || (b > 0.001 && b < 0.999) || model.care.trayOut || model.care.select.isSelecting || model.care.tripActive
        }
        var e: Float? = nil
        if sim.totalMass > 0 { var m: Float = 0; for a in actors { m = max(m, a.sim.kineticEnergy() / a.sim.totalMass) }; e = m }
        lastEnergy = e ?? -1
        let flipped = idleRest.update(dt: dt, active: active, energy: e)
        if idleRest.resting { restFrames += 1 } else { activeFrames += 1 }
        if flipped { applyFrameRate(stage); NSLog("[melon] idle rest: %@ (KE %.5f)", idleRest.resting ? "30 fps" : "back to full rate", Double(e ?? -1)) }
    }

    /// Frame pacing: the wall-clock gap between two draws jitters by a millisecond or two around the display's interval, which made the
    /// accumulator run 0 / 1 / 2 steps on a steady display. A gap within 35% of a whole number of display intervals is snapped to exactly
    /// that many, so a steady 60 Hz display runs one 1/60 step per frame (and 120 Hz exactly every other frame); real hitches pass through.
    static func pacedDt(_ raw: Double, fps: Int) -> Float {
        let raw = min(raw, 0.1)
        let interval = 1.0 / Double(max(fps, 1))
        let n = (raw / interval).rounded()
        if n >= 1, abs(raw / interval - n) < 0.35 { return Float(n * interval) }
        return Float(raw)
    }

    func draw(in view: MTKView) {
        guard let renderer, let stage = stageView, view.drawableSize.width >= 2, view.drawableSize.height >= 2 else { return }
        let dw0 = PerfMeter.begin()          // (timing only: the wait for the next drawable; one Bool test when the meter is off)
        guard let drawable = view.currentDrawable else { return }
        let drawableMs = PerfMeter.elapsedMs(since: dw0)
        LaunchTiming.mark("first frame drawn")
        PerfMeter.frameBegin()
        PerfMeter.add(.drawable, ms: drawableMs)
        let cpu0 = CACurrentMediaTime()
        if let f = SmoothDraw.forceFPS, stage.preferredFramesPerSecond != f { stage.preferredFramesPerSecond = f }          // (-SmoothForceFPS: a pinned display rate for the scripted checks)
        let now = SmoothDraw.virtualClock && lastTime != 0 ? lastTime + 1.0 / Double(max(stage.preferredFramesPerSecond, 1)) : cpu0          // (-SmoothVirtualClock: a synthetic clock, one display interval per frame)
        if MicTrace.recording { MicTrace.frame(now) }          // the mic trace's frame-pacing window (Voice/MicTrace.swift); one Bool test when off
        let rawIntervalMs = lastTime == 0 ? 0 : (now - lastTime) * 1000          // (the dev glitch probe's hitch reading)
        let dt = lastTime == 0 ? Float(1.0 / 60) : Self.pacedDt(Double(now - lastTime), fps: stage.preferredFramesPerSecond)
        lastTime = now
        adaptScale(stage, dt: Double(dt))

        // Waits only when the GPU is BodySlot.ring frames behind; logged apart so "cpu" is CPU work (sim + skin + encode), not the GPU wait.
        let waitBefore = dbgWait
        let w0 = CACurrentMediaTime()
        let pmW = PerfMeter.begin()
        renderer.beginFrame()
        PerfMeter.end(.gpuwait, pmW)
        dbgWait += CACurrentMediaTime() - w0
        let m = model
        let reduce = m.reduceMotion

        // model -> sim
        for a in actors { a.sim.firmness = Float(m.firmness); a.sim.damping = Float(m.damping) }
        let paused = m.paused
        if m.coverUp != lastCover { lastCover = m.coverUp; applyFrameRate(stage); acc = 0; NSLog("[melon] cover: %@", m.coverUp ? "up (5 fps)" : "down") }
        if paused != lastPaused {
            lastPaused = paused
            if paused { cancelGrab() }
        }
        if m.resetTick != lastReset {
            lastReset = m.resetTick
            for a in actors { a.reset(drop: reduce ? 0 : 0.35, shift: actors.count > 1) }
            acc = 0
            mode = (mode == .grab) ? .none : mode
        }
        if m.nudgeTick != lastNudge {
            lastNudge = m.nudgeTick
            if !paused { for a in actors { a.sim.nudge(strength: reduce ? 0.45 : 1) } }
        }

        #if DEBUG
        if autoDrag { runAutoDrag(now: now, stage: stage) }
        if demo { runDemo(now: now, stage: stage) }
        #endif

        let tt0 = CACurrentMediaTime()
        touchDemo(now: now)
        petTwoDemo(now: now)
        runScripted(now: now)
        if game, A11yAssist.active { a11y.tick(now: now) }
        touchTick(dt: dt, now: now)
        dbgTouch += CACurrentMediaTime() - tt0

        // fixed-step simulation
        let s0 = CACurrentMediaTime()
        var steppedThisFrame = false
        var smoothSteps = 0
        if !paused {
            acc += dt * (m.slow ? 0.25 : 1) * (game && model.care.volley.inScene ? GameCare.volleyTimeScale * GameCare.volleySlowScale : 1)          // (-VolleySlow: capture aid)
            // At most 2 steps per frame; leftover time is dropped so one slow frame cannot snowball into more work.
            // (a frame whose last pass already cost over 12 ms of CPU does at most ONE step: slow motion for a moment instead of a catch-up spiral of 2 steps per frame)
            let maxSteps = SmoothDraw.maxSteps(base: lastCPUFrameMs > 12 ? 1 : 2, dt: dt, fps: stage.preferredFramesPerSecond, stepDt: sim.stepDt, cpuMs: lastCPUFrameMs)          // (smooth-motion-r1: a steady 30 / 24 fps frame keeps real speed)
            var steps = 0
            while acc >= sim.stepDt - 1e-6 && steps < maxSteps {          // (1e-6: a snapped 1/60 frame is exactly one step)
                let pmB = PerfMeter.begin()
                hopTick(reduce: reduce)
                if game, SmoothDraw.on { SmoothDraw.recordStep(model.care.play) }          // (the ball's state after this step: what the next frames interpolate from)
                PerfMeter.end(.brain, pmB)
                let st0 = CACurrentMediaTime()
                var lt = st0
                stepSims.removeAll(keepingCapacity: true)
                let awayOn = game && (model.care.park.inScene || model.care.volley.inScene || model.care.groom.inScene || model.care.raceBook.roomAway || model.care.showBook.roomAway)
                for a in actors where !(awayOn && model.care.parkHides(a.id)) && a.updateSleep(forceAwake: sleepForced(a)) { stepSims.append(a.sim) }          // (park / volleyball / groomer: the Jelbies at home are far away: not stepped, drawn or worn; at most 4 bodies play)
                let touching = (stageView?.activeTouches ?? 0) > 0
                for a in parkActors where a.updateSleep(forceAwake: touching || touchHolds(a.id)) { stepSims.append(a.sim) }          // (a visitor who stands still sleeps like the Jelbies do; a touch wakes him)          // (a guest asleep at home skips his step like the Jelbies)
                lapEnd(.sleep, &lt)
                let pmS = PerfMeter.begin()
                JellyParallel.step(stepSims)                   // every awake body's XPBD step, one per core (settled Jellies sleep)
                PerfMeter.end(.sim, pmS)
                lapEnd(.step, &lt)
                if SmoothDraw.trace { SmoothDraw.traceStep(play: game ? model.care.play : nil, bodies: stepSims) }
                dbgStepOnly += CACurrentMediaTime() - st0; acc -= sim.stepDt; steps += 1
            }
            if steps == maxSteps { acc = min(acc, sim.stepDt) }
            steppedThisFrame = steps > 0
            smoothSteps = steps
            SmoothDraw.alpha = min(max(acc / sim.stepDt, 0), 1)          // how far this frame is into the next step
            var rt = CACurrentMediaTime()
            if steps > 0 { for a in actors { a.brain?.refitBeans(a.sim, a.skinner) }; for a in parkActors { a.brain?.refitBeans(a.sim, a.skinner) } }          // (the beans follow the body's pose AFTER the step)
            let pmF = PerfMeter.begin()
            if game, steps > 0 { model.care.refreshHeld(actors: actors, renderer: renderer); model.care.refreshMasks(renderer: renderer); model.care.refreshDecor(renderer: renderer, time: Float(CACurrentMediaTime().truncatingRemainder(dividingBy: 1000))); model.care.refreshWallPicture(renderer: renderer) }
            else if game, SmoothDraw.wantsBallFrame(model.care.play) { model.care.refreshDecor(renderer: renderer, time: Float(CACurrentMediaTime().truncatingRemainder(dividingBy: 1000))) }          // (a frame with no step: the ball between two steps)
            PerfMeter.end(.feature, pmF)
            lapEnd(.refit, &rt)
            simTime += dt * (m.slow ? 0.25 : 1) * (reduce ? 0.25 : 1)   // drives the lava colour drift
            dbgSteps += steps
        }
        dbgSim += CACurrentMediaTime() - s0

        updateIdleRest(stage, dt: Double(dt))
        let sk0 = CACurrentMediaTime()
        for a in actors { a.skinner.tickBlink(dt: dt) }
        for a in parkActors { a.skinner.tickBlink(dt: dt) }
        skinJobs.removeAll(keepingCapacity: true)
        let parkOn = game && (model.care.park.inScene || model.care.volley.inScene || model.care.groom.inScene || model.care.raceBook.roomAway || model.care.showBook.roomAway)
        let bathHides = game && (model.care.bath.look.visible || model.care.bath.cameraBlend > 0)
        let washedID = bathHides ? min(model.care.bath.targetID, actors.count - 1) : 0
        for a in actors {
            if parkOn, model.care.parkHides(a.id) { ContactField.invalidate(a.id); continue }          // the ones at home during a park visit are not drawn (nor worn): no skinning for them
            if bathHides, a.id != washedID { ContactField.invalidate(a.id); continue }          // the bath close-up shows the washed Jelly alone (renderer.setHidden for the rest): no skinning for them
            a.skinner.legBlendShoes = a.brain?.shoesWorn ?? false          // (legs blend: shoes-worn bodies stay exactly as they are)
            a.brain?.armBlendSpecies = true          // (arm blend: every species; -ArmBlend 0 = off)
            if let sp = a.appearance?.jellySpecies { a.brain?.species = sp }          // (the signature moves' guard, from the stage too: the Spring's showcase never runs tickFeature)
            a.brain?.pandaInk = a.appearance?.jellySpecies == JellyRoster.pandaID          // (the waving Panda's ink: set here, every frame, because the Jelly Spring's showcase stage never runs tickWear)
            skinJobs.append(JellyParallel.SkinJob(skinner: a.skinner, sim: a.sim, dst: renderer.dynPointer(body: a.id), id: a.id, root: a.floor))
        }
        for a in parkActors { if let sp = a.appearance?.jellySpecies { a.brain?.species = sp }; a.brain?.armBlendSpecies = true; a.brain?.pandaInk = a.appearance?.jellySpecies == JellyRoster.pandaID; a.skinner.legBlendShoes = a.brain?.shoesWorn ?? false; skinJobs.append(JellyParallel.SkinJob(skinner: a.skinner, sim: a.sim, dst: renderer.dynPointer(body: a.id), id: a.id, root: a.floor)) }
        let pmK = PerfMeter.begin()
        JellyParallel.skin(skinJobs, index: renderMesh.index)
        for j in skinJobs { renderer.setLegBlend(j.skinner.legBlend, body: j.id); renderer.setWaveBlend(j.skinner.waveBlend, body: j.id) }
        #if targetEnvironment(simulator)
        if ClipProbe.on, game { ClipProbe.run(skinJobs, bodies: actors + parkActors, care: model.care, dt: dt) }          // (no-clip-r1 capture aid: Melon/ClipProbe.swift)
        #endif
        FeatureClip.apply(jobs: skinJobs)          // a limb / ear / tail drawn inside ANOTHER Jelbie goes out to his surface (FeatureClip.swift); also the table the features read
        PerfMeter.end(.skin, pmK)
        if FootLog.on {          // -FootLog 1: after the whole skin pass (weld + leash), log any foot piece that was outside the body or had to be pulled (Melon/FootLog.swift). Only the actors skinned this frame (hidden ones keep stale values).
            let skinned = actors.filter { !(parkOn && model.care.parkHides($0.id)) && !(bathHides && $0.id != washedID) }
            FootLog.shared.record(actors: skinned + parkActors, dt: dt, scene: sceneName)
            FootLog.shared.recordMoves(actors: actors, parkActors: parkActors, scene: sceneName)
        }
        dbgSkin += CACurrentMediaTime() - sk0
        lap[Lap.skin.rawValue] += CACurrentMediaTime() - sk0
        let pmW2 = PerfMeter.begin()
        var wt = CACurrentMediaTime()
        if game, steppedThisFrame { model.care.refreshShoes(actors + model.care.campBodies(parkActors), renderer: renderer, time: Float(CACurrentMediaTime())) }
        lapEnd(.shoes, &wt)          // after the skin: the shoes are built from the bean vertices as DRAWN (the drawn-space bean guard included)
        if game { model.care.refreshWear(actors + model.care.campBodies(parkActors), extra: parkActors, renderer: renderer, time: Float(CACurrentMediaTime().truncatingRemainder(dividingBy: 1000))) }          // after the skin: surface-bound pieces read this frame's skin
        lapEnd(.wear, &wt)
        PerfMeter.end(.wear, pmW2)
        let pmM = PerfMeter.begin()
        for a in actors.dropFirst() {
            if let w = a.skinner.takeMatWrites() { renderer.writeMat(w.vertices, values: w.values, body: a.id) }
        }
        for a in parkActors {
            if let w = a.skinner.takeMatWrites() { renderer.writeMat(w.vertices, values: w.values, body: a.id) }
        }
        if let w = skinner.takeMatWrites() {
            let t0 = CACurrentMediaTime()
            renderer.writeMat(w.vertices, values: w.values)
            matCost += CACurrentMediaTime() - t0; matN += 1
        } else if matN > 0 {
            NSLog("%@", String(format: "[melon] wave arm mat writes: %.1f us per frame (%d frames)", matCost / Double(matN) * 1e6, matN))
            matCost = 0; matN = 0
        }
        PerfMeter.end(.feature, pmM)
        lapEnd(.mat, &wt)
        let c = sim.centroid()
        if !game { rig.follow(centroid: c, dt: dt, grabbing: mode == .grab) }

        // camera + light
        let pts = stage.bounds.size
        let safe: CGRect
        if stage.traitCollection.horizontalSizeClass == .regular {
            safe = CGRect(x: pts.width * 0.05, y: pts.height * 0.12, width: pts.width * 0.62, height: pts.height * 0.70)
        } else {
            safe = CameraRig.fullSafeRect(pts)
        }
        let raceFollow = game ? model.care.raceFollow(actors, dt: dt) : nil          // a curved course: the follow camera (Race/RaceCamera.swift); nil on the Puddle
        // The projection's aspect is the DRAWABLE's (the pixels actually rendered), never the view's point size: a drawable that lags the bounds
        // (a rotation, a scale change, a new SDK laying the view out differently) would otherwise stretch the Jellies. The two agree whenever
        // the drawable is bounds x scale; the first mismatch is logged once.
        let drawAspect = Float(view.drawableSize.width / max(view.drawableSize.height, 1))
        if !aspectChecked, pts.height > 1 {
            aspectChecked = true
            let ptAspect = Float(pts.width / pts.height)
            NSLog("[melon] camera: drawable %.0fx%.0f (aspect %.4f), bounds %.1fx%.1f pt (aspect %.4f) @ %.2fx, safe %@ | eye (%.2f, %.2f, %.2f) target (%.2f, %.2f, %.2f) wide x%.2f lift %.1f, %d Jellies",
                  view.drawableSize.width, view.drawableSize.height, drawAspect, pts.width, pts.height, ptAspect, Double(stage.contentScaleFactor), NSCoder.string(for: stage.safeAreaInsets),
                  GameCamera.eye.x, GameCamera.eye.y, GameCamera.eye.z, GameCamera.target.x, GameCamera.target.y, GameCamera.target.z, GameCamera.roomWideScale, GameCamera.roomWideLift, actors.count)
            if abs(drawAspect / ptAspect - 1) > 0.01 { NSLog("[melon] camera: WARNING drawable and bounds aspects differ by %.1f%%", Double(abs(drawAspect / ptAspect - 1) * 100)) }
        }
        if game { RoomSwipe.tick(dt: dt, now: now, allowed: roomSwipeAllowed, touching: stage.activeTouches > 0) }
        if game { let av = model.care.focusCardAvoidEased(size: pts, dt: dt); GameCamera.focusAvoid = av.rect; GameCamera.focusAvoidW = av.weight }          // (a tour card over the cuddle close-up: the body keeps 12 pt clear, eased; no card = the plain pose)
        let cam = game ? GameCamera.camera(aspect: drawAspect, focus: model.care.focus.blend, bath: model.care.bath.cameraBlend, race: model.care.race.cameraBlend, raceFollow: raceFollow, show: model.care.show.cameraBlend, showFrame: model.care.showFrame) : rig.camera(viewSize: pts, safeRect: safe)
        lastCam = cam
        haveCam = true
        if game { CardKeepOutFeed.viewProj = cam.viewProj; CardKeepOutFeed.size = pts; CardKeepOutFeed.stage = self; CardKeepOutFeed.valid = pts.width > 1 && pts.height > 1 }          // (the tour / tip card's keep-out reads the camera in use: GameCare+CardKeepOut.swift)
        #if DEBUG || JELBIES_DEV_ARGS || targetEnvironment(simulator)
        if GlitchProbe.on {          // glitch-hunt-r1: dev builds only, `-GlitchProbe 1`, logging only (Melon/GlitchProbe.swift)
            var dst: [ObjectIdentifier: UnsafeMutablePointer<Float>] = [:]
            for j in skinJobs { dst[ObjectIdentifier(j.skinner)] = j.dst }
            var bodies: [(key: Int, actor: JellyActor, dyn: UnsafeMutablePointer<Float>)] = []
            for a in actors { if let d = dst[ObjectIdentifier(a.skinner)] { bodies.append((a.id, a, d)) } }
            for a in parkActors { if let d = dst[ObjectIdentifier(a.skinner)] { bodies.append((1000 + a.id, a, d)) } }
            if game {          // glitch-hunt-r2: the props (a held / tossed food piece, the play ball) for the probe's `prop` kind
                var props: [(key: String, pos: SIMD3<Float>)] = []
                for a in actors { if let b = a.brain, case .dine = b.script, b.dine.holding, let p = b.heldDrawnPos { props.append(("food\(a.id)", p)) } }          // (r3: the DRAWN piece, the toss arc included)
                if model.care.play.phase != .off { props.append(("ball", model.care.play.ball.pos)) }
                GlitchProbe.shared.recordProps(props, steps: smoothSteps, scene: sceneName, wipe: model.care.glitchWipe)
            }
            GlitchProbe.shared.record(bodies: bodies, steps: smoothSteps, scene: sceneName, touching: (stageView?.activeTouches ?? 0) > 0 || mode != .none, cover: m.coverUp, wipe: game ? model.care.glitchWipe : 0,
                                      cam: cam, rawIntervalMs: rawIntervalMs, cpuMs: lastCPUFrameMs)
        }
        #endif
        renderer.perfFocus = game && model.care.focus.blend > 0.001      // PerfMeter ctx: GPU time in the close-up
        renderer.perfNote = !game ? "" : model.paused ? "paused" : model.care.select.isSelecting ? "select" : model.care.trayOut ? "tray" : ""
        if game { syncRoam(aspect: drawAspect) }          // the roaming floor follows the screen (a rotation changes how much floor is on screen)
        if game, RoomRoamProbe.on { RoomRoamProbe.tick(actors: actors, parkActors: parkActors, model: model, aspect: drawAspect) }          // (dev only, log only: -RaceWallProbe 1; RoomRoam+Probe.swift)
        // Outlines (a projection of every skinned vertex + a hull, per Jelly) are only needed while a highlight is up; a double tap / touch-down
        // refreshes them on demand (`refreshOutlines`), so a roster of three no longer pays for them every frame.
        if game, model.care.select.isSelecting {
            // every Jelly's outline comes from his own skinned vertices
            model.care.select.publish(viewProj: cam.viewProj, size: pts, skins: { skinStream(of: $0) })
        }
        if game, let h = model.care.select.highlighted, h < actors.count, !model.paused, !model.care.focus.isActive, !model.care.bath.active, !model.care.tripActive, !model.care.arranging {
            model.care.select.publishRing(id: h, floor: actors[h].floor, viewProj: cam.viewProj, size: pts)          // the persistent pick's floor ring
        }
        if game, model.care.trophyFocusID != nil { model.care.trophyProj = (cam.viewProj, pts) }          // (the focused trophy's gold outline: Trophies/TrophyCase.swift)
        let camIn = game && model.care.focus.blend > 0.25
        var light = game ? GameCamera.light(centroids: model.care.litActors(actors, camIn: camIn).filter { !model.care.parkHides($0.id) && !model.care.showParked($0.id) }.map { $0.sim.centroid() } + parkActors.filter { !model.care.show.onStage || !model.care.showHides($0.id) }.map { $0.sim.centroid() }) : rig.light(centroid: c)          // (the show: the home Jelmiko off stage and the hidden rival bodies are far away: they must not stretch the light's box)
        if game { light.intensity *= DayLight.at(hour: model.preview ? 12 : DayClock.shared.displayHour).jellyMul }          // night: the Jellies' key light is dialled down (never dark)
        if game, !model.preview { updateTuck(renderer, dt: 1.0 / 60) }

        // MetalFX: the drawable stays native; the scene renders smaller and is upscaled. Otherwise render size == drawable size.
        // A cut-out stage (Jelly Spring pedestal, opening story, first day home) is composited over SwiftUI with alpha, and MetalFX spatial has no alpha: the renderer
        // skips the upscale there and its tone map copies pixel for pixel, so a smaller render landed in the view's top-left corner at 73% / 50% size (phone only:
        // the simulator never scales). A cut-out therefore always renders at the drawable's own size.
        let fx = Self.metalFXFlag && !model.cutout
        var rw = Int(view.drawableSize.width), rh = Int(view.drawableSize.height)
        renderer.metalFXEnabled = fx
        if fx {
            let native = Double(stage.window?.screen.scale ?? stage.contentScaleFactor)
            if fxScale == 0 { fxScale = native }          // (the scaler's top rung; it steps down from there)
            let k = min(1, fxScale / max(native, 1))
            rw = max(2, Int((Double(rw) * k).rounded())); rh = max(2, Int((Double(rh) * k).rounded()))
        }
        renderer.roomCacheEnabled = Self.roomCacheFlag
        renderer.gfxOpt = Self.gfxOptFlags
        if game {
            // every Jelly: his own dirt / shine (Bob's and the washed Jelly's from the clean-up flow); the bath close-up shows the washed Jelly alone
            let bathRoom = model.care.bath.look.visible || model.care.bath.cameraBlend > 0
            let washed = bathRoom ? min(model.care.bath.targetID, actors.count - 1) : 0
            renderer.bathBody = washed
            renderer.raceCourse = model.care.race.course.tier
            renderer.trophyShelf = model.care.shownTrophySpec          // (empty when the player hid the case: Trophies/TrophyCase.swift)
            renderer.cutout = model.cutout
            renderer.room?.shoesInCutout = model.shoesInCutout
            renderer.dayHourOverride = model.preview ? 12 : nil          // a showcase is always noon (the portrait path does the same, below)
            renderer.raceVisible = model.care.race.trackVisible
            renderer.room?.setRaceRibbon(model.care.raceRibbonFrame(reduceMotion: m.reduceMotion))          // (the finish ribbon: whole, then broken by the first racer over the line)
            renderer.showVisible = model.care.show.onStage
            renderer.parkVisible = model.care.park.inScene || model.care.volley.inScene || model.care.groom.inScene
            let weather = weatherFrame(reduce: m.reduceMotion)
            renderer.weatherLook = weather.look
            weatherExposure = weather.exposure
            for a in actors {
                renderer.setRacePalette(model.care.racePalette(for: a.id), own: a.appearance, body: a.id)
                renderer.setHidden(model.hideJellies || (bathRoom && a.id != washed) || model.care.showHides(a.id) || model.care.parkHides(a.id), body: a.id)
                renderer.setBathLook(model.care.renderLook(for: a.id), body: a.id)
            }
            for a in model.care.raceBook.extra { renderer.setRacePalette(model.care.racePalette(for: a.id), own: a.appearance, body: a.id) }          // the track's temporary rivals
            for a in model.care.showBook.extra {          // the show's borrowed rival bodies: their tint, and out of the picture except in the Trick round
                renderer.setRacePalette(model.care.racePalette(for: a.id), own: a.appearance, body: a.id)
                renderer.setHidden(model.hideJellies || model.care.showHides(a.id), body: a.id)
            }
        }
        renderer.resize(width: rw, height: rh)
        lastRW = rw; lastRH = rh
        var fp = FrameParams()
        fp.time = simTime
        fp.shape = SIMD4<Float>(Shape.T, Shape.Ro, Shape.skin, Shape.pale)
        fp.exposure = game ? weatherExposure : 1          // (a storm dims the room and a flash lifts it: Melon/Weather.swift)
        fp.meshAlpha = m.showMesh ? 0.32 : 0
        fp.bg = m.palette.palette.matte ? melonCreamLinear : melonBackgroundLinear
        renderer.setUniforms(camera: cam, light: light, palette: m.palette.palette, params: fp,
                             viewSize: SIMD2<Float>(Float(rw), Float(rh)))
        if m.showMesh { sim.x.withUnsafeBufferPointer { renderer.uploadParticles($0.baseAddress!) } }
        let pmE = PerfMeter.begin()
        lapEnd(.camera, &wt)
        renderer.draw(drawable: drawable, showMesh: m.showMesh)
        PerfMeter.end(.encode, pmE)
        lapEnd(.encode, &wt)

        if !firstFrameDone {
            firstFrameDone = true
            #if SNAPSHOT_XCHECK
            snapshotXCheckStart()
            #endif
            if m.status == .starting { m.status = paused ? .paused : .live }
        }

        readoutT += dt
        if readoutT > 0.12 {
            readoutT = 0
            publishReadouts()
        }

        SmoothDraw.frame(steps: smoothSteps, play: game ? model.care.play : nil, now: now, fps: stage.preferredFramesPerSecond, measuredFPS: nil, stepDt: sim.stepDt)
        PerfMeter.frameEnd()
        dbgCPU += CACurrentMediaTime() - cpu0
        lastCPUFrameMs = (CACurrentMediaTime() - cpu0 - (dbgWait - waitBefore)) * 1000
        dbgFrames += 1
        if dbgStart == 0 { dbgStart = now }
        if now - dbgStart >= 1 {
            let el = now - dbgStart
            let f = Double(dbgFrames)
            let g = renderer.takeGPUStats()
            let picks = actors.reduce(0) { $0 + ($1.brain?.pickCount ?? 0) }, pickTimeouts = actors.reduce(0) { $0 + ($1.brain?.pickTimeoutCount ?? 0) }
            lastCPUMs = (dbgCPU - dbgWait) / f * 1000
            if Self.diagLogOn {
                NSLog("%@", String(format: "[melon] perf: cpu %.2f ms (+ gpu wait %.2f ms), gpu %.2f ms, sim %.2f ms (%.2f ms/step, %d steps), skin %.2f ms, %d Jellies | %.1f fps, interval %.2f ms | picks %d, timed out %d",
                             (dbgCPU - dbgWait) / f * 1000, dbgWait / f * 1000, g.avgMs, dbgSim / f * 1000,
                             dbgSteps > 0 ? dbgSim / Double(dbgSteps) * 1000 : 0, dbgSteps, dbgSkin / f * 1000, actors.count, f / el, el / f * 1000, picks, pickTimeouts))
                NSLog("%@", String(format: "[melon] env: thermal %@, lowPower %@, drawable %dx%d @ %.2fx (native %.0fx), fps pref %d (display max %d, measured %.1f), focus %@, adaptive %@ (%d changes), gpu mem %.1f MB, target rebuilds %d | gfx: %@%@",
                                   Self.thermalName(ProcessInfo.processInfo.thermalState), ProcessInfo.processInfo.isLowPowerModeEnabled ? "ON" : "off",
                                   Int(view.drawableSize.width), Int(view.drawableSize.height), Double(stage.contentScaleFactor), Double(stage.window?.screen.scale ?? 0),
                                   stage.preferredFramesPerSecond, stage.window?.screen.maximumFramesPerSecond ?? 0, f / el,
                                   model.care.focus.isActive ? "ON" : "off", Self.adaptiveEnabled ? "on" : "off", scaleChanges,
                                   Double(renderer.device.currentAllocatedSize) / 1_048_576, renderer.targetRebuilds, gfxSummary(renderer, frames: f, rw: rw, rh: rh),
                                   renderer.perfPasses ? " | passes ms: " + renderer.takePassStats() : ""))
                let slept = actors.reduce(0) { $0 + $1.sleptSteps }, wakes = actors.reduce(0) { $0 + $1.wakeCount }
                NSLog("[melon] sleep: %d of %d Jelly-steps skipped, %d wakes, asleep now: %@", slept - lastSlept, dbgSteps * actors.count, wakes - lastWakes, actors.map { $0.asleep ? "z" : "-" }.joined())
                lastSlept = slept; lastWakes = wakes
                NSLog("%@", "[melon] parts (mean ms per frame / longest single call, main thread): " + Lap.allCases.map { String(format: "%@ %.2f/%.1f", $0.label, lap[$0.rawValue] / f * 1000, lapMax[$0.rawValue] * 1000) }.joined(separator: ", "))
                NSLog("%@", "[melon] hop parts (mean ms per step / longest single call): " + HopDiag.take(steps: dbgSteps))
                NSLog("[melon] planner: %@", BlobBrain.takePlanStats())
                let bodies = JellyParallel.takeBodyTimes()
                NSLog("%@", String(format: "[melon] bodies: %d steps, per-body step mean %.2f ms, slowest body mean %.2f ms / max %.2f ms (slowest = body %d), step wall (dispatch + wait) mean %.2f ms", bodies.steps, bodies.mean * 1000, bodies.slowestMean * 1000, bodies.max * 1000, bodies.maxIndex, bodies.wallMean * 1000))
                if actors.count > 1 {
                    NSLog("[melon] jellies: %@", actors.map { let c = $0.sim.centroid(); return String(format: "%d(%.2f,%.2f)%@", $0.id, c.x, c.z, $0.isWalking ? "w" : "") }.joined(separator: " "))
                }
                if game {
                    let hc = model.touch.haptics.takeCost()
                    NSLog("%@", String(format: "[touch] perf: sim step %.3f ms, brain %.3f ms/step, touch frame %.3f ms (haptics update %.4f ms) per frame",
                                       dbgSteps > 0 ? dbgStepOnly / Double(dbgSteps) * 1000 : 0, dbgSteps > 0 ? dbgBrain / Double(dbgSteps) * 1000 : 0,
                                       dbgTouch / f * 1000, hc.ms))
                }
            } else {          // still drain the per-window accumulators so they never grow
                if renderer.perfPasses { _ = renderer.takePassStats() }; _ = HopDiag.take(steps: dbgSteps); _ = BlobBrain.takePlanStats(); _ = JellyParallel.takeBodyTimes()
                renderer.resetRoomCacheCounters(); restFrames = 0; activeFrames = 0
                lastSlept = actors.reduce(0) { $0 + $1.sleptSteps }; lastWakes = actors.reduce(0) { $0 + $1.wakeCount }
                if game { _ = model.touch.haptics.takeCost() }
            }
            for a in actors { a.brain?.pickCount = 0; a.brain?.pickTimeoutCount = 0 }
            for i in lap.indices { lap[i] = 0; lapMax[i] = 0 }
            dbgBrain = 0; dbgStepOnly = 0; dbgTouch = 0; dbgSkin = 0
            dbgFrames = 0; dbgStart = now; dbgCPU = 0; dbgWait = 0; dbgSim = 0; dbgSteps = 0
            fflush(stdout)
        }
    }

    // MARK: fitting room (the shop's item sheet)

    private var lastRW = 0, lastRH = 0
    private var fitTex: MTLTexture?

    /// Jelly `id` wearing `look`, drawn by the game renderer itself (the room, the real body shader, the real wardrobe / shoe meshes, the jersey) into an
    /// offscreen target between two frames, from a close 3/4 camera in front of him. nil when there is no game renderer to ask.
    /// `look` nil: a plain portrait of him as he is (what he wears now), for the Studio and the Condition card.
    func fittingSnapshot(look: WearLook?, jelly id: Int) -> UIImage? { renderSnapshot(look: look, jelly: id, headPortrait: nil) }

    /// A lobby avatar (Volleyball, Track, Training): the Jelbie's body (and what he wears) alone on a transparent backdrop, framed on the head with a little body, drawn by the
    /// same game renderer. `colour` / `wear` draw a Park visitor instead on this body (his palette and his one worn item): what plays at the beach.
    func headSnapshot(_ key: HeadPortraitKey) -> UIImage? { renderSnapshot(look: nil, jelly: key.jelly, headPortrait: key) }

    /// The shoe try-on camera: the aim point above the floor and the height of the view, in world units (the whole Jelmiko, shoes inside the frame).
    /// The frame is worked out for the TALLEST species (Matcha, species 2: antennas with balls, reaching up to (crown + length x featureScale 1.25) x sizeScale 1.05 = about 1.93; Teddy's ears stop 5 canvas units short):
    /// its top is `focus + span / 2` = 1.95 and its bottom -0.6 (both shoes whole under the soles at 0). Every other species is shorter, so every species fits with a margin above the head piece.
    static let shoeFrameFocus: Float = 0.675, shoeFrameSpan: Float = 2.55
    /// World height of the tallest head piece (see above), for the test that pins the frame.
    static var tallestHeadTop: Float { Float((BobForm.top + AntennaBean.length * 1.25 + AntennaBean.ballR * 1.25) * 1.05) }
    private func renderSnapshot(look: WearLook?, jelly id: Int, headPortrait hp: HeadPortraitKey?) -> UIImage? {
        let tA = CACurrentMediaTime()
        defer { if look != nil { WearPreviewLog.write("snapshot-total ms=\(Int((CACurrentMediaTime() - tA) * 1000)) size=\(lastRW)x\(lastRH)") } }
        guard game, let renderer, let room = renderer.room, actors.indices.contains(id) else { return nil }
        // the size of the last frame (nil until the stage has drawn one: the caller asks again)
        let W = lastRW, H = lastRH
        guard W > 8, H > 8, firstFrameDone else { return nil }
        let care = model.care, a = actors[id]
        // every picture of him (lobby avatar, action shot, wardrobe / Bag preview) is a clean front-facing stand of the body's rest shape, over where he is: never the live particles
        // (eating and leaning, mid-step, lying asleep, held, on a toy). The live body, skin state and pose cache are put back after (RestStand.swift).
        let c0 = a.sim.bodyPose(iterations: 3).centroid
        let liveStand = RestStand.enter(sim: a.sim, skinner: a.skinner, brain: a.brain, xz: SIMD2(c0.x, c0.z))
        defer { liveStand() }
        care.store.fitting = look.map { (id, $0) }
        let visitorPalette: Palette? = hp?.colour.map { JellyPalettes.park($0) } ?? hp?.rivalTint.map { LocalRivalSource.palette(for: $0, name: hp?.rivalName ?? "Rival") }
        if let p = visitorPalette { renderer.setPalette(p, body: id) }
        // a lobby avatar is the same picture at any hour, in any mood and after any romp: noon light, no sleep tuck, a clean body (no dirt / lint / shine, mouth shut) and the plain rest face
        let liveHour = renderer.dayHourOverride, liveTuck = renderer.tuckAmount
        var restoreBody: () -> Void = {}
        var restoreArms: () -> Void = {}          // the action shot's posed arms, put back
        restoreBody = renderer.neutralBody(id)          // (every picture: a clean body, no live wave fillet / bath wet / open mouth; a lobby avatar also noon light, no tuck, the cutout)
        if hp != nil { renderer.cutout = true; renderer.dayHourOverride = 12; renderer.tuckAmount = 0 }
        defer {
            if hp != nil { renderer.cutout = model.cutout; renderer.dayHourOverride = liveHour; renderer.tuckAmount = liveTuck; restoreArms() }
            restoreBody()
            if visitorPalette != nil { renderer.setRacePalette(care.racePalette(for: id), own: a.appearance, body: id) }
            care.store.fitting = nil
            room.setWear(opaque: RoomMesh(), translucent: RoomMesh(), bounds: []); room.setShoes(RoomMesh())
            care.wearDrawn = true; care.shoesDrawn = false; care.shoeSig = []
            renderer.invalidateRoomCache()
        }
        room.shoesInCutout = hp?.pose != nil          // (the action shot shows his shoes; the head portrait and the picker draw none)
        defer { room.shoesInCutout = false }
        renderer.beginFrame()
        for o in actors { renderer.setHidden(o.id != id, body: o.id) }
        renderer.raceVisible = false
        room.raceVisible = false
        renderer.showVisible = false
        room.showVisible = false
        // (the Studio's action shot keeps his arms at rest, as in the room: a posed arm deformed the skin the neck cord and the tutu are bound to, and they rode up it. `pose` only turns the camera.)
        // (a lobby avatar with a brain skins AFTER its throwaway feature tick below, with that tick's own ear / pom scales, not the live ones)
        let skinLater = hp != nil && a.brain != nil
        if skinLater {}
        else if hp != nil { a.skinner.withRestArms { a.skinner.withNeutralFace { a.skinner.update(x: a.sim.x, index: renderMesh.index, into: renderer.dynPointer(body: id)) } } }
        else { a.skinner.withRestArms { a.skinner.update(x: a.sim.x, index: renderMesh.index, into: renderer.dynPointer(body: id)) } }
        let w = WornSet(); w.body = WearBody.shared; w.soundOn = false; w.ignoreHide = true
        if let b = a.brain {
            w.tick(id: id, brain: b, sim: a.sim, outfit: hp?.rivalTint != nil && hp?.pose == nil ? (hp?.rivalWear ?? [:]).filter { $0.key == .head || $0.key == .face } : HeadPortraitKey.outfitDrawn(hp?.borrowed == true ? (hp?.wear.map { [$0.slot: $0] } ?? [:]) : care.store.outfit(id), pose: hp == nil ? 0 : hp?.pose), role: .none, hideAll: false, dt: 1.0 / 60)          // (a head portrait wears nothing)
            if w.shown(id, .hands) != nil { w.setArms(id, care.armFrames(a, rest: true)) }
        }
        renderer.setLegBlend(a.skinner.legBlend, body: id)          // (the leg join's shading follows the skin drawn here, not the live frame's)
        renderer.setJersey(w.jersey(id), body: id)
        // a lobby avatar also grows its species feature (Moss's daisy, on the hat band when he wears a hat; Lavender's wings; Pip's tail): a throwaway FeatureSet, ticked once on this
        // body, so the live one (the room's) is never touched. A Park friend has none (a visitor with a signature is never picked for the lobby).
        var featureMesh = RoomMesh()
        if hp != nil, let b = a.brain {
            let fs = FeatureSet(); fs.body = WearBody.shared; fs.ignoreHide = true
            let feature: JellyFeature = hp?.borrowed == true ? (hp?.feature ?? .none) : (a.profile?.feature ?? JellyRoster.feature(slot: id))          // (a Park friend keeps his own signature: spikes, wings, daisy; a rival has none)
            // the player's own adopted Amber Pip keeps his russet spikes in a lobby picture; a rival / Park visitor drawn on this body never gets them
            fs.setSpikeTint(id, feature == .spines && hp?.colour == nil && hp?.rivalTint == nil ? JellyVariantBook.spikeTint(for: JellyVariants.active(a.profile?.character ?? JellyRoster.character(id))) : nil)
            var worn: [String] = []
            for sl in WearSlot.allCases where sl != .feet { if let l = w.shown(id, sl), !l.art.isEmpty { worn.append(l.art) } }
            let drive = TeddyDrive.portrait(fs: fs, id: id, brain: b, sim: a.sim, feature: feature, worn: worn)
            let liveSkin = (a.skinner.teddyEarScale, a.skinner.teddyPomScale, a.skinner.teddySway), liveAntenna = (a.skinner.antennaOn, a.skinner.antennaScale, a.skinner.antennaLift)
            drive.apply(to: a.skinner)
            a.skinner.withRestArms { a.skinner.withNeutralFace { a.skinner.update(x: a.sim.x, index: renderMesh.index, into: renderer.dynPointer(body: id)) } }
            (a.skinner.teddyEarScale, a.skinner.teddyPomScale, a.skinner.teddySway) = liveSkin; (a.skinner.antennaOn, a.skinner.antennaScale, a.skinner.antennaLift) = liveAntenna
            if let fl = fs.slot(id) { w.setArtOverride(id, fl.fit.hatVariant) }
            fs.syncCarry(id, sim: a.sim)
            featureMesh = fs.frame { renderer.skinPointer(body: $0) }
        }
        // the action shot is a still picture with his arms at rest: the limb push (which shoves a worn strand out of a swinging arm's way) only kinks the neck cord and the tutu round the arm roots, so it is off for this draw
        let limbPush = WearLimbs.enabled
        if hp?.pose != nil { WearLimbs.enabled = false }
        var f = w.frame(theme: room.theme, time: 0.4) { renderer.skinPointer(body: $0) }
        WearLimbs.enabled = limbPush
        if !featureMesh.vertices.isEmpty {
            let base = UInt32(f.opaque.vertices.count)
            f.opaque.vertices += featureMesh.vertices
            f.opaque.indices += featureMesh.indices.map { $0 + base }
        }
        room.setWear(opaque: f.opaque, translucent: f.translucent, bounds: [])
        room.setShoes(hp != nil && hp?.pose == nil ? RoomMesh() : care.shoeFrame([a], time: 0.4, drawn: { [weak renderer] o in renderer?.skinPointer(body: o.id) }).mesh)          // (no shoes in a head portrait)
        // a close camera in front of him (his own facing, turned a quarter toward the side)
        let pose = a.sim.bodyPose(iterations: 3)
        let c = pose.centroid
        // 2026-11-15 (the user's Jelly Race lobby picture: "Why is it showing top view weird random bug"): an avatar is drawn from the body as it is in the
        // paused room. Caught lying, flopped, flung or mid-flip, it was photographed from its crown or its feet (this camera stands in front of the FLATTENED
        // facing and frames by world heights). `stood` is that body stood up about its own centre (HeadPortraitFrame; nil while it is upright enough): the
        // camera and the light below are worked out for the stood body, then carried over to the body as it lies. Nothing of the body moves.
        let stood = hp != nil ? HeadPortraitFrame(rotation: pose.rotation, centroid: c, particles: a.sim.x) : nil
        var fwd = pose.rotation.act(SIMD3<Float>(0, 0, 1)); fwd.y = 0
        fwd = simd_length(fwd) > 1e-3 ? simd_normalize(fwd) : SIMD3(0, 0, 1)
        if let stood { fwd = stood.forward }          // (off its feet: the heading of the stood body, not the flattened facing of the lying one)
        let yaw: Float = hp?.pose.map { SnapshotArmPose.pose($0).yaw } ?? (hp != nil ? 0.0 : (look == nil ? 0.3 : 0.5))
        let dir = SIMD3<Float>(fwd.x * cosf(yaw) + fwd.z * sinf(yaw), 0, -fwd.x * sinf(yaw) + fwd.z * cosf(yaw))
        let head = look.map { $0.slot == .head || $0.slot == .face || $0.slot == .neck } ?? false
        var faceScale: Float = 1
        var faceAim = false          // a head portrait aims at the front of the face (HeadPortraitKey.faceTarget)
        var focusY: Float = head ? c.y + (look?.slot == .head ? 0.5 : 0.3) : c.y + (look == nil ? 0.2 : 0.1)
        var span: Float = look == nil ? 2.3 : (look?.slot == .feet ? 1.5 : (head ? 1.9 : 2.0))
        if look?.slot == .feet { focusY = a.sim.floorY + Self.shoeFrameFocus; span = Self.shoeFrameSpan }          // a shoe's try-on picture shows the whole Jelmiko like a hat's, aimed a little lower so both shoes sit inside the frame with a margin under them (the old aim cut them at the bottom edge)
        if hp != nil {
            // framed on the body's own top (the particles' highest point), so a squat or a tall body, in either orientation, shows the whole head with the same margin above it
            var topY = -Float.infinity
            var k = 1
            while k < a.sim.x.count { topY = max(topY, a.sim.x[k]); k += 3 }
            if let stood { topY = stood.topY }          // (off its feet: the crown of the stood body)
            span = HeadPortraitKey.span
            focusY = topY.isFinite ? topY - span * HeadPortraitKey.topFraction : a.sim.restCentroid.y + HeadPortraitKey.focusUp
            if hp?.pose == nil, topY.isFinite {
                span = HeadPortraitKey.faceSpan * faceScale; focusY = topY - HeadPortraitKey.faceCentreBelowTop * faceScale; faceAim = true
            }          // the whole face, from below the mouth up past the crown and the feature
            if hp?.pose != nil, topY.isFinite {          // the Studio's action shot: the whole body from the floor to the crown (and a hat), centred, with a margin all round
                let floorY = stood?.floorY ?? a.sim.floorY          // (off its feet: the soles of the stood body)
                span = max((topY - floorY) * HeadPortraitKey.actionHeadroom, 1.3)          // room above the hat
                // the camera aims so the floor under him lands at `actionFloorFraction` of the picture's height (solved for the pitch and the aspect: the same in either orientation)
                let thA = tanf(GameCamera.fovY / 2), m = min(thA, thA * Float(W) / Float(H)), pt = HeadPortraitKey.actionPitch
                let k = Float(2 * HeadPortraitKey.actionFloorFraction - 1)
                focusY = floorY + (k * span / 2) / (cosf(pt) - k * sinf(pt) * m)
            }
        }          // the head, hats and a little body fill the circle
        let aspect = Float(W) / Float(H)
        let target = faceAim ? HeadPortraitKey.faceTarget(centre: c, facing: dir, topY: focusY + HeadPortraitKey.faceCentreBelowTop * faceScale, scale: faceScale) : SIMD3<Float>(c.x, focusY, c.z)
        // (hp != nil: looking down like the room camera, where the face was approved, so the latitude-curved brows read flat, not slanted; the action shot: a little above level, so the tutu reads as a skirt)
        let eye = HeadPortraitKey.eye(target: target, dir: dir, span: span, aspect: aspect, pitch: hp == nil ? nil : (hp?.pose != nil ? HeadPortraitKey.actionPitch : HeadPortraitKey.portraitPitch))
        var cam = CameraState()
        // a lobby avatar: the camera's up is the BODY's up (a head rolled by a lean, a walk shear or an idle tilt still shows level eyes)
        var camUp = SIMD3<Float>(0, 1, 0)
        if hp != nil { let u = pose.rotation.act(SIMD3<Float>(0, 1, 0)); if simd_length(u) > 1e-3, u.y > 0.5 { camUp = simd_normalize(u) } }
        if stood != nil { camUp = SIMD3<Float>(0, 1, 0) }          // (off its feet: the stood body's up is the world's)
        cam.view = M4.lookAt(eye: eye, at: target, up: camUp)
        cam.viewProj = M4.mul(M4.perspective(fovy: GameCamera.fovY, aspect: aspect, near: 0.2, far: 60), cam.view)
        cam.invViewProj = M4.invert(cam.viewProj)
        cam.pos = eye; cam.fwd = simd_normalize(target - eye)
        var light = GameCamera.light(centroid: c)
        if let stood { stood.carry(camera: &cam, light: &light) }          // (off its feet: the same pixels, shadow and key light as the stood body)
        var fp = FrameParams()
        fp.time = simTime
        fp.shape = SIMD4<Float>(Shape.T, Shape.Ro, Shape.skin, Shape.pale)
        fp.exposure = 1; fp.meshAlpha = 0
        let pal = JellyRoster.palette(slot: id) ?? model.palette.palette
        fp.bg = pal.matte ? melonCreamLinear : melonBackgroundLinear
        renderer.roomCacheEnabled = false
        renderer.resize(width: W, height: H)
        renderer.setUniforms(camera: cam, light: light, palette: pal, params: fp, viewSize: SIMD2<Float>(Float(W), Float(H)))
        if fitTex == nil || fitTex!.width != W || fitTex!.height != H {
            let td = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: W, height: H, mipmapped: false)
            td.usage = [.renderTarget, .shaderRead]; td.storageMode = .shared
            fitTex = renderer.device.makeTexture(descriptor: td)
        }
        guard let tex = fitTex, let cmd = renderer.queue.makeCommandBuffer() else { return nil }
        let tB = CACurrentMediaTime()
        renderer.draw(to: tex, commandBuffer: cmd, showMesh: false)
        let tC = CACurrentMediaTime()
        cmd.waitUntilCompleted()
        if look != nil { WearPreviewLog.write("phases setup=\(Int((tB - tA) * 1000)) encode=\(Int((tC - tB) * 1000)) gpuwait=\(Int((CACurrentMediaTime() - tC) * 1000))") }
        // only the centred square is read back (and kept): a crop of a full frame would keep the whole frame alive behind the picture
        guard let (part, px) = Self.centredSquare(of: tex, width: W, height: H, premultiplied: hp != nil) else { return nil }
        let side = min(W, H)
        let img = UIImage(cgImage: part)
        if hp?.pose != nil {          // the action shot: where his lowest drawn pixel is (fraction of the picture's height), so the podium can be put exactly under his feet
            var low = 0
            px.withUnsafeBytes { p in
                for y in stride(from: side - 1, through: 0, by: -1) {
                    var hit = false
                    for x in stride(from: 0, to: side, by: 2) where p[(y * side + x) * 4 + 3] > 40 { hit = true; break }
                    if hit { low = y; break }
                }
            }
            img.feetFraction = CGFloat(low + 1) / CGFloat(side)
        }
        #if SNAPSHOT_XCHECK
        SnapshotXCheck.check(tex: tex, W: W, H: H, premultiplied: hp != nil, kind: hp == nil ? (look == nil ? "portrait" : "tryon") : (hp?.pose == nil ? "head" : "action\(hp?.pose ?? 0)"), who: id, new: img, newPx: px)
        #endif
        return img
    }

    /// The centred side x side square of a bgra8 texture (side = the shorter edge) as a picture, with its own side x side bytes (rows of `side * 4`).
    /// The same pixels as reading the whole frame and cropping the picture to that square, without keeping the frame.
    static func centredSquare(of tex: MTLTexture, width W: Int, height H: Int, premultiplied: Bool) -> (CGImage, [UInt8])? {
        let side = min(W, H)
        let x0 = (W - side) / 2, y0 = (H - side) / 2
        var px = [UInt8](repeating: 0, count: side * side * 4)
        px.withUnsafeMutableBytes { tex.getBytes($0.baseAddress!, bytesPerRow: side * 4, from: MTLRegionMake2D(x0, y0, side, side), mipmapLevel: 0) }
        let cs = CGColorSpaceCreateDeviceRGB()
        let alpha = premultiplied ? CGImageAlphaInfo.premultipliedFirst.rawValue : CGImageAlphaInfo.noneSkipFirst.rawValue
        // (the CGContext must not outlive the buffer: make the image inside the closure)
        guard let img = px.withUnsafeMutableBytes({ p -> CGImage? in
            CGContext(data: p.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: cs,
                      bitmapInfo: alpha | CGBitmapInfo.byteOrder32Little.rawValue)?.makeImage() }) else { return nil }
        return (img, px)
    }

    private static func thermalName(_ t: ProcessInfo.ThermalState) -> String {
        switch t { case .nominal: return "nominal"; case .fair: return "fair"; case .serious: return "SERIOUS"; case .critical: return "CRITICAL"; @unknown default: return "?" }
    }

    private func publishReadouts() {
        guard !game else { return }          // only the sandbox stats panel reads these; in the game each write re-ran observers for nothing, 8x a second
        model.volumePct = Double(sim.volumeRatio() * 100)
        let ke = sim.kineticEnergy() / sim.totalMass * (massG / 1000) * powf(bobScaleCm / 100, 2)
        model.kineticMicroJ = Double(ke) * 1e6
        model.mass = Double(massG)
    }

    // MARK: Camera

    func pinch(scale: Float) {
        guard !game, mode != .grab, scale > 0 else { return }
        rig.applyZoom(factor: 1 / scale)
    }

    func resetCamera() { if !game { rig.reset() } }

    // MARK: Multi-Blob select (the highlight itself is BlobSelect / SelectionOverlay)

    /// Double tap in the game: select the Blob under the finger (roaming only; with one Blob there is no select step).
    func gameDoubleTap(_ p: CGPoint) {
        guard !PhotoCam.active else { return }
        guard game, !model.care.focus.isActive, !model.care.tripActive else { return }
        guard !model.care.arranging else { return }
        refreshOutlines()
        // The silhouette hit stays first (several Jellies: unchanged); the live skin pick (as the single tap uses) is the fallback: with ONE Jelbie no silhouettes are published until a pick is
        // already running, so the outline hit alone never found him (a voice name started a pick, which is why it "worked after voice").
        let size = stageView?.bounds.size ?? touchSize
        let under = model.care.select.hit(p) ?? (size.width > 1 ? pickJelly(p, size)?.id : nil)
        if let id = under {          // a Jelly under the finger: highlight him; double-tapping an already highlighted sleeper pokes him awake (interim gesture)
            if model.care.select.highlighted == id, model.care.selectBrain(id)?.isSleeping == true { model.care.select.rehighlight(); model.care.pokeSleeper(id); return }          // (the poke is also a highlight action: the menu opens)
            model.care.tapJelly(id); return
        }
        if trophyCaseTap(p).face { model.care.openTrophyCard(); return }          // the trophy case on the wall: its settings card
        if let uid = decorUnderFinger(p) {          // a placed piece (and no Jelly in front of it)
            let toy = model.care.store.placedDecor.first { $0.uid == uid }.map { GameCare.isFloorToy($0.kind) } ?? false
            if toy { model.care.putAwayToyByDoubleTap(uid) }          // a floor toy: back into the Bag with a poof (toy-sweep-r1) - the move-it screen is for furniture
            else { model.care.pickUpDecor(uid) }          // furniture: pick it up to move it
        }
    }

    /// The placed decor piece under a screen point, unless a Jelly drawn there is nearer the camera (he wins: his tap / pet / select is unchanged).
    func decorUnderFinger(_ p: CGPoint) -> Int? {
        guard game, haveCam, !model.care.arranging, !model.care.focus.isActive, !model.care.bath.active, !model.care.tripActive, !model.care.store.placedDecor.isEmpty, let size = stageView?.bounds.size, size.width > 1,
              let d = model.care.decorHit(screen: p, size: size) else { return nil }
        let jd = pickJelly(p, size).map { simd_distance($0.hit, lastCam.pos) }
        return GameCare.decorWins(pieceT: d.t, jellyDistance: jd) ? d.piece.uid : nil
    }

    /// Fresh silhouettes for a hit test (several Jellies, nothing highlighted: they are not published every frame). One Jelly has no select step.
    private func refreshOutlines() {
        guard game, haveCam, actors.count > 1, let stage = stageView else { return }
        let pts = stage.bounds.size, vp = lastCam.viewProj
        model.care.select.publish(viewProj: vp, size: pts, skins: { skinStream(of: $0) })
    }

    /// A tap on the floor (not on a Blob) cancels a pending selection.
    func gameSingleTap(_ p: CGPoint) {
        if PhotoCam.active {          // Photo mode: a tap on a Jelbie makes him look at the camera
            if let size = stageView?.bounds.size, size.width > 1, let id = pickJelly(p, size)?.id { PhotoCam.onTapJelly?(id) }
            return
        }
        let sel = model.care.select
        if game, !model.care.focus.isActive, !model.care.bath.active, !model.care.tripActive, !model.care.arranging, touchSize.width > 1 {
            if let id = pickJelly(p, touchSize)?.id ?? { refreshOutlines(); return sel.hit(p) }() { model.care.tapJelly(id); return }          // a Jelbie: highlight him
            if sel.isSelecting { sel.cancel() }                                                       // the floor: let go of the highlight
            if sel.highlighted != nil { model.care.clearHighlight() }
        } else if game, sel.isSelecting, sel.hit(p) == nil { sel.cancel() }
        if game, !model.care.focus.isActive, !model.care.bath.active, !model.care.tripActive, touchSize.width > 1, pickJelly(p, touchSize) == nil, let id = trophyCaseTap(p).item {
            model.care.focusTrophy(id); return          // a trophy on the wall: look at it (its plate shows)
        }
        if game, !model.care.focus.isActive, !model.care.bath.active, !model.care.tripActive, touchSize.width > 1, pickJelly(p, touchSize) == nil, windowTapped(p, touchSize) {
            DayClock.shared.skipToNextPhase()            // the window: skip to the next part of the day (a short time-lapse)
            AudioHub.shared.uiConfirm()
        }          // (a tap on empty floor / wall / sky does nothing: no head tilt, no cue)
    }

    /// What a screen point hits of the trophy case on the back wall (nothing while the editor, a close-up or the plate is up, or when the case is hidden).
    func trophyCaseTap(_ p: CGPoint) -> (item: String?, face: Bool) {
        guard game, haveCam, !PhotoCam.active, !model.care.arranging, model.care.wallEdit == nil, model.care.trophyFocusID == nil, !model.care.focus.isActive, !model.care.bath.active, !model.care.tripActive,
              let size = stageView?.bounds.size, size.width > 1,
              let w = GameCamera.wallHit(ndc: ndc(p, size), invViewProj: lastCam.invViewProj) else { return (nil, false) }
        return model.care.trophyHit(wall: w)
    }

    /// True when a screen point lands on one of the back-wall windows.
    func windowTapped(_ p: CGPoint, _ size: CGSize) -> Bool {
        let ray = unproject(ndc: ndc(p, size), invViewProj: lastCam.invViewProj)
        let z = RoomLayout.minZ - RoomGeometry.insetDepth * 0.5
        guard abs(ray.d.z) > 1e-5 else { return false }
        let t = (z - ray.o.z) / ray.d.z
        guard t > 0 else { return false }
        let q = ray.o + ray.d * t
        return DayWindow.contains(x: q.x, y: q.y)
    }

    /// A real Jelly's skinned vertex stream and its vertex count, for the outline (nil: no renderer / no such Jelly, which gives the empty outline).
    private func skinStream(of id: Int) -> (UnsafePointer<Float>, Int)? {
        guard let renderer, id < actors.count else { return nil }
        return (renderer.skinPointer(body: id), renderMesh.vertexCount)
    }

    /// A real Jelly's render vertices projected to screen points (for his outline and for hit tests).
    private func screenPoints(of id: Int, _ size: CGSize, _ vp: simd_float4x4) -> [CGPoint] {
        guard let renderer, id < actors.count else { return [] }
        let d = renderer.skinPointer(body: id)
        var out: [CGPoint] = []
        out.reserveCapacity(renderMesh.vertexCount)
        for i in 0..<renderMesh.vertexCount {
            let o = 6 * i
            let q = vp * SIMD4<Float>(d[o], d[o + 1], d[o + 2], 1)
            if q.w > 1e-4 { out.append(CGPoint(x: CGFloat(q.x / q.w * 0.5 + 0.5) * size.width, y: CGFloat(1 - (q.y / q.w * 0.5 + 0.5)) * size.height)) }
        }
        return out
    }

    // MARK: Pointer handling (shared by touches and the DEBUG auto-drag)

    private func ndc(_ p: CGPoint, _ size: CGSize) -> SIMD2<Float> {
        SIMD2<Float>(Float(p.x / size.width) * 2 - 1, 1 - Float(p.y / size.height) * 2)
    }

    private func rotMat(_ a: SIMD3<Float>, _ ang: Float) -> [Float] {
        let c = cosf(ang), s = sinf(ang), t = 1 - c
        let x = a.x, y = a.y, z = a.z
        return [t * x * x + c, t * x * y - s * z, t * x * z + s * y,
                t * x * y + s * z, t * y * y + c, t * y * z - s * x,
                t * x * z - s * y, t * y * z + s * x, t * z * z + c]
    }

    private func dragTarget(_ p: CGPoint, _ size: CGSize, limited: Bool = true) -> SIMD3<Float>? {
        let ray = unproject(ndc: ndc(p, size), invViewProj: lastCam.invViewProj)
        let den = simd_dot(ray.d, planeN)
        if abs(den) < 1e-5 { return nil }
        let t = simd_dot(planeP - ray.o, planeN) / den
        var q = ray.o + ray.d * t
        let dx = q.x - rig.target.x, dz = q.z - rig.target.z, lim: Float = 3.4
        let dl = (dx * dx + dz * dz).squareRoot()
        if dl > lim { q.x = rig.target.x + dx / dl * lim; q.z = rig.target.z + dz / dl * lim }
        if !limited { return q }                        // the raw point under the finger (the throw speed is measured on it)
        q.y = min(max(q.y, 0.02), 3.2)
        if game, model.care.focus.isFocused {
            // he stays near the close-up's spot while lifted
            let spot = model.care.focusSpot(for: touchID), sx = spot.x, sz = spot.y
            q.x = min(max(q.x, sx - 0.18), sx + 0.18); q.z = min(max(q.z, sz - 0.5), sz + 0.5)       // held: his whole body stays in the close-up (it is nearly as wide as the frame)
            q.y = min(q.y, planeP.y + 0.4)            // lifted a hand's width: feet clear of the floor, still whole in the close-up frame
        }
        if game {
            // keep the held patch over the visible floor (and off the sofa / props)
            let k = GameCamera.constrain(SIMD3<Float>(q.x, 0, q.z), radius: 0.35, openSides: model.care.focusGroup.isRow && model.care.focus.isFocused)
            q.x = k.x; q.z = k.z
        }
        return q
    }

    private func applyGrab(_ p: CGPoint, _ size: CGSize) {
        if let q = dragTarget(p, size) {
            grabGoal = q
            tSim.moveGrab(target: q, rot: rotMat(lastCam.fwd, twist + model.touch.heldSway))
            liftHeight = q.y - planeP.y
        }
        if let raw = dragTarget(p, size, limited: false) {
            grabSamples.append((CACurrentMediaTime(), raw)); if grabSamples.count > 8 { grabSamples.removeFirst() }
        }
    }

    /// Where the held patch is headed (kept so the happy sway can turn the patch every frame, not only when the finger moves).
    private var grabGoal: SIMD3<Float>?

    private func cancelGrab() {
        if mode == .grab { tSim.endGrab(); mode = .none; dragID = nil; second = nil }
    }

    /// The Jelly under a screen point and the point on his body (the rendered mesh first, then the nearest particle within a fingertip), nearest first.
    /// In the close-up only the focused Jellies can be touched (the others are hidden).
    private func pickJelly(_ p: CGPoint, _ size: CGSize) -> (id: Int, hit: SIMD3<Float>)? {
        guard let renderer else { return nil }
        let ids = (game && model.care.focus.isActive && !model.care.focusGroup.ids.isEmpty) ? model.care.focusGroup.ids : Array(actors.indices)
        let bodies = ids.filter { $0 < actors.count }.map { TouchPick.Body(id: $0, dyn: renderer.skinPointer(body: $0), x: actors[$0].sim.x) }
        return TouchPick.pick(p, size: size, viewProj: lastCam.viewProj, invViewProj: lastCam.invViewProj, bodies: bodies,
                              index: renderMesh.index, bodyIndexCount: renderMesh.body.first + renderMesh.body.count)
    }

    /// The point on a Jelly's body under a screen point (any visible Jelly).
    private func pickBody(_ p: CGPoint, _ size: CGSize) -> SIMD3<Float>? { pickJelly(p, size)?.hit }

    /// The finger goes to another Jelly: the one it leaves lets go of the touch play first (its state is for one body).
    private func routeTouch(to id: Int) {
        guard id != touchID, id < actors.count else { return }
        if let b = tBrain { model.touch.cancel(sim: tSim, brain: b, skinner: tSkinner) }
        touchID = id
    }

    // MARK: Accessibility (Accessibility/JelbieAccessibility.swift, JelbieActions.swift)

    /// The Jelly in the tub (the washer), for the accessibility elements.
    var a11yWasherID: Int? { washer?.id }

    /// The screen box of Jelly `id`'s body in the view's space, from the last camera (nil before the first frame / for an unknown id).
    func a11yScreenRect(of id: Int, size: CGSize) -> CGRect? {
        guard game, haveCam, size.width > 1, id >= 0, id < actors.count else { return nil }
        let pts = screenPoints(of: id, size, lastCam.viewProj)
        guard let f = pts.first else { return nil }
        var lo = f, hi = f
        for p in pts { lo.x = min(lo.x, p.x); lo.y = min(lo.y, p.y); hi.x = max(hi.x, p.x); hi.y = max(hi.y, p.y) }
        return CGRect(x: lo.x, y: lo.y, width: hi.x - lo.x, height: hi.y - lo.y)
    }

    /// Starts a scripted finger on Jelly `id` (the close-up touches as accessibility actions). False when a script runs, a real finger is down, or he is not in focus.
    @discardableResult
    func startScripted(_ kind: ScriptedTouch.Kind, jelly id: Int) -> Bool {
        guard game, haveCam, scriptedRun == nil, (stageView?.activeTouches ?? 0) == 0, mode == .none, model.care.focus.isFocused, id < actors.count else { return false }
        touchID = id
        scriptedRun = ScriptedTouchRun(kind, jelly: id, start: CACurrentMediaTime())
        return true
    }
    var scriptedRunning: Bool { scriptedRun != nil }

    /// Feeds the running script to the SAME pointer path a finger uses. A real touch cancels it.
    private func runScripted(now: CFTimeInterval) {
        guard var run = scriptedRun else { return }
        guard let stage = stageView, haveCam, game else { scriptedRun = nil; return }
        let size = stage.bounds.size
        let cancelled = stage.activeTouches > 0 || !model.care.focus.isFocused
        let c = actors[run.jelly].sim.centroid()
        let right = SIMD3<Float>(lastCam.view.columns.0.x, lastCam.view.columns.1.x, lastCam.view.columns.2.x)
        let up = SIMD3<Float>(lastCam.view.columns.0.y, lastCam.view.columns.1.y, lastCam.view.columns.2.y)
        func at(_ o: SIMD2<Float>) -> CGPoint { screenPoint(c + right * o.x + up * o.y, size) }
        for e in run.step(now: now, cancelled: cancelled) {
            switch e {
            case .down(let k, let o): pointerDown(id: ObjectIdentifier(scriptPointers[k]), point: at(o), size: size)
            case .move(let k, let o): pointerMove(id: ObjectIdentifier(scriptPointers[k]), point: at(o), size: size)
            case .up(let k): pointerUp(id: ObjectIdentifier(scriptPointers[k]))
            }
        }
        scriptedRun = run.finished ? nil : run
    }

    // Capture aid (not DEBUG-only so the Release sim build can film it): -TouchDemo pet strokes him on a 14 s loop once he is in focus mode.
    private let touchDemoName = UserDefaults.standard.string(forKey: "TouchDemo")
    private var tdT0: CFTimeInterval = 0
    private var tdDown = false
    private var tdCalled = false
    private var tdStage = 0
    private var tdHeartT: CFTimeInterval = 0
    private var tdAnchor: SIMD3<Float>?

    private func screenPoint(_ w: SIMD3<Float>, _ size: CGSize) -> CGPoint {
        let c = lastCam.viewProj * SIMD4<Float>(w.x, w.y, w.z, 1)
        return CGPoint(x: CGFloat(c.x / c.w * 0.5 + 0.5) * size.width, y: CGFloat(0.5 - c.y / c.w * 0.5) * size.height)
    }

    /// Capture aid (DevArgs-gated, any build): `-PetTwo 2|3` strokes the close-up's first 2 (or 3) Jelmiko at once with scripted fingers, each on its own pointer, on a 12 s loop (9 s of strokes),
    /// e.g. `-SetRoster pip,moss,lavender -GameAction callall -PetTwo 3`. `-PetTwo 1` = the first Jelmiko only (the single-stroke strip to compare).
    private let petTwoCount: Int = DevArgs.enabled ? UserDefaults.standard.integer(forKey: "PetTwo") : 0
    private let petTwoPointers = [NSObject(), NSObject(), NSObject()]
    private var petTwoT0: CFTimeInterval = 0
    private var petTwoDown = [false, false, false]

    private func petTwoDemo(now: CFTimeInterval) {
        guard petTwoCount > 0, game, haveCam, let stage = stageView else { return }
        guard model.care.focus.isFocused, !model.care.focusGroup.ids.isEmpty else {
            for k in 0..<3 where petTwoDown[k] { pointerUp(id: ObjectIdentifier(petTwoPointers[k])); petTwoDown[k] = false }
            return
        }
        if petTwoT0 == 0 { petTwoT0 = now }
        guard now - petTwoT0 > 2.0 else { return }
        let t = (now - petTwoT0 - 2.0).truncatingRemainder(dividingBy: 12)
        let size = stage.bounds.size
        let right = SIMD3<Float>(lastCam.view.columns.0.x, lastCam.view.columns.1.x, lastCam.view.columns.2.x)
        let up = SIMD3<Float>(lastCam.view.columns.0.y, lastCam.view.columns.1.y, lastCam.view.columns.2.y)
        let ids = model.care.focusGroup.ids
        for k in 0..<min(petTwoCount, 3, ids.count) {
            let id = ObjectIdentifier(petTwoPointers[k])
            let start = 0.0 + 0.4 * Double(k)
            if t >= start, t < 9 {
                let c = actors[ids[k]].sim.centroid()
                let ph = Float(t - start), kk = Float(min(1, (t - start) / 0.6))
                let pt = screenPoint(c + right * (0.4 * sinf(2 * .pi * 0.8 * ph + Float(k)) * kk) + up * (0.15 + 0.2 * sinf(2 * .pi * 0.4 * ph) * kk), size)
                if !petTwoDown[k] { petTwoDown[k] = true; pointerDown(id: id, point: pt, size: size) } else { pointerMove(id: id, point: pt, size: size) }
            } else if petTwoDown[k] { pointerUp(id: id); petTwoDown[k] = false }
        }
    }

    private func touchDemo(now: CFTimeInterval) {
        guard game, let name = touchDemoName, haveCam, let stage = stageView else { return }
        if name.hasPrefix("hold"), !tdCalled, !model.care.focus.isActive { tdCalled = true; model.care.call() }          // dev only (hold-wear-r1): the close-up for ONE Jelbie, as the call button does
        let A = ObjectIdentifier(self), B = ObjectIdentifier(stage)
        guard model.care.focus.isFocused else {
            if tdDown { pointerUp(id: A); pointerUp(id: B); tdDown = false }
            return
        }
        if tdT0 == 0 { tdT0 = now }
        guard now - tdT0 > 1.5 else { return }
        let size = stage.bounds.size
        let c = tSim.centroid()
        let right = SIMD3<Float>(lastCam.view.columns.0.x, lastCam.view.columns.1.x, lastCam.view.columns.2.x)
        let up = SIMD3<Float>(lastCam.view.columns.0.y, lastCam.view.columns.1.y, lastCam.view.columns.2.y)
        func at(_ x: Float, _ y: Float) -> CGPoint { screenPoint(c + right * x + up * y, size) }
        func sm(_ v: Double) -> Float { let k = Float(min(1, max(0, v))); return k * k * (3 - 2 * k) }
        let el = now - tdT0 - 1.5
        switch name {
        case "pet":
            let t = el.truncatingRemainder(dividingBy: 14)
            if t < 9, now - tdHeartT > 0.8 { tdHeartT = now; model.touch.spawnHeart(now: now) }       // capture aid: hearts show even before he is happy enough
            if t < 9 {
                let k = Float(min(1, t / 0.6)), ph = Float(t)
                let pt = at(0.4 * sinf(2 * .pi * 0.8 * ph) * k, 0.25 * sinf(2 * .pi * 0.4 * ph) * k)
                if !tdDown { tdDown = true; pointerDown(id: A, point: pt, size: size) } else { pointerMove(id: A, point: pt, size: size) }
            } else if tdDown { pointerUp(id: A); tdDown = false }
        case "pickup", "holdpickup":      // double-tap and hold on the crown, lift, hang there wiggling, let go (14 s loop)
            let t = el.truncatingRemainder(dividingBy: 14)
            let lift = 0.45 * sm((t - 0.9) / 1.2)
            let crown = at(0, 0.62)
            if t < 0.12 { if !tdDown { tdDown = true; pointerDown(id: A, point: crown, size: size) } }              // tap 1
            else if t < 0.30 { if tdDown { pointerUp(id: A); tdDown = false } }
            else if t < 6 {                                                                                         // tap 2, held, then lifted
                if !tdDown { tdDown = true; pointerDown(id: A, point: crown, size: size) }
                else { pointerMove(id: A, point: at(0, 0.62 + lift), size: size) }
            } else if tdDown { pointerUp(id: A); tdDown = false }
        case "throw":       // lift, then a fast flick up and to the side on release; he gets back up on his own (28 s loop)
            let t = el.truncatingRemainder(dividingBy: 28)
            if t < 0.12 { if !tdDown { tdDown = true; pointerDown(id: A, point: at(0, 0.62), size: size) } }       // tap 1
            else if t < 0.30 { if tdDown { pointerUp(id: A); tdDown = false } }
            else if t < 2.15 {
                let lift = 0.4 * sm((t - 0.9) / 0.7)
                if !tdDown { tdDown = true; pointerDown(id: A, point: at(0, 0.62), size: size) }
                else if t < 1.9 { pointerMove(id: A, point: at(0, 0.62 + lift), size: size) }
                else { let k = Float(min(1, (t - 1.9) / 0.25)); pointerMove(id: A, point: at(1.1 * k, 0.62 + lift + 1.0 * k), size: size) }   // ~1.5 u in 0.2 s: a flick
            } else if tdDown { pointerUp(id: A); tdDown = false }
        case "drag":        // hold, drag along the floor, lift and swing him around, set him down gently (18 s loop; anchored to where he started)
            let t = el.truncatingRemainder(dividingBy: 18)
            if tdAnchor == nil || t < 0.05 { tdAnchor = c }
            let a0 = tdAnchor ?? c
            func atA(_ x: Float, _ y: Float) -> CGPoint { screenPoint(a0 + right * x + up * y, size) }
            if t < 0.12 { if !tdDown { tdDown = true; pointerDown(id: A, point: atA(0, 0.62), size: size) } }       // tap 1 of the double tap
            else if t < 0.30 { if tdDown { pointerUp(id: A); tdDown = false } }
            else if t < 14 {
                var x: Float = 0, y: Float = 0.62
                if t > 0.5 && t < 1.2 { y = 0.62 + 0.14 * sm((t - 0.5) / 0.5) }                                     // hold, then a little up: that is the pick up
                else if t >= 1.2 && t < 4 { x = 0.55 * sinf(Float(t - 1.2) * 1.9) * sm((t - 1.2) / 0.4); y = 0.62 + 0.14 }   // dragged along the floor (just clear of it)
                else if t >= 4 && t < 10 { let k = sm((t - 4) / 0.8); x = 0.6 * sinf(Float(t - 4) * 2.4) * k; y = 0.76 + 0.30 * k + 0.12 * sinf(Float(t - 4) * 3.1) * k }
                else if t >= 10 { let k = 1 - sm((t - 10) / 1.5); x = 0.4 * k * sinf(Float(t - 10) * 2.4); y = 0.76 + 0.30 * k }
                if !tdDown { tdDown = true; pointerDown(id: A, point: atA(0, 0.62), size: size) }
                else { pointerMove(id: A, point: atA(x, y), size: size) }
            } else if tdDown { pointerUp(id: A); tdDown = false }
        case "holdtrick":   // dev only: the flip trick, then a headstand, then a back bounce, each commanded once per 40 s loop (clothes must stay on through every one)
            let t = el.truncatingRemainder(dividingBy: 40)
            if let b = brain {
                if t > 1.0 && t < 1.3 && b.commandedFlip == false && !b.isFlipping { b.flipCompact = false; b.commandedFlipFail = false; b.commandedFlip = true }
                if t > 14.0 && t < 14.3 && b.commandedIdle == nil { b.commandedIdle = .headstand }
                if t > 28.0 && t < 28.3 && b.commandedIdle == nil { b.commandedIdle = .backBounce }
            }
        case "holdflip", "holdreal":    // dev only (holdreal = the same lift and hold but the turn stops at the finger's real 1.3 rad cap, so it shows what a real finger hold can reach): lift, turn him upside down (the grab's twist, past the finger's 1.3 rad cap), hold 4 s, then a plain drop with no flick (14 s loop; the taps are 0.35 s wide so a slow simulator frame rate still sees them)
            let t = (el * 0.1).truncatingRemainder(dividingBy: 14)          // the demo clock runs at a tenth of the speed: the simulator build steps the soft body about 10x slower than real time, and the grab's turn follows it
            let lift = 0.5 * sm((t - 0.9) / 0.8)
            if t < 6.5 {                                                                                            // double tap (down, up, down in ONE frame: a slow simulator frame rate cannot miss the 0.3 s window), held, lifted, turned over at 1.5...2.5 s, held until 6.5 s (4 s upside down)
                if !tdDown && tdStage == 0 { tdStage = 1; let p0 = at(0, 0.45); pointerDown(id: A, point: p0, size: size); pointerUp(id: A); pointerDown(id: A, point: p0, size: size); tdDown = true }
                else if tdDown { pointerMove(id: A, point: at(0, 0.45 + lift), size: size); twist = (name == "holdreal" ? 1.3 : Float.pi) * sm((t - 1.5) / 1.0) }
            } else { if tdDown { pointerUp(id: A); tdDown = false }; tdStage = 2 }
            if t < 0.5, tdStage == 2 { tdStage = 0 }
        case "holdthrow":   // dev only: double tap (one frame), lift, then a flick up and to the side and let go (28 s loop); a slow simulator frame rate cannot miss the taps
            let t = el.truncatingRemainder(dividingBy: 28)
            let lift = 0.4 * sm((t - 0.9) / 0.7)
            if t < 2.15 {
                if !tdDown && tdStage == 0 { tdStage = 1; let p0 = at(0, 0.45); pointerDown(id: A, point: p0, size: size); pointerUp(id: A); pointerDown(id: A, point: p0, size: size); tdDown = true }
                else if tdDown && t < 1.9 { pointerMove(id: A, point: at(0, 0.45 + lift), size: size) }
                else if tdDown { let k = Float(min(1, (t - 1.9) / 0.25)); pointerMove(id: A, point: at(1.1 * k, 0.45 + lift + 1.0 * k), size: size) }
            } else { if tdDown { pointerUp(id: A); tdDown = false }; tdStage = 2 }
            if t < 0.5, tdStage == 2 { tdStage = 0 }
        case "cheeks":      // two fingers on the cheeks pinch together, hold, let go (9 s loop)
            let t = el.truncatingRemainder(dividingBy: 9)
            if t < 4 {
                let g = 0.5 - 0.3 * sm((t - 0.5) / 1.0)
                if !tdDown { tdDown = true; pointerDown(id: A, point: at(-0.5, 0.16), size: size); pointerDown(id: B, point: at(0.5, 0.16), size: size) }
                else { pointerMove(id: A, point: at(-g, 0.16), size: size); pointerMove(id: B, point: at(g, 0.16), size: size) }
            } else if tdDown { pointerUp(id: A); pointerUp(id: B); tdDown = false }
        default:
            if name.hasPrefix("holdtrick:"), let b = brain {          // dev only (hold-wear-r1): ONE trick per 30 s loop, e.g. -TouchDemo holdtrick:superSpring (an IdleKind name, or flip)
                let t = el.truncatingRemainder(dividingBy: 30), what = String(name.dropFirst(10))
                if t > 1.0 && t < 1.3 {
                    if what == "flip" { if !b.commandedFlip && !b.isFlipping { b.flipCompact = false; b.commandedFlipFail = false; b.commandedFlip = true } }
                    else if let k = IdleKind(rawValue: what), b.commandedIdle == nil { b.commandedIdle = k }
                }
            }
        }
    }

    /// The phone's tilt / shake as the touch play gets them: nothing at all on a stage whose model has `phoneMotionOff` (the premium store).
    static func motionInput(off: Bool, gx: Float, shk: Float) -> (gx: Float, shk: Float) { off ? (0, 0) : (gx, shk) }

    /// Once per frame, before the fixed steps: the touch play of focus mode (the pet finger's dent, his reactions, the haptics).
    private func touchTick(dt: Float, now: CFTimeInterval) {
        guard game, let brain = tBrain, brain.enabled else { return }
        let f = model.care.focus
        let play = model.touch
        model.care.focusGroup.touchAnchor = (f.isFocused && touchID != 0) ? tSim.centroid() : nil
        let bathLive = model.care.bath.acceptsTouch
        play.haptics.setWarm(f.phase == .approaching || f.phase == .focused || bathLive || BubbleWand.shared.hapticsWanted)
        HapticDriver.room = play.haptics
        HapticDriver.roomBusy = { [weak self] in guard let c = self?.model.care else { return false }; return c.race.active || c.volley.active || c.volley.inScene || c.bath.active || c.tripActive }
        let tn = model.care.needs(for: touchID)
        play.mood = tn.mood; play.attentionWanted = tn.wantedNeed == .attention      // a grumpy Blob is touched with an annoyed reaction
        // getting back up: after a throw (or if he is left lying) he rights himself and walks back to the spot
        let held = mode == .grab || tSim.grabbing || mode == .pet || mode == .pending || mode == .cheeks
        play.holdsBrain = play.getUpFrame(dt: dt, now: now, held: held, focusSpot: f.isFocused ? model.care.focusSpot(for: touchID) : (bathLive ? BathFlow.standXZ : nil), sim: tSim, brain: brain)
        if !(f.isFocused || bathLive) || model.paused {
            if mode == .pet || mode == .pending || mode == .cheeks { mode = .none }
            cheekFingers = []; gesture.cancel(); pickArm.reset()
            cancelLanes()
            DeviceMotionFeed.shared.setRunning(false)
            if !play.holdsBrain { play.cancel(sim: tSim, brain: brain, skinner: tSkinner) }
            return
        }
        if restSurface == nil { restSurface = RestSurface(mesh: renderMesh) }
        if bathLive { cancelLanes() }
        laneTick(dt: dt, now: now)          // the second / third finger's pet lanes, before the primary's frame so its one haptic request sees their levels
        // phone tilt / shake (the -TouchDemo tilt capture aid feeds a scripted tilt and shakes instead of the sensors)
        var gx: Float, shk: Float
        if touchDemoName == "tilt" {
            if tdT0 == 0 { tdT0 = now }
            let t = Float(now - tdT0)
            gx = max(-1, min(1, 0.9 * sinf(t * 1.3))) * (t > 2 ? 1 : 0)
            shk = (t > 8 && t < 10.5 && Int(t * 4) % 2 == 0) ? 2.6 : 0
        } else if model.phoneMotionOff {
            DeviceMotionFeed.shared.setRunning(false)          // (the premium store's stages: the sensors are never switched on there)
            gx = 0; shk = 0
        } else {
            let feed = DeviceMotionFeed.shared
            feed.setRunning(true)
            gx = feed.gravityX; shk = feed.shake
        }
        (gx, shk) = Self.motionInput(off: model.phoneMotionOff, gx: gx, shk: shk)          // (also the scripted -TouchDemo tilt: the same input proves before and after)
        if gx != 0 || shk != 0 || play.isActive {
            play.motionFrame(dt: dt, now: now, gravityX: gx, shake: shk, sim: tSim, brain: brain, skinner: tSkinner)
        }
        gesture.tick(t: now)
        if mode == .pending {
            if gesture.kind == .pickUp { beginPickUp(last, touchSize) }       // double-tap and hold: he lifts without needing to drag
            else if gesture.kind == .hold { mode = .pet }                      // a single press-hold is petting
        }
        // the fingertip dent: a stroke, a press that has not decided yet, or the last moment of a tap
        var ray: (o: SIMD3<Float>, d: SIMD3<Float>)?
        var scr: SIMD2<Float>?
        if (mode == .pet || mode == .pending || now < tapUntil), touchSize.width > 0 {
            let r = unproject(ndc: ndc(petPoint, touchSize), invViewProj: lastCam.invViewProj)
            ray = (r.o, r.d)
            scr = SIMD2(Float(petPoint.x / touchSize.width), Float(petPoint.y / touchSize.height))
        }
        if mode == .cheeks || play.pinch > 0 || play.visPinch != 0 {
            var rays: [(o: SIMD3<Float>, d: SIMD3<Float>)]?
            var gap: Float = 0
            if mode == .cheeks, cheekFingers.count == 2, touchSize.width > 0 {
                rays = cheekFingers.map { let r = unproject(ndc: ndc($0.p, touchSize), invViewProj: lastCam.invViewProj); return (r.o, r.d) }
                gap = Float(hypot(cheekFingers[0].p.x - cheekFingers[1].p.x, cheekFingers[0].p.y - cheekFingers[1].p.y))
            }
            play.cheeksFrame(dt: dt, now: now, rays: rays, gap: gap, sim: tSim, brain: brain, skinner: tSkinner, surface: restSurface)
        } else if mode != .grab, !tSim.grabbing {
            play.petFrame(dt: dt, now: now, ray: ray, screen: scr, sim: tSim, brain: brain, skinner: tSkinner, surface: restSurface)
        }
        if bathLive { model.care.bath.touch(contact: play.contact, hitLocal: play.hitLocal, world: play.hitWorld, speed: play.speed, dt: dt) }
        // pick up / throw: the stretch he is under, the excitement while he is held up, the landing thump
        play.trackImpacts(now: now, sim: tSim)
        if play.thrown, haveCam {
            // soft walls at the visible edges of the close-up (at his depth, with a margin): a throw bounces off them, he stays whole in the picture
            let c = tSim.centroid()
            func onPlane(_ ndc: SIMD2<Float>, z: Float) -> SIMD3<Float> {
                let r = unproject(ndc: ndc, invViewProj: lastCam.invViewProj)
                let t = abs(r.d.z) > 1e-4 ? (z - r.o.z) / r.d.z : 0
                return r.o + r.d * t
            }
            let zf = c.z + 0.5                                   // the front of the body is the widest on screen
            let l = onPlane(SIMD2(-0.90, 0), z: zf), rr = onPlane(SIMD2(0.90, 0), z: zf), tp = onPlane(SIMD2(0, 0.78), z: c.z)
            let spot = model.care.focusSpot(for: touchID)
            play.wallsFrame(now: now, sim: tSim, limits: TouchPlay.FrameLimits(xMin: min(l.x, rr.x), xMax: max(l.x, rr.x), zMin: spot.y - 1.2, zMax: spot.y + 0.3, yMax: tp.y))
        }
        if tSim.grabbing, let g = grabGoal, play.heldSway != 0 {
            tSim.moveGrab(target: g, rot: rotMat(lastCam.fwd, twist + play.heldSway))        // the happy ~1 Hz sway, even with the finger still
        }
        if tSim.grabbing {
            play.squishDepth = min(0.5, tSim.deformation() * TouchPlay.liftDepthGain)
            play.petFrameIdle(dt: dt, now: now)
        } else if play.squishDepth > 0 {
            play.squishDepth = 0; play.petFrameIdle(dt: dt, now: now)
        }
        play.heldFrame(dt: dt, now: now, grabbing: tSim.grabbing, liftHeight: liftHeight, sim: tSim, brain: brain, skinner: tSkinner)
    }

    // MARK: two-finger petting lanes (PetLanes.swift)

    private func laneBody(_ id: Int) -> (SoftBody, BlobBrain?, Skinner)? {
        id < actors.count ? (actors[id].sim, actors[id].brain, actors[id].skinner) : nil
    }

    private func cancelLane(_ id: Int) {
        let b = laneBody(id)
        lanes.cancel(id, sim: b?.0, brain: b?.1, skinner: b?.2)
        model.care.bubbleHub.laneHeads[id] = nil
    }

    private func cancelLanes() {
        guard !lanes.isEmpty else { return }
        lanes.cancelAll(body: { laneBody($0) })
        model.care.bubbleHub.laneHeads = [:]
    }

    private func laneTick(dt: Float, now: CFTimeInterval) {
        if model.touch.haptics.companion == nil { model.touch.haptics.companion = { [weak self] in self?.lanes.companionLevels() } }
        guard !lanes.isEmpty else { return }
        let care = model.care
        lanes.tick(dt: dt, now: now, surface: restSurface, body: { l in
            guard l.jelly < actors.count, l.jelly != touchID, care.focusGroup.ids.contains(l.jelly), let br = actors[l.jelly].brain, br.enabled else { cancelLane(l.jelly); return nil }
            let n = care.needs(for: l.jelly)
            var ray: (o: SIMD3<Float>, d: SIMD3<Float>)?
            var scr: SIMD2<Float>?
            if l.finger != nil, l.size.width > 0 {
                let r = unproject(ndc: ndc(l.point, l.size), invViewProj: lastCam.invViewProj)
                ray = (r.o, r.d)
                scr = SIMD2(Float(l.point.x / l.size.width), Float(l.point.y / l.size.height))
            }
            return PetLanes.Body(sim: actors[l.jelly].sim, brain: br, skinner: actors[l.jelly].skinner, mood: n.mood, attentionWanted: n.wantedNeed == .attention, ray: ray, screen: scr)
        }, credit: { id, amount in care.needs(for: id).gain(.attention, amount); let n = care.needs(for: id); if n.mood != .grumpy || n.wantedNeed == .attention { care.bondTouch(slot: id, seconds: amount / NeedsTuning.petRate) } },
        heart: { id, born in care.bubbleHub.spawnHeart(for: id, now: born) })
        var heads: [Int: SIMD3<Float>] = [:]
        for id in lanes.lanes.keys where id < actors.count { let c = actors[id].sim.centroid(); heads[id] = SIMD3(c.x, c.y + BlobShape.H * 0.5, c.z) }
        care.bubbleHub.laneHeads = heads
    }

    private func beginPickUp(_ p: CGPoint, _ size: CGSize) {
        guard let hit = gestureHit else { return }
        model.touch.releaseContact(sim: tSim, skinner: tSkinner)
        mode = .grab
        twist = 0
        planeP = hit
        planeN = lastCam.fwd
        liftHeight = 0
        grabSamples = []
        tSim.beginGrab(hit: hit, radius: 0.4)
        applyGrab(p, size)
    }

    /// Let go of a held Bob: a fast flick throws him, anything else drops him.
    private func releaseGrab(_ r: TouchGesture.Release) {
        tSim.endGrab()
        mode = .none
        if case .throwIt = r, grabSamples.count >= 2, let a = grabSamples.first(where: { grabSamples.last!.t - $0.t < 0.1 }), let b = grabSamples.last, b.t - a.t > 0.01 {
            var v = (b.q - a.q) / Float(b.t - a.t)
            v.x *= 0.35; v.z *= 0.35
            let hs = simd_length(SIMD2(v.x, v.z)); if hs > 0.9 { v.x *= 0.9 / hs; v.z *= 0.9 / hs }          // a throw bounces around the room, it does not leave it
            v.y = min(max(v.y, 2.5), 4.2)
            let sp = simd_length(v)
            if sp > 6 { v *= 6 / sp }
            tSim.launch(velocity: v, spin: SIMD3<Float>(0, 0, v.x > 0 ? -2.5 : 2.5))
            throwHold = 1.0
            model.touch.thrown = true
            model.touch.haptics.transient(now: CACurrentMediaTime(), intensity: 0.5, sharpness: 0.3)       // the release
        } else { model.touch.jellyLetGo(now: CACurrentMediaTime()) }       // dropped: the jelly snaps back and settles, the haptic follows its wobble
        grabSamples = []; liftHeight = 0
    }

    // MARK: Room swipe (Room/RoomSwipe.swift)

    private var swipeID: ObjectIdentifier?
    private var swipeStart = CGPoint.zero, swipeLast = CGPoint.zero, swipeLastT = 0.0
    private var swipeLive = false

    /// The room swipe may run only in the plain home room: no close-up / meal / Play / bath / trip / arrange / wall edit / night skip / launch curtain.
    var roomSwipeAllowed: Bool {
        guard game, !RoomSwipe.off, !model.preview, !model.paused, !PhotoCam.active else { return false }
        let c = model.care
        if c.focus.isActive || c.focus.blend > 0 || c.bath.active || c.bath.cameraBlend > 0 || c.tripActive || c.raceBusy || c.play.active || c.arranging || c.wallEdit != nil
            || c.nightSkip.active || c.trayOut || c.meal != nil || c.park.inScene || c.cafe.active || c.race.cameraBlend > 0 || c.show.cameraBlend > 0 { return false }
        if GameCamera.playBlend > 0 || GameCamera.wallEditBlend > 0 || GameCamera.trophyBlend > 0 || GameCamera.groomOn || GameCamera.beachOn { return false }
        if c.select.isSelecting || c.select.highlighted != nil { return false }          // (the highlight ring and menu are drawn over a Jelmiko: they stay put)
        if LaunchGate.shared.visible { return false }
        return true
    }

    func swipeDown(touches: Set<UITouch>, first: Bool, in view: UIView) {
        if swipeID != nil || swipeLive { endSwipe() }          // a second finger: the swipe is over (pinch / two-finger touches never orbit)
        guard first, touches.count == 1, let t = touches.first, roomSwipeAllowed, view.bounds.width > 1, haveCam else { return }
        let p = t.location(in: view)
        if pickJelly(p, view.bounds.size) != nil { return }          // a touch that begins on a Jelmiko is his (petting, close-up)
        refreshOutlines()
        if model.care.select.hit(p) != nil || trophyCaseTap(p).item != nil { return }          // (nor on a Jelmiko's outline or a trophy: those are taps)
        swipeID = ObjectIdentifier(t); swipeStart = p; swipeLast = p; swipeLastT = CACurrentMediaTime()
    }

    func swipeMove(touches: Set<UITouch>, in view: UIView) {
        guard let sid = swipeID, let t = touches.first(where: { ObjectIdentifier($0) == sid }) else { return }
        guard roomSwipeAllowed else { endSwipe(); return }
        let p = t.location(in: view), now = CACurrentMediaTime()
        if !swipeLive {
            let dx = p.x - swipeStart.x, dy = p.y - swipeStart.y
            if max(abs(dx), abs(dy)) >= RoomSwipe.startDistance { swipeLive = true; RoomSwipe.begin(now: now); if DevArgs.enabled { NSLog("[roomswipe] begin yaw %.1f pitch %.1f deg", Double(RoomSwipe.yaw * 180 / .pi), Double(RoomSwipe.pitch * 180 / .pi)) }; swipeLast = swipeStart; swipeLastT = now - 0.016 }
            else { return }
        }
        RoomSwipe.drag(dx: p.x - swipeLast.x, dy: p.y - swipeLast.y, dt: now - swipeLastT, now: now)
        swipeLast = p; swipeLastT = now
    }

    func swipeUp(touches: Set<UITouch>) {
        guard let sid = swipeID, touches.contains(where: { ObjectIdentifier($0) == sid }) else { return }
        endSwipe()
    }

    private func endSwipe() {
        if swipeLive { RoomSwipe.end(now: CACurrentMediaTime()); if DevArgs.enabled { NSLog("[roomswipe] end yaw %.1f pitch %.1f deg", Double(RoomSwipe.yaw * 180 / .pi), Double(RoomSwipe.pitch * 180 / .pi)) } }
        swipeID = nil; swipeLive = false
    }

    func pointerDown(id: ObjectIdentifier, point p: CGPoint, size: CGSize, time: Double? = nil) {
        guard haveCam, size.width > 0, size.height > 0 else { return }
        if game, model.care.park.inScene { if model.care.park.place == .camp { CampUI.shared.beginDrag(id: id, at: p, body: parkHit(p, size)) }; parkTap(p, size); return }          // the park: a tap on a visitor opens his card (Park/MelonController+Park.swift)
        if game, !parkActors.isEmpty, !model.paused, mode == .none, !model.care.focus.isActive, !model.care.bath.active, pickBody(p, size) == nil, guestTap(p, size) { return }          // a friend over: a tap on him opens his card
        if game, model.care.tripActive { return }          // on the track (or the show's stage) the screen is the buttons: no touch play, no selection, no voice
        if game, model.care.bath.acceptsTouch {
            // the clean-up: every touch is a scrub (no gesture classifier: no pick up, throw or cheeks), starting anywhere
            if mode == .none, !model.paused { mode = .pet; dragID = id; last = p; petPoint = p; touchSize = size }
            return
        }
        if game {
            // touch play only acts inside focus mode (Come here): a roaming Bob is not grabbed, and nothing orbits or zooms.
            // The GESTURE decides the action (pet / tap / pick up / throw / cheeks), never switching mid-gesture.
            let f = model.care.focus
            guard f.isFocused, !model.paused else { return }
            let now = CACurrentMediaTime()
            if mode == .none {
                guard model.touch.getUpPhase == .off, let picked = pickJelly(p, size) else { return }
                if lanes.liveIDs.contains(picked.id) { return }                       // a second finger is already petting him: one stroke per body
                if lanes.lanes[picked.id] != nil { cancelLane(picked.id) }            // (a lane still settling from a lifted finger: the new primary takes the body over)
                let hit = picked.hit
                routeTouch(to: picked.id)
                mode = .pending; dragID = id; last = p; petPoint = p; touchSize = size; gestureHit = hit
                gesture.down(t: now, p: p, armed: pickArm.touchDown(time: now, point: p))
            } else if mode == .pending, id != dragID, pickJelly(p, size)?.id == touchID, !gesture.armed, gesture.secondDown(t: now) {
                mode = .cheeks; touchSize = size
                model.touch.releaseContact(sim: tSim, skinner: tSkinner)
                cheekFingers = [(dragID!, petPoint), (id, p)]
            } else if id != dragID, mode == .pending || mode == .pet, let picked = pickJelly(p, size),
                      PetRoute.route(primary: mode == .pet ? .pet : .pending, picked: picked.id, touchID: touchID, liveLanes: lanes.liveIDs) == .lane {
                // two thumbs: a later finger on ANOTHER Jelmiko pets him on his own lane; the first finger's gesture is not touched (a hold / drag / cheeks pinch ignores it, see PetRoute)
                lanes.begin(jelly: picked.id, finger: id, point: p, size: size, target: model.touch.haptics)
            }
            return
        }
        if mode == .grab, id != dragID {
            if second == nil {
                second = (id, p)
                twist0 = twist - Float(atan2(p.y - last.y, p.x - last.x))
            }
            return
        }
        if mode != .none { return }
        let hit: SIMD3<Float>? = model.paused ? nil : pickBody(p, size)
        dragID = id
        last = p
        if let hit {
            mode = .grab
            twist = 0
            planeP = hit
            planeN = lastCam.fwd
            tSim.beginGrab(hit: hit, radius: 0.4)
        } else {
            mode = .orbit
        }
    }

    func pointerMove(id: ObjectIdentifier, point p: CGPoint, size: CGSize) {
        guard haveCam else { return }
        if game, model.care.park.place == .camp, CampUI.shared.dragMoved(id: id, to: p, now: CACurrentMediaTime()) { return }          // (the Camp yard: a drag on a body strokes it)
        if lanes.move(finger: id, point: p, size: size) { return }
        if let k = cheekFingers.firstIndex(where: { $0.id == id }) { cheekFingers[k].p = p; touchSize = size; return }
        if game, id == dragID, model.care.bath.acceptsTouch, mode == .pet { petPoint = p; touchSize = size; last = p; return }
        if game, id == dragID {
            let now = CACurrentMediaTime()
            touchSize = size; last = p
            switch mode {
            case .pending:
                petPoint = p
                gesture.move(t: now, p: p)
                if gesture.kind == .pet { mode = .pet }
                else if gesture.kind == .pickUp { beginPickUp(p, size) }
            case .pet: petPoint = p; gesture.move(t: now, p: p)
            case .grab: gesture.move(t: now, p: p); applyGrab(p, size)
            default: break
            }
            return
        }
        if let s = second, s.id == id {
            second = (id, p)
            twist = twist0 + Float(atan2(p.y - last.y, p.x - last.x))
            twist = max(-1.3, min(1.3, twist))
            applyGrab(last, size)
            return
        }
        guard id == dragID, mode != .none else { return }
        let dx = Float(p.x - last.x), dy = Float(p.y - last.y)
        last = p
        if mode == .grab {
            applyGrab(p, size)
        } else if !game {
            rig.orbit(dAzimuth: -dx * 0.006, dElevation: dy * 0.005)
        }
    }

    func pointerUp(id: ObjectIdentifier, time: Double? = nil) {
        if CampUI.shared.endDrag(id: id) { return }
        if lanes.end(finger: id) { return }          // (a lane finger lifted or cancelled by the system: its stroke ends, nothing else does)
        if let k = cheekFingers.firstIndex(where: { $0.id == id }) {
            cheekFingers.remove(at: k)
            if cheekFingers.count < 2, mode == .cheeks { mode = .none; dragID = nil; gesture.cancel() }
            return
        }
        if game, id == dragID, mode == .pet, model.care.bath.active { mode = .none; dragID = nil; return }
        if game, id == dragID {
            let now = CACurrentMediaTime()
            let r = gesture.up(t: now)
            switch mode {
            case .pending:
                if r == .tap { model.touch.tap(now: now); tapUntil = now + 0.22; pickArm.tapUp(time: now, point: last) }
                mode = .none
            case .grab: releaseGrab(r)
            default: mode = .none
            }
            dragID = nil
            return
        }
        if let s = second, s.id == id { second = nil; return }
        guard id == dragID else { return }
        if mode == .grab { tSim.endGrab() }
        mode = .none
        dragID = nil
        second = nil
    }

    // MARK: DEBUG auto-drag (launch argument -MelonAutoDrag 1)

    #if DEBUG
    private func project(_ w: SIMD3<Float>, _ size: CGSize) -> CGPoint {
        let c = lastCam.viewProj * SIMD4<Float>(w.x, w.y, w.z, 1)
        return CGPoint(x: CGFloat((c.x / c.w * 0.5 + 0.5)) * size.width, y: CGFloat((0.5 - c.y / c.w * 0.5)) * size.height)
    }

    /// t=1.5s grab the apex (highest particle), pull 1.5 units up (screen-up) over 1s, hold, release at t=4.5s.
    private func runAutoDrag(now: CFTimeInterval, stage: MelonStageView) {
        guard haveCam else { return }
        if autoT0 == 0 { autoT0 = now }
        let t = now - autoT0
        let size = stage.bounds.size
        let id = ObjectIdentifier(self)
        switch autoPhase {
        case 0 where t > 1.5:
            let tip = demoPos(demoApexIndex())
            // camera-up in world space
            let up = SIMD3<Float>(lastCam.view.columns.0.y, lastCam.view.columns.1.y, lastCam.view.columns.2.y)
            autoStart = project(tip, size)
            autoEnd = project(tip + up * 1.5, size)
            pointerDown(id: id, point: autoStart, size: size)
            autoPhase = 1
            NSLog("[melon] autodrag: grab at %@ mode=%@", "\(autoStart)", "\(mode)"); fflush(stdout)
        case 1:
            let k = CGFloat(min(1, max(0, (t - 1.5) / 1.0)))
            pointerMove(id: id, point: CGPoint(x: autoStart.x + (autoEnd.x - autoStart.x) * k,
                                               y: autoStart.y + (autoEnd.y - autoStart.y) * k), size: size)
            if t > 4.5 { pointerUp(id: id); autoPhase = 2; NSLog("[melon] autodrag: released"); fflush(stdout) }
        default: break
        }
    }

    // MARK: DEBUG choreographed demo (launch argument -MelonDemo 1)

    private func demoPos(_ i: Int) -> SIMD3<Float> { SIMD3<Float>(sim.x[3 * i], sim.x[3 * i + 1], sim.x[3 * i + 2]) }

    /// Highest particle (Bob's apex).
    private func demoApexIndex() -> Int {
        var best = 0, bh = -Float.greatestFiniteMagnitude
        for i in 0..<sim.n { let y = sim.x[3 * i + 1]; if y > bh { bh = y; best = i } }
        return best
    }

    /// Particle with the largest x among those near belly height (about 35% of the way up the body).
    private func demoSideIndex() -> Int {
        var lo = Float.greatestFiniteMagnitude, hi = -Float.greatestFiniteMagnitude
        for i in 0..<sim.n { let y = sim.x[3 * i + 1]; lo = min(lo, y); hi = max(hi, y) }
        let belly = lo + (hi - lo) * 0.35
        var best = 0, bx = -Float.greatestFiniteMagnitude
        for i in 0..<sim.n {
            let p = demoPos(i)
            if abs(p.y - belly) > (hi - lo) * 0.15 { continue }
            if p.x > bx { bx = p.x; best = i }
        }
        return best
    }

    /// Screen-space offset (px) for a world-space move of (right, up) units, using the camera axes at step start.
    private func demoOffset(_ r: Double, _ u: Double) -> CGPoint {
        CGPoint(x: demoRight.dx * r + demoUp.dx * u, y: demoRight.dy * r + demoUp.dy * u)
    }

    private func demoSmooth(_ x: Double) -> Double { let k = min(1, max(0, x)); return k * k * (3 - 2 * k) }

    private func demoBegin(_ world: SIMD3<Float>, _ size: CGSize, _ id: ObjectIdentifier) {
        let a = project(world, size)
        let up = SIMD3<Float>(lastCam.view.columns.0.y, lastCam.view.columns.1.y, lastCam.view.columns.2.y)
        let right = SIMD3<Float>(lastCam.view.columns.0.x, lastCam.view.columns.1.x, lastCam.view.columns.2.x)
        let pu = project(world + up, size), pr = project(world + right, size)
        demoUp = CGVector(dx: pu.x - a.x, dy: pu.y - a.y)
        demoRight = CGVector(dx: pr.x - a.x, dy: pr.y - a.y)
        demoAnchor = a
        pointerDown(id: id, point: a, size: size)
    }

    private func runDemo(now: CFTimeInterval, stage: MelonStageView) {
        guard haveCam else { return }
        if demoT0 == 0 { demoT0 = now }
        let t = now - demoT0 - 1.5
        if t < 0 || demoStep >= 8 { return }
        let size = stage.bounds.size
        let A = ObjectIdentifier(self)
        let B = ObjectIdentifier(stage)
        func at(_ r: Double, _ u: Double) -> CGPoint {
            let o = demoOffset(r, u); return CGPoint(x: demoAnchor.x + o.x, y: demoAnchor.y + o.y)
        }
        // step durations (s)
        let durs: [Double] = [4.2, 4.0, 5.2, 3.6, 2.5, 5.5, 7.0, 0.1]
        let s = t - demoStepT0
        switch demoStep {
        case 0: // apex: stretch him tall (up + sideways), release, wobble
            if !demoFresh { demoFresh = true; NSLog("[bob] demo: a) grab apex, stretch up and sideways"); demoBegin(demoPos(demoApexIndex()), size, A) }
            if s < 1.8 { let k = demoSmooth(s / 1.2); pointerMove(id: A, point: at(-0.35 * k, 0.55 * k), size: size) }
            else if s < 1.85 { pointerUp(id: A); NSLog("[bob] demo: a) release, wobble") }
        case 1: // side wiggle
            if !demoFresh { demoFresh = true; NSLog("[bob] demo: b) grab side, wiggle"); demoBegin(demoPos(demoSideIndex()), size, A) }
            if s < 2.0 { let k = sin(4 * Double.pi * s / 2.0) * demoSmooth(s / 0.3); pointerMove(id: A, point: at(0.5 * k, 0), size: size) }
            else if s < 2.05 { pointerUp(id: A); NSLog("[bob] demo: b) release, wobble") }
        case 2: // top: lift + two-finger twist
            if !demoFresh { demoFresh = true; NSLog("[bob] demo: c) grab top, lift, twist"); demoBegin(demoPos(demoApexIndex()), size, A) }
            if s < 0.9 { let k = demoSmooth(s / 0.8); pointerMove(id: A, point: at(0, 0.45 * k), size: size) }
            else if s < 3.1 {
                let center = at(0, 0.45), rad = 90.0
                func f(_ th: Double) -> CGPoint { CGPoint(x: center.x + rad * cos(th), y: center.y + rad * sin(th)) }
                if second == nil { pointerDown(id: B, point: f(0), size: size) }
                let u = (s - 0.9) / 2.0
                // 0 -> +1.0 -> -1.0 -> 0 over 2 s
                let ang: Double
                if u < 0.25 { ang = demoSmooth(u / 0.25) }
                else if u < 0.75 { ang = 1 - 2 * demoSmooth((u - 0.25) / 0.5) }
                else { ang = -1 + demoSmooth((u - 0.75) / 0.25) }
                pointerMove(id: B, point: f(ang), size: size)
            } else if s < 3.15 { pointerUp(id: B); pointerUp(id: A); NSLog("[bob] demo: c) release both, wobble") }
        case 3: // orbit
            if !demoFresh {
                demoFresh = true; NSLog("[bob] demo: d) orbit camera")
                demoAnchor = CGPoint(x: size.width * 0.12, y: size.height * 0.88)
                pointerDown(id: A, point: demoAnchor, size: size)
            }
            if s < 3.0 {
                let u = s / 3.0
                let k = u < 0.5 ? demoSmooth(u / 0.5) : 1 - demoSmooth((u - 0.5) / 0.5)
                // azimuth change = -dx * 0.006; ~40deg = 0.70 rad -> dx = -116 px
                pointerMove(id: A, point: CGPoint(x: demoAnchor.x + 116 * k, y: demoAnchor.y), size: size)
            } else if s < 3.05 { pointerUp(id: A) }
        case 4: // nudge
            if !demoFresh { demoFresh = true; NSLog("[bob] demo: e) nudge"); model.nudge() }
        case 5: // squash: push the apex down toward the floor
            if !demoFresh { demoFresh = true; NSLog("[bob] demo: f) grab apex, push down to squash"); demoBegin(demoPos(demoApexIndex()), size, A) }
            if s < 2.5 { let k = demoSmooth(s / 1.6); pointerMove(id: A, point: at(0, -0.5 * k), size: size) }
            else if s < 2.55 { pointerUp(id: A); NSLog("[bob] demo: f) release, settle") }
        case 6: // hop around for a few seconds
            if !demoFresh { demoFresh = true; NSLog("[bob] demo: g) hop around"); model.hopping = true }
            if s > 6.6 && model.hopping { model.hopping = false; NSLog("[bob] demo: g) stop hopping") }
        default:
            NSLog("[bob] demo: ended"); fflush(stdout)
        }
        if s >= durs[demoStep] { demoStep += 1; demoStepT0 = t; demoFresh = false }
    }
    #endif
}

#if SNAPSHOT_XCHECK
// MARK: snapshot cross-check (test builds only: compiled in only with -DSNAPSHOT_XCHECK, which the store build never sets)
// `-SnapshotXCheck <path>` in the real app (simulator / dev args): once the stage has drawn, every picture kind is asked for from the running stage, in the drawn size
// and in the turned size (landscape), for every Jelmiko of the roster. Each time the OLD read-back-and-crop is run on the SAME rendered texture and compared with the
// new centred-square picture, byte for byte (both drawn into fresh contexts), and the feet fraction of the action shot too. A report goes to <path>; new pictures to <path>.d.
@MainActor
enum SnapshotXCheck {
    static var lines: [String] = []
    static var mismatches = 0, checks = 0
    static var dumpDir: String?

    static func bytes(of img: CGImage) -> [UInt8] {
        let w = img.width, h = img.height
        var out = [UInt8](repeating: 0, count: w * h * 4)
        out.withUnsafeMutableBytes { p in
            let c = CGContext(data: p.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
            c.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        return out
    }

    static func check(tex: MTLTexture, W: Int, H: Int, premultiplied: Bool, kind: String, who: Int, new: UIImage, newPx: [UInt8]) {
        // the old code, as it was: the whole frame, a W x H picture, cropped to the centred square
        var px = [UInt8](repeating: 0, count: W * H * 4)
        px.withUnsafeMutableBytes { tex.getBytes($0.baseAddress!, bytesPerRow: W * 4, from: MTLRegionMake2D(0, 0, W, H), mipmapLevel: 0) }
        let side = min(W, H)
        let alpha = premultiplied ? CGImageAlphaInfo.premultipliedFirst.rawValue : CGImageAlphaInfo.noneSkipFirst.rawValue
        guard let full = px.withUnsafeMutableBytes({ p -> CGImage? in
                  CGContext(data: p.baseAddress, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4, space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: alpha | CGBitmapInfo.byteOrder32Little.rawValue)?.makeImage() }),
              let old = full.cropping(to: CGRect(x: (W - side) / 2, y: (H - side) / 2, width: side, height: side)), let nw = new.cgImage else {
            lines.append("NOIMAGE \(kind) who=\(who) \(W)x\(H)"); mismatches += 1; return
        }
        let x0 = (W - side) / 2, y0 = (H - side) / 2
        let a = bytes(of: old), b = bytes(of: nw)
        var differing = 0
        if a.count == b.count { for i in 0..<a.count where a[i] != b[i] { differing += 1 } } else { differing = -1 }
        var sqDiff = 0
        for y in 0..<side { for x in 0..<side { for k in 0..<4 where newPx[(y * side + x) * 4 + k] != px[((y0 + y) * W + x0 + x) * 4 + k] { sqDiff += 1 } } }
        var feetOld = -1.0
        if kind.hasPrefix("action") {
            var low = 0
            px.withUnsafeBytes { p in
                for y in stride(from: y0 + side - 1, through: y0, by: -1) {
                    var hit = false
                    for x in stride(from: x0, to: x0 + side, by: 2) where p[(y * W + x) * 4 + 3] > 40 { hit = true; break }
                    if hit { low = y - y0; break }
                }
            }
            feetOld = Double(CGFloat(low + 1) / CGFloat(side))
        }
        let feetNew = kind.hasPrefix("action") ? Double(new.feetFraction ?? -2) : -1
        let same = differing == 0 && sqDiff == 0 && feetOld == feetNew && old.alphaInfo == nw.alphaInfo && old.width == nw.width && old.height == nw.height
        // how much of the picture is drawn (a blank picture would prove nothing)
        var lit = 0
        for i in stride(from: 3, to: b.count, by: 4) where b[i] > 0 { lit += 1 }
        checks += 1; if !same { mismatches += 1 }
        let name = "\(kind)_who\(who)_\(W)x\(H)"
        lines.append("\(same ? "IDENTICAL" : "DIFFERENT") \(name) side=\(side) bytesDiffering=\(differing) squareBytesDiffering=\(sqDiff) feetOld=\(feetOld) feetNew=\(feetNew) alphaPixels=\(lit)/\(side * side) oldBytes=\(W * H * 4) newBytes=\(side * side * 4)")
        if let dir = dumpDir { try? new.pngData()?.write(to: URL(fileURLWithPath: "\(dir)/\(name).png")) }
    }
}

extension MelonController {
    fileprivate func snapshotXCheckStart() {
        guard DevArgs.enabled, let path = UserDefaults.standard.string(forKey: "SnapshotXCheck") else { return }
        SnapshotXCheck.dumpDir = path + ".d"
        try? FileManager.default.createDirectory(atPath: path + ".d", withIntermediateDirectories: true)
        Task { @MainActor in
            for _ in 0..<150 where !(self.game && !self.actors.isEmpty && self.renderer?.room != nil) { try? await Task.sleep(nanoseconds: 100_000_000) }
            try? await Task.sleep(nanoseconds: 4_000_000_000)          // (the room settled)
            let W0 = self.lastRW, H0 = self.lastRH
            SnapshotXCheck.lines.append("STAGE \(W0)x\(H0) actors=\(self.actors.count) roster=\(self.actors.indices.map { JellyRoster.character($0) })")
            // the drawn size is what a phone held upright gives; the turned size is what it gives held sideways
            for (w, h) in [(W0, H0), (H0, W0)] {
                self.lastRW = w; self.lastRH = h
                for id in self.actors.indices {
                    _ = self.fittingSnapshot(look: .crownGold, jelly: id)          // a try-on, a head piece
                    _ = self.fittingSnapshot(look: .sneakerMint, jelly: id)        // a try-on, a shoe
                    _ = self.fittingSnapshot(look: nil, jelly: id)                 // the plain portrait
                    _ = self.headSnapshot(HeadPortraitKey(jelly: id, colour: nil, wear: nil, pose: nil))          // the lobby head picture
                    for pose in 0...2 { _ = self.headSnapshot(HeadPortraitKey(jelly: id, colour: nil, wear: nil, pose: pose)) }          // the Studio's action shots
                }
            }
            self.lastRW = W0; self.lastRH = H0
            SnapshotXCheck.lines.append("DONE checks=\(SnapshotXCheck.checks) mismatches=\(SnapshotXCheck.mismatches)")
            try? SnapshotXCheck.lines.joined(separator: "\n").appending("\n").write(toFile: path, atomically: true, encoding: .utf8)
        }
    }
}
#endif
