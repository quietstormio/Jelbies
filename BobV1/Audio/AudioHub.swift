//
//  AudioHub.swift
//  The game's sound: music (director-driven playlist, crossfades, gaps, play layer), the room ambience bed and the effects.
//
//  AUDIO SESSION OWNER: this hub. Its base category is `.ambient` (respects the silent switch, mixes with other apps' audio). The voice mic
//  (Voice/SpeechInput.swift) still needs `.playAndRecord`; it switches the category while its engine runs and tells the hub through
//  `micSessionBegan()` / `micSessionEnded()`. While the mic's session is up the hub never touches the category; when it ends the hub puts
//  `.ambient` back (instead of the old `setActive(false)`). While Bob LISTENS (voice.mode onOpen/onClose -> `micListening`) music, ambience and
//  effects duck to silence (DuckState) and come back after a short settle, so the speaker cannot leak into dictation.
//  EARS (Audio/EarsListener.swift) is the third session user: while it is on the category is `.playAndRecord` + mixWithOthers (`earsSession`,
//  the hub keeps off the category), it pauses for the voice mic (`micSessionBegan` -> `Ears.voicePause`, `micSessionEnded` -> resume), every
//  effect the hub fires is noted (`Ears.noteAppSound`: the app's own boops must not read as claps), the speaker music level is reported each
//  tick (the detector's app-music exclusion), and while the Jellies dance to someone else's music the app's own music ducks (`earsDancing`),
//  which breaks the speaker -> mic feedback loop.
//
//  Everything is AVAudioPlayer based (music/ambience stream, effects are tiny pooled players, per-effect rate limits, no immediate variant
//  repeat, optional pan by the Jelly's screen x). Muted (`-Mute 1`, or the XCTest host) the hub creates nothing and every call returns at once.
//

import Foundation
import AVFoundation
import Observation
import QuartzCore
import UIKit

@MainActor
@Observable
final class AudioHub {
    static let shared = AudioHub()

    var settings: AudioSettings { didSet { if settings != oldValue { settings.save(to: defaults); if settings.musicOn != oldValue.musicOn { reapplySession() }; applyLevels(); refreshNowPlaying() } } }
    /// The sound panel's now-playing row (observed; assigned only when it changes).
    private(set) var nowPlaying = NowPlaying.initial
    /// `-Mute 1` or running under XCTest: no session, no players.
    private(set) var muted: Bool

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var duck = DuckState()
    @ObservationIgnored private var director: MusicDirector
    @ObservationIgnored private var input = MusicInput()
    @ObservationIgnored private var picker = VariantPicker()
    @ObservationIgnored private var started = false
    @ObservationIgnored private var active = true                // foreground
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var lastTick = CACurrentMediaTime()
    @ObservationIgnored private var micSession = false
    @ObservationIgnored private var verifyTask: Task<Void, Never>?
    /// 0...1 multiplier on all game music + ambience: 0 at a return from the background / an interruption, then rises over `resumeFadeSeconds` (no pop-in).
    @ObservationIgnored private var resumeFade: Float = 1
    static let resumeFadeSeconds: Float = 1.5
    /// Catches music that should be audible but is not (a failed reactivation, a dropped interruption-ended, a route change under the players).
    @ObservationIgnored private var watchdog = MusicWatchdog()
    /// The home room's ambience bed in the café: slews to 0 there and back to 1 elsewhere (a step is a pop). Derived from the director's scene only, so it cannot stick.
    @ObservationIgnored private var homeAmbience: Float = 1
    @ObservationIgnored private var earsSession = false
    /// Another app (Music, Spotify, a podcast) is playing: the game's music + ambience stay silent, effects mix on top. The saved setting is untouched.
    @ObservationIgnored private(set) var otherAudioPlaying = false
    @ObservationIgnored private var danceGain: Float = 1
    @ObservationIgnored private var danceTarget: Float = 1
    // weather (the storm's sounds): the rain bed, and the music dip at a thunder
    @ObservationIgnored private var rainPlayer: AVAudioPlayer?
    @ObservationIgnored private var rainLevel: Float = 0
    @ObservationIgnored private var stormDuck: Float = 1
    @ObservationIgnored private var stormDuckLow: Float = 1
    @ObservationIgnored private var stormDuckClock: Double = 0
    /// How loud the app's own music is on the speaker right now (0...1; the ear's music exclusion reads it).
    @ObservationIgnored private(set) var speakerMusicLevel: Float = 0
    // music
    private struct Deck { var player: AVAudioPlayer; var fader = Fader(); var track: MusicTrack }
    @ObservationIgnored private var decks: [Deck] = []
    @ObservationIgnored private var scene: SceneMusicEngine?
    /// What the screens want: the race / drill (from the stage) wins over the town / shop (from the game screen).
    @ObservationIgnored private var raceScene: MusicScene = .none
    @ObservationIgnored private var townScene: MusicScene = .none
    @ObservationIgnored private var jingle: AVAudioPlayer?
    @ObservationIgnored private var layer: (player: AVAudioPlayer, fader: Fader)?
    @ObservationIgnored private var ambDay: (player: AVAudioPlayer, fader: Fader)?
    @ObservationIgnored private var ambEve: (player: AVAudioPlayer, fader: Fader)?
    @ObservationIgnored private var lengths: [MusicTrack: Double] = [:]
    /// The main music's level, slewed between the director's targets (mode changes ramp; the play-layer duck falls in 1 s and lifts in ~3 s).
    @ObservationIgnored private var mainSlew = MainGainSlew()
    // effects
    @ObservationIgnored private var pool: [String: [AVAudioPlayer]] = [:]
    @ObservationIgnored private var variantCount: [String: Int] = [:]
    @ObservationIgnored private var lastPlay: [String: Double] = [:]
    @ObservationIgnored private var lastFoot: [Double] = [0, 0, 0]
    @ObservationIgnored private var snores = SnoreScheduler()
    @ObservationIgnored private var sleepSounds = SleepSoundScheduler()
    @ObservationIgnored private var murmurs = SleepMurmurScheduler()
    /// Called for the Jelly that snores now (the sleep z's ride it).
    @ObservationIgnored var onSnore: ((Int) -> Void)?
    /// The silence filler spoke for this slot (the brain opens its mouth a moment): AmbientVoice.swift.
    @ObservationIgnored var onAmbient: ((Int) -> Void)?
    /// The stage says the room is the HOME room right now (no trip, no bath); gates the ambient voice and the movement-sound boost.
    @ObservationIgnored var atHome = false
    @ObservationIgnored private var ambientSched = AmbientVoiceScheduler()
    /// Seconds since this slot last voiced anything (chirp / babble, a context voice, an emote voice).
    func secondsSinceVoice(slot: Int) -> Double {
        let i = min(max(slot, 0), 2)
        return Self.clock() - max(lastVoice[i], lastContextVoice[i], lastEmoteVoice[i])
    }
    @ObservationIgnored private var lastVoice: [Double] = [0, 0, 0]
    /// When each Jelbie's own emote voice (hic, woozy) last played: his ambient chirp / babble waits `emoteVoiceHush` s after it (a nice balance: they do not speak too much).
    @ObservationIgnored private var lastEmoteVoice: [Double] = [-100, -100, -100]
    static let emoteVoiceHush: Double = 6
    @ObservationIgnored private var lastMood: [Int: BlobMood] = [:]
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    /// The most recent music events (tests / the debug log).
    @ObservationIgnored private(set) var eventLog: [MusicEvent] = []

    init(defaults: UserDefaults = .standard, muted: Bool? = nil) {
        self.defaults = defaults
        let d = defaults
        self.muted = muted ?? (d.integer(forKey: "Mute") != 0 || ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil)
        settings = AudioSettings(defaults: d)
        director = MusicDirector()
        director.length = { [unowned self] t in self.trackLength(t) }
        director.keepSongAtBedtime = !(DevArgs.enabled && UserDefaults.standard.bool(forKey: "NightSongOld"))
        refreshNowPlaying()
    }
    nonisolated deinit {}


    // MARK: AudioLog diagnostic (silent unless `-AudioLog 1`; the default is read once)
    static let audioLog = UserDefaults.standard.bool(forKey: "AudioLog")
    /// Always on, few lines (session set, a track asked for, interruption / route / media reset): the phone's console shows the live session and the levels that decide audibility.
    /// `outputVolume` 0 + category `ambient` is the silent switch or the volume down; `playAndRecord` ignores the switch.
    private func slog(_ what: String) {
        if flightHeld { return }          // (`-MicVariant inFlight`: no session reads while a switch is in flight)
        let s = AVAudioSession.sharedInstance()
        JLog.audio("\(what) | cat=\(s.category.rawValue) opts=\(s.categoryOptions.rawValue) vol=\(String(format: "%.2f", s.outputVolume)) other=\(s.isOtherAudioPlaying) mic=\(micSession) ears=\(earsSession) scene=\(director.scene) active=\(active)")
        NSLog("[audio] %@ | category=%@ options=%lu outputVolume=%.2f otherAudio=%d silenceHint=%d | musicOn=%d musicVol=%.2f level=%.3f duck=%.2f danceGain=%.2f stormDuck=%.2f resumeFade=%.2f muted=%d started=%d active=%d mic=%d ears=%d scene=%@",
              what, s.category.rawValue, s.categoryOptions.rawValue, s.outputVolume, s.isOtherAudioPlaying, s.secondaryAudioShouldBeSilencedHint,
              settings.musicOn, settings.musicVolume, musicLevelNow, duck.gain, danceGain, stormDuck, resumeFade, muted, started, active, micSession, earsSession, String(describing: director.scene))
    }
    @ObservationIgnored private var diagCounts: [String: Int] = [:]
    @ObservationIgnored private var diagLastState = -100.0
    /// Logs one request and, when it was dropped, the guard that dropped it (`why` nil = it got past every guard).
    /// Tests: every request with the guard that dropped it (nil = PLAYED), independent of -AudioLog.
    nonisolated(unsafe) static var dropTap: ((String, String?) -> Void)?
    private func diag(_ what: String, _ jelly: Int?, _ why: String?, v: Float? = nil) {
        Self.dropTap?(what, why)
        guard Self.audioLog else { return }
        diagCounts["\(what) \(why ?? "PLAYED")", default: 0] += 1
        NSLog("[audio] req %@ slot %@ -> %@", what, jelly.map(String.init) ?? "-", why ?? ("PLAYED" + (v.map { String(format: " v=%.2f", $0) } ?? "")))
        stateLine()
    }
    /// At most once a second: the gates' state and the running per-reason counts.
    private func stateLine() {
        guard Self.audioLog else { return }
        let t = CACurrentMediaTime()
        guard t - diagLastState >= 1 else { return }
        diagLastState = t
        let counts = diagCounts.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: "; ")
        NSLog("[audio] state muted=%d started=%d active=%d sfxLevel=%.2f duck=%.2f level=%.3f musicOn=%d deckPlaying=%d scene=%@ race=%@ counts{%@}", muted, started, active, settings.sfxLevel, duck.gain, settings.sfxLevel * duck.gain, settings.musicOn, deckPlaying, String(describing: director.scene), String(describing: raceScene), counts)
    }
    @ObservationIgnored private var diagLastMusic = -100.0
    /// `-AudioLog 1`: every music play, every mode change (kept = the song ran on) and, once a second, the real deck position / volume.
    private func musicDiag(_ ev: [MusicEvent], from old: MusicMode, bedtime: Bool, napping: Bool) {
        guard Self.audioLog else { return }
        var played = false
        for e in ev {
            if case .playTrack(let t, let fade) = e {
                played = true
                NSLog("[audio] music play %@ fade %.2f mode=%@", t.rawValue, fade, String(describing: director.mode))
            }
        }
        if director.mode != old {
            NSLog("[audio] music mode %@ -> %@ track=%@ pos=%.1f kept=%d bedtime=%d", String(describing: old), String(describing: director.mode),
                  director.current?.rawValue ?? "gap", director.elapsed, played ? 0 : 1, bedtime ? 1 : 0)
        }
        let t = CACurrentMediaTime()
        guard t - diagLastMusic >= 1 else { return }
        diagLastMusic = t
        let deck = director.current.flatMap { cur in decks.last(where: { $0.track == cur }) }
        NSLog("[audio] music now mode=%@ track=%@ pos=%.1f vol=%.3f decks=%d gain=%.2f bedtime=%d napping=%d", String(describing: director.mode),
              director.current?.rawValue ?? "gap", deck?.player.currentTime ?? director.elapsed, Double(deck?.player.volume ?? 0), decks.count,
              mainSlew.gain, bedtime ? 1 : 0, napping ? 1 : 0)
    }
    /// The first of the shared gates that blocks an effect (muted / not started / background / level), or nil.
    private func gateWhy() -> String? {
        if muted { return "muted" }
        if !started { return "!started" }
        if !active { return "!active" }
        if effectsHeld { return "welcome-back cover" }
        let level = settings.sfxLevel * duck.gain
        if level <= 0.01 { return String(format: "level=%.3f sfxLevel=%.2f duck=%.2f", level, settings.sfxLevel, duck.gain) }
        return nil
    }

    // MARK: lifecycle

    /// Start the session, the music and the 30 Hz mixer. Call once when the game screen appears.
    func start() {
        guard !muted, !started else { return }
        started = true
        setUpSession()
        ambDay = loopPlayer("day_room"); ambEve = loopPlayer("evening_room")
        ambDay?.player.play(); ambEve?.player.play()
        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] n in
            let type = (n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init)
            let shouldResume = ((n.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt).map { AVAudioSession.InterruptionOptions(rawValue: $0).contains(.shouldResume) }) ?? false
            Task { @MainActor in
                self?.slog("interruption \(type.map { $0 == .began ? "began" : "ended shouldResume=\(shouldResume)" } ?? "?")")
                if type == .began { self?.interruptedSince = CACurrentMediaTime() }
                // show-perfect-r1: an interruption that ends is ALWAYS resumed, shouldResume or not (the game's music mixes with everything: it never waits for the system's say-so); the guard then judges the voice
                if type == .ended { self?.interruptedSince = nil; self?.refreshOtherAudio(); self?.resumeAfterInterruption(verify: true); self?.guardNudge() }
            }
        })
        observers.append(nc.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] n in
            PerfMeter.span("route.observer") {
            let why = (n.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt) ?? 99
            if MicSessionTuning.quietRoute {          // `-MicVariant quietRoute`: no session reads, no log on main; only the two nudges
                Task { @MainActor in self?.watchdog.nudge(); self?.guardNudge() }
                return
            }
            let out = AVAudioSession.sharedInstance().currentRoute.outputs.map(\.portType.rawValue).joined(separator: ",")
            Task { @MainActor in PerfMeter.span("route.task") { self?.slog("route change reason=\(why) outputs=\(out)"); self?.watchdog.nudge(); self?.guardNudge() } }
            }          // a headphone / Bluetooth change can stop the players without a notification: re-check soon
        })
        observers.append(nc.addObserver(forName: AVAudioSession.silenceSecondaryAudioHintNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.slog("silenceSecondaryAudioHint"); self?.refreshOtherAudio(); self?.watchdog.nudge() }
        })
        observers.append(nc.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.handleMediaServicesReset() }
        })
        lastTick = CACurrentMediaTime()
        let t = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in Task { @MainActor in PerfMeter.span("audio.tick") { self?.tick() } } }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        // The effect pool is built off the main thread and only after the first frames (350 AVAudioPlayers were created + prepared inside onAppear, the
        // Continue path). A sound asked for before it lands is created on demand by `fire`, exactly as after the foreground rebuild.
        preloadTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard let self, !Task.isCancelled else { return }
            self.preloadEffects()
        }
        observers.append(nc.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.relieveMemory() }
        })
    }

    @ObservationIgnored private var preloadTask: Task<Void, Never>?

    /// A system memory warning: drop the idle prepared effect players (they are rebuilt on demand) and the scene engine's stopping / surplus voices.
    private func relieveMemory() {
        // (a player handed to the play queue that has not started yet is not `isPlaying`: dropping it lost its sound, so queued players stay too)
        for (k, ps) in pool { let busy = ps.filter { queuedPlayers.contains(ObjectIdentifier($0)) || $0.isPlaying }; if busy.isEmpty { pool[k] = nil } else { pool[k] = busy } }
        scene?.trim()
    }

    /// `offMain`: the mic just let go of the session (every release). The category switch + reactivation are synchronous IPC to mediaserverd and
    /// stalled the main thread (the game loop) for a visible hitch on every mic release, so that path runs them on `AudioSessionQueue` (ordered
    /// before the next mic activation, which uses the same queue) and only the result comes back to the main actor.
    private func setUpSession(offMain: Bool = false, trace: PressTrace? = nil, micRelease: Bool = false) {
        guard !micSession, !earsSession else { return }
        refreshOtherAudio()
        let plan = SessionPolicy.plan(musicOn: settings.musicOn, otherAudioPlaying: otherAudioPlaying, micActive: false)
        if offMain {
            sessionRetry?.cancel()
            let gen = PutBackGate.shared.enqueue()
            // `-MicVariant inFlight`: the mic's put-back is a switch in flight too (set here, before the queue hop; ended inside the queue block on every path)
            let flight: Int? = (micRelease && MicSessionTuning.inFlight) ? SessionFlight.shared.begin() : nil
            sessionRetry = Task { @MainActor [weak self] in
                let ok: Bool = await withCheckedContinuation { c in
                    AudioSessionQueue.shared.async {
                        defer { if let flight { SessionFlight.shared.end(flight) } }
                        // a mic press that came in before this ran voids it: no `.ambient` bounce in front of the next `.playAndRecord`
                        guard PutBackGate.shared.shouldRun(gen) else { trace?.putBackOutcome = "voided"; trace?.mark(.putBack); c.resume(returning: true); return }
                        let ok = Self.applySession(plan)
                        trace?.putBackOutcome = ok ? "ran" : "failed"; trace?.mark(.putBack)
                        c.resume(returning: ok)
                    }
                }
                guard let self, !Task.isCancelled else { return }
                if ok { self.sessionRetry = nil; self.finishPendingResume(); return }
                await self.sessionRetryLoop()
            }
            return
        }
        let s = AVAudioSession.sharedInstance()
        try? s.setCategory(plan.category, mode: .default, options: plan.options)
        defer { slog("session set (main)") }
        do { try s.setActive(true); sessionRetry?.cancel(); sessionRetry = nil }
        catch {
            // right after a return from another app the other app can still hold the session: the old `try?` dropped the failure and the players then ran on a
            // half-reactivated session (quiet / silent until something else poked it). Retry a few times, 0.25 s apart.
            sessionRetry?.cancel()
            sessionRetry = Task { @MainActor [weak self] in await self?.sessionRetryLoop() }
        }
    }

    /// The category + activation (any thread; the off-main path runs it on `AudioSessionQueue`). The category is only set when it differs.
    nonisolated private static func applySession(_ plan: SessionPlan) -> Bool {
        let s = AVAudioSession.sharedInstance()
        if s.category != plan.category || s.categoryOptions != plan.options { try? s.setCategory(plan.category, mode: .default, options: plan.options) }
        let ok = (try? s.setActive(true)) != nil
        NSLog("[audio] session set (off-main) category=%@ options=%lu active=%d outputVolume=%.2f", s.category.rawValue, s.categoryOptions.rawValue, ok, s.outputVolume)
        return ok
    }

    private func sessionRetryLoop() async {
        for _ in 0..<8 {
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }          // replaced / cancelled: whoever replaced it owns `sessionRetry` and the pending resume
            guard started, active, !micSession, !earsSession else { sessionRetry = nil; pendingResume = false; return }
            let s = AVAudioSession.sharedInstance()
            let plan = SessionPolicy.plan(musicOn: settings.musicOn, otherAudioPlaying: otherAudioPlaying, micActive: false)
            try? s.setCategory(plan.category, mode: .default, options: plan.options)
            if (try? s.setActive(true)) != nil { playAll(); scene?.resume(); sessionRetry = nil; finishPendingResume(played: true); return }
        }
        // out of retries: the players are still started (best effort, as before) so a later watchdog pass can judge them
        sessionRetry = nil
        playAll(); scene?.resume(); finishPendingResume(played: true)
    }

    private func playAll() {
        rebuildAfterMediaReset()          // (only after a media services reset: the session is back, the players are made again before they are started)
        for d in decks { d.player.play() }
        layer?.player.play(); ambDay?.player.play(); ambEve?.player.play()
        resumeLoops()
    }

    // MARK: media services reset (the system's audio server restarted: every AVAudioPlayer made before it is dead)

    /// The reset notification arrives several times in a few milliseconds and the players must not be made while the server is still down (creating them there measured
    /// 232 ms on the main thread): it only sets `mediaResetPending`; the ONE rebuild runs in `playAll`, i.e. once the session is back, just before the players are started again.
    /// A reset that arrives in the background waits for the next return to the foreground (which starts the players through the same path).
    @ObservationIgnored private var mediaResetPending = false
    @ObservationIgnored private(set) var mediaResetRebuilds = 0
    @ObservationIgnored private(set) var mediaResetPasses = 0          // (resume passes the notifications led to: a burst is one)
    /// Bumped by the rebuild: an effect player that was being made on the play queue before it never joins the new pool.
    @ObservationIgnored private var poolGeneration = 0
    /// The notification: the first one acts at once, exactly as before (scene engine, resume pass); the others of the burst (the phone logged three in 40 ms) only count, and
    /// 0.15 s later ONE more pass runs for them. The rebuild waits until that window is over (`rebuildAfterMediaReset`), so it runs once, after the last notification.
    @ObservationIgnored private var mediaResetTask: Task<Void, Never>?
    @ObservationIgnored private var mediaResetExtra = 0
    private func mediaResetPass() {
        mediaResetPasses += 1
        recreateSceneEngine(why: "media services reset"); resumeAfterInterruption(verify: true); guardNudge()
    }
    private func handleMediaServicesReset() {
        slog("media services reset")
        mediaResetPending = true
        if mediaResetTask != nil { mediaResetExtra += 1; return }
        mediaResetTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            guard let self else { return }
            self.mediaResetTask = nil
            if self.mediaResetExtra > 0 { self.mediaResetExtra = 0; self.mediaResetPass() }
            else if self.mediaResetPending, self.started, self.active, !self.pendingResume { self.playAll() }          // (a pass whose players were started inside the window: rebuild now)
        }
        mediaResetPass()          // (after the window is open: a pass that starts the players at once, as on the mic, must not rebuild before the rest of the burst)
    }
    private func rebuildAfterMediaReset() {
        guard mediaResetPending, mediaResetTask == nil else { return }
        mediaResetPending = false
        mediaResetRebuilds += 1
        poolGeneration += 1
        let t0 = CACurrentMediaTime()
        // effects: the dead pooled players and their bookkeeping (the next `fire` of each effect makes a fresh one)
        pool.removeAll(); creating.removeAll(); queuedPlayers.removeAll()
        // music decks whose player is dead (made before the reset: not playing); the director starts the next track on a new player (`ensureMusic`)
        decks.removeAll { !$0.player.isPlaying }          // (a deck started after the notification is alive and plays: it stays)
        // the two room ambience beds and the play layer come back as new players at the same fader levels
        ambDay = rebuiltLoop("day_room", like: ambDay)
        ambEve = rebuiltLoop("evening_room", like: ambEve)
        if let l = layer, l.fader.level > 0.0001 || l.fader.target > 0 { layer = rebuiltLoop("lofi_play", like: l) } else { layer = nil }          // (an idle layer is made again by its next `.layerOn`)
        // one-shots: made on demand by their own code
        cancelPendingJingle(); jingle = nil; sting = nil; clips.removeAll()
        rainPlayer = nil          // `stormBed` makes it again at the next step that wants rain
        // loops: nothing else would make these again while their scene is still running, so a wanted one is made now
        if scrubPlayer != nil { scrubPlayer = nil; installScrubPlayer(); if scrubWanted, let p = scrubPlayer { startScrub(p) } }
        beachPlayer = nil; if beachWant { beachAmbience(true) }
        crowdPlayers = []; crowdFade = -1; if crowdWant { raceCrowd(true) }
        JLog.audio("media reset rebuild #\(mediaResetRebuilds): \(String(format: "%.0f", (CACurrentMediaTime() - t0) * 1000)) ms")
    }
    private func rebuiltLoop(_ name: String, like old: (player: AVAudioPlayer, fader: Fader)?) -> (player: AVAudioPlayer, fader: Fader)? {
        guard let old, let n = loopPlayer(name) else { return nil }
        return (n.player, old.fader)
    }

    /// A resume that is waiting for the off-main session setup: the ensure-music pass (and the 0.5 s re-check when asked) runs once the players have been started.
    @ObservationIgnored private var pendingResume = false
    @ObservationIgnored private var pendingVerify = false
    private func finishPendingResume(played: Bool = false) {
        guard pendingResume else { return }
        pendingResume = false
        let verify = pendingVerify; pendingVerify = false
        guard started, active else { return }
        if !played { playAll(); scene?.resume() }
        finishResume(verify: verify)
    }
    private func finishResume(verify: Bool) {
        ensureMusic(delay: false)
        if verify { verifyTask?.cancel(); verifyTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            if !Task.isCancelled { self?.ensureMusic(delay: true) }
        } }
    }
    /// Test hook: waits for an in-flight session setup / retry (and the resume behind it).
    func _settleResume() async { await sessionRetry?.value }
    var _sessionRetryInFlight: Bool { sessionRetry != nil }
    func _setSessionRetryForTest(_ t: Task<Void, Never>?) { sessionRetry = t }
    func _resumeForTest(verify: Bool = false, fadeIn: Bool = true) { resumeAfterInterruption(verify: verify, fadeIn: fadeIn) }
    var _pendingResume: Bool { pendingResume }
    /// Welcome-back cover: effects stay silent until it begins to fade (`holdEffects`). `resumeReady`: the session is active again, no reactivation retry is pending and the music fade-in has started.
    @ObservationIgnored private var effectsHeld = false
    func holdEffects(_ on: Bool) { effectsHeld = on }
    var resumeReady: Bool { !started || muted || (active && sessionRetry == nil && resumeFade > 0.05) }
    @ObservationIgnored private var sessionRetry: Task<Void, Never>?
    @ObservationIgnored private var settleTask: Task<Void, Never>?

    /// The music setting flipped: re-apply the (mixing) category live.
    private func reapplySession() { if started { setUpSession() } }

    /// Reads whether another app is making sound (and the system's silence hint) and re-levels the game's music.
    private func refreshOtherAudio() {
        PerfMeter.span("audio.refreshOther") {
        guard !muted, !flightHeld else { return }
        let s = AVAudioSession.sharedInstance()
        let now = s.isOtherAudioPlaying || s.secondaryAudioShouldBeSilencedHint
        if now != otherAudioPlaying { otherAudioPlaying = now; applyLevels(); refreshNowPlaying() }
        }
    }

    /// Music level the game really uses: the setting, silenced while someone else's audio plays.
    private var musicLevelNow: Float { SessionPolicy.gameMusicAllowed(musicOn: settings.musicOn, otherAudioPlaying: otherAudioPlaying) ? settings.musicVolume : 0 }

    private func resumeAfterInterruption(verify: Bool = false, fadeIn: Bool = true) {
        guard started, active else { return }
        if fadeIn { resumeFade = 0; applyLevels() }          // everything comes back silent, then rises (resume-from-background fades in)
        if micSession || earsSession {                       // no session switch to wait for: resume at once, as before
            playAll(); scene?.resume(); finishResume(verify: verify)
            return
        }
        // The category switch + reactivation are blocking IPC: they run on `AudioSessionQueue`, and the players / scene engine start on the main actor
        // when that succeeds (or the retry loop gets through). A retry already in flight owns the session: just queue this resume behind it.
        pendingResume = true; pendingVerify = pendingVerify || verify
        if sessionRetry == nil { setUpSession(offMain: true) }
    }

    /// The beach and crowd loops come back after a background / interruption when their scene still wants them (they were paused with the session).
    private func resumeLoops() {
        if beachWant, let p = beachPlayer, !p.isPlaying, settings.sfxLevel > 0.01 { p.play() }
        if crowdWant, crowdPlayers.count == 2, !crowdPlayers[crowdCur].isPlaying { crowdPlayers[crowdCur].play(); crowdFade = -1 }
    }

    /// True when a main deck that should be audible is really playing.
    private var deckPlaying: Bool { decks.contains { $0.fader.target > 0 && $0.player.isPlaying } }

    /// After a resume: start the next room track when the director is in a gap or nothing plays (1.5 s fade-in), and bring a scene's music back
    /// if its engine lost it. `delay`: the 0.5 s re-check (also rebuilds a scene whose engine is not running).
    func ensureMusic(delay: Bool) {
        guard started, active else { return }
        perform(director.resumed(deckPlaying: deckPlaying, fade: 1.5))
        if let t = director.sceneTrack, !(scene?.isPlaying(t) ?? false) {
            if scene?.current != t {          // lost (or never started)
                NSLog("[audio] ensureMusic: scene %@ lost, sending sceneOn again (current=%@)", t.rawValue, scene?.current?.rawValue ?? "nil")
                perform([.sceneOn(t, fade: 1.5)])
            }
            else if delay { scene?.recoverIfStalled() }                             // decoded but its node stopped
        }
    }

    /// Test seams.
    /// Tests on a host without audio output (the simulator) must not start an AVAudioEngine: the scene request is logged only.
    @ObservationIgnored var _sceneEngineDisabled = false
    var _decksPlaying: Bool { deckPlaying }
    var _directorScene: MusicScene { director.scene }
    func _forceGap(_ s: Double) { director.forceGap(s) }
    var _inGap: Bool { director.gapLeft != nil }
    var _micSession: Bool { micSession }
    /// Trace only (Voice/MicTrace.swift): the scene engine's identity, and whether the game's music that should be playing is advancing.
    var traceSceneEngineID: ObjectIdentifier? { scene?.traceEngineID }
    @ObservationIgnored private var traceDeckPos: [ObjectIdentifier: (ct: Double, host: Double)] = [:]
    func traceMusicProbe() -> (expected: Bool, playing: Bool) {
        let host = CACurrentMediaTime()
        var expected = false, advancing = false
        for d in decks where d.fader.target > 0.01 {
            expected = true
            let id = ObjectIdentifier(d.player), ct = d.player.currentTime
            if let p = traceDeckPos[id] {
                let dh = host - p.host, dc = ct - p.ct
                if d.player.isPlaying, dc < -0.01 || dc >= dh * 0.5 { advancing = true }          // (a loop wrap makes dc negative)
            } else if d.player.isPlaying { advancing = true }
            traceDeckPos[id] = (ct, host)
        }
        if let s = scene, let t = s.current { expected = true; if s.isPlaying(t) { advancing = true } }
        return (expected, advancing)
    }
    var _musicLevelNow: Float { musicLevelNow }
    /// no-stuck-r1 (dev builds' stuck detector, Dev/StuckDetector.swift): music that should be heard (started, in front, not muted, music on, not in a gap between songs, no mic) and whether any of it is playing.
    var stuckMusicProbe: (wanted: Bool, playing: Bool, why: String) {
        let wanted = started && active && !muted && musicLevelNow > 0.01 && director.gapLeft == nil && !micSession && !otherAudioPlaying
        if flightHeld { return (false, false, "mic switch in flight") }          // (`-MicVariant inFlight`: no player read)
        let scenePlays = director.sceneTrack.map { scene?.isPlaying($0) ?? false } ?? false
        return (wanted, deckPlaying || scenePlays, "scene=\(director.scene) sceneTrack=\(director.sceneTrack?.rawValue ?? "-") decks=\(decks.count) deckPlaying=\(deckPlaying) scenePlays=\(scenePlays) level=\(musicLevelNow)")
    }
    func _setOtherAudio(_ on: Bool) { otherAudioPlaying = on; applyLevels(); refreshNowPlaying() }
    var _sceneEngine: SceneMusicEngine? { scene }
    /// Test seam: each live deck's effective volume (fader x main gain).
    var _deckEffective: [Float] { decks.map { equalPower($0.fader.level) * Float(mainSlew.gain) } }
    var _mainGain: Double { mainSlew.gain }
    var _homeAmbience: Float { homeAmbience }
    var _resumeFade: Float { resumeFade }
    func _tick(_ dt: Double) { _ = dt; tick() }
    var _directorMode: MusicMode { director.mode }
    var _directorCurrent: MusicTrack? { director.current }
    func _setMinDwell(_ s: Double) { director.minDwell = s }

    /// Foreground / background (scenePhase).
    func setForeground(_ on: Bool) {
        guard started, on != active else { return }
        active = on
        if on {
            lastTick = CACurrentMediaTime()
            // Idempotent restore: every level multiplier is rebuilt from the settings (a duck / storm dip / dance dip / mode slew left over from before the
            // background can never carry over), the effect players are rebuilt (their session was torn down while away), then the music fades back in.
            stormDuck = 1; stormDuckLow = 1; stormDuckClock = 0
            danceGain = danceTarget
            mainSlew = MainGainSlew()
            otherAudioPlaying = false          // re-read below from the session
            refreshOtherAudio()
            pool.removeAll(); creating.removeAll()
            resumeAfterInterruption(verify: true)
            // after the fade-in window the targets are forced once more (a tick that was starved, a failed reactivation) - never left below the setting
            settleTask?.cancel()
            settleTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(Double(Self.resumeFadeSeconds) + 0.7))
                guard let self, !Task.isCancelled, self.active else { return }
                self.resumeFade = 1; self.refreshOtherAudio(); self.applyLevels()
            }
        } else {
            verifyTask?.cancel(); settleTask?.cancel(); sessionRetry?.cancel(); sessionRetry = nil; pendingResume = false; pendingVerify = false
            resumeFade = 0
            micSession = false          // the mic engine died with the background; a stale flag would skip setUpSession on return
            for d in decks { d.player.pause() }
            layer?.player.pause(); ambDay?.player.pause(); ambEve?.player.pause()
            cancelPendingJingle()          // (a delayed race-win jingle must not start after the app came back)
            scene?.pause(); jingle?.pause()
            beachPlayer?.pause(); for p in crowdPlayers where p.isPlaying { p.pause() }
            for ps in pool.values { for p in ps where p.isPlaying { p.stop() } }
        }
    }

    // MARK: mic (single session owner)

    /// SpeechInput brought its `.playAndRecord` session up: hands off (and Ears lets go of the input).
    func micSessionBegan() { PerfMeter.span("mic.sessionBegan") { micSession = true; PerfMeter.sub("mic.sessionBegan.voicePause") { Ears.shared.voicePause() } } }
    /// SpeechInput's engine is down: put the ambient session back (or hand the session back to Ears). Returns false when the hub is not running
    /// (the caller then deactivates as before).
    @discardableResult
    func micSessionEnded() -> Bool { PerfMeter.span("mic.sessionEnded") { micSessionEndedBody() } }
    private func micSessionEndedBody() -> Bool {
        // dev bench only (`-MicBenchNoSwitch 1`): no put-back between presses, and `micSession` stays up so no other path touches the category; the bench puts it back at its end
        if MicBench.holdSession && MicBench.sessionHeld { let tr = MicTrace.recording ? MicTrace.latest : nil; tr?.putBackOutcome = "held"; tr?.mark(.putBack); return true }
        micSession = false
        let tr = MicTrace.recording ? MicTrace.latest : nil
        if earsSession { Ears.shared.voiceResume(); tr?.putBackOutcome = "none-ears"; tr?.mark(.putBack) }          // (Ears owns the session: no put-back runs)
        guard started else { if !earsSession { tr?.putBackOutcome = "no-hub"; tr?.mark(.putBack) }; return false }
        setUpSession(offMain: true, trace: tr, micRelease: true)
        return true
    }
    /// Bob starts / stops listening: everything ducks to silence and returns after a short settle.
    func micListening(_ on: Bool) {
        if on { duck.micOpened(); Ears.shared.voicePause() }
        else {
            duck.micClosed()
            // the voice engine normally ends through `micSessionEnded`; if it never came up (cancelled before the session) Ears resumes here
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                guard let self, !self.micSession else { return }
                Ears.shared.voiceResume()
            }
        }
    }
    var isDucked: Bool { duck.isDucked || duck.listening }

    // MARK: `-MicVariant inFlight`: no main-thread call into a player / the session / the scene engine while a mic switch is in flight
    /// True only with the variant on AND a press / release switch in flight (the cap is 1.5 s). Always false otherwise.
    private var flightHeld: Bool { MicSessionTuning.inFlight && SessionFlight.shared.isSet() }
    /// Music events asked for during the flight, performed in order when it ends. Time the mixed calls (`scene.update`, crowd) did not get.
    @ObservationIgnored private var flightEvents: [MusicEvent] = []
    @ObservationIgnored private var flightDt = 0.0
    @ObservationIgnored private var flightWasHeld = false
    @ObservationIgnored private var flightLevelsDirty = false
    /// The press, before the switch is asked for: the duck's gain goes to silence and the levels are written NOW (while the main thread may still talk to the players).
    func micCutBeforeSwitch() {
        guard MicSessionTuning.inFlight, started, active, !micSession else { return }
        duck.snapToFloor()
        applyLevels()
    }
    /// The first tick after the flight: catch the skipped work up.
    private func flightCatchUp(dt: Double) {
        flightWasHeld = false
        let ev = flightEvents; flightEvents = []
        if !ev.isEmpty { perform(ev) }
        refreshOtherAudio()
        applyLevels()
    }

    /// Music is on and audible (the Jellies sway to it).
    var musicAudible: Bool { started && !muted && musicLevelNow > 0.05 }
    // MARK: ears (Audio/EarsListener.swift)

    /// Ears set its `.playAndRecord` + mixWithOthers session: the hub keeps off the category until `earsSessionEnded`.
    func earsSessionBegan() {
        earsSession = true
        // the hub's own .ambient (cold launch: hub.start can land after Ears' detached activation) must never be the last word while the input engine runs:
        // re-assert the full-level mic plan (.playAndRecord, .default mode, defaultToSpeaker + mixWithOthers + A2DP) - idempotent
        let plan = SessionPolicy.plan(musicOn: true, otherAudioPlaying: false, micActive: true)
        let s = AVAudioSession.sharedInstance()
        try? s.setCategory(plan.category, mode: .default, options: plan.options)
        try? s.setActive(true)
        slog("session set (ears mic plan)")
    }
    func earsSessionEnded() { earsSession = false; if started, !micSession { setUpSession() } }
    /// The Jellies dance to music from outside: the app's own music fades down (and the mic stops hearing it).
    func earsDancing(_ on: Bool) { danceTarget = on ? AudioMix.danceDuck : 1 }
    var isDanceDucked: Bool { danceTarget < 1 }

    // MARK: situation (from the stage, once per sim step; cheap)

    /// `napping[i]`: Jelly i is settled in a night nap. `playing`: any Jelly zooms / plays (with each other or a toy). `xs`: their floor x (pan).
    func situation(napping: [Bool], playing: Bool, xs: [Float], moods: [BlobMood], scene: MusicScene = .none, home: Bool = false, ambient: [Bool] = [], walking: [Bool] = [], night: Double = 0, guest: (slot: Int, napping: Bool, x: Float)? = nil) {
        guard !muted, started else { return }
        atHome = home && scene == .none && director.scene == .none && townScene == .none
        input.allNapping = !napping.isEmpty && !napping.contains(false)
        input.playing = playing
        raceScene = scene
        input.scene = scene != .none ? scene : townScene
        let now = Self.clock()
        // a sleepover friend at home snores and sleep-talks like the Jelbies (his own slot past the roster; the music's `allNapping` above stays the Jelbies')
        var sleepers = napping, sleepX = xs
        if let g = guest, g.slot >= napping.count, g.slot < 4 {
            while sleepers.count < g.slot { sleepers.append(false) }
            sleepers.append(g.napping)
            while sleepX.count < g.slot { sleepX.append(0) }
            sleepX.append(g.x)
        }
        for i in snores.due(napping: sleepers, now: now, random: { Double.random(in: $0) }) {
            snore(jelly: i, x: i < sleepX.count ? sleepX[i] : 0)
            onSnore?(i)
        }
        for (i, kind) in sleepSounds.due(napping: sleepers, now: now, random: { Double.random(in: $0) }) {
            sleepSound(kind, jelly: i, x: i < sleepX.count ? sleepX[i] : 0)
        }
        if SleepMurmurTuning.enabled {          // (sleep-talk, sleepers only, ON TOP of the snores / coos: they keep their own schedules and hush)
            let lastOwn = (0..<4).map { max(lastPlay["snore#\($0)"] ?? -100, lastPlay["sleepsound#\($0)"] ?? -100) }
            let nextOwn = (0..<4).map { j in [snores.next[j], sleepSounds.next[j]].filter { $0 > 0 }.min() ?? 0 }
            for (i, v) in murmurs.due(napping: sleepers, now: now, nextOwn: nextOwn, lastOwn: lastOwn, random: { Double.random(in: $0) }) {
                sleepMurmur(v, jelly: i, x: i < sleepX.count ? sleepX[i] : 0)
            }
        }
        for i in moods.indices {
            if let old = lastMood[i], old != moods[i] {
                if moods[i] == .happy { chirp(jelly: i, .happy, x: i < xs.count ? xs[i] : 0) }
                else if moods[i] == .grumpy { chirp(jelly: i, .sad, x: i < xs.count ? xs[i] : 0) }
            }
            lastMood[i] = moods[i]
        }
        if AmbientVoiceTuning.enabled, atHome, !ambient.isEmpty, gateWhy() == nil {
            let since = (0..<3).map { secondsSinceVoice(slot: $0) }
            let eligible = (0..<3).map { $0 < ambient.count && ambient[$0] && !($0 < napping.count && napping[$0]) }
            for i in ambientSched.due(eligible: eligible, walking: walking, since: since, now: now, night: night, random: { Double.random(in: $0) }) {
                let v = AmbientVoiceTuning.pick(night: night, grumpy: i < moods.count && moods[i] == .grumpy, random: { Double.random(in: $0) })
                if v.isContext { Self.requestSrcTap?("voice:\(v.rawValue)@ambient", i); contextVoice(jelly: i, v, chance: 1, x: i < xs.count ? xs[i] : 0) }
                else { chirp(jelly: i, v, x: i < xs.count ? xs[i] : 0, src: "ambient") }
                onAmbient?(i)
            }
        }
    }

    /// The Town / Shop / Track screens (the game screen tells; `.none` = back in the room).
    func setTownScene(_ s: MusicScene) {
        townScene = s
        guard !muted, started else { return }
        input.scene = raceScene != .none ? raceScene : townScene
    }

    /// The species picker (Start/AdoptionCenter.swift): its calm loop on the same scene path the Profile uses (director -> SceneMusicEngine, so the Sound settings, mute and
    /// level apply). `on`: starts the hub if the opening came first (it has not run yet on a new game) and fades picker_1 in. Off: only while the picker's scene is still the
    /// current one (the room's own `setTownScene` may already have taken over, and must not be undone): the loop fades out and nothing else plays until the room sets its scene.
    func pickerMusic(_ on: Bool) {
        if on {
            guard !muted else { return }
            if !started { homeAmbience = 0 }          // (no room bed under the picker, not even for the first second)
            start()
            JLog.audio("picker music on (hub started=\(started))")
            setTownScene(.picker)
        } else {
            guard started, townScene == .picker else { return }
            JLog.audio("picker music off")
            setTownScene(.pickerOff)
        }
    }

    /// Song time (seconds, as heard) of a scene track, nil while it is not playing (muted, still decoding): the Jelly Show's dance clock
    /// (contest_stage_2 on stage, studio_practice_1 in the Studio drill).
    func songTime(of t: SceneTrack) -> Double? {
        guard !muted, started, active else { return nil }
        return scene?.songTime(of: t)
    }
    /// Why `songTime(of:)` is nil now (the Jelly Show's dance log under `-AudioLog 1`).
    func songClockWhy(of t: SceneTrack) -> String {
        if muted { return "audio muted" }
        if !started { return "audio hub not started" }
        if !active { return "app not active" }
        guard let scene else { return "no scene engine" }
        return scene.songTimeWhy(of: t)
    }
    /// The route's output latency in ms (the Jelly Show's dance log; songTime already subtracts it).
    var outputLatencyMS: Double { AVAudioSession.sharedInstance().outputLatency * 1000 }
    /// The track of this scene is decoded and playing.
    func scenePlaying(_ s: MusicScene) -> Bool { (director.scene == s ? director.sceneTrack : s.track).map { scene?.isPlaying($0) ?? false } ?? false }

    /// The Jelly Show's sounds (Show/ShowFlow.swift): existing effects under the show's names.
    func showCue(_ c: ShowCue) {
        switch c {
        case .perfect: play(.tick, volume: 0.9)
        case .good: play(.goodStep)
        case .slip: play(.wobble, volume: 0.6)
        case .countdown: play(.countdownBeep)
        case .go: play(.whistle)
        case .ring: play(.tick, volume: 0.5)
        case .land: play(.statUp, volume: 0.8)
        case .flop: play(.wobble); play(.boop, volume: 0.5)
        case .burst: play(.perkSparkle); play(.sparkle)
        case .jingle(let win): playJingle(win ? .win : .lose)
        }
    }

    /// A result jingle (trimmed, faded at its end). Follows the music setting.
    /// `after` > 0 (the race win: Race/RaceFlow.swift, RaceWinAudio) starts it that many seconds from now, once the effect before it has finished; the
    /// mute / background / level checks are made when it starts, and `cancelPendingJingle` (the race leaving, the app backgrounding) drops it.
    func playJingle(_ j: Jingle, after delay: TimeInterval = 0) {
        jingleWork?.cancel(); jingleWork = nil
        if delay > 0 {
            let w = DispatchWorkItem { [weak self] in self?.jingleWork = nil; self?.playJingle(j) }
            jingleWork = w
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: w)
            return
        }
        guard !muted, started, active else { diag("jingle:\(j.rawValue)", nil, muted ? "muted" : (started ? "inactive" : "notStarted")); return }
        let level = musicLevelNow * duck.gain
        guard level > 0.01, let u = url(j.rawValue), let p = try? AVAudioPlayer(contentsOf: u) else { return }
        jingle?.stop()
        diag("jingle:\(j.rawValue)", nil, nil, v: min(1, level * 0.7))
        p.volume = min(1, level * 0.7)
        p.prepareToPlay(); p.play()
        jingle = p
        DispatchQueue.main.asyncAfter(deadline: .now() + max(j.trim - 0.4, 0.1)) { [weak p] in p?.setVolume(0, fadeDuration: 0.4) }
        DispatchQueue.main.asyncAfter(deadline: .now() + j.trim) { [weak p] in p?.stop() }
    }

    /// The result jingle waiting for its start (a delayed `playJingle`).
    @ObservationIgnored private var jingleWork: DispatchWorkItem?
    /// Drops a delayed result jingle that has not started yet (the screen it belonged to is gone). A jingle already playing is left alone.
    func cancelPendingJingle() { jingleWork?.cancel(); jingleWork = nil }
    /// Tests: a delayed jingle is waiting.
    var jinglePending: Bool { jingleWork != nil }

    // MARK: intro sting

    @ObservationIgnored private var sting: AVAudioPlayer?

    /// The intro's one-shot sting (plays before `start()`, so it sets the session up itself). Follows -Mute and the sound-effects level.
    func playIntroSting(_ name: String) {
        guard !muted else { return }
        let level = settings.sfxLevel
        guard level > 0.01, let u = url(name), let p = try? AVAudioPlayer(contentsOf: u) else { return }
        if !started { setUpSession() }
        sting?.stop()
        p.volume = min(1, level * AudioMix.sfxMaster * 1.5)
        p.prepareToPlay(); p.play()
        sting = p
    }

    /// For the intro video's own audio: sets the session up (as the sting does) and returns the volume to play it at (0 = muted / sound effects off).
    func introVideoVolume() -> Float {
        if !started { setUpSession() }
        guard !muted else { return 0 }
        let level = settings.sfxLevel
        return level > 0.01 ? Float(min(1, level * AudioMix.sfxMaster * 1.5)) : 0
    }

    /// Fades the intro sting out (a tap to skip).
    func stopIntroSting() {
        guard let p = sting else { return }
        sting = nil
        p.setVolume(0, fadeDuration: 0.3)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { p.stop() }
    }

    // MARK: opening story (Start/OpeningStory.swift)

    /// The opening's players live on their own queue: `prepareToPlay`/`play` start the output device and blocked the main thread.
    @ObservationIgnored private let openingPlayers = OpeningAudioPlayers()

    /// A clip of the game opening. `music` follows the Music setting (the underscore), otherwise the sound-effects level. Sets the session up itself
    /// (the opening plays before the room exists). Muted / the setting off = silent.
    func playOpening(_ name: String, volume: Float = 1, music: Bool = false, fadeIn: TimeInterval = 0) {
        guard !muted else { return }
        guard let u = url(name) else { return }
        if !started { setUpSession() }          // reads whether another app is playing, so the music level below respects it
        let level = music ? musicLevelNow : settings.sfxLevel          // opening music is silent while someone else's audio plays, like the room's music
        guard level > 0.01 else { return }
        let target = min(1, volume * level * (music ? 1 : AudioMix.sfxMaster * 1.2))
        if music { JLog.audio("opening music play \(name) target=\(String(format: "%.2f", target)) fadeIn=\(String(format: "%.2f", fadeIn))") }
        openingPlayers.play(url: u, name: name, target: target, fadeIn: fadeIn, music: music)
    }

    /// The player came back to the app during the opening story: its music, paused by the system while the app was away, plays on from where it stopped.
    /// Nothing happens for a story that was skipped or has ended (its players are gone), for a finished track or for the sound effects.
    func resumeOpeningMusic() {
        guard !muted else { return }
        refreshOtherAudio()          // (like `playOpening`: the story's music stays silent while someone else's audio plays or the Music setting is off)
        guard musicLevelNow > 0.01 else { return }
        openingPlayers.resumeMusic()
    }
    func _adoptOpeningMusicForTest(_ name: String, _ p: AVAudioPlayer) { openingPlayers._adopt(name, p) }
    func _drainOpeningForTest() { openingPlayers._drain() }

    /// Fades the opening's sounds out (a skip, or the end).
    func stopOpening(fade: TimeInterval = 0.5) {
        JLog.audio("opening stop fade=\(String(format: "%.2f", fade))")
        openingPlayers.stop(fade: fade)
    }

    // MARK: effects

    /// Bundle lookups cached by name (a miss too): `fire` asked the bundle for the file on EVERY play, a directory search on the main thread.
    @ObservationIgnored private var urlCache: [String: URL?] = [:]
    private func url(_ name: String) -> URL? {
        if let hit = urlCache[name] { return hit }
        let u = Bundle.main.url(forResource: name, withExtension: "m4a")
        urlCache[name] = .some(u)
        return u
    }

    // MARK: one-off clips (the Groomer's bell / ambience / reveal: no variants, follow the sound-effects setting)

    @ObservationIgnored private var clips: [String: AVAudioPlayer] = [:]

    /// Plays the bundled clip `name` (no _N variants) once at the sound-effects level. Muted / sound effects off = silent (captions are the caller's).
    func playClip(_ name: String, volume: Float = 1, fadeIn: TimeInterval = 0) {
        Self.requestTap?("clip:\(name)")
        guard !muted, started, active else { return }
        let level = settings.sfxLevel * duck.gain
        guard level > 0.01, let u = url(name), let p = try? AVAudioPlayer(contentsOf: u) else { return }
        clips[name]?.stop()
        let target = min(1, volume * level * AudioMix.sfxMaster * 1.5)
        p.volume = fadeIn > 0 ? 0 : target
        p.prepareToPlay(); p.play()
        if fadeIn > 0 { p.setVolume(target, fadeDuration: fadeIn) }
        clips[name] = p
    }

    /// Fades a clip out and stops it (a skipped visit, the reveal).
    func stopClip(_ name: String, fade: TimeInterval = 0.3) {
        guard let p = clips.removeValue(forKey: name) else { return }
        p.setVolume(0, fadeDuration: fade)
        DispatchQueue.main.asyncAfter(deadline: .now() + fade + 0.05) { p.stop() }
    }

    private func variants(_ sfx: SFX) -> Int {
        if let n = variantCount[sfx.rawValue] { return n }
        var n = 0
        while url("\(sfx.rawValue)_\(sfx.firstTake + n)") != nil { n += 1 }          // takes firstTake ..< firstTake + n (squish: 2, 3)
        variantCount[sfx.rawValue] = n
        return n
    }

    /// One preload entry: the clip name, its file and whether it needs rate control.
    private struct PreloadItem: Sendable { let name: String; let url: URL; let rate: Bool }
    /// AVAudioPlayer is thread-safe to create and prepare; the box only carries finished players back to the main actor.
    private struct PreloadBatch: @unchecked Sendable { var made: [(name: String, player: AVAudioPlayer)] = [] }

    /// Every effect file the pool preloads (bundle lookups: a directory search each, so this runs off the main thread).
    nonisolated private static func preloadItems() -> [PreloadItem] {
        func find(_ n: String) -> URL? { Bundle.main.url(forResource: n, withExtension: "m4a") }
        var out: [PreloadItem] = []
        for c in JellyVoiceSet.snoreCharacters { for r in [0.0, 0.99] {
            let name = JellyVoiceSet.snoreFile(character: c, roll: r)
            if let u = find(name) { out.append(PreloadItem(name: name, url: u, rate: false)) }
        } }
        for c in JellyVoiceSet.snoreCharacters { for v in 1...JellyVoiceSet.sleepCooVariants {
            let name = JellyVoiceSet.sleepCooFile(character: c, roll: (Double(v) - 0.5) / Double(JellyVoiceSet.sleepCooVariants))
            if let u = find(name) { out.append(PreloadItem(name: name, url: u, rate: false)) }
        } }
        for c in JellyVoiceSet.voiceCharacters { for v in JellyVoice.allCases { for k in 1...(v.hasVariants ? 3 : 1) {
            let name = JellyVoiceSet.file(character: c, v, variant: k)
            if let u = find(name) { out.append(PreloadItem(name: name, url: u, rate: true)) }
        } } }
        for s in SFX.allCases where s != .snore {
            var n = 0
            while find("\(s.rawValue)_\(s.firstTake + n)") != nil { n += 1 }
            for v in s.firstTake...(s.firstTake + max(n, 1) - 1) {
                let name = "\(s.rawValue)_\(v)"
                if let u = find(name) { out.append(PreloadItem(name: name, url: u, rate: s == .squeakPolish)) }
            }
        }
        return out
    }

    private func preloadEffects() {
        let gen0 = poolGeneration          // (a media services reset while this runs: the players made so far are dead and must not join the pool)
        if scrubPlayer == nil, let u = url("scrub_loop_1"), let p = try? AVAudioPlayer(contentsOf: u) {
            p.numberOfLoops = -1; p.volume = 0; p.prepareToPlay(); scrubPlayer = p
        }
        Task.detached(priority: .utility) { [weak self] in
            let items = Self.preloadItems()
            var i = 0
            while i < items.count {
                var batch = PreloadBatch()
                for it in items[i..<min(i + 24, items.count)] {
                    guard let p = try? AVAudioPlayer(contentsOf: it.url) else { continue }
                    if it.rate { p.enableRate = true }
                    p.prepareToPlay()
                    batch.made.append((it.name, p))
                }
                i += 24
                let done = batch
                let alive: Bool = await MainActor.run {
                    guard let self, self.started, self.poolGeneration == gen0 else { return false }
                    for (name, p) in done.made where self.pool[name] == nil { self.pool[name] = [p] }          // a clip fired meanwhile already made its own
                    return true
                }
                if !alive { return }
            }
        }
    }

    // MARK: the bath's scrub loop (a looping layer while the finger scrubs; 150 ms fades)

    @ObservationIgnored private var scrubPlayer: AVAudioPlayer?
    @ObservationIgnored private(set) var scrubWanted = false
    /// Test seam: every effect that got past the guards, in order (muted hubs record nothing).
    @ObservationIgnored private(set) var _playLog: [String] = []

    private func installScrubPlayer() {
        if let u = url("scrub_loop_1"), let p = try? AVAudioPlayer(contentsOf: u) { p.numberOfLoops = -1; p.volume = 0; p.prepareToPlay(); scrubPlayer = p }
    }
    private func startScrub(_ p: AVAudioPlayer) {
        let level = settings.sfxLevel * duck.gain
        p.volume = 0
        if !p.isPlaying { p.currentTime = 0; p.play() }
        p.setVolume(min(1, SFX.scrubLoop.gain * level * AudioMix.sfxMaster), fadeDuration: BathSFX.scrubFade)
        Ears.shared.noteAppSound()          // (as `scrubLoop(true)` does at the same point)
    }

    /// True while the finger scrubs the soap: the loop fades in; false: it fades out and stops. Idempotent per frame.
    func scrubLoop(_ on: Bool) {
        let level = settings.sfxLevel * duck.gain
        let want = on && !muted && started && active && level > 0.01
        guard want != scrubWanted else { return }
        scrubWanted = want
        guard let p = scrubPlayer else { return }
        if want {
            p.volume = 0
            if !p.isPlaying { p.currentTime = 0; p.play() }
            p.setVolume(min(1, SFX.scrubLoop.gain * level * AudioMix.sfxMaster), fadeDuration: BathSFX.scrubFade)
            Ears.shared.noteAppSound()
        } else {
            p.setVolume(0, fadeDuration: BathSFX.scrubFade)
            DispatchQueue.main.asyncAfter(deadline: .now() + BathSFX.scrubFade + 0.05) { [weak self] in
                if self?.scrubWanted == false { p.stop() }
            }
        }
    }

    private func panFor(x: Float?) -> Float { x.map { min(max($0 / 5, -1), 1) * 0.5 } ?? 0 }

    /// `AVAudioPlayer.play()` + the setters are synchronous round trips to the audio server: 25-40 ms each on the phone's main thread (a footstep every
    /// 0.26 s per Jelly was the whole "brain stall"). They go to this serial queue instead; the main thread only picks the player.
    private static let playQueue = DispatchQueue(label: "io.mgsllc.BobV1.sfx", qos: .userInitiated)
    /// Players handed to the queue and not yet started (main thread only): a second `fire` in the same instant takes another one.
    @ObservationIgnored private var queuedPlayers = Set<ObjectIdentifier>()
    @ObservationIgnored private var creating: [String: Int] = [:]

    /// Test seam: called on main for every clip that really started playing (`play()` returned true), by file name. The request taps fire before the guards; this one does not.
    /// Test seams: the clock the voice / effect gaps read (a sim soak runs it at sim time), `firedTap` = a request that got past every guard and reached `fire`,
    /// `dryRun` = `fire` stops after the tap (a soak must not play real audio at 100x), `_openForTest` = an unmuted, started hub without the audio session.
    nonisolated(unsafe) static var clock: () -> Double = { CACurrentMediaTime() }
    nonisolated(unsafe) static var firedTap: ((String) -> Void)?
    /// Like firedTap with the volume the clip is fired at (the level tests).
    nonisolated(unsafe) static var firedVolumeTap: ((String, Float) -> Void)?
    nonisolated(unsafe) static var dryRun = false
    func _openForTest() { muted = false; started = true; active = true }
    nonisolated(unsafe) static var playedTap: ((String) -> Void)?
    func _fire(_ name: String, volume: Float = 0.7) { fire(name, volume: volume, pan: 0) }
    /// Tests (AudioLifecycleTests): hold the play queue so a handed-over player stays queued; the media reset / memory warning seams and what they changed.
    nonisolated(unsafe) static var _playQueueHold: DispatchSemaphore?
    func _cancelPreloadForTest() { preloadTask?.cancel() }
    func _mediaResetForTest() { handleMediaServicesReset() }
    func _relieveMemoryForTest() { relieveMemory() }
    var _mediaResetPending: Bool { mediaResetPending }
    var _mediaResetRebuilds: Int { mediaResetRebuilds }
    var _mediaResetPasses: Int { mediaResetPasses }
    var _queuedCount: Int { queuedPlayers.count }
    func _poolCount(_ name: String) -> Int { pool[name]?.count ?? 0 }
    func _poolPlayers(_ name: String) -> [AVAudioPlayer] { pool[name] ?? [] }
    func _stopPoolPlayers() { for ps in pool.values { for p in ps { p.stop() } } }
    var _ambDayPlayer: AVAudioPlayer? { ambDay?.player }
    var _ambEvePlayer: AVAudioPlayer? { ambEve?.player }
    var _ambDayFaderLevel: Float? { ambDay?.fader.level }
    func _setAmbDayFaderForTest(_ v: Float) { ambDay?.fader.snap(v) }
    var _beachPlayer: AVAudioPlayer? { beachPlayer }
    var _crowdPlayers: [AVAudioPlayer] { crowdPlayers }
    var _scrubPlayer: AVAudioPlayer? { scrubPlayer }
    func _installScrubForTest() { installScrubPlayer() }
    private func fire(_ name: String, volume: Float, pan: Float, rate: Float = 1) {
        Self.firedTap?(name); Self.firedVolumeTap?(name, volume)
        if Self.dryRun { return }
        guard let u = url(name) else { return }
        let q0 = PerfProbe.begin()
        if flightHeld { return }          // (`-MicVariant inFlight`: an effect asked for during a mic switch (~1 s) is dropped: its pool pick reads isPlaying on main)
        let ps = pool[name] ?? []
        var p = ps.first(where: { !queuedPlayers.contains(ObjectIdentifier($0)) && !$0.isPlaying })
        PerfProbe.end("au.pick", q0)
        if p == nil, ps.count + (creating[name] ?? 0) < 3 {          // a fourth overlapping voice is not made: a first overlap builds the player on the queue too (file read + prepare)
            creating[name, default: 0] += 1
            let gen = poolGeneration
            Self.playQueue.async { [weak self] in
                guard let np = try? AVAudioPlayer(contentsOf: u) else { DispatchQueue.main.async { guard let self, gen == self.poolGeneration else { return }; self.creating[name, default: 1] -= 1 }; return }
                np.enableRate = true; np.prepareToPlay()
                np.volume = volume; np.pan = pan; np.rate = rate; np.currentTime = 0; let ok = np.play()
                // (a player made before a media services reset belongs to the old, dead pool: it is not added to the new one)
                DispatchQueue.main.async { guard let self, gen == self.poolGeneration else { return }; self.creating[name, default: 1] -= 1; self.pool[name, default: []].append(np); if ok { Self.playedTap?(name) } }
            }
            Ears.shared.noteAppSound()
        }
        guard let p else { return }
        let id = ObjectIdentifier(p)
        queuedPlayers.insert(id)
        let hold = Self._playQueueHold
        Self.playQueue.async { [weak self] in
            hold?.wait()
            p.volume = volume
            p.pan = pan
            p.rate = rate
            p.currentTime = 0
            let ok = p.play()
            DispatchQueue.main.async { self?.queuedPlayers.remove(id); if ok { Self.playedTap?(name) } }
        }
        let q4 = PerfProbe.begin()
        Ears.shared.noteAppSound()
        PerfProbe.end("au.ears", q4)
    }

    /// Plays a random variant of `sfx` (never the same twice in a row). `x`: the Jelly's floor x for a gentle pan.
    /// `rate`: playback speed (1 = as recorded; a squeak is a boop at 1.7, a drum thump a boop at 0.55).
    /// Test seam: every request (before the mute / rate guards), e.g. "jump", "chirp:happy". nil in the app.
    nonisolated(unsafe) static var requestTap: ((String) -> Void)?
    /// Like requestTap but for chirps only, with the caller tag ("chirp:happy@idle") and the slot (diagnosis soak).
    nonisolated(unsafe) static var requestSrcTap: ((String, Int) -> Void)?
    /// cafe-regulars-r1: true only while the café sets the guest pair's table out before the player sees the room: no clink, no "ooh" (they and their table are simply there).
    nonisolated(unsafe) static var hushTableSetup = false
    func play(_ sfx: SFX, jelly: Int? = nil, x: Float? = nil, volume: Float = 1, rate: Float = 1) {
        if Self.hushTableSetup, sfx == .setdown { return }
        Self.requestTap?(sfx.rawValue)
        if !PlayHaptics.ownsTap, let c = SFXCue(rawValue: sfx.rawValue) { HapticDriver.room?.cue(.sfx(c), energy: volume) }          // (the landing / squish / boop haptic: Haptics+Emotes.swift; independent of the sound being muted)
        if let t = SoundCaptions.text(sfx, jelly: jelly.map { JellyRoster.name(slot: $0) }) { CaptionCenter.shared.post(t) }          // a11y: captions even when muted
        if let w = gateWhy() { diag("play:\(sfx.rawValue)", jelly, w); return }
        let level = settings.sfxLevel * duck.gain
        let now = Self.clock()
        let key = jelly.map { "\(sfx.rawValue)#\($0)" } ?? sfx.rawValue
        if let j = jelly, [.emoteHic, .emoteWoozy, .emoteSpinHug, .emoteStarSigh, .emoteTilt, .emoteWelcome, .emoteCheckIn, .emoteRoar].contains(sfx) || sfx.isSigRoar { lastEmoteVoice[min(max(j, 0), 2)] = now }
        if let l = lastPlay[key], now - l < sfx.minGap { diag("play:\(sfx.rawValue)", jelly, "minGap"); return }
        lastPlay[key] = now
        let n = variants(sfx)
        guard n > 0 else { diag("play:\(sfx.rawValue)", jelly, "novariants"); return }
        let homeMul: Float = atHome && HomeMoveSoundTuning.sounds.contains(sfx) ? HomeMoveSoundTuning.gainMul : 1          // (the home room's walking / running sounds are louder; everywhere else unchanged)
        let vol = min(1, sfx.gain * volume * level * AudioMix.sfxMaster * homeMul)
        diag("play:\(sfx.rawValue)", jelly, nil, v: vol)
        _playLog.append(sfx.rawValue); if _playLog.count > 64 { _playLog.removeFirst() }
        let v = picker.pick(sfx.rawValue, count: n) + sfx.firstTake
        fire("\(sfx.rawValue)_\(v)", volume: vol, pan: panFor(x: x), rate: rate)
    }

    /// The meal wake's stretch sound (one per sleeper, at the start of his stretch). Three staggered sleepers never stack loudly: a play within `wakeStretchOverlap` s of another's goes out at `wakeStretchOverlapGain`.
    static let wakeStretchOverlap: Double = 1.5, wakeStretchOverlapGain: Float = 0.6
    private var lastWakeStretch: Double = -100
    func wakeStretch(jelly: Int, x: Float? = nil) {
        let now = Self.clock()
        let v: Float = now - lastWakeStretch < Self.wakeStretchOverlap ? Self.wakeStretchOverlapGain : 1
        lastWakeStretch = now
        NSLog("[wakesfx] meal wake stretch jelly=%d gain=%.2f", jelly, v)
        play(.wakeStretch, jelly: jelly, x: x, volume: v)
    }

    /// The haptic an effect carries (`SFXCue`: squish / boop / wobble ...) WITHOUT its sound: where a special move's own clip replaces an effect cue, the cue's haptic stays exactly as it was (same energy, same beat).
    func hapticOnly(_ sfx: SFX, volume: Float) {
        if !PlayHaptics.ownsTap, let c = SFXCue(rawValue: sfx.rawValue) { HapticDriver.room?.cue(.sfx(c), energy: volume) }
    }

    /// A sleeping Jelly's snore, in its own CHARACTER's voice (snore_jelly{c}_{1|2}, like the chirps; ~30% end in a bubble pop).
    func snore(jelly: Int, x: Float? = nil) {
        if let t = SoundCaptions.text(.snore, jelly: JellyRoster.name(slot: jelly)) { CaptionCenter.shared.post(t) }          // a11y: captions even when muted
        if let w = gateWhy() { diag("snore", jelly, w); return }
        let level = settings.sfxLevel * duck.gain
        let now = Self.clock()
        let key = "snore#\(jelly)"
        if let l = lastPlay[key], now - l < SFX.snore.minGap { diag("snore", jelly, "minGap"); return }
        if now - lastSleepAny < 2.5 { diag("snore", jelly, "hush sleepAny"); return }          // two sleepers never overlap
        diag("snore", jelly, nil)
        lastSleepAny = now
        lastPlay[key] = now
        let name = JellyVoiceSet.snoreFile(character: JellyRoster.speciesOf(slot: jelly), roll: Double.random(in: 0..<1))
        fire(name, volume: min(1, SFX.snore.gain * level * AudioMix.sfxMaster), pan: panFor(x: x))
    }

    // Jelly Circuit cues. Named hooks: dedicated sounds are added later under these names; for now they use existing effects.
    /// A sleeping Jelly's extra sounds (2026-11-04): a soft coo in its own voice, or now and then a quieter snore. Added ON TOP of `snore` (its rate is unchanged).
    func sleepSound(_ kind: SleepSound, jelly: Int, x: Float? = nil) {
        let what = kind == .coo ? "coo" : "softSnore"
        if let w = gateWhy() { diag(what, jelly, w); return }
        let level = settings.sfxLevel * duck.gain
        let now = Self.clock()
        let key = "sleepsound#\(jelly)"
        if let l = lastPlay[key], now - l < 3 { diag(what, jelly, "minGap"); return }
        if now - lastSleepAny < 2.5 { diag(what, jelly, "hush sleepAny"); return }
        diag(what, jelly, nil)
        lastSleepAny = now
        lastPlay[key] = now
        let c = JellyRoster.speciesOf(slot: jelly)
        switch kind {
        case .coo:
            fire(JellyVoiceSet.sleepCooFile(character: c, roll: Double.random(in: 0..<1)), volume: min(1, SleepSoundScheduler.cooGain * level * AudioMix.sfxMaster), pan: panFor(x: x))
        case .softSnore:
            fire(JellyVoiceSet.snoreFile(character: c, roll: 0.99), volume: min(1, SFX.snore.gain * SleepSoundScheduler.softSnoreGain * level * AudioMix.sfxMaster), pan: panFor(x: x))
        }
    }

    /// A sleeper's quiet sleep-talk (hum / ooh): an existing clip in its own voice at low gain, logged `voice:<v>@sleep`.
    /// It reads the other sleep sounds' times but changes none of them (no shared hush is read or set: only the SAME sleeper's own snore / coo is kept clear, in the scheduler), so the snores and coos keep their rate.
    func sleepMurmur(_ v: JellyVoice, jelly: Int, x: Float = 0) {
        let what = "voice:\(v.rawValue)@sleep"
        Self.requestSrcTap?(what, jelly)
        if let w = gateWhy() { diag(what, jelly, w); return }
        let level = settings.sfxLevel * duck.gain
        let i = min(max(jelly, 0), 2)
        let now = Self.clock()
        if now - lastVoice[i] < 2.2 || now - lastContextVoice[i] < 2.2 { diag(what, jelly, "hush voice"); return }
        if let l = lastPlay["murmur#\(jelly)"], now - l < 10 { diag(what, jelly, "minGap"); return }
        diag(what, jelly, nil, v: SleepMurmurTuning.gain * level)
        lastPlay["murmur#\(jelly)"] = now
        CaptionCenter.shared.post(SoundCaptions.voice(v, name: JellyRoster.name(slot: jelly)))
        let c = JellyRoster.speciesOf(slot: jelly)
        fire(JellyVoiceSet.file(character: c, v, variant: Int.random(in: 1...3)), volume: min(1, SleepMurmurTuning.gain * level * AudioMix.sfxMaster), pan: panFor(x: x), rate: JellyVoiceSet.rate(character: c, v))
    }

    func raceCountdownBeep() { play(.countdownBeep) }
    func raceGo() { play(.raceGo) }
    func raceFinish() { play(.raceFinish) }
    func raceStumble() { play(.stumble) }
    func raceCue(_ c: RaceCue) {
        switch c { case .countdownBeep: raceCountdownBeep(); case .go: raceGo(); case .finish: raceFinish() }
    }

    // MARK: race crowd (quiet loop with a crossfade at the loop point)

    @ObservationIgnored private var crowdPlayers: [AVAudioPlayer] = []
    @ObservationIgnored private var crowdWant = false
    @ObservationIgnored private var crowdLevel: Float = 0
    @ObservationIgnored private var crowdCur = 0
    @ObservationIgnored private var crowdFade: Double = -1          // seconds into a crossfade, -1 = none

    /// The crowd murmurs while a race is on (fades in and out).
    func raceCrowd(_ on: Bool) {
        guard !muted, started else { return }
        crowdWant = on
        if on, crowdPlayers.isEmpty, let u = url("crowd_loop_1") {
            crowdPlayers = (0..<2).compactMap { _ in try? AVAudioPlayer(contentsOf: u) }
            for p in crowdPlayers { p.volume = 0; p.prepareToPlay() }
        }
        if on, crowdPlayers.count == 2, !crowdPlayers[crowdCur].isPlaying, active { crowdPlayers[crowdCur].currentTime = 0; crowdPlayers[crowdCur].play() }
    }

    private func tickCrowd(dt: Double) {
        guard crowdPlayers.count == 2 else { return }
        crowdLevel += Float(dt) * (crowdWant ? 1 : -1) / 1.2
        crowdLevel = min(max(crowdLevel, 0), 1)
        let cur = crowdPlayers[crowdCur], nxt = crowdPlayers[1 - crowdCur]
        let base = settings.sfxLevel * duck.gain * AudioMix.crowd * crowdLevel
        if crowdWant || crowdLevel > 0 {
            if crowdFade < 0, cur.isPlaying, cur.duration - cur.currentTime <= AudioMix.crowdCrossfade { nxt.currentTime = 0; nxt.play(); crowdFade = 0 }
        }
        if crowdFade >= 0 {
            crowdFade += dt
            let k = Float(min(crowdFade / AudioMix.crowdCrossfade, 1))
            cur.volume = base * (1 - k); nxt.volume = base * k
            if k >= 1 { cur.stop(); crowdCur = 1 - crowdCur; crowdFade = -1 }
        } else { cur.volume = base }
        if !crowdWant, crowdLevel == 0 { for p in crowdPlayers where p.isPlaying { p.stop() }; crowdFade = -1 }
    }

    // MARK: beach ambience (Volley/): a quiet wave and breeze loop under the music while the court is up

    @ObservationIgnored private var beachPlayer: AVAudioPlayer?
    @ObservationIgnored private var beachWant = false
    func beachAmbience(_ on: Bool) {
        guard !muted, started else { return }
        beachWant = on
        if on {
            if beachPlayer == nil, let u = url("volley_beach_amb") { beachPlayer = try? AVAudioPlayer(contentsOf: u); beachPlayer?.numberOfLoops = -1; beachPlayer?.prepareToPlay() }
            beachPlayer?.volume = min(1, settings.sfxLevel * duck.gain * 0.25)
            if let p = beachPlayer, !p.isPlaying, active, settings.sfxLevel > 0.01 { p.play() }
        } else if let p = beachPlayer, p.isPlaying { p.setVolume(0, fadeDuration: 0.5); DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { p.stop() } }
    }

    // MARK: weather (Melon/Weather.swift): thunder and rumbles under the music, the rain on the glass, a relieved sigh

    /// The storm's events of this step. Clips are the app's own (storm_*.m4a); captions and the request tap fire even when muted.
    func storm(_ events: [StormEvent], plan: StormPlan?) {
        for e in events {
            switch e.kind {
            case .rumble: stormSound("storm_rumble_1", volume: AudioMix.stormRumble, caption: "Distant thunder", duck: AudioMix.stormDuckFar)
            case .thunder(let i):
                if let s = plan?.strikes[safe: i], s.close { stormSound("storm_thunder_\(s.variant)", volume: AudioMix.stormThunder, caption: "Thunder", duck: AudioMix.stormDuckClose) }
                else { stormSound("storm_rumble_1", volume: AudioMix.stormRumble, caption: "Distant thunder", duck: AudioMix.stormDuckFar) }
            case .phase(.clearing):
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in self?.stormSound("storm_relief_sigh", volume: AudioMix.stormSigh, caption: "Relieved sighs", duck: 1) }
            default: break
            }
        }
    }
    private func stormSound(_ name: String, volume: Float, caption: String, duck low: Float) {
        Self.requestTap?("storm:\(name)")
        CaptionCenter.shared.post(caption)
        if low < 1 { stormDuckLow = min(stormDuckLow, low); stormDuckClock = 0; stormDuck = min(stormDuck, low) }
        playClip(name, volume: volume)
    }
    /// The rain on the glass: a quiet loop that follows the storm's rain amount (0 = off).
    func stormBed(rain: Float) {
        let want: Float = rain <= 0.004 ? 0 : AudioMix.stormRainFloor + (1 - AudioMix.stormRainFloor) * rain
        rainLevel += max(-1.0 / 240, min(1.0 / 150, want - rainLevel))
        guard !muted, started else { return }
        if rainLevel > 0.002 {
            if rainPlayer == nil, let u = url("storm_rain_loop") { rainPlayer = try? AVAudioPlayer(contentsOf: u); rainPlayer?.numberOfLoops = -1; rainPlayer?.prepareToPlay() }
            rainPlayer?.volume = min(1, settings.sfxLevel * duck.gain * AudioMix.stormRain * rainLevel)
            if let p = rainPlayer, !p.isPlaying, active, settings.sfxLevel > 0.01 { p.play() }
        } else if let p = rainPlayer, p.isPlaying { p.stop() }
    }

    func uiTap() { play(.uitap) }
    func uiConfirm() { play(.uiconfirm) }

    /// A quiet foot plant (rate limited per Jelly; louder on a run).
    func footstep(jelly: Int, x: Float, running: Bool) {
        Self.requestTap?("step")
        guard !muted, started else { return }
        let i = min(max(jelly, 0), 2)
        let now = Self.clock()
        if now - lastFoot[i] < (running ? 0.16 : 0.26) { return }
        lastFoot[i] = now
        play(.footstep, jelly: i, x: x, volume: running ? 1.2 : 0.8)
    }

    /// The voice file of the Jelly in a SLOT: its CHARACTER's set (Bob / Pip / Moss / Lavender each sound different).
    @MainActor static func voiceFile(slot: Int, _ v: JellyVoice) -> String { JellyVoiceSet.file(character: JellyRoster.speciesOf(slot: slot), v) }

    /// The Jelly's own voice (by slot -> character): happy / sad / babble.
    /// `src` names the caller ("idle", "greet", "wave", "cafe", ...; "other" when untagged). It only goes into the diag / AudioLog text and `requestSrcTap`;
    /// `requestTap` keeps the plain "chirp:<voice>" string.
    func chirp(jelly: Int, _ v: JellyVoice, x: Float = 0, src: String = "other") {
        Self.requestTap?("chirp:\(v)")
        Self.requestSrcTap?("chirp:\(v)@\(src)", jelly)
        CaptionCenter.shared.post(SoundCaptions.voice(v, name: JellyRoster.name(slot: jelly)))          // a11y: captions even when muted
        let what = "chirp:\(v)@\(src)"
        if let w = gateWhy() { diag(what, jelly, w); return }
        let level = settings.sfxLevel * duck.gain
        let i = min(max(jelly, 0), 2)
        let now = Self.clock()
        if now - lastVoice[i] < 2.2 { diag(what, jelly, "hush lastVoice"); return }
        if now - lastEmoteVoice[i] < Self.emoteVoiceHush { diag(what, jelly, "hush emote"); return }
        if now - lastContextVoice[i] < 0.5 { diag(what, jelly, "hush context"); return }
        lastVoice[i] = now
        let name = Self.voiceFile(slot: jelly, v)
        diag(what, jelly, nil, v: 0.7 * level)
        if Self.audioLog { NSLog("[audio] chirp slot %d char %d -> %@", jelly, JellyRoster.speciesOf(slot: jelly), name) }
        fire(name, volume: 0.7 * level, pan: panFor(x: x))
    }

    /// The Sing trick's voice (stage 1 of the trick plan): `sing_jelly{n}` when that file is in the bundle (the real tune arrives later), otherwise the
    /// existing `lala_jelly{n}` as the placeholder. Not an `SFX` case on purpose (the SFX suites demand `_1` files and a caption per case). Its own 3 s gate per
    /// Jelbie (a repeated tap still animates but does not stack voices); stamps `lastVoice` / `lastEmoteVoice` so the ambient chirps hush while he sings.
    @ObservationIgnored private var lastSing: [Double] = [-100, -100, -100]
    @discardableResult
    func sing(jelly: Int, x: Float = 0) -> String? {
        CaptionCenter.shared.post(SoundCaptions.voice(.lala, name: JellyRoster.name(slot: jelly)))          // a11y: captions even when muted
        let what = "sing"
        if let w = gateWhy() { diag(what, jelly, w); return nil }
        let level = settings.sfxLevel * duck.gain
        let i = min(max(jelly, 0), 2)
        let now = Self.clock()
        if now - lastSing[i] < 3 { diag(what, jelly, "hush sing"); return nil }
        let c = JellyRoster.speciesOf(slot: jelly)
        let n = JellyVoiceSet.borrowed(JellyVoiceSet.index(character: c))
        let real = "sing_jelly\(n)"
        let name = url(real) != nil ? real : "lala_jelly\(n)"
        lastSing[i] = now; lastVoice[i] = now; lastEmoteVoice[i] = now
        diag(what, jelly, nil, v: 0.8 * level)
        fire(name, volume: 0.8 * level, pan: panFor(x: x), rate: JellyVoiceSet.rate(character: c, .lala))
        return name
    }

    /// The bath's creature voice (Bath/BathVoices.swift): one of the existing voice clips (`v`, its variant), in the voice set of the Jelly in
    /// `jelly`'s slot. Past the shared gates (muted / background / level) and its own 0.9 s gap per Jelly; stamps `lastVoice` / `lastContextVoice` so no ambient voice lands on it.
    /// Returns whether it was fired (the bath's plan only remembers a vocal that played). `soft` = the quiet idle one. Logged `bath:<voice>`.
    static let bathVoiceGain: Float = 0.7, bathVoiceSoftGain: Float = 0.5, bathVoiceGap: Double = 0.9
    @ObservationIgnored private var lastBathVoice: [Double] = [-100, -100, -100]
    @discardableResult
    func bathVoice(jelly: Int, _ v: JellyVoice, variant: Int = 1, soft: Bool = false, x: Float = 0) -> Bool {
        let what = "bath:\(v.rawValue)"
        Self.requestTap?(what)
        let name = JellyRoster.name(slot: jelly)
        CaptionCenter.shared.post(SoundCaptions.voice(v, name: name))          // a11y: captions even when muted
        if let w = gateWhy() { diag(what, jelly, w); return false }
        let level = settings.sfxLevel * duck.gain
        let i = min(max(jelly, 0), 2)
        let now = Self.clock()
        if now - lastBathVoice[i] < Self.bathVoiceGap { diag(what, jelly, "hush bath"); return false }
        lastBathVoice[i] = now; lastVoice[i] = now; lastContextVoice[i] = now
        let c = JellyRoster.speciesOf(slot: jelly)
        let gain = (soft ? Self.bathVoiceSoftGain : Self.bathVoiceGain) * level
        diag(what, jelly, nil, v: gain)
        fire(JellyVoiceSet.file(character: c, v, variant: variant), volume: gain, pan: 0, rate: JellyVoiceSet.rate(character: c, v))
        return true
    }

    @ObservationIgnored private var lastSleepAny: Double = -100
    @ObservationIgnored private var lastContextVoice: [Double] = [-100, -100, -100]
    /// The context voices (curious / ooh / hum / hello / yawn / yay / uhoh): a short call that fits what the Jelbie is doing, in the home room only. They ADD variety:
    /// they wait for the ambient voice's gap (1 s) and their own (2.2 s), and an ambient chirp waits 0.5 s after one, so a Jelbie never plays two voices at once.
    func contextVoice(jelly: Int, _ v: JellyVoice, chance: Double = 1, x: Float = 0) {
        if Self.hushTableSetup { return }
        Self.requestTap?("voice:\(v.rawValue)")
        let what = "voice:\(v.rawValue)"
        guard v.isContext || v == .happy else { diag(what, jelly, "notContext"); return }          // (.happy: the playful idle moves, where the giggle used to be)
        if let w = gateWhy() { diag(what, jelly, w); return }
        guard director.scene == .none, raceScene == .none else { diag(what, jelly, "scene \(director.scene) race \(raceScene)"); return }
        let level = settings.sfxLevel * duck.gain
        let i = min(max(jelly, 0), 2)
        let now = Self.clock()
        if now - lastVoice[i] < (v == .happy ? 2.2 : 1.0) { diag(what, jelly, "hush lastVoice"); return }          // (a happy chirp keeps the chirp's own 2.2 s gap)
        if now - lastContextVoice[i] < 2.2 { diag(what, jelly, "hush context"); return }
        if now - lastEmoteVoice[i] < Self.emoteVoiceHush { diag(what, jelly, "hush emote"); return }
        let p = atHome && HomeVoiceTuning.enabled ? HomeVoiceTuning.homeChance(chance) : chance          // (at home every context voice's chance x1.3, at least 0.45 when its base is >= 0.1; one central place)
        guard Double.random(in: 0..<1) < p else { diag(what, jelly, "chance"); return }
        diag(what, jelly, nil)
        lastContextVoice[i] = now
        if v == .happy { lastVoice[i] = now }          // (it is a chirp: the ambient / next chirp waits its 2.2 s)
        CaptionCenter.shared.post(SoundCaptions.voice(v, name: JellyRoster.name(slot: jelly)))
        let c = JellyRoster.speciesOf(slot: jelly), j = min(max(jelly, 0), 2)
        var variant = 1
        if v.hasVariants { repeat { variant = Int.random(in: 1...3) } while variant == lastVariant[j][v.rawValue] ?? 0 }          // (a repeat of the same voice differs)
        lastVariant[j][v.rawValue] = variant
        fire(JellyVoiceSet.file(character: c, v, variant: variant), volume: 0.7 * level, pan: panFor(x: x), rate: JellyVoiceSet.rate(character: c, v))
    }
    @ObservationIgnored private var lastVariant: [[String: Int]] = [[:], [:], [:]]

    /// The WIN cheer (a first place, BlobBrain+Win.swift): the Jelmiko's own `yay` voice, always (no chance roll), in the race / Show scenes too (`contextVoice` is the home room's only).
    /// Past the gates (muted / not started / level) like every voice; it takes the voice slots, so an ambient chirp does not talk over it.
    func winVoice(jelly: Int, x: Float = 0) {
        Self.requestTap?("voice:yay")
        let what = "voice:yay@win"
        CaptionCenter.shared.post(SoundCaptions.voice(.yay, name: JellyRoster.name(slot: jelly)))
        if let w = gateWhy() { diag(what, jelly, w); return }
        let level = settings.sfxLevel * duck.gain
        let i = min(max(jelly, 0), 2)
        let now = Self.clock()
        lastVoice[i] = now; lastContextVoice[i] = now
        diag(what, jelly, nil, v: 0.8 * level)
        let c = JellyRoster.speciesOf(slot: jelly), j = i
        var variant = 1
        repeat { variant = Int.random(in: 1...3) } while variant == lastVariant[j]["yay"] ?? 0
        lastVariant[j]["yay"] = variant
        fire(JellyVoiceSet.file(character: c, .yay, variant: variant), volume: 0.8 * level, pan: panFor(x: x), rate: JellyVoiceSet.rate(character: c, .yay))
    }

    @ObservationIgnored private var lastRegularVoice: Double = 0
    /// A café regular's voice (by species character, not roster slot): the same chirp / babble files.
    /// A café guest's voice (cafe-regulars-r1: a background murmur at another table, half the volume of the player's own Jelmiko; `quiet` = the pair's shorter hush, so two guests can take turns).
    func chirp(character: Int, _ v: JellyVoice, quiet: Bool = false) {
        guard !muted, started, active else { return }
        let level = settings.sfxLevel * duck.gain
        guard level > 0.01 else { return }
        let now = Self.clock()
        if now - lastRegularVoice < (quiet ? 1.0 : 2.2) { return }
        lastRegularVoice = now
        fire(JellyVoiceSet.file(character: character, v), volume: 0.3 * level, pan: 0)
    }

    /// Haptics' touch transients -> squish / boop / wobble (the pairing HapticDriver.soundHook promised).
    private var letGoRing = LetGoRing()

    func touch(kind: String, intensity: Float, gain: Float = 1) {
        guard !muted, started else { return }
        switch kind {
        case "wobble": play(.wobble, volume: (0.5 + 0.5 * min(1, intensity * 1.5)) * gain)
        case "impact": play(.squish, volume: (0.6 + 0.4 * min(1, intensity)) * gain)
        case "letgo":
            guard letGoRing.shouldSound(now: CACurrentMediaTime()) else { return }
            play(.letgo, volume: min(1, TouchSound.letGoBase + TouchSound.letGoSlope * intensity) * gain)
        default:
            if intensity >= 0.85 { play(.boop, volume: 0.9 * gain) }
            else if intensity >= 0.28 { play(.squish, volume: (0.55 + 0.5 * intensity) * gain) }
        }
    }

    // MARK: music

    private func loopPlayer(_ name: String) -> (player: AVAudioPlayer, fader: Fader)? {
        guard let u = url(name), let p = try? AVAudioPlayer(contentsOf: u) else { return nil }
        p.numberOfLoops = -1
        p.volume = 0
        p.prepareToPlay()
        return (p, Fader())
    }

    private func trackLength(_ t: MusicTrack) -> Double {
        if let l = lengths[t] { return l }
        let l = url(t.rawValue).flatMap { try? AVAudioPlayer(contentsOf: $0).duration } ?? 90
        lengths[t] = l
        return l
    }

    private func refreshNowPlaying() {
        let n = NowPlaying.make(muted: muted, musicOn: settings.musicOn, musicVolume: settings.musicVolume, otherAudioPlaying: otherAudioPlaying,
                                mode: director.mode, scene: director.scene, current: director.current, inGap: director.gapLeft != nil, layerOn: director.layerOn, sceneTrack: director.sceneTrack)
        if n != nowPlaying { nowPlaying = n }
    }

    /// Skip to the next song (crossfade `MusicDirector.skipFade`). Does nothing when the row says Skip is disabled.
    func skipTrack() {
        refreshNowPlaying()
        guard nowPlaying.canSkip, started, active else { return }
        let wasLayer = director.layerOn
        let outgoing = decks.count
        perform(director.skip())
        // The play layer ducked the playlist to x0.12 and skip() drops that duck; the song just skipped must not jump louder as it fades out.
        if wasLayer { for i in 0..<min(outgoing, decks.count) { decks[i].fader.level = min(decks[i].fader.level, Float(MusicDirector.layerDuck)) } }
    }

    private func perform(_ events: [MusicEvent]) {
        if flightHeld { flightEvents += events; return }          // (`-MicVariant inFlight`: a track start / stop waits for the switch to return)
        defer { refreshNowPlaying() }
        for e in events {
            eventLog.append(e); if eventLog.count > 40 { eventLog.removeFirst() }
            switch e {
            case .playTrack(let t, let fade):
                slog("room track ask \(t.rawValue) fade=\(String(format: "%.2f", fade))")
                for i in decks.indices { decks[i].fader.ramp(to: 0, over: fade) }
                guard let u = url(t.rawValue), let p = try? AVAudioPlayer(contentsOf: u) else { break }
                p.volume = 0
                p.prepareToPlay()
                if lengths[t] == nil { lengths[t] = p.duration }          // (the length of the player just opened: trackLength need not open a throwaway one)
                if active { p.play() }
                NSLog("[audio] room track %@ started: isPlaying=%d volume=%.2f", t.rawValue, p.isPlaying, p.volume)
                var f = Fader(); f.snap(0); f.ramp(to: 1, over: fade)
                decks.append(Deck(player: p, fader: f, track: t))
            case .fadeOutMain(let fade):
                for i in decks.indices { decks[i].fader.ramp(to: 0, over: fade) }
            case .layerOn(let fade):
                if layer == nil { layer = loopPlayer("lofi_play") }
                layer?.player.currentTime = 0
                if active { layer?.player.play() }
                layer?.fader.ramp(to: 1, over: fade)
            case .layerOff(let fade):
                layer?.fader.ramp(to: 0, over: fade)
            case .sceneOn(let t, let fade):
                if _sceneEngineDisabled { break }
                slog("scene track ask \(t.rawValue) fade=\(String(format: "%.2f", fade))")
                if scene == nil { scene = SceneMusicEngine() }
                scene?.play(t, fade: fade)
            case .sceneOff(let fade):
                JLog.audio("scene off ask fade=\(String(format: "%.2f", fade))")
                scene?.stopAll(fade: fade)
            }
        }
    }

    @ObservationIgnored private var crossGate = CrossfadeClockGate()
    @ObservationIgnored private var crossTrack: MusicTrack?
    @ObservationIgnored private var heardGate = HeardGate()
    @ObservationIgnored private var layerGate = IntervalGate(every: 0.5)
    /// Dev A/B (`-PerfOldAudioReads 1`, dev builds only): every player read on every tick, as before the read gates.
    static let oldReads = DevArgs.enabled && UserDefaults.standard.bool(forKey: "PerfOldAudioReads")

    private func tick() {
        stateLine()
        guard started else { return }
        let now = CACurrentMediaTime()
        let dt = min(now - lastTick, 0.25)
        let clamped = now - lastTick > 0.25
        lastTick = now
        guard active else { return }
        DayClock.shared.refresh()
        duck.update(dt: dt)
        if stormDuck < 1 {          // the music dips at a rumble and comes back over a few seconds
            stormDuckClock += dt
            stormDuck = min(1, stormDuckLow + (1 - stormDuckLow) * Float(max(0, stormDuckClock - 0.4) / AudioMix.stormDuckBack))
            if stormDuck >= 1 { stormDuckLow = 1 }
        }
        if danceGain != danceTarget {
            let step = Float(dt) / (danceTarget < danceGain ? 1.0 : 2.0)
            danceGain = danceTarget < danceGain ? max(danceTarget, danceGain - step) : min(danceTarget, danceGain + step)
        }
        let held = flightHeld
        if held { flightWasHeld = true; flightDt += dt }
        else if flightWasHeld { flightCatchUp(dt: dt) }
        var inp = input
        inp.phase = DayPhase.of(hour: DayClock.shared.hour)
        inp.bedtime = SleepHours.isNight(hour: DayClock.shared.hour)
        // the crossfade into the next song is timed from the player that really plays the current one (a frame hitch must not outrun the file)
        // (the player is asked every tick only inside the last seconds before the crossfade; twice a second otherwise: AudioReadGate.swift, `-PerfOldAudioReads 1` = every tick as before)
        if held { crossGate.invalidate() }
        else if let cur = director.current {
            let changed = cur != crossTrack; crossTrack = cur
            if Self.oldReads || crossGate.shouldRead(dt: dt, remaining: director.crossfadeIn, trackChanged: changed, clamped: clamped),
               let d = PerfMeter.sub("audio.tick.read", { decks.last(where: { $0.track == cur && $0.fader.target > 0 && $0.player.isPlaying }) }) { director.syncElapsed(PerfMeter.sub("audio.tick.read") { d.player.currentTime }) }
        } else { crossTrack = nil }
        let modeBefore = director.mode
        let ev = director.update(dt: dt, input: inp)
        musicDiag(ev, from: modeBefore, bedtime: inp.bedtime, napping: inp.allNapping)
        perform(ev)
        resumeFade = min(1, resumeFade + Float(dt) / Self.resumeFadeSeconds)
        homeAmbience = HomeAmbience.slew(homeAmbience, scene: director.scene, dt: dt)
        if held { watchdog.reset(); heardGate.invalidate() }
        else if !micSession, musicLevelNow > 0.01 {
            let wantsRoom = director.scene == .none && director.current != nil && director.gapLeft == nil
            let wantsScene = director.sceneTrack != nil && director.scene != .none && !director.scene.isSilentScreen
            let shouldPlay = wantsRoom || wantsScene
            // (only the answer that is used is asked, and only while music is wanted; a heard answer is trusted for half a second, a not-heard one is re-asked every tick)
            let heard: Bool
            if !shouldPlay { heardGate.invalidate(); heard = false }
            else if Self.oldReads { heard = PerfMeter.sub("audio.tick.read") { wantsRoom ? deckPlaying : (director.sceneTrack.map { scene?.isPlaying($0) ?? false } ?? false) } }
            else { heard = heardGate.heard(dt: dt, key: wantsRoom ? 1 : 2) { PerfMeter.sub("audio.tick.read") { wantsRoom ? deckPlaying : (director.sceneTrack.map { scene?.isPlaying($0) ?? false } ?? false) } } }
            if watchdog.update(dt: dt, shouldPlay: shouldPlay, isPlaying: heard) {
                slog("watchdog: \(wantsRoom ? "room music" : "scene \(director.sceneTrack?.rawValue ?? "?")") not playing for \(MusicWatchdog.grace) s, restarting")
                if sessionRetry == nil { resumeAfterInterruption(verify: true, fadeIn: false) }          // a session retry in flight resumes by itself: don't hammer it every 5 s
            }
        } else { watchdog.reset(); heardGate.invalidate() }
        sceneGuardTick(dt: dt)
        mainSlew.update(mode: director.modeGain(playing: input.playing), duck: director.duckGain, dt: dt)
        for i in decks.indices { decks[i].fader.update(dt: dt) }
        let carried = held ? 0 : flightDt          // (time the scene engine / crowd did not get during a flight; 0 without the variant)
        if !held { scene?.update(dt: dt + carried) }
        layer?.fader.update(dt: dt); ambDay?.fader.update(dt: dt); ambEve?.fader.update(dt: dt)
        if held { return }          // (`-MicVariant inFlight`: the faders and the duck kept their clocks; no player / scene engine call, no level write until the switch has returned)
        tickCrowd(dt: dt + carried)
        flightDt = 0
        decks.removeAll { d in
            if d.fader.level <= 0.0001 && d.fader.target == 0 { PerfMeter.sub("audio.tick.stop") { d.player.stop() }; return true }
            return false
        }
        if let l = layer, l.fader.level <= 0.0001, l.fader.target == 0, Self.oldReads || layerGate.fire(dt: dt), PerfMeter.sub("audio.tick.read", { l.player.isPlaying }) { PerfMeter.sub("audio.tick.stop") { l.player.pause() } }
        applyLevels()
    }

    // MARK: the scene music guard (show-perfect-r1)

    /// While a Show round (or any scene) wants music, the scene voice is checked twice a second: the engine runs, the node plays and its render clock advances. A voice that is not healthy for
    /// `guardBadSeconds` is rebuilt (never stacked: the rebuild drops the old voice first) and the event is written to JLog. Also: the session category is put back after the voice input / mic changed it.
    static let guardBadSeconds = 0.75, guardCheckEvery = 0.5
    @ObservationIgnored private var guardClock = 0.0
    @ObservationIgnored private var guardBad = 0.0
    @ObservationIgnored private var guardCooldown = 0.0
    @ObservationIgnored private var interruptedSince: Double?
    @ObservationIgnored private(set) var guardRestarts = 0
    @ObservationIgnored var guardLast = ""
    func guardNudge() { guardBad = max(guardBad, Self.guardBadSeconds - 0.5); guardClock = Self.guardCheckEvery }
    @ObservationIgnored private var guardFailStreak = 0
    @ObservationIgnored private var guardCategoryBad = 0.0
    @ObservationIgnored private var guardLevelLog = -100.0
    private func sceneGuardTick(dt: Double) {
        guard MusicWatchdog.on else { return }
        if flightHeld { guardBad = 0; guardCategoryBad = 0; return }          // (`-MicVariant inFlight`: no scene / session read while a mic switch is in flight)
        guardClock += dt
        guard guardClock >= Self.guardCheckEvery else { return }
        let elapsed = guardClock; guardClock = 0
        if guardCooldown > 0 { guardCooldown -= elapsed; return }
        if let i = interruptedSince, CACurrentMediaTime() - i > 25 { interruptedSince = nil }          // (an interruption whose end never came: judge again)
        guard !muted, started, active, !micSession, interruptedSince == nil, sessionRetry == nil, !pendingResume, settings.musicOn,
              let t = director.sceneTrack, director.scene != .none, !director.scene.isSilentScreen, !_sceneEngineDisabled else { guardBad = 0; guardCategoryBad = 0; return }
        refreshOtherAudio()          // (a stale "someone else is playing" is what silences the game's music for good)
        if musicLevelNow <= 0.01 { guardBad = 0; return }
        let m = musicLevelNow * duck.gain * AudioMix.music * danceGain * stormDuck * resumeFade
        if m < 0.01, CACurrentMediaTime() - guardLevelLog > 5 {          // wanted, playing at the engine, and still inaudible: say which factor holds it down
            guardLevelLog = CACurrentMediaTime()
            JLog.audio("guard: scene \(t.rawValue) wanted but the level is \(String(format: "%.3f", m)): setting=\(String(format: "%.2f", musicLevelNow)) duck=\(String(format: "%.2f", duck.gain)) dance=\(String(format: "%.2f", danceGain)) storm=\(String(format: "%.2f", stormDuck)) resume=\(String(format: "%.2f", resumeFade)) other=\(otherAudioPlaying)")
        }
        if !earsSession {          // the voice input / mic changed the category and did not put it back (for 1.5 s: a mic bring-up is allowed its moment): put it back
            let s = AVAudioSession.sharedInstance()
            let plan = SessionPolicy.plan(musicOn: settings.musicOn, otherAudioPlaying: otherAudioPlaying, micActive: false)
            if s.category != plan.category || s.categoryOptions != plan.options {
                guardCategoryBad += elapsed
                if guardCategoryBad > 1.5 {
                    guardCategoryBad = 0
                    JLog.audio("guard: session category is \(s.category.rawValue)/\(s.categoryOptions.rawValue), not \(plan.category.rawValue)/\(plan.options.rawValue): putting it back")
                    setUpSession(offMain: true)
                }
            } else { guardCategoryBad = 0 }
        }
        guard let sc = scene else { guardBad += elapsed; if guardBad > Self.guardBadSeconds { guardFix(t, why: "no scene engine", absent: true) }; return }
        switch sc.health(of: t) {
        case .healthy, .loading: guardBad = 0; guardFailStreak = 0
        case .absent:
            guardBad += elapsed
            if guardBad > Self.guardBadSeconds { guardFix(t, why: "no voice for \(t.rawValue)", absent: true) }
        case .stalled(let why):
            guardBad += elapsed
            if guardBad > Self.guardBadSeconds { guardFix(t, why: why) }
        }
    }
    private func guardFix(_ t: SceneTrack, why: String, absent: Bool = false) {
        guardBad = 0; guardCooldown = 1.0; guardRestarts += 1; guardFailStreak += 1
        guardLast = why
        JLog.audio("guard restart #\(guardRestarts) (streak \(guardFailStreak)): scene \(t.rawValue) \(why)")
        NSLog("[audio] guard restart: scene %@ %@", t.rawValue, why)
        if guardFailStreak >= 3 || scene == nil { recreateSceneEngine(why: "guard restarts keep failing (\(why))"); guardFailStreak = 0 }          // (a dead engine is not asked again and again: a new one)
        if absent || scene?.current != t { perform([.sceneOn(t, fade: 0.6)]) } else { scene?.rebuild(reason: why) }
    }
    /// A new `SceneMusicEngine` (after a media services reset, or restarts that keep failing); the scene's voice is asked for again by the next guard / ensure pass.
    private func recreateSceneEngine(why: String) {
        JLog.audio("scene engine recreated: \(why)")
        scene?.shutdown()
        scene = _sceneEngineDisabled ? nil : SceneMusicEngine()
    }
    /// Test / dev hooks (the fault injection).
    func _guardHealth(_ t: SceneTrack) -> SceneMusicEngine.Health? { scene?.health(of: t) }
    func _injectEngineStop() { scene?._injectEngineStop() }
    func _injectMediaServicesReset() { NotificationCenter.default.post(name: AVAudioSession.mediaServicesWereResetNotification, object: AVAudioSession.sharedInstance()) }
    func _scenePeak(_ seconds: Double) async -> Float { await scene?._peak(over: seconds) ?? 0 }
    func _simulateInterruption(began: Bool, shouldResume: Bool) {
        var info: [AnyHashable: Any] = [AVAudioSessionInterruptionTypeKey: (began ? AVAudioSession.InterruptionType.began : .ended).rawValue]
        if !began { info[AVAudioSessionInterruptionOptionKey] = shouldResume ? AVAudioSession.InterruptionOptions.shouldResume.rawValue : 0 }
        NotificationCenter.default.post(name: AVAudioSession.interruptionNotification, object: AVAudioSession.sharedInstance(), userInfo: info)
    }
    func _simulateRouteChange(reason: AVAudioSession.RouteChangeReason) {
        NotificationCenter.default.post(name: AVAudioSession.routeChangeNotification, object: AVAudioSession.sharedInstance(), userInfo: [AVAudioSessionRouteChangeReasonKey: reason.rawValue])
    }
    var _sceneVoiceCount: Int { scene?._voiceCount ?? 0 }

    private func applyLevels() {
        guard started else { return }
        if flightHeld { return }          // (`-MicVariant inFlight`: no player volume write / read; the first tick after the flight writes every level once)
        let m = musicLevelNow * duck.gain * AudioMix.music * danceGain * stormDuck * resumeFade
        let main = Float(mainSlew.gain)
        var loud: Float = 0
        // (the sub-spans separate the AVAudioPlayer volume writes from the isPlaying / volume reads; same calls, same order)
        for d in decks { let v = equalPower(d.fader.level) * main * m; PerfMeter.sub("audio.levels.write") { d.player.volume = v }; if PerfMeter.sub("audio.levels.read", { d.player.isPlaying }) { loud = max(loud, PerfMeter.sub("audio.levels.read") { d.player.volume }) } }
        if let l = layer { let v = l.fader.level * m * 1.1; PerfMeter.sub("audio.levels.write") { l.player.volume = v } }
        scene?.setLevel(m)
        if let l = layer, PerfMeter.sub("audio.levels.read", { l.player.isPlaying }) { loud = max(loud, PerfMeter.sub("audio.levels.read") { l.player.volume }) }
        if let sc = scene { loud = max(loud, sc.loudest) }       // the scene music (race, town, drill) counts too
        speakerMusicLevel = loud
        Ears.shared.speakerMusicLevel(loud)
        // ambience follows the clock blend continuously (day room by day, evening room evening + night)
        let b = DayClock.shared.blend
        let a = musicLevelNow * duck.gain * AudioMix.ambience * resumeFade
        let cafeQuiet = homeAmbience          // the café has its own music: the home room's ambience bed fades off there (and back on leaving, whatever the exit)
        PerfMeter.sub("audio.levels.write") {
            ambDay?.player.volume = Float(b.morning + b.day) * a * cafeQuiet
            ambEve?.player.volume = Float(b.evening + b.night) * a * cafeQuiet
        }
    }
}

/// Owns the opening story's players on a dedicated serial queue (not `AudioSessionQueue`: main-thread code does `.sync` on that one). A `stop`
/// queued after a `play` always runs after it, so nothing can start after a skip.
nonisolated final class OpeningAudioPlayers: @unchecked Sendable {
    private let queue = DispatchQueue(label: "io.mgsllc.BobV1.openingAudio", qos: .userInitiated)
    private var players: [String: AVAudioPlayer] = [:]   // queue only
    private var counter = 0                              // queue only

    func play(url: URL, name: String, target: Float, fadeIn: TimeInterval, music: Bool) {
        queue.async { [self] in
            guard let p = try? AVAudioPlayer(contentsOf: url) else { return }
            p.volume = fadeIn > 0 ? 0 : target
            p.prepareToPlay(); p.play()
            if fadeIn > 0 { p.setVolume(target, fadeDuration: fadeIn) }
            if music { players[name]?.stop(); players[name] = p }
            else {
                counter += 1
                let key = name + "#\(counter)"
                players[key] = p
                queue.asyncAfter(deadline: .now() + 4) { [self] in players[key] = nil }
            }
        }
    }

    /// After a trip to the background: the music players (keys without `#`) that were paused in the middle of the track play on. A skip / the end empties
    /// `players`, so a story that is over never restarts.
    func resumeMusic() {
        queue.async { [self] in
            var music = 0
            for (key, p) in players where !key.contains("#") {
                music += 1
                let was = p.isPlaying, t = p.currentTime, d = p.duration
                var started = false
                if !was && t > 0.05 && t < d - 0.25 { let v = p.volume; p.volume = 0; started = p.play(); p.setVolume(v, fadeDuration: started ? 1.5 : 0) }          // (the same fade-in as every other return)
                #if DEBUG || JELBIES_DEV_ARGS || targetEnvironment(simulator)
                NSLog("[audio] opening music resume %@: wasPlaying=%d t=%.1f/%.1f play()=%d nowPlaying=%d", key, was, t, d, started, p.isPlaying)
                #endif
            }
            #if DEBUG || JELBIES_DEV_ARGS || targetEnvironment(simulator)
            NSLog("[audio] opening music resume: %d music player(s) held", music)
            #endif
        }
    }
    /// Tests: put a player in as the music `name`, and wait for everything queued so far.
    func _adopt(_ name: String, _ p: AVAudioPlayer) { queue.sync { players[name] = p } }
    func _drain() { queue.sync {} }

    func stop(fade: TimeInterval) {
        queue.async { [self] in
            let all = players
            players = [:]
            for (_, p) in all { p.setVolume(0, fadeDuration: fade) }
            queue.asyncAfter(deadline: .now() + fade + 0.05) { for (_, p) in all { p.stop() } }
        }
    }
}

#if DEBUG || JELBIES_DEV_ARGS || targetEnvironment(simulator)
// show-soak-r1: the Jelly Show soak probe's read-only view of the music (Dev/ShowSoakProbe.swift). Reads only.
extension AudioHub {
    struct SoakAudio {
        var muted: Bool, started: Bool, active: Bool, musicOn: Bool, musicVolume: Float
        var directorScene: String, directorTrack: String, engineCurrent: String, trackPlaying: Bool, loudest: Float
        var levelNow: Float, duck: Float, danceGain: Float, stormDuck: Float, resumeFade: Float, mainGain: Double
        var deckPlaying: Bool, inGap: Bool, roomTrack: String, micSession: Bool, otherAudio: Bool, engineRunning: Bool
        var jinglePlaying: Bool, guardRestarts: Int
    }
    func soakAudio() -> SoakAudio {
        let t = director.sceneTrack
        return SoakAudio(muted: muted, started: started, active: active, musicOn: settings.musicOn, musicVolume: settings.musicVolume,
                         directorScene: String(describing: director.scene), directorTrack: t?.rawValue ?? "-", engineCurrent: scene?.current?.rawValue ?? "-",
                         trackPlaying: t.map { scene?.isPlaying($0) ?? false } ?? false, loudest: scene?.loudest ?? 0,
                         levelNow: musicLevelNow, duck: duck.gain, danceGain: danceGain, stormDuck: stormDuck, resumeFade: resumeFade, mainGain: mainSlew.gain,
                         deckPlaying: deckPlaying, inGap: director.gapLeft != nil, roomTrack: director.current?.rawValue ?? "-", micSession: micSession,
                         otherAudio: otherAudioPlaying, engineRunning: scene?.engineRunning ?? false, jinglePlaying: jingle?.isPlaying ?? false, guardRestarts: guardRestarts)
    }
}
#endif
