//
//  VoiceCoordinator.swift
//  Voice v1 glue, owned by GameCare: the training book, the listen-mode state machine and the speech input, plus the queue of reactions that
//  `GameCare.tick` runs on Bob (pattern: `wantHop`). Holds no UI. The press / release entry points are what the HUD mic and the double-tap-hold
//  gesture call; `hear(_:)` is the synchronous end of a listen (tests and the debug script call it directly).
//
//  Listening pose: if he is free he stops, turns to the camera (stepped turn) and wanders no more until release; if he is DOING a trick-able move
//  (the player is teaching it) he keeps doing it. Either way the attention tilt eases 0.06 rad up and one blink marks the open. Restored after.
//  Reactions never show text: they are existing moves (look / slump / hop / sit ...), a blink, a heart bubble, or the need bubble.
//  A voice "come" (known from the start: "come here") is the game's Come here: he walks to the front, then focus / cuddle mode starts
//  (`GameCare.comeHere`); already in focus it is a happy hop. Grumpy never refuses come (decided in VoiceTraining); the reliability roll applies otherwise.
//

import AVFoundation
import Foundation
import Observation
import QuartzCore
import UIKit
import simd

/// Something the player should read about the mic.
enum VoiceNotice: String, Identifiable, Equatable {
    case explainer, denied, needsInternet, unavailable
    var id: String { rawValue }
}

@MainActor
@Observable
final class VoiceCoordinator {
    let training: VoiceTraining
    let mode: VoiceMode
    /// He is doing the come move right now (a voice walk, or the few seconds after it started): a word said then is a rep.
    private(set) var comingNow = false
    /// How many learned-word "come" commands were carried out (the tutorial's "Try it" ends on the next one).
    private(set) var comeCommands = 0
    @ObservationIgnored private var comeUntil: Double = 0
    @ObservationIgnored let input: SpeechInput
    /// Mirror of the input's availability (the real input is not observable): the mic button shows a slash / a progress ring from it.
    private(set) var availability: VoiceAvailability = .unknown
    var _availabilityForTest: VoiceAvailability { get { availability } set { availability = newValue } }        // test seam
    /// Bumped when the trick book should open (the close-up's Train button).
    private(set) var bookRequest = 0
    /// A card the player should see about the mic: the first-press explainer, or why the mic cannot be used (GameScreen shows it as a sheet).
    var notice: VoiceNotice?
    func dismissNotice() { notice = nil }
    /// The explainer's button: the system permission alert (and the first speech download) come right after it.
    func explainerContinue() {
        notice = nil
        Task { [weak self] in
            guard let self else { return }
            await self.input.prepare(contextualWords: [])
            self.availability = self.input.availability
            if self.micUnusable { self.showNotice() }
        }
    }
    /// The card for the current unusable state (none when the mic works).
    private func showNotice() {
        switch availability {
        case .denied: notice = .denied
        case .unavailable(let reason): notice = reason == DictationSpeechInput.needsInternetReason ? .needsInternet : .unavailable
        default: break
        }
    }
    /// The slashed mic was tapped: try again (the permission or the connection may be fixed now) and say why if it still cannot work.
    func slashedTap() {
        input.resetForRetry(); availability = input.availability
        guard !micUnusable else { showNotice(); return }
        notice = nil
        Task { [weak self] in
            guard let self else { return }
            await self.input.prepare(contextualWords: [])
            self.availability = self.input.availability
            if self.micUnusable { self.showNotice() }
        }
    }
    /// The app came back to the foreground: a failed first-run download or a permission changed in Settings gets another go.
    func sceneBecameActive() {
        guard micUnusable else { return }
        input.resetForRetry(); availability = input.availability
        prewarm()
    }
    /// The first press of a new player: the mic permission has never been asked, so explain it first (real mic only).
    private var needsExplainer: Bool {
        input is DictationSpeechInput && AVAudioApplication.shared.recordPermission == .undetermined
    }
    /// W2: the close-up's "Train" opens the focused Jelly's trick book (the same request the unusable mic makes).
    func requestTrickBook() { bookRequest += 1 }
    /// W2: the book the last decision used (a Jelly other than slot 0 can be the subject), the brain the listening tilt sits on, and who the open listen was about.
    @ObservationIgnored var lastBook: VoiceTraining?
    @ObservationIgnored weak var tiltBrain: BlobBrain?
    @ObservationIgnored var subjectAtOpen = 0
    /// How many listens have opened (the HUD's accessibility value; UI tests read it).
    private(set) var openCount = 0
    /// How many times the edge glow was drawn (the HUD's accessibility value; UI tests read it, since a press blocks the test while it holds).
    private(set) var glowShown = 0
    /// Touch-down -> glow drawn, in ms (nil until the first glow of a listen); the HUD exposes it and the UI test budgets it.
    private(set) var glowLatencyMs: Int?
    private(set) var audioLatencyMs: Int?
    /// True once the first real input buffer of THIS press arrived from the mic tap (or the 1.2 s watchdog found the engine running). The edge glow
    /// and the open tick wait for it; the pressed state and the duck do not. False on release / cancel / failure.
    private(set) var micLive = false
    /// Touch-down -> mic live, in ms (nil until live; the "mic live after N ms" log line and the tests read it).
    private(set) var micLiveMs: Int?
    /// Fires once per press when the mic goes live (the open haptic tick).
    @ObservationIgnored var onLive: (() -> Void)?
    @ObservationIgnored private var liveWatch: Task<Void, Never>?
    @ObservationIgnored private var liveWatchFired = false
    /// The watchdog: no buffer this long after touch-down and the recovery / fallback path runs.
    static let liveWatchSeconds: Double = 1.2
    @ObservationIgnored private var downAt: Double = 0
    /// Wakes the graphics idle-rest governor (set by the stage; `begin()` calls it).
    @ObservationIgnored var wake: (() -> Void)?
    @ObservationIgnored private var levelMin: Float = 1
    @ObservationIgnored private var levelMax: Float = 0
    @ObservationIgnored private var levelCount = 0
    @ObservationIgnored private var offMain = 0
    static var logging: Bool { UserDefaults.standard.bool(forKey: "VoiceLog") }
    func glowAppeared() {
        glowShown += 1
        if glowLatencyMs == nil, downAt > 0 {
            let ms = Int((CACurrentMediaTime() - downAt) * 1000)
            glowLatencyMs = ms
            if Self.logging { NSLog("[voice] open latency: touch-down -> glow visible %d ms", ms) }
        }
    }
    /// Smoothed live level 0...1 (the mic halo, the bars, the glow and Bob's nod read it).
    var level: Float { mode.glowLevel }
    /// Call early (app start): if the mic is already permitted, check assets and warm the recogniser so the first press starts fast.
    func prewarm() {
        guard availability == .unknown, input is DictationSpeechInput,
              AVAudioApplication.shared.recordPermission == .granted else { return }
        Task { [weak self] in
            guard let self else { return }
            await self.input.prepare(contextualWords: [])
            self.availability = self.input.availability
        }
    }
    @ObservationIgnored private var nod: Float = 0

    @ObservationIgnored weak var care: GameCare?
    @ObservationIgnored private let clock: () -> Double

    /// The flip never needs the player: untrained (a teaching rep) he faceplants about 1 time in `flipFailOneIn`, never on the first try and
    /// never twice in a row. `flipRoll` is uniform 0..<1 (tests inject it). `flipFailQueued` = a learned flip missed its reliability roll and
    /// is queued as a faceplant instead of the generic miss.
    static let flipFailChance = 1.0 / 3.0
    @ObservationIgnored var flipRoll: () -> Double = { Double.random(in: 0..<1) }
    @ObservationIgnored private(set) var flipTries = 0
    @ObservationIgnored private(set) var lastFlipFailed = false
    @ObservationIgnored private var flipFailQueued = false
    @ObservationIgnored private var seenFaceplants = 0
    /// Who each "goodnight" meant (tests).
    @ObservationIgnored private(set) var goodnightLog: [[Int]] = []
    @ObservationIgnored private var queue: [(r: VoiceReaction, kind: VoiceFeedback.Kind?, ids: [Int], target: VoiceTarget)] = []
    // MARK: multi-Jelly hooks (phase B wires these; the lab has one real Jelly, Bob = id 0)
    /// The legacy language-model fallback, used only when one is INJECTED (the fake in tests). The shipped app routes free phrasing through `ai.router`.
    @ObservationIgnored let intentModel: VoiceIntentModel?
    /// Natural commands (Tier A / Tier B) and their queue (AI/AIHub.swift). Ticked from `tick`.
    let ai: AIHub
    /// The understood command (or why it could not be done), as a pill on the HUD (`VoiceFeedbackView`, id `voice-understood`).
    private(set) var understood: VoiceUnderstood?
    @ObservationIgnored private var understoodSeq = 0
    /// The Jelly ids in the room (default: the selection model's blobs).
    @ObservationIgnored var jellyIDs: (() -> [Int])?
    /// A Jelly was NAMED: select it (default: `care.rosterPick(id)`, the same outline highlight a tap gives).
    @ObservationIgnored var onSelect: ((Int) -> Void)?
    /// "Everyone ...": called with all ids before the action runs.
    @ObservationIgnored var onEveryone: (([Int]) -> Void)?
    /// Come here for these ids (default: Bob comes if id 0 is in the list; the close-up frames all in phase B).
    @ObservationIgnored var onComeHere: (([Int]) -> Void)?
    /// stopFighting: stop any interaction and step them apart (Bob alone: just a stop plus a sheepish look).
    @ObservationIgnored var onStopFighting: (([Int]) -> Void)?
    /// A reaction for Jellies other than Bob (ids != 0); Bob's own part still runs here.
    @ObservationIgnored var onRemote: ((VoiceReaction, [Int]) -> Void)?
    /// "Goodnight": the Jellies (ids) that go to bed now (the stage sets `commandedGoodnight` on their brains).
    @ObservationIgnored var onGoodnight: (([Int]) -> Void)?
    /// The language-model request in flight (tests await it).
    private(set) var intentTask: Task<Void, Never>?
    /// How the last utterance was understood: "det", "model", "timeout", "error", "unavailable" and the ms it took.
    private(set) var lastParse: (path: String, ms: Int)?
    @ObservationIgnored private var currentIDs: [Int] = []
    @ObservationIgnored var session = 0
    @ObservationIgnored private var runningAtOpen: VoiceTrick?
    @ObservationIgnored private weak var brainRef: BlobBrain?
    @ObservationIgnored private var startTask: Task<Void, Never>?
    /// The open press as the speech input sees it (marked at release / cancel).
    @ObservationIgnored private var press: MicPress?
    @ObservationIgnored var stopping = false
    /// The timing trace of the newest press and of the one whose reaction is being decided (nil unless `-VoiceLog` / `-MicBench`; Voice/MicTrace.swift).
    @ObservationIgnored private(set) var trace: PressTrace?
    @ObservationIgnored private var decisionTrace: PressTrace?
    /// `MicTuning.overlapTail` as read at the last press / release: false = the old behaviour (a press during the previous command's tail is refused).
    @ObservationIgnored private var overlapAtPress = true
    /// Capture / test aid: this text is "heard" on release instead of the input's.
    @ObservationIgnored var debugTranscript: String?

    // pose
    @ObservationIgnored private var poseDue = false
    @ObservationIgnored private var lift: Float = 0            // eased attention tilt added while listening (rad)
    @ObservationIgnored private var basePitch: Float = 0
    @ObservationIgnored private var faceLocked = false         // the listening turn was started: keep him from wandering off

    // follow-ups
    @ObservationIgnored private var pendingHop = false
    @ObservationIgnored private var hopWait: Float = 0
    @ObservationIgnored private var hopStarted = false
    @ObservationIgnored private var walkAfterHop = false
    /// The name moment: hop (commanded, at once), then the walk, the turn, and `nameHold` seconds of attention.
    @ObservationIgnored private var nameHop = false
    @ObservationIgnored private var nameTurning = false
    @ObservationIgnored private var nameHopSeen = false
    @ObservationIgnored private var nameWalking = false
    @ObservationIgnored private var holdLeft: Float = 0
    /// A voice walk (come / toward the camera) is under way; its finish turns him to the camera.
    @ObservationIgnored private(set) var voiceGoing = false
    @ObservationIgnored private var goAge: Float = 0
    @ObservationIgnored private var turnDue = false
    @ObservationIgnored private var seenTakeoffs = 0
    @ObservationIgnored private var seenLandings = 0

    // MARK: feedback (the player sees that he heard, understood and is learning)

    /// What was heard, as a pill above the mic (`VoiceFeedbackView`).
    private(set) var heard: VoiceHeard?
    /// His understanding, as a small bubble beside his head.
    private(set) var feedback: VoiceFeedback?
    /// "Learned “word” -> Trick" toast.
    private(set) var toast: VoiceToast?
    /// Every feedback event in order (tests read it; capped).
    private(set) var feedbackLog: [VoiceFeedback.Kind] = []
    @ObservationIgnored private var heardSeq = 0
    @ObservationIgnored private var feedbackSeq = 0
    @ObservationIgnored var perkLeft: Float = 0
    static let promptTime: Double = 8
    func now() -> Double { clock() }

    func emitFeedback(_ r: VoiceReaction, override: VoiceFeedback.Kind?) {
        let kind: VoiceFeedback.Kind?
        if let o = override { kind = o == .silent ? nil : o }          // .silent: a demonstration (trick-book row), not a command
        else {
            switch r {
            case .perform(let t): kind = .obeyed(t)
            case .wrongTrick(let said, _): kind = .missed(said, pct: Int(((lastBook ?? training).reliability(said) * 100).rounded()))
            case .puzzled, .ignore, .dontKnow: kind = .unknown
            case .grumpyIgnore: kind = .grumpy
            case .nicknameStep(let n): kind = .nameRep(n)
            case .nicknameLearned: kind = .nameLearned
            case .social(let s): kind = .social(s)
            case .nameHeard, .acknowledged: kind = nil
            }
        }
        guard let kind else { return }
        feedbackSeq += 1
        feedback = VoiceFeedback(id: feedbackSeq, kind: kind, born: clock())
        feedbackLog.append(kind); if feedbackLog.count > 60 { feedbackLog.removeFirst() }
        switch kind {
        case .nameRep, .nameLearned: perkLeft = 0.6
        default: break
        }
        announceFeedback(kind)          // a11y: VoiceOver hears "Moss learned Sit" (VoiceCoordinator+A11y.swift)
    }

    static let tiltLift: Float = 0.06                          // 0.28 -> 0.34 with the game's default tilt
    static let tiltTime: Float = 0.25
    /// Extra attention tilt at full speech level (rad): a very small lean-in.
    static let nodMax: Float = 0.035
    /// "Come" stops here (a little in front of the focus call spot, so it can never be mistaken for the Come here approach).
    static var comeSpot: SIMD2<Float> { FreeFloor.nearest(to: SIMD2(0, GameCamera.callSpot.y - 0.4)) }          // (the nearest open floor when decor covers it)
    /// The name makes him walk this far toward the camera.
    static let nameWalk: Float = 1.5
    /// ... and then keeps his attention on the camera this long.
    static let nameHold: Float = 2.0
    /// After a come starts it counts as "doing the move" for this long (seconds), even when he was already at the spot.
    static let comeWindow: Double = 4

    nonisolated deinit {}

    init(training: VoiceTraining? = nil, input: SpeechInput? = nil, intentModel: VoiceIntentModel? = nil,
         ai: AIHub? = nil, now: @escaping () -> Double = { Date.timeIntervalSinceReferenceDate }) {
        // Free phrasing: the legacy model only when injected (tests). The shipped app uses the AI hub's router (Apple Intelligence when the phone has
        // it, the rule parser otherwise; `-VoiceNoModel 1` pins the rules). Unit tests get a hub with no model.
        let testing = NSClassFromString("XCTestCase") != nil
        self.intentModel = intentModel
        self.ai = ai ?? AIHub(model: testing ? nil : AIModels.commandModel())
        self.training = training ?? VoiceTraining()
        self.clock = now
        self.mode = VoiceMode(now: now)
        self.input = input ?? SpeechInputFactory.make()
        availability = self.input.availability
        mode.onSend = { [weak self] text in self?.process(text) }
        MicTuning.applyLaunchArguments()                // `-MicOverlapTail 0|1` (dev arguments only) is stored for later launches
    }

    // MARK: listening

    var isListening: Bool { mode.isListening }
    /// True when the mic is known to be unusable (slashed mic; it opens the trick book).
    var micUnusable: Bool {
        switch availability { case .unavailable, .denied: return true; default: return false }
    }

    var _startTask: Task<Void, Never>? { startTask }        // test seam

    /// Speculative mic start (first tap of a double-tap on empty space, mic-button touch-down). Cheap, off the main thread, cancels itself.
    func warmUp() {
        guard mode.phase == .idle, !stopping, !micUnusable else { return }
        input.warmUp()
    }

    /// Press (button down / second tap down). False = nothing opened (busy, or the mic is unusable and the book was requested instead).
    @discardableResult
    func begin() -> Bool {
        overlapAtPress = MicTuning.overlapTail          // read on each press (a dev launch that sets it takes effect at once)
        guard mode.phase == .idle, !stopping else { return false }
        wake?()                                    // leave the 30 fps idle rest now (the mic button does not pass through the Metal view's touches)
        if micUnusable { input.resetForRetry(); availability = input.availability }
        if micUnusable { showNotice(); return false }
        if needsExplainer { notice = .explainer; return false }
        downAt = CACurrentMediaTime()
        trace = MicTrace.begin(t0: downAt)
        trace?.overlap = overlapAtPress
        session = nextSession()
        glowLatencyMs = nil; audioLatencyMs = nil
        micLive = false; micLiveMs = nil; liveWatchFired = false; liveWatch?.cancel()
        levelMin = 1; levelMax = 0; levelCount = 0; offMain = 0
        if overlapAtPress { input.cutPostRoll() }      // a press during the previous command's post-roll ends it now; that command still finishes unseen
        if MicSessionTuning.inFlight { AudioHub.shared.micCutBeforeSwitch() }          // `-MicVariant inFlight`: music / ambience cut to silence BEFORE the switch (writes are frozen during it)
        input.warmUp()                                 // first: the session + engine bring-up is spawned off the main thread at touch-down
        PerfMeter.span("mic.press.voicePause") { Ears.shared.voicePause() }          // Ears lets go of the input before the voice engine takes the session
        intentModel?.prewarm()                         // the first request must not pay the model load
        guard mode.begin() else { MicTrace.discard(trace); trace = nil; return false }       // phase = .listening: the glow / pressed state read it on the very next view update
        Ears.shared.holdBegan()                        // Music Ears (when owned) listens for music on this same mic while the button is held
        if Self.logging { NSLog("[voice] begin() ran synchronously in %d ms (glow state set)", Int((CACurrentMediaTime() - downAt) * 1000)) }
        let liveSession = session
        input.armLive { [weak self] in self?.goLive(session: liveSession, watchdog: false) }
        liveWatch = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(Self.liveWatchSeconds * 1e9))
            guard !Task.isCancelled else { return }
            self?.liveWatchdog(session: liveSession)
        }
        openCount += 1
        subjectAtOpen = subjectID
        runningAtOpen = brainRef.map { subjectBrain($0) }.flatMap(Self.running)
        poseDue = true
        input.onLevel = { [weak self] l in
            guard let self else { return }
            if !Thread.isMainThread { self.offMain += 1 }
            self.levelCount += 1; self.levelMin = min(self.levelMin, l); self.levelMax = max(self.levelMax, l)
            self.mode.levelUpdate(l)
        }
        // Every roster name, custom name and nickname FIRST (the recogniser keeps only the first 100 strings), then every Jelly's learned words.
        var seenWords = Set<String>()
        let words = (training.names.priorityWords + (care?.jellies ?? []).flatMap { $0.training.contextualWords } + training.contextualWords).filter { seenWords.insert($0).inserted }
        let t0 = downAt
        let micPress = MicPress()
        press = micPress
        startTask = Task { [weak self] in
            guard let self else { return }
            // Everything slow runs behind the UI: let the glow / pressed state / tick commit first (audio before the engine is up is dropped).
            try? await Task.sleep(nanoseconds: 16_000_000)
            if let care = self.care { PerfMeter.span("ai.prewarm") { self.ai.router.prewarm(catalog: self.ai.catalog(care: care)) } }      // Apple Intelligence: availability re-read, the next session built now (after the glow committed, not on the press)
            let watcher = Task { @MainActor [weak self] in            // a first-use download shows its progress on the mic
                while !Task.isCancelled {
                    self?.availability = self?.input.availability ?? .unknown
                    try? await Task.sleep(nanoseconds: 200_000_000)
                }
            }
            defer { watcher.cancel() }
            do {
                try await self.input.start(contextualWords: words, press: micPress); self.availability = self.input.availability
                let ms = Int((CACurrentMediaTime() - t0) * 1000)
                self.audioLatencyMs = ms
                if self.liveWatchFired { self.goLive(session: liveSession, watchdog: true) }          // the watchdog ran before the engine finished starting
                if Self.logging { NSLog("[voice] open latency: touch-down -> glow visible %d ms, -> audio running %d ms", self.glowLatencyMs ?? -1, ms) }
            }
            catch {
                self.availability = self.input.availability
                if self.mode.isListening { self.mode.cancel() }
                self.liveWatch?.cancel(); self.micLive = false
                Ears.shared.holdEnded()
                if self.micUnusable { self.showNotice() }
            }
        }
        trace?.mark(.begin)
        return true
    }

    /// The mic is live for this press: the glow (it reads `micLive`) appears and the open tick fires, once.
    private func goLive(session s: Int, watchdog: Bool) {
        guard s == session, mode.isListening, !micLive else { return }
        let ms = Int((CACurrentMediaTime() - downAt) * 1000)
        micLive = true
        micLiveMs = ms
        trace?.mark(.live)
        liveWatch?.cancel()
        if Self.logging {
            let skipped = (input as? DictationSpeechInput)?.lastPutBackSkipped ?? false
            NSLog("[voice] mic live after %d ms%@ (put-back skipped: %@)", ms, watchdog ? " (watchdog: engine running, no buffer signal)" : "", skipped ? "yes" : "no")
        }
        onLive?()
    }

    /// 1.2 s after touch-down. A mic that reports running (`start` returned) is live even if the buffer signal was missed (the glow must never stay off
    /// for a working mic). Otherwise the engine is still starting: `start` going live later, or its failure (cancel + notice), is the recovery path.
    private func liveWatchdog(session s: Int) {
        guard s == session, mode.isListening, !micLive else { return }
        liveWatchFired = true
        if audioLatencyMs != nil { goLive(session: s, watchdog: true) }
        else if Self.logging { NSLog("[voice] no mic buffer %.1f s after touch-down; engine still starting (recovery path armed)", Self.liveWatchSeconds) }
    }

    /// Release (button up / finger lifted). A hold under 0.25 s is a cancel; otherwise the transcript is collected and `hear` runs.
    func release() {
        guard mode.isListening else { return }
        let tr = trace
        MicTrace.released(tr)
        decisionTrace = tr
        Ears.shared.holdEnded()                        // released: Music Ears stops listening, a dance tails off
        if Self.logging {
            NSLog("[voice] level range min %.3f max %.3f over %d updates (off-main %d)", levelCount > 0 ? levelMin : -1, levelMax, levelCount, offMain)
        }
        let st = startTask
        let released = press
        released?.markReleased()
        // The glow / pressed state end on THIS call: the transcript (analyzer finalise) can take a second, the UI never waits for it.
        let long = mode.endHold()
        liveWatch?.cancel(); micLive = false          // (after endHold: its close tick reads `micLive`)
        tr?.mark(.listenOff)
        let overlap = MicTuning.overlapTail
        if overlap { input.willStop() }
        if !long {
            Task { [input] in await st?.value; await input.abort() }
            return
        }
        if !overlap {                                  // the switch is off: exactly the behaviour before the overlapping tail
            stopping = true
            Task { [weak self] in
                await st?.value
                guard let self else { return }
                let text = await self.input.stop(press: released)
                tr?.mark(.transcript)
                self.stopping = false
                let said = self.debugTranscript ?? text
                self.debugTranscript = nil
                self.hear(said)
                tr?.mark(.heard)
            }
            return
        }
        // The listen is over for the player at once, and a new press may open right away (it used to be refused until the transcript was in).
        // The command is finished unseen, in order: each tail waits for the one before it, then is acted on with ITS press's session / subject.
        let snap = (session, subjectAtOpen, runningAtOpen)
        mode.finish()
        let prev = lastTail
        lastTail = Task { [weak self] in
            await st?.value
            guard let self else { return }
            let text = await self.input.stop(press: released)
            tr?.mark(.transcript)
            await prev?.value
            let said = self.debugTranscript ?? text
            self.debugTranscript = nil
            let now = (self.session, self.subjectAtOpen, self.runningAtOpen)
            (self.session, self.subjectAtOpen, self.runningAtOpen) = snap
            self.process(said)
            (self.session, self.subjectAtOpen, self.runningAtOpen) = now
            tr?.mark(.heard)
        }
    }
    /// The previous command's tail (post-roll, finalize, reaction): the next one is acted on after it.
    @ObservationIgnored private var lastTail: Task<Void, Never>?
    /// Test seam: waits for the newest command tail.
    func _settleTail() async { await lastTail?.value }

    /// The end of a listen: the mode sends it (or cancels a short hold) and the reaction is queued.
    func hear(_ transcript: String) {
        if mode.phase == .processing { mode.send(transcript) } else { mode.end(transcript: transcript) }
    }

    /// Abort (backgrounded): nothing is sent.
    func cancel() {
        let st = startTask
        press?.markReleased()
        Ears.shared.holdEnded()
        if mode.phase != .idle { mode.cancel(); mode.finish(); if MicTuning.overlapTail { input.willStop() }; Task { [input] in await st?.value; await input.abort() } }
        liveWatch?.cancel(); micLive = false
    }

    func enqueue(_ r: VoiceReaction, _ kind: VoiceFeedback.Kind?, ids: [Int] = [], target: VoiceTarget = .selected) {
        queue.append((r, kind, ids, target))
        if typedPending != 0 {          // the command typed in the trick book has its answer: nothing matched (shrug / "?" / a trick he does not have), or it ran
            switch r { case .ignore, .puzzled, .dontKnow: resolveTyped(ran: false); default: resolveTyped(ran: true) }
        }
    }

    /// What the trick book's "Type a command" box learns about its last send (`id` counts the sends): `ran` false = nothing matched.
    struct TypedResult: Equatable { let id: Int; let ran: Bool }
    private(set) var typedResult: TypedResult?
    @ObservationIgnored private var typedSeq = 0
    @ObservationIgnored private var typedPending = 0
    private func resolveTyped(ran: Bool) { typedResult = TypedResult(id: typedPending, ran: ran); typedPending = 0 }

    /// The HUD's understood line ("Pip: go to sleep"; `ok` false = why it could not be done).
    func showUnderstood(_ text: String, ok: Bool) {
        understoodSeq += 1
        understood = VoiceUnderstood(id: understoodSeq, text: text, ok: ok, born: clock())
        GameMessageCenter.shared.post(text, icon: ok ? "checkmark.circle.fill" : "questionmark.circle.fill", priority: ok ? .normal : .important, identifier: "voice-understood", announce: false)          // (the one message bar; A11yEvents below speaks it)
        A11yEvents.say(ok ? text : "Could not: \(text)", .normal)
    }

    /// "<name> is too hungry for tricks": why a grumpy Jelmiko refuses (the need his bubble shows; `grumpyIgnore` itself is unchanged).
    func grumpyLine(for id: Int, care: GameCare) -> String {
        let name = care.jelly(id)?.name ?? "Your Jelmiko"
        switch care.needs(for: id).wantedNeed {
        case .hunger?: return "\(name) is too hungry for tricks"
        case .thirst?: return "\(name) is too thirsty for tricks"
        case .attention?: return "\(name) wants a cuddle before tricks"
        default: return "\(name) is too grumpy for tricks"
        }
    }

    /// The Jelly ids in the room.
    var presentIDs: [Int] { jellyIDs?() ?? care?.jellies.map(\.id) ?? [0] }
    /// The selected Jelly (Bob by default).
    var selectedJellyID: Int { care?.targetJelly ?? 0 }
    /// Who a target means right now.
    func ids(for t: VoiceTarget) -> [Int] {
        switch t {
        case .selected: return [selectedJellyID]
        case .jelly(let id): return [id]
        case .jellies(let ids): return ids.filter(presentIDs.contains)
        case .everyone: return presentIDs
        }
    }

    private func process(_ transcript: String) {
        defer { mode.finish() }
        guard let care else { return }
        // a meal / tray owns him: commands are ignored and nothing is learned
        if care.trayOut { decisionTrace?.mark(.reaction); enqueue(.ignore, nil); return }
        #if DEBUG          // what the player said never reaches the system log in a shipped build
        if Self.logging { NSLog("[voice] process transcript=\"%@\" tokens=%@", transcript, VoiceMatcher.tokens(transcript).joined(separator: ",")) }
        #endif
        let trimmed = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        heardSeq += 1
        heard = VoiceHeard(id: heardSeq, text: trimmed.isEmpty ? "\u{2026}" : "\u{201C}\(trimmed)\u{201D}", born: clock())
        GameMessageCenter.shared.post(heard?.text ?? "", priority: .chatty, identifier: "voice-heard", announce: false)
        if !trimmed.isEmpty { A11yEvents.say("\(subjectName) heard \(trimmed)", .low) }          // a11y: the heard pill is transient
        if roomCommand(transcript) { decisionTrace?.mark(.reaction); Ears.shared.commandHeard(); return }           // a learned word in the room: every Jelbie who knows it, or the named / highlighted one
        let t0 = CACurrentMediaTime()
        let who = subject(for: transcript)
        let bk = book(for: who); lastBook = bk
        let d = bk.decideFull(transcript: transcript, runningMove: nil, mood: moodMeant(by: transcript), session: session)
        // "everyone come eat", "come have a drink", "come get a bath": the loose come rule would win, but the sentence is a meal / nap / bath /
        // question for the natural-command path. Only the rules' confident new-kind verbs override, so taught words and the social phrases stand.
        if !d.noMatch, intentModel == nil, VoiceMatcher.looksLikeCome(VoiceMatcher.tokens(transcript)) {
            let rules = RuleParser.parse(transcript, names: training.names, catalog: ai.catalog(care: care))
            if rules.confident, rules.command.isActionable, Self.overridesCome(rules.command.action) {
                askRouter(transcript, deterministic: d, t0: t0); return
            }
        }
        if d.noMatch, !VoiceMatcher.tokens(transcript).isEmpty {
            if let model = intentModel {                                   // the legacy injected model (tests)
                guard model.availability.isAvailable else {
                    recordParse("unavailable", t0, transcript); finish(d, transcript: transcript); return
                }
                askModel(model, transcript: transcript, deterministic: d, t0: t0)
                return
            }
            askRouter(transcript, deterministic: d, t0: t0)                // natural commands: Tier A when the phone has it, else the rules
            return
        }
        recordParse("det", t0, transcript)
        finish(d, transcript: transcript)
    }

    /// The mood of the Jelly a transcript is aimed at (a name in it), else of the targeted one: a grumpy Jelly is the one who refuses (but always comes).
    private func moodMeant(by transcript: String) -> BlobMood {
        guard let care else { return .happy }
        if let id = training.names.resolve(tokens: VoiceMatcher.tokens(transcript)).first?.id { return care.needs(for: id).mood }
        return care.needs(for: care.targetJelly).mood
    }

    func recordParseRoom() { lastParse = ("det", 0) }

    private func recordParse(_ path: String, _ t0: Double, _ transcript: String) {
        let ms = Int((CACurrentMediaTime() - t0) * 1000)
        decisionTrace?.mark(.reaction)          // (the real decision point: the router / model paths answer here, later than `heard`)
        lastParse = (path, ms)
        #if DEBUG
        if Self.logging { NSLog("VOICELOG parse path=%@ ms=%d text=\"%@\"", path, ms, transcript) }
        #endif
    }

    /// (b) the model fallback: free phrasing -> a structured intent, within `modelBudget` seconds. Never produces text for the player.
    private func askModel(_ model: VoiceIntentModel, transcript: String, deterministic d: VoiceDecision, t0: Double) {
        let learned = book.learnedTricks.filter { $0 != .come }
        let names = JellyRoster.currentNames
        intentTask = Task { @MainActor [weak self] in
            var path = "model"
            var intent: ModelIntent?
            do {
                intent = try await Self.withBudget(VoiceTuning.modelBudget) { try await model.interpret(transcript, learned: learned, names: names) }
            } catch VoiceModelError.timedOut { path = "timeout" } catch { path = "error" }
            guard let self, let care = self.care else { return }
            self.recordParse(path, t0, transcript)
            var decision = d
            if let i = intent, i.confidence >= VoiceTuning.modelMinConfidence, i.action != .none {
                var target = d.target
                if target == .selected {
                    switch i.targetKind {
                    case .everyone: target = .everyone
                    case .named: if let h = self.training.names.match(token: i.targetName) { target = .jelly(h.id) }
                    case .selected: break
                    }
                }
                self.lastBook = self.book(for: { target.firstNamed ?? self.subjectID }()); decision = self.lastBook!.decide(model: i.action, target: target, mood: { if let id = target.firstNamed { return care.needs(for: id).mood }; return care.needs(for: care.targetJelly).mood }())
            }
            self.finish(decision, transcript: transcript)
        }
    }

    /// The natural-command verbs that beat a loose "come" in the same sentence ("everyone come eat").
    static func overridesCome(_ a: JellyAction) -> Bool {
        switch a { case .feed, .drink, .sleep, .clean, .whoIs: return true; default: return false }
    }

    /// Natural commands (AI/IntentRouter.swift): the rule parser, then the on-device model for free phrasing, validated against the live catalog.
    /// Legacy actions (come, social, learned tricks) go through the usual decision; the new ones are queued for `execute` once the hold is over.
    private func askRouter(_ transcript: String, deterministic d: VoiceDecision, t0: Double) {
        guard let care else { finish(d, transcript: transcript); return }
        let catalog = ai.catalog(care: care)
        let names = training.names
        let selected = selectedJellyID
        if let r = ai.router.routeNow(transcript, names: names, catalog: catalog) {      // Tier B / no model: instant, like the legacy path
            recordParse(r.path, t0, transcript)
            apply(r.command, deterministic: d, transcript: transcript, care: care)
            return
        }
        intentTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let r = await self.ai.router.route(transcript, names: names, catalog: catalog, selected: selected)
            guard let care = self.care else { return }
            self.recordParse(r.path, t0, transcript)
            self.apply(r.command, deterministic: d, transcript: transcript, care: care)
        }
    }

    func apply(_ c: JellyCommand, deterministic d: VoiceDecision, transcript: String, care: GameCare) {
        if c.action != .none { Ears.shared.commandHeard() }
        let target: VoiceTarget = c.who.asVoiceTarget
        func mood() -> BlobMood { if let id = target.firstNamed { return care.needs(for: id).mood }; return care.needs(for: care.targetJelly).mood }
        func legacy(_ a: VoiceAction) { let bk = book(for: target.firstNamed ?? subjectID); lastBook = bk; finish(bk.decide(model: a, target: target, mood: mood()), transcript: transcript) }
        switch c.action {
        case .none: finish(d, transcript: transcript)
        case .come: legacy(.come)
        case .stop: legacy(.social(.stop))
        case .stopFighting: legacy(.social(.stopFighting))
        case .praise: legacy(.social(.praise))
        case .scold: legacy(.social(.scold))
        case .play: legacy(.social(.play))
        case .trick(let t): legacy(.trick(t))
        case .wake: legacy(.social(.wakeUp))
        case .sleep: legacy(.social(.goodnight))                        // bedtime is the existing goodnight (yawn, cuddle pile, tucked in)
        case .playWith where c.object == nil: legacy(.social(.play))    // "play with Moss" and no toy named: the usual play
        default:
            if case .jellies(let ids) = c.who, !ids.allSatisfy(presentIDs.contains) { finish(VoiceDecision(reaction: .puzzled, target: .jelly(ids[0])), transcript: transcript); return }
            ai.commandQueue.append(c)
        }
    }

    nonisolated static func withBudget<T: Sendable>(_ seconds: Double, _ op: @escaping @MainActor @Sendable () async throws -> T) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { g in
            g.addTask { try await op() }
            g.addTask { try await Task.sleep(nanoseconds: UInt64(seconds * 1e9)); throw VoiceModelError.timedOut }
            defer { g.cancelAll() }
            return try await g.next()!
        }
    }

    /// A decision becomes feedback + a queued reaction (with who it is for), and a named Jelly is selected.
    func finish(_ d: VoiceDecision, transcript: String) {
        guard let care else { return }
        if !d.noMatch { Ears.shared.commandHeard() }          // a command during the hold wins over the dance
        var r = d.reaction
        if r == .perform(.come) { comeCommands += 1 }
        var ids = ids(for: d.target)
        if case .jelly(let id) = d.target, !presentIDs.contains(id) { r = .puzzled; ids = [] }        // a name for a Jelly that is not here
        if case .jellies(let named) = d.target, !named.allSatisfy(presentIDs.contains) { r = .puzzled; ids = [] }
        // a trick this Jelmiko was never taught / bought: say so on the HUD line (the "?" bubble alone read as "it only highlighted")
        // a grumpy Jelmiko refuses a trick: say why, naming the need his bubble shows ("Alien is too hungry for tricks")
        if r == .grumpyIgnore, let id = ids.first ?? d.target.firstNamed { showUnderstood(grumpyLine(for: id, care: care), ok: false) }
        if case .dontKnow(let t) = r, let id = ids.first ?? d.target.firstNamed {
            showUnderstood("\(care.jelly(id)?.name ?? "Your Jelmiko") doesn't know \(t.title) yet", ok: false)
        }
        var kind: VoiceFeedback.Kind?
        switch r {
        case .ignore:
            if VoiceMatcher.tokens(transcript).isEmpty { kind = .nothing }
            else if let m = (lastBook ?? training).lastMiss { kind = .missed(m, pct: Int(((lastBook ?? training).reliability(m) * 100).rounded())) }
            else { kind = .unknown }
        case .wrongTrick(let said, _): kind = .missed(said, pct: Int(((lastBook ?? training).reliability(said) * 100).rounded()))
        default: break
        }
        // a name wakes ONLY that Jelbie (sleepy wake); selecting him wakes nobody. Any word counts as an interaction (the night-idle clock).
        if case .jelly(let id) = d.target, presentIDs.contains(id), r != .social(.goodnight), r != .social(.wakeUp) { care.wakeSleeper(id) }
        if case .jellies = d.target, r != .social(.goodnight), r != .social(.wakeUp) { for id in ids { care.wakeSleeper(id) } }
        if ids.isEmpty { care.noteInteraction() } else { for id in ids { care.noteInteraction(jelly: id) } }
        // naming a Jelly selects it (the outline a tap gives); come already zooms onto him, and the close-up needs no highlight
        if case .jelly(let id) = d.target, presentIDs.contains(id), !care.focus.isActive, r != .perform(.come), d.nameOnly || d.reaction == .nameHeard {
            if let f = onSelect { f(id) } else { care.rosterPick(id, quietHop: true) }          // ONLY the name by itself selects him and opens the menu; a name with a trick / command runs it with no highlight and no menu
        }
        if d.target == .everyone { onEveryone?(ids) }
        if r == .ignore, (lastBook ?? training).lastMiss == .flip, flipRoll() < 0.5 {            // he knew it but missed: sometimes it is a faceplant
            flipFailQueued = true
            enqueue(.perform(.flip), kind, ids: ids); return
        }
        enqueue(r, kind, ids: ids, target: d.target)
    }

    // MARK: nicknames: typed in the Voice book only (matched automatically like custom names); there is no spoken lesson.

    /// Typed commands (accessibility, no microphone): the same path a heard phrase takes.
    func typed(_ words: String) {
        let text = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, mode.phase == .idle, !stopping, care != nil else { return }
        session = training.newSession()
        subjectAtOpen = subjectID
        runningAtOpen = brainRef.map { subjectBrain($0) }.flatMap(Self.running)
        typedSeq += 1; typedPending = typedSeq
        process(text)
        if typedPending != 0, intentTask == nil { resolveTyped(ran: true) }          // handled in the room (a learned word) with no reaction of its own
    }

    /// Debug / capture: a listen that "hears" `words` after `hold` seconds.
    func simulate(_ words: String, hold: Double = 1.2) async {
        guard begin() else { return }
        try? await Task.sleep(nanoseconds: UInt64(hold * 1e9))
        debugTranscript = words
        release()
    }

    /// Capture aid (`-VoiceHoldOpen <s>`, dev args only): holds the mic open with the glow live for that long (the simulator has no mic buffers), then lets go.
    func debugHoldOpen(_ seconds: Double) async {
        guard begin() else { return }
        goLive(session: session, watchdog: true)
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9))
        cancel()
    }

    /// Debug / capture (`-VoiceLearned 1`): his name and every trick count as learned with their suggestion words.
    func debugLearnAll() {
                for t in VoiceTrick.allCases where training.unlocked(t) { training.debugLearn(t, word: t.suggestion, reliability: 0.95) }
    }

    /// The trick book row: do the trick now (so the next said word binds to it).
    func show(_ t: VoiceTrick) {
        enqueue(.perform(t), .silent, ids: [subjectID])
    }

    // MARK: mapping

    static func trick(for kind: IdleKind?) -> VoiceTrick? {
        switch kind {
        case .sit: return .sit
        case .jacks: return .jacks
        case .run, .stumble: return .run
        case .look: return .look
        case .tail: return .spin
        case .bounce: return .hop
        case .signatureFlourish: return .showOff
        case .proudStrut: return .strut
        case .sing: return .sing
        case .hula: return .hula
        case .superSpring: return .superSpring
        case .corkscrew: return .corkscrew
        case .oneLegSpin: return .oneLegSpin
        case .moonwalk: return .moonwalk
        case .backBounce: return .backBounce
        case .headstand: return .headstand
        case .politeBow: return .bow
        case .bellyDrum: return .bellyDrum
        case .dizzyWobble: return .dizzySpin
        default: return nil
        }
    }
    static func idleKind(for t: VoiceTrick) -> IdleKind? {
        switch t {
        case .sit: return .sit
        case .jacks: return .jacks
        case .run: return .run
        case .look: return .look
        case .spin: return .tail
        case .hop: return .bounce
        case .showOff: return .signatureFlourish
        case .strut: return .proudStrut
        case .sing: return .sing
        case .hula: return .hula
        case .superSpring: return .superSpring
        case .corkscrew: return .corkscrew
        case .oneLegSpin: return .oneLegSpin
        case .moonwalk: return .moonwalk
        case .backBounce: return .backBounce
        case .headstand: return .headstand
        case .bow: return .politeBow
        case .bellyDrum: return .bellyDrum
        case .dizzySpin: return .tail          // (the spin; `commandedDizzyEnd` makes it end in the dizzy wobble)
        case .hug: return nil          // (not an IdleKind of its own: `BlobBrain.commandBestHug`, a flagged hula, BlobBrain+BestHug.swift)
        case .flip, .come: return nil
        }
    }
    /// The trick-able move he is doing right now (nil = none).
    static func running(_ b: BlobBrain) -> VoiceTrick? {
        if case .flipPlay = b.script { return .flip }
        if b.isBestHugging { return .hug }
        if !b.idleState.yielding, let t = trick(for: b.idleState.kind) { return t }
        return nil
    }
    private func runningNow(_ b: BlobBrain) -> VoiceTrick? { Self.running(b) ?? (voiceGoing || clock() < comeUntil ? .come : nil) }
    /// A listen opened while he was coming (the tutorial keeps saying "hold the mic" through a long hold).
    var listeningToCome: Bool { mode.isListening && runningAtOpen == .come }

    // MARK: tick (GameCare.tick)

    func tick(care: GameCare, brain: BlobBrain, sim: SoftBody?, dt: Float) {
        brainRef = brain
        let coming = voiceGoing || clock() < comeUntil
        if coming != comingNow { comingNow = coming }
        if voiceGoing { goAge += dt; if goAge > 15 { voiceGoing = false } }      // a cancelled walk (he was grabbed) never reports back
        if mode.phase == .idle { runningAtOpen = nil }

        // listening pose
        let listening = mode.isListening
        if poseDue, listening {
            poseDue = false
            subjectAtOpen = subjectID
            runningAtOpen = runningNow(subjectBrain(brain))
            brain.blinkRequested = true
            let act = brain.activity
            let free = act == .idle || act == .walking || act == .lookingAround || act == .steppingInPlace || act == .turning
            if let sim, free, runningAtOpen == nil, brain.idleState.kind == nil || brain.idleState.kind == .slump,
               !care.focus.isActive, !care.trayOut, !(care.touchPlay?.holdsBrain ?? false) {
                brain.startTurn(to: brain.faceCameraYaw(), sim: sim)
                faceLocked = true
            }
        } else if poseDue { poseDue = false }
        if listening { brain.restTimer = max(brain.restTimer, 1) }               // no new wander while he listens
        if !listening { faceLocked = false }
        let target: Float = (listening || holdLeft > 0 || nameTurning) ? Self.tiltLift : 0
        let lb = subjectBrain(brain)          // (W2: the listening tilt sits on the Jelly the listen is about)
        if lb !== tiltBrain, lift > 0, let old = tiltBrain { old.attentionPitch = basePitch; lift = 0; nod = 0 }          // (the subject changed mid-listen: the old one is put back)
        tiltBrain = lb
        if lift == 0 && target > 0 { basePitch = lb.attentionPitch }
        if lift != target {
            lift += max(-Self.tiltLift / Self.tiltTime * dt, min(Self.tiltLift / Self.tiltTime * dt, target - lift))
            if abs(lift - target) < 1e-4 { lift = target }
            lb.attentionPitch = (lift == 0 ? basePitch : basePitch + lift) + nod
        }
        // tiny nod on speech bursts: a small extra tilt (body only) eased toward the live level while he listens
        if perkLeft > 0 { perkLeft = max(0, perkLeft - dt) }
        let nodTarget: Float = listening ? Self.nodMax * max(0, min(1, (mode.glowLevel - 0.25) / 0.6)) : (perkLeft > 0 ? Self.nodMax * 1.6 : 0)
        if nod != nodTarget {
            let step = Self.nodMax / 0.12 * dt
            let new = nod + max(-step, min(step, nodTarget - nod))
            lb.attentionPitch += new - nod
            nod = abs(new) < 1e-5 && nodTarget == 0 ? 0 : new
        }

        if let tp = care.touchPlay { tp.pruneHearts(now: CACurrentMediaTime()) }
        flipFeedbackTick(care: care, brain: brain)
        ai.tick(care: care, bob: brain, dt: dt)                    // natural commands: the nap driver, Bob's brain (AI/AIHub.swift)
        // flip haptics (the driver is warm only in focus mode, so roaming is silent): a light tick at take-off, a strong soft thump on landing
        if brain.flipTakeoffs != seenTakeoffs || brain.flipLandings != seenLandings {
            let now = CACurrentMediaTime()
            if brain.flipTakeoffs != seenTakeoffs { care.touchPlay?.haptics.transient(now: now, intensity: 0.35, sharpness: 0.45) }
            if brain.flipLandings != seenLandings { care.touchPlay?.haptics.transient(now: now, intensity: 0.95, sharpness: 0.15) }
            seenTakeoffs = brain.flipTakeoffs; seenLandings = brain.flipLandings
        }
        guard let sim else { return }

        // the name moment: hop now, walk toward the camera, turn, hold attention
        if nameHop {
            hopWait += dt
            if case .hopPlay = brain.script { nameHopSeen = true }
            else if nameHopSeen || hopWait > 1.5 {
                let landed = nameHopSeen
                nameHop = false; nameHopSeen = false; hopWait = 0
                brain.nameHopDone()
                if landed {
                    brain.blinkRequested = true                  // the happy blink at landing
                    if walkAfterHop { walkAfterHop = false; nameWalking = true; if !walkToward(brain, sim: sim) { nameWalking = false; beginHold(brain, sim: sim) } }
                }
                walkAfterHop = false
            }
        }
        // follow-ups of a voice hop / a voice walk
        if pendingHop {
            if case .none = brain.script, brain.idleState.kind == nil, brain.activity != .touched {
                pendingHop = false; hopWait = 0
                brain.startHopPlay(sim: sim, distance: 0.0001)
                hopStarted = true
            } else {
                hopWait += dt
                if Self.running(brain) == nil { brain.interruptScript = true }       // feedback never cuts a flip / a trick being taught: the hop waits (or is dropped)
                brain.restTimer = max(brain.restTimer, 1)
                if hopWait > 2 { pendingHop = false; hopWait = 0; walkAfterHop = false }
            }
        } else if hopStarted, !nameHop, case .none = brain.script {
            hopStarted = false
            if walkAfterHop { walkAfterHop = false; walkToward(brain, sim: sim) }
        }
        if turnDue {
            turnDue = false
            if voiceGoing {
                voiceGoing = false
                if !care.focus.isActive {
                    if nameWalking { nameWalking = false; beginHold(brain, sim: sim) }
                    else { brain.startTurn(to: brain.faceCameraYaw(), sim: sim) }
                }
            }
        }
        if nameTurning, case .none = brain.script, brain.activity != .turning { nameTurning = false; holdLeft = Self.nameHold }
        if holdLeft > 0 {
            // attention: no wander, no idle behaviour, eyes (the whole body) on the camera
            holdLeft -= dt
            brain.restTimer = max(brain.restTimer, 1)
            brain.idleState.cooldown = max(brain.idleState.cooldown, 3)
            if care.focus.isActive || brain.activity == .touched { holdLeft = 0 }
        }

        // one reaction at a time, once the hold is over
        if !listening, !queue.isEmpty { let q = queue.removeFirst(); run(q.r, kind: q.kind, ids: q.ids, target: q.target, care: care, brain: brain) }
        else if !listening, !ai.commandQueue.isEmpty { execute(ai.commandQueue.removeFirst(), care: care, brain: brain) }
    }

    // MARK: flip

    private func flipFeedbackTick(care: GameCare, brain: BlobBrain) {
        if brain.flipFaceplants != seenFaceplants {
            seenFaceplants = brain.flipFaceplants
            if care.focus.isActive { care.touchPlay?.haptics.transient(now: CACurrentMediaTime(), intensity: 0.9, sharpness: 0.05) }     // dull thud
            else { UIImpactFeedbackGenerator(style: .heavy).impactOccurred(intensity: 0.8) }
        }
    }

    /// Does this flip faceplant? A queued reliability miss always does; while the word is not learned about 1 in 3, never the first try, never twice running.
    func rollFlipFail() -> Bool {
        let fail: Bool
        if flipFailQueued { fail = true }
        else if (lastBook ?? training).isLearned(.flip) { fail = false }
        else { fail = flipTries > 0 && !lastFlipFailed && flipRoll() < Self.flipFailChance }
        flipFailQueued = false
        flipTries += 1; lastFlipFailed = fail
        return fail
    }

    /// `GameCare` reports a finished `.goTo`: ours turns him to the camera.
    func goFinished() { if voiceGoing { turnDue = true } }

    /// Starts the walk toward the camera; false = he is already (nearly) at the front, nothing to walk.
    @discardableResult
    private func walkToward(_ brain: BlobBrain, sim: SoftBody) -> Bool {
        let here = GameCare.floorPos(brain, sim)
        let d = brain.cameraPosXZ - here
        let len = simd_length(d)
        guard len > 0.01 else { return false }
        var goal = here + d / len * Self.nameWalk
        goal.y = min(goal.y, GameCamera.callSpot.y + 0.4)            // never off the front of the floor
        guard simd_length(goal - here) > 0.3 else { return false }
        startWalk(to: goal, brain)
        return true
    }
    /// The stepped turn to the camera; the hold of attention starts when it is over.
    private func beginHold(_ brain: BlobBrain, sim: SoftBody) {
        brain.startTurn(to: brain.faceCameraYaw(), sim: sim)
        nameTurning = true
    }
    private func startWalk(to goal: SIMD2<Float>, _ brain: BlobBrain) {
        voiceGoing = true; goAge = 0; turnDue = false
        brain.requestNow(.goTo(goal))
    }

    // MARK: reactions

    private func run(_ r: VoiceReaction, kind: VoiceFeedback.Kind?, ids: [Int] = [], target: VoiceTarget = .selected, care: GameCare, brain: BlobBrain) {
        if UserDefaults.standard.bool(forKey: "VoiceLog") { NSLog("VOICELOG reaction=%@ mood=%@ ids=%@", String(describing: r), String(describing: care.needs.mood), ids.description) }   // capture aid
        if care.trayOut, r != .acknowledged { return }               // a meal owns him (the "I heard you" blink for the meal he was just asked for still shows)
        if r == .social(.goodnight), care.raceBusy { return }        // no bedtime during a race trip (or the roll up before it)
        let focused = care.focus.isActive
        if focused, care.focus.phase == .approaching { return }
        if r == .social(.goodnight) {            // a group command like come-here-everyone: every awake Jelly (or the one meant) goes to bed
            emitFeedback(r, override: kind)
            let meant: [Int]
            switch target {
            case .everyone: meant = presentIDs
            case .jelly(let id): meant = [id]
            case .jellies(let named): meant = named
            case .selected: meant = focused ? [care.targetJelly] : presentIDs          // (a plain "goodnight" is everyone; a highlight is not a target)
            }
            goodnightLog.append(meant); if goodnightLog.count > 20 { goodnightLog.removeFirst() }
            care.registerBedtime(meant)          // retried by the night-rest book until each one lies down
            if let f = onGoodnight { f(meant) } else { brain.commandedGoodnight = true }
            return
        }
        if r == .social(.wakeUp) {          // one by name wakes only him; everyone (or a plain "wake up") wakes all
            emitFeedback(r, override: kind)
            let meant: [Int]
            switch target {
            case .everyone: meant = presentIDs
            case .jelly(let id): meant = [id]
            case .jellies(let named): meant = named
            case .selected: meant = focused ? [care.targetJelly] : presentIDs
            }
            if Set(meant) == Set(presentIDs) { care.wakeAll() } else { for id in meant { care.wakeSleeper(id) } }
            return
        }
        if case .perform = r {          // the relationship: a trick (or "come here") obeyed on a voice command counts for each Jelmiko meant (a flop `.wrongTrick` does not)
            let comesToCloseUp = r == .perform(.come) && !focused && onComeHere == nil && care.jellyCount > 1
            let meant: [Int]
            if comesToCloseUp {
                switch target {
                case .jelly(let id): meant = [id]
                case .jellies(let named): meant = named
                case .selected: meant = [care.targetJelly]
                case .everyone: meant = presentIDs
                }
            } else { meant = ids.isEmpty ? [0] : ids }
            care.bondObeyed(meant)
        }
        if r == .perform(.come), !focused, onComeHere == nil, care.jellyCount > 1 {      // come goes to the close-up of the Jelly meant (GameCare+Focus)
            emitFeedback(r, override: kind)
            comeUntil = clock() + Self.comeWindow
            switch target {
            case .jelly(let id): care.comeHere(jelly: id)
            case .jellies(let named): care.comeHere(jellies: named)          // exactly the ones named; the rest keep roaming
            case .selected: care.comeHere(jelly: nil)                 // = care.targetJelly
            case .everyone: care.comeHereEveryone()
            }
            if Self.logging { NSLog("VOICELOG come target=%@ closeUpOn=%@", String(describing: target), care.focusGroup.ids.description) }          // capture aid
            return
        }
        if ids.count == 1, ids[0] != 0, runSubject(r, id: ids[0], kind: kind, care: care) { return }          // (W2: a trick, a lesson step or a shrug for a Jelly other than slot 0)
        let others = ids.filter { $0 != 0 }
        if !others.isEmpty { onRemote?(r, others) }
        if !ids.isEmpty, !ids.contains(0) { emitFeedback(r, override: kind); return }      // only other Jellies were meant: Bob does nothing
        currentIDs = ids.isEmpty ? [0] : ids
        let trickRunning = Self.running(brain) != nil
        emitFeedback(r, override: kind)
        switch r {
        case .perform(let t), .wrongTrick(_, let t):
            doTrick(t, care: care, brain: brain, focused: focused)
        case .acknowledged:
            brain.blinkRequested = true; perkLeft = 0.6                // he heard and is on it: a blink and the small ear-perk tilt
        case .nicknameStep:
            brain.blinkRequested = true                              // a nod: he noticed (plus the small ear-perk tilt, see `perkLeft`)
        case .puzzled, .ignore, .dontKnow:
            if !trickRunning { brain.commandedIdle = .look }         // the tilt / shrug: look away briefly and back
        case .grumpyIgnore:
            if !trickRunning { brain.commandedIdle = .slump }
            care.showNeedBubble()
        case .nameHeard, .nicknameLearned:
            if brain.isSleeping { break }          // a sleeper rolling up groggy takes no name hop
            nameHop = true; nameHopSeen = false; hopWait = 0; walkAfterHop = !focused
            brain.commandedNameHop = true
        case .social(let s):
            doSocial(s, care: care, brain: brain, focused: focused, trickRunning: trickRunning)
        }
    }

    /// Stops what he is doing: walks, runs, hops and idle moves end (a flip in the air is allowed to land first), pending follow-ups are dropped.
    func stopNow(brain: BlobBrain) {
        voiceGoing = false; pendingHop = false; walkAfterHop = false; hopWait = 0; comeUntil = 0
        nameHop = false; nameTurning = false; nameWalking = false; holdLeft = 0
        guard Self.running(brain) != .flip, Self.running(brain) != .superSpring, Self.running(brain) != .corkscrew, Self.running(brain) != .backBounce, Self.running(brain) != .headstand else { return }          // (a flip, a spring or a corkscrew in the air lands first; on his back / his head he gets up by himself)
        brain.interruptScript = true
        brain.commandedIdle = nil
        if brain.idleState.kind != nil, !brain.idleState.yielding { brain.idleState.yielding = true; brain.idleState.yieldT = 0 }
    }

    private func doSocial(_ s: VoiceSocial, care: GameCare, brain: BlobBrain, focused: Bool, trickRunning: Bool) {
        switch s {
        case .stop:
            stopNow(brain: brain)
            brain.stop()                                             // and any social he is in ends
        case .stopFighting:
            stopNow(brain: brain)
            onStopFighting?(currentIDs)                              // phase C: stop any interaction and step the Jellies apart
            if Self.running(brain) == nil { brain.commandedIdle = .look }      // alone he is just sheepish: a look away and back
        case .praise:
            care.needs.gain(.attention, VoiceTuning.praiseAttention)  // a small attention boost
            care.touchPlay?.spawnHeart(now: CACurrentMediaTime())
            brain.blinkRequested = true
            if !focused { pendingHop = true; hopWait = 0; walkAfterHop = false }     // the happy hop
        case .scold:
            if !trickRunning { brain.commandedIdle = .slump }        // the droop
        case .play:
            care.touchPlay?.spawnHeart(now: CACurrentMediaTime())
            if !focused { pendingHop = true; hopWait = 0; walkAfterHop = false }
        case .wave:
            if !trickRunning { brain.requestNow(.wave) }             // the existing wave: turn to the camera, wave
        case .goodnight, .wakeUp:
            break                                                    // (handled before: a group command)
        }
    }

    private func doTrick(_ t: VoiceTrick, care: GameCare, brain: BlobBrain, focused: Bool) {
        switch t {
        case .come:
            comeUntil = clock() + Self.comeWindow
            if focused { pendingHop = true; hopWait = 0; walkAfterHop = false; return }       // already in the close-up: a happy hop
            if let f = onComeHere { f(currentIDs) }                  // phase B: every Jelly in the list comes, the close-up frames them all
            else { care.comeHere(jelly: currentIDs.first ?? 0) }             // the same call as tapping him: he walks to the front, then the camera zooms into cuddle mode
                                                 // (a grumpy Bob comes too: his grumpy walk is already slow and small, and the close-up petting cheers him up)
        case .run where focused:
            pendingHop = true; hopWait = 0; walkAfterHop = false      // a run would carry him off the focus spot
        case .hug:
            care.startBond(brain: brain)
        case .flip:
            brain.flipCompact = focused
            brain.commandedFlipFail = rollFlipFail()
            brain.commandedFlip = true
        case .superSpring, .corkscrew, .moonwalk:
            brain.flipCompact = focused          // (a lower jump in the close-up; the moonwalk's short version)
            brain.commandedIdle = Self.idleKind(for: t)
        default:
            brain.commandedIdle = Self.idleKind(for: t)
        }
        brain.commandedDizzyEnd = t == .dizzySpin
    }
}
