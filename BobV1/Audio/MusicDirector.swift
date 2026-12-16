//
//  MusicDirector.swift
//  What music plays when: a pure state machine (no players, no clock). The audio engine feeds it dt + the situation each frame and carries out
//  the events it returns. Rules:
//    - day / morning: the day playlist, shuffled, no repeat until the whole pool has played;
//    - evening (17-21): an evening track first, then evening + day tracks at a lower volume; night (21-6): the lo-fi playlist;
//    - every Jelly napping in the daytime: lo-fi (quiet), back to the time-of-day music once one wakes; at bedtime hours (`MusicInput.bedtime`)
//      the song that plays simply runs on through falling asleep and waking (only the level eases; lo-fi follows when it ends): `keepSongAtBedtime`;
//    - after every 1 or 2 tracks a 30...90 s gap where only the room ambience plays; tracks crossfade over `fade` seconds;
//    - play layer (lofi_play): fades in ~1 s when the Jellies play / zoom, fades out 8...10 s after it calms; 2 min cooldown;
//      never at night (night only lifts the music volume a little while they play).
//    - screens: a `scene` (race, the final stretch, training, shop, town; Audio/SceneMusic.swift) fades the room music and the play layer out and plays
//      the scene's own track (crossfading between scenes); `results` is silence (a jingle plays); back to `none` the room music crossfades in again.
//

import Foundation

nonisolated enum MusicTrack: String, CaseIterable, Sendable {
    case day1 = "day_1", day2 = "day_2", day3 = "day_3", day4 = "day_4", day5 = "day_5"
    case day6 = "day_6", day7 = "day_7", day8 = "day_8", day9 = "day_9"          // new 2026-10-23 (isNew)
    case day10 = "day_10", day11 = "day_11", day12 = "day_12"                    // new 2026-11-01 (isNew)
    case evening1 = "evening_1", evening2 = "evening_2", evening3 = "evening_3"
    case evening4 = "evening_4", evening5 = "evening_5", evening6 = "evening_6"  // new 2026-11-01
    case night1 = "night_1", night2 = "night_2", night3 = "night_3", night4 = "night_4", night5 = "night_5"
    case night6 = "night_6", night7 = "night_7", night8 = "night_8"              // new 2026-11-01
    case day13 = "day_13", evening7 = "evening_7", night9 = "night_9"           // new 2026-11-16: lofi R&B, the user's picks on the music page ("Day b and evening b are ok add them along with the night song")
    case evening8 = "evening_8", night10 = "night_10"                             // new 2026-12-04: R&B sleep soul + chill evening R&B, owner picks
    case day14 = "day_14", evening9 = "evening_9", night11 = "night_11"           // new 2026-12-15: Peach Daydream, Amber Hush, Starlit Pillow (lofi R&B, owner picks: "Those are all excellent add them")
    case lofiPlay = "lofi_play"

    static let dayPool: [MusicTrack] = [.day1, .day2, .day3, .day4, .day5, .day6, .day7, .day8, .day9, .day10, .day11, .day12, .day13, .day14]
    static let eveningPool: [MusicTrack] = [.evening1, .evening2, .evening3, .evening4, .evening5, .evening6, .evening7, .evening8, .evening9]
    static let lofiPool: [MusicTrack] = [.night1, .night2, .night3, .night4, .night5, .night6, .night7, .night8, .night9, .night10, .night11]

    /// Display name (the sound panel's now-playing row).
    var title: String {
        switch self {
        case .day1: return "Soft Sunset"
        case .day2: return "Window Light"
        case .day3: return "Bubble Drift"
        case .day4: return "Pastel Haze"
        case .day5: return "Lazy Cloud"
        case .day6: return "Warm Static"
        case .day7: return "Sunny Chorus"
        case .day8: return "Bubble Pop"
        case .day9: return "Daydream Pads"
        case .day10: return "Sunbeam Keys"
        case .day11: return "Harp Hammock"
        case .day12: return "Skippy Strings"
        case .day13: return "Sun Nap"
        case .evening1: return "Golden Hour"
        case .evening2: return "Lamp Glow"
        case .evening3: return "Dusk Steps"
        case .evening4: return "Lamp Lighters"
        case .evening5: return "Violet Sky"
        case .evening6: return "Supper Glow"
        case .evening7: return "Porch Light"
        case .night1: return "Moon Nap"
        case .night2: return "Rainy Glass"
        case .night3: return "Sleepy Lamp"
        case .night4: return "Rain Hush"
        case .night5: return "Night Drift"
        case .night6: return "Lullaby Lantern"
        case .night7: return "Moonlit Hush"
        case .night8: return "Blanket Fort"
        case .night9: return "Moon Pillow"
        case .evening8: return "Golden Porch"
        case .night10: return "Sleep Soul"
        case .day14: return "Peach Daydream"
        case .evening9: return "Amber Hush"
        case .night11: return "Starlit Pillow"
        case .lofiPlay: return "Zoomies"
        }
    }
    /// Added 2026-10-23 (the user can veto any: remove the case, its pool entry and the m4a).
    var isNew: Bool {
        switch self { case .day6, .day7, .day8, .day9, .day10, .day11, .day12, .evening2, .evening3, .evening4, .evening5, .evening6,
             .night4, .night5, .night6, .night7, .night8, .day13, .evening7, .night9, .evening8, .night10, .day14, .evening9, .night11: return true; default: return false }
    }
}

nonisolated enum MusicMode: Equatable, Sendable {
    case day, evening, night, nap
    var usesLofi: Bool { self == .night || self == .nap }
}

nonisolated struct MusicInput: Equatable, Sendable {
    var phase: DayPhase = .day
    var allNapping = false
    var playing = false
    /// What the screen in front wants (race / training / shop / town); `.none` = the room.
    var scene: MusicScene = .none
    /// Sleeping hours (`SleepHours.isNight`, about 20:22-07:07): a sleep that starts now is the night's sleep, not a daytime nap.
    var bedtime = false
}

nonisolated enum MusicEvent: Equatable, Sendable {
    case playTrack(MusicTrack, fade: Double)
    case fadeOutMain(fade: Double)
    case layerOn(fade: Double)
    case layerOff(fade: Double)
    /// A screen's own track starts (fading in; the others fade out) / stops.
    case sceneOn(SceneTrack, fade: Double)
    case sceneOff(fade: Double)
}

nonisolated struct MusicDirector {
    var fade = 3.0
    /// Set by `resumed`: the next mode change after a return is immediate (the day may have moved on while he was away).
    private var snapPending = false
    var length: (MusicTrack) -> Double
    var rand: () -> Double
    /// Mode switches wait at least this long after the last one (a time-lapse or a Jelly waking and napping again must not flap the music).
    var minDwell = 5.0
    /// The user (2026-11-14): "When they go to sleep at night don't change the song keep the song that was going when they went to sleep".
    /// true = at bedtime hours the playing song runs on through the sleep moment and through a wake-up (only the level eases); false = the old
    /// behaviour (a new song at every mode change). Dev switch for an A/B on one build: `-NightSongOld 1` (AudioHub.init).
    var keepSongAtBedtime = true
    static let gapRange: ClosedRange<Double> = 30...90
    static let layerRelease: ClosedRange<Double> = 8...10
    static let layerCooldown = 120.0
    static let layerFadeIn = 1.0, layerFadeOut = 3.0

    private(set) var mode: MusicMode = .day
    private(set) var current: MusicTrack?
    private(set) var elapsed = 0.0
    private(set) var gapLeft: Double?
    private(set) var gapLength = 0.0
    private(set) var tracksSincePause = 0
    private(set) var tracksBeforeGap = 1
    private(set) var layerOn = false
    /// The screen scene that is playing (`.none` = the room's own music).
    private(set) var scene: MusicScene = .none
    /// The track playing for `scene` (park / cafe pick one of two at random on entering).
    private(set) var sceneTrack: SceneTrack?
    static let sceneFade = 1.2
    /// The species picker's loop: in over 1.5 s (under the opening's underscore going out), out over 1 s.
    static let pickerFadeIn = 1.5, pickerFadeOut = 1.0
    private(set) var cooldownLeft = 0.0
    private var calm = 0.0
    private var release = 9.0
    private var dwell = 100.0
    private var started = false
    private var eveningIntro = true
    private var bag: [MusicTrack] = []
    /// A playlist scene (the café): the shuffled tracks still to play and how long the current one has played.
    private var sceneBag: [SceneTrack] = []
    private(set) var sceneElapsed = 0.0
    private var eveningBag: [MusicTrack] = []
    private(set) var lastPlayed: MusicTrack?
    private(set) var played: [MusicTrack] = []

    init(length: @escaping (MusicTrack) -> Double = { _ in 90 }, rand: @escaping () -> Double = { Double.random(in: 0..<1) }) {
        self.length = length; self.rand = rand
    }

    static func mode(for input: MusicInput) -> MusicMode {
        if input.allNapping { return .nap }
        switch input.phase { case .morning, .day: return .day; case .evening: return .evening; case .night: return .night }
    }

    /// Volume of the main music for the situation (evening is quieter, the nap lo-fi is quiet, play at night lifts a little).
    static let layerDuck = 0.12
    /// The mode's own level (no play-layer duck): what the hub slews towards slowly, so a day -> evening -> night change is a ramp, never a step.
    func modeGain(playing: Bool = false) -> Double {
        var g: Double
        switch mode { case .day: g = 1; case .evening: g = 0.7; case .night: g = 0.75; case .nap: g = 0.5 }
        if mode == .night, playing { g *= 1.18 }
        return g
    }
    /// The play layer takes over (the playlist waits underneath at `layerDuck`).
    var duckGain: Double { layerOn ? Self.layerDuck : 1 }
    func mainGain(playing: Bool = false) -> Double { modeGain(playing: playing) * duckGain }
    var layerGain: Double { layerOn ? 1 : 0 }

    private mutating func nextTrack() -> MusicTrack {
        if mode == .evening, eveningIntro {          // an evening track opens the evening; none repeats until all have opened one
            eveningIntro = false
            if eveningBag.isEmpty { eveningBag = shuffled(MusicTrack.eveningPool, avoiding: lastPlayed) }
            let t = eveningBag.removeFirst()
            bag.removeAll { $0 == t }            // it must not come round again from the main bag
            lastPlayed = t
            return t
        }
        let pool = Self.pool(mode)
        bag.removeAll { !pool.contains($0) }
        if bag.isEmpty {
            bag = shuffled(pool, avoiding: lastPlayed)
        }
        if bag.count > 1, bag[0] == lastPlayed { bag.swapAt(0, 1) }
        let t = bag.removeFirst()
        lastPlayed = t
        return t
    }

    private static func pool(_ m: MusicMode) -> [MusicTrack] {
        m.usesLofi ? MusicTrack.lofiPool : m == .evening ? MusicTrack.eveningPool + MusicTrack.dayPool : MusicTrack.dayPool
    }

    /// Does the song that plays now (or the gap) simply run on across this mode change?
    private func keepsSong(to want: MusicMode, bedtime: Bool, afterReturn: Bool) -> Bool {
        guard keepSongAtBedtime else { return false }
        if mode.usesLofi && want.usesLofi { return true }          // night <-> nap: the same quiet playlist either way
        if afterReturn { return false }                           // back from away: the clock's music at once, as before
        if want == .nap { return bedtime }                        // falling asleep at bedtime hours keeps the song; a daytime nap still gets lo-fi
        if mode == .nap, let cur = current, Self.pool(want).contains(cur) { return true }   // waking while the kept song still plays and it fits the hour
        return false
    }

    private func shuffled(_ pool: [MusicTrack], avoiding last: MusicTrack?) -> [MusicTrack] {
        var b = pool
        for i in stride(from: b.count - 1, to: 0, by: -1) { b.swapAt(i, Int(rand() * Double(i + 1)) % (i + 1)) }
        if b.count > 1, b[0] == last { b.swapAt(0, b.count - 1) }
        return b
    }

    private mutating func startNext(_ ev: inout [MusicEvent], fade f: Double? = nil) {
        let t = nextTrack()
        current = t; elapsed = 0; gapLeft = nil
        played.append(t)
        ev.append(.playTrack(t, fade: f ?? fade))
    }

    /// Back from the background / an interruption. The gap clock froze while away, so a return mid-gap would give up to 90 s of silence: start the
    /// next track now (fading in over `fade`). Also when the room's music should be playing but no deck actually is (`deckPlaying` false).
    /// Does nothing while a screen's scene music is up (the hub re-checks the scene engine itself).
    mutating func resumed(deckPlaying: Bool, fade f: Double = 1.5) -> [MusicEvent] {
        snapPending = true          // the next `update` snaps to the clock's mood at once (no 3 s crossfade, no minDwell wait)
        guard started, scene == .none else { return [] }
        guard gapLeft != nil || !deckPlaying else { return [] }
        var ev: [MusicEvent] = []
        pickGapPlan()
        tracksSincePause = 0
        startNext(&ev, fade: f)
        return ev
    }

    /// The hub reports the real playback position of the deck that plays `current` (a hitch in the frame clock must not let the file end before the
    /// next track has started: the crossfade is timed from the player, not from the sum of dt).
    mutating func syncElapsed(_ t: Double) {
        guard current != nil, gapLeft == nil, t.isFinite, t >= 0 else { return }
        elapsed = max(elapsed, t)
    }

    /// Seconds until the playlist starts the next track (the crossfade point), nil in a gap / without a track.
    var crossfadeIn: Double? {
        guard let cur = current, gapLeft == nil else { return nil }
        return max(length(cur) - fade, 0.1) - elapsed
    }

    static let skipFade = 1.5          // crossfade on Skip
    static let skipMinInterval = 0.75  // taps inside this do nothing (each playTrack spawns a deck)
    private var sinceSkip = 100.0

    /// Skip to the next track of the current playlist (no repeat until the pool cycles). [] (nothing changes) while a screen's scene music is up,
    /// before the first update, or within `skipMinInterval` of the last skip. In a gap it ends the gap. The play layer is released so the new track is heard.
    mutating func skip(fade f: Double = MusicDirector.skipFade) -> [MusicEvent] {
        guard started, scene == .none || scene.isPlaylist, sinceSkip >= Self.skipMinInterval else { return [] }
        sinceSkip = 0
        var ev: [MusicEvent] = []
        if scene.isPlaylist {          // the café: the next track of ITS playlist, crossfaded
            if let t = nextSceneTrack() { ev.append(.sceneOn(t, fade: f)) }
            return ev
        }
        if layerOn { layerOn = false; cooldownLeft = Self.layerCooldown; ev.append(.layerOff(fade: f)) }
        tracksSincePause = 0
        pickGapPlan()
        startNext(&ev, fade: f)
        return ev
    }

    /// The next track of a playlist scene: shuffled, each once, and the first of a new shuffle is never the one that just played.
    private mutating func nextSceneTrack() -> SceneTrack? {
        let all = scene.tracks
        guard !all.isEmpty else { return nil }
        if sceneBag.isEmpty {
            var b = all
            for i in stride(from: b.count - 1, to: 0, by: -1) { b.swapAt(i, min(Int(rand() * Double(i + 1)), i)) }
            if b.count > 1, b.last == sceneTrack { b.swapAt(0, b.count - 1) }          // (the bag is popped from the back)
            sceneBag = b
        }
        let t = sceneBag.removeLast()
        sceneTrack = t; sceneElapsed = 0
        return t
    }

    /// Test seam: be in an ambience-only gap of `length` seconds.
    mutating func forceGap(_ length: Double) {
        guard started, scene == .none else { return }
        current = nil; gapLength = length; gapLeft = length
    }

    private mutating func pickGapPlan() {
        tracksBeforeGap = rand() < 0.5 ? 1 : 2
    }

    mutating func update(dt: Double, input: MusicInput) -> [MusicEvent] {
        var ev: [MusicEvent] = []
        dwell += dt
        sinceSkip += dt
        cooldownLeft = max(0, cooldownLeft - dt)

        // screens
        if input.scene != scene {
            let old = scene
            scene = input.scene
            if old == .none {                       // leaving the room: its music and the play layer fade out
                ev.append(.fadeOutMain(fade: Self.sceneFade))
                if layerOn { layerOn = false; cooldownLeft = Self.layerCooldown; ev.append(.layerOff(fade: Self.sceneFade)) }
                current = nil; gapLeft = nil; tracksSincePause = 0
            }
            let cands = scene.tracks
            sceneBag = []; sceneElapsed = 0
            if scene.isPlaylist { sceneTrack = nil; _ = nextSceneTrack() }
            else { sceneTrack = cands.isEmpty ? nil : cands[min(Int(rand() * Double(cands.count)), cands.count - 1)] }
            if let t = sceneTrack { ev.append(.sceneOn(t, fade: scene == .picker ? Self.pickerFadeIn : old == .none ? Self.sceneFade : (scene.isDanceSong ? 0.06 : 0.8))) }          // (a dance song comes in at once: its prompts are on its beats) }
            else if scene.isSilentScreen { ev.append(.sceneOff(fade: old == .picker ? Self.pickerFadeOut : 0.5)) }
            else {                                  // back in the room
                ev.append(.sceneOff(fade: old == .picker ? Self.pickerFadeOut : Self.sceneFade))          // (the picker's loop leaves in 1 s; the room theme comes in under it with its own fade)
                started = true; dwell = 0
                mode = Self.mode(for: input)
                if mode == .evening { eveningIntro = true }
                pickGapPlan()
                startNext(&ev)
            }
        }
        if scene.isPlaylist, let cur = sceneTrack {          // the café: on to the next track as this one ends (crossfaded)
            sceneElapsed += dt
            if sceneElapsed >= cur.loopEnd - Self.skipFade, let t = nextSceneTrack() { ev.append(.sceneOn(t, fade: Self.skipFade)) }
        }
        if scene != .none { return ev }          // a screen's music plays: no playlist, no play layer

        // mode
        let want = Self.mode(for: input)
        if !started {
            started = true
            mode = want
            if want == .evening { eveningIntro = true }
            pickGapPlan()
            startNext(&ev)
        } else if snapPending {
            snapPending = false
            if want != mode {
                if keepsSong(to: want, bedtime: input.bedtime, afterReturn: true) {
                    mode = want; dwell = 0
                } else {
                    if want == .evening { eveningIntro = true }
                    mode = want; dwell = 0
                    tracksSincePause = 0
                    startNext(&ev, fade: 0.4)
                }
            }
        } else if want != mode, dwell >= minDwell {
            if keepsSong(to: want, bedtime: input.bedtime, afterReturn: false) {
                mode = want; dwell = 0          // the song (or the gap) runs on; only the level follows the mode (modeGain)
            } else {
                if want == .evening { eveningIntro = true }
                mode = want; dwell = 0
                tracksSincePause = 0
                startNext(&ev)               // crossfade straight into the new mood's music (also ends a gap)
            }
        }

        // playlist
        elapsed += dt
        if var g = gapLeft {
            g -= dt
            if g <= 0 { gapLeft = nil; pickGapPlan(); startNext(&ev) } else { gapLeft = g }
        } else if let cur = current, elapsed >= max(length(cur) - fade, 0.1) {
            tracksSincePause += 1
            if tracksSincePause >= tracksBeforeGap {
                tracksSincePause = 0
                ev.append(.fadeOutMain(fade: fade))
                current = nil
                gapLength = Self.gapRange.lowerBound + rand() * (Self.gapRange.upperBound - Self.gapRange.lowerBound)
                gapLeft = gapLength
            } else {
                startNext(&ev)
            }
        }

        // play layer
        let night = mode.usesLofi
        if layerOn {
            calm = input.playing ? 0 : calm + dt
            if night || calm >= release {
                layerOn = false; cooldownLeft = Self.layerCooldown
                ev.append(.layerOff(fade: Self.layerFadeOut))
            }
        } else if input.playing && !night && cooldownLeft <= 0 {
            layerOn = true; calm = 0
            release = Self.layerRelease.lowerBound + rand() * (Self.layerRelease.upperBound - Self.layerRelease.lowerBound)
            ev.append(.layerOn(fade: Self.layerFadeIn))
        }
        return ev
    }
}


/// Smooths the main music's level between the director's targets so no mode change (day -> evening -> night -> nap) and no play-layer duck is a step
/// in the middle of a song: the mode level ramps at `modeRate` (full scale per second, 0.12 = a 0.3 change takes 2.5 s, inside the 3 s crossfade),
/// the duck falls fast (the play layer fades in over 1 s) and is released slowly (the layer fades out over 3 s). Pure; the hub calls `update` per tick.
nonisolated struct MainGainSlew: Equatable, Sendable {
    static let modeRate = 0.12, duckFall = 0.9, duckRise = 0.35
    private(set) var mode = 1.0, duck = 1.0
    private var primed = false
    var gain: Double { mode * duck }
    mutating func update(mode m: Double, duck d: Double, dt: Double) {
        guard primed else { mode = m; duck = d; primed = true; return }
        mode += min(max(m - mode, -Self.modeRate * dt), Self.modeRate * dt)
        let r = (d < duck ? Self.duckFall : Self.duckRise) * dt
        duck += min(max(d - duck, -r), r)
    }
}

/// Equal-power crossfade curve for a deck fader level 0...1 (a linear pair dips 3 dB in the middle of a crossfade): sin(level x pi/2).
nonisolated func equalPower(_ level: Float) -> Float { sinf(min(max(level, 0), 1) * .pi / 2) }
