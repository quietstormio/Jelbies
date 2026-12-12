//
//  GameCare+SkipNight.swift
//  "Sleep until morning": a cosy ~4 s cut-scene that skips the rest of the night on the game clock (never forced; the player can play through the night).
//    (timings below are the old ones; see NightSkipTuning: the sweep is now hidden under a full cover 5.6-7.6 and the cover fades out slowly 7.6-10.6, eased)
//    0.0-1.4  the room dims, everybody is asked to bed (the usual goodnight / sleep code, with the new sleep fidgets)
//    1.4-2.2  the view fades to a starry night with Zzz; anybody still up is put down while it is hidden
//    2.2      the clock jumps to 7:00 on the next Day; the needs / dirt catch up gently (the time-away curve: never starve); a sleepover guest is told to leave
//    2.2-4.2  the time-lapse runs to sunrise while the stars fade; 3.4 the soft chime and the Jelbies wake (stretches, yawns)
//  A tap skips to the end. Reduce Motion: a plain fade (0.5 in, jump, 0.5 out; no stars, no time-lapse).
//

import Foundation

enum NightSkipTuning {
    /// bedtime 0-1.5 (HUD fades out, room dims, everybody settles) | sleeping 1.5-4.8 (dim hold, lullaby fades in) | night to morning 4.8-7.6 (stars, jump at 5.6, 2 s time-lapse) | morning 7.6-9.1 (wake, HUD back)
    /// The whole clock sweep (jump 5.6, `lapse` 2 s) runs under the FULL cover (5.6-7.6); only then does the cover fade slowly (7.6-10.6, eased) onto the morning room, so the windows and the room light arrive together.
    static let dimEnd: Float = 1.5, sleepEnd: Float = 4.8, starsEnd: Float = 5.6, jumpAt: Float = 5.6, starsFade: Float = 7.6, wakeAt: Float = 7.6, total: Float = 10.6
    /// A tap: the cover eases to fully opaque (at the pace of the untapped scene's own darkening, 0.2 s at least), the clock lands behind it, then the SAME slow eased fade-out as the untapped ending runs (it is never shortened).
    static let tapCoverPerUnit: Float = 1.8          // seconds to close the whole cover (0.55 -> 1 takes 0.8 s, as in the untapped scene); never under tapCoverMin
    static let tapCoverMin: Float = 0.2
    /// Reduce Motion only: a tap runs the rest of its (already short, eased) fade at this speed.
    static let tapSpeed: Float = 3
    static let lapse: Double = 2.0
    /// A tap is ignored for the first second; the lullaby fades in over `musicFade` as the Jelbies settle.
    static let tapAfter: Float = 1.0, musicFade: TimeInterval = 1.5
    /// Reduce Motion
    static let rmIn: Float = 0.5, rmWake: Float = 0.7, rmTotal: Float = 1.3
    static let dimOpacity: Double = 0.55
}

struct NightSkipState {
    var active = false
    var t: Float = 0
    var reduce = false
    var timeDone = false, woke = false
    /// 1; `tapSpeed` after a Reduce Motion tap; huge on a return from the background.
    var speed: Float = 1
    /// A tap in the full cut-scene: seconds since the tap, and the cover / stars it started from.
    var tapped = false
    var tapT: Float = 0, tapDur: Float = 0, tapCover0: Double = 0, tapStars0: Double = 0
    /// 0...1 black-navy cover (dim -> full), and 0...1 how much of the starry art shows through it.
    var cover: Double = 0
    var stars: Double = 0
    /// Bumped each time the morning arrives (tests).
    var skips = 0
}

extension GameCare {
    static let nightClip = "night_to_morning_1"
    private var rosterActors: [JellyActor] { raceBook.actors.filter { $0.brain != nil && $0.id < max(jellies.count, 1) } }
    /// Every Jelbie in the roster is lying asleep (the goodnight is done): the moon button then offers the skip more loudly.
    var rosterAllAsleep: Bool { let a = rosterActors; return !a.isEmpty && a.allSatisfy { $0.brain?.isSleeping == true } }
    /// The "Sleep until morning" button is shown: evening on and all night, nothing else going on.
    var nightSkipOffered: Bool { !nightSkip.active && canBedtime && !LaunchGate.shared.visible && DayClock.shared.skipOffered }

    func startNightSkip() {
        guard nightSkipOffered else { return }
        nightSkip = NightSkipState(active: true, t: 0, reduce: A11ySettings.shared.reduceMotion)
        select.cancel()
        if !nightSkip.reduce { bedtimeAll() }
        AudioHub.shared.playClip(Self.nightClip, fadeIn: nightSkip.reduce ? 0 : NightSkipTuning.musicFade)          // the lullaby that swells into the morning chime and birds (follows the sound settings)
        CaptionCenter.shared.post("Lullaby, then morning birds")
    }

    /// A tap during the cut-scene: run the rest of it quickly (the cover still eases in, the morning arrives under it, the cover eases out).
    /// `force` (the app came back from the background) finishes everything now, with no sweep.
    func skipNightCutscene(force: Bool = false) {
        guard nightSkip.active, force || nightSkip.t >= NightSkipTuning.tapAfter else { return }
        AudioHub.shared.stopClip(Self.nightClip, fade: 0.4)
        if !force, !nightSkip.reduce {
            guard !nightSkip.tapped, nightSkip.t < NightSkipTuning.starsFade else { return }          // (a second tap, or a tap during the fade-out: nothing)
            nightSkip.tapped = true; nightSkip.tapT = 0; nightSkip.tapDur = max(NightSkipTuning.tapCoverMin, NightSkipTuning.tapCoverPerUnit * Float(1 - nightSkip.cover)); nightSkip.tapCover0 = nightSkip.cover; nightSkip.tapStars0 = nightSkip.stars
            return
        }
        if force {
            nightSkip.tapped = false
            nightSkip.speed = 1000
            nightSkip.t = nightSkip.reduce ? NightSkipTuning.rmTotal : NightSkipTuning.total
            tickNightSkip(dt: 0)
        } else { nightSkip.speed = NightSkipTuning.tapSpeed }
    }

    func tickNightSkip(dt: Float) {
        guard nightSkip.active else { return }
        var s = nightSkip
        s.t += dt * s.speed
        let T = NightSkipTuning.self
        func ease(_ x: Float) -> Double { let u = Double(min(max(x, 0), 1)); return u * u * (3 - 2 * u) }
        let fast = s.speed > 1          // a return from the background (or a Reduce Motion tap): no visible sweep, whatever the cover shows
        if s.tapped, !s.reduce {
            // a tap: cover (and stars) ease to full, the morning lands behind it, then the normal fade-out runs from its start
            s.tapT += dt
            let f = ease(s.tapT / s.tapDur)
            s.cover = s.tapCover0 + (1 - s.tapCover0) * f; s.stars = s.tapStars0 + (1 - s.tapStars0) * f
            if s.tapT >= s.tapDur {
                nightSkip = s
                if !nightSkip.timeDone { morningArrives(sweep: false) }
                DayClock.shared.endLapse()
                s = nightSkip
                s.tapped = false; s.t = T.starsFade; s.cover = 1; s.stars = 1
            }
            nightSkip = s
            return
        }
        if s.reduce {
            let up = ease(s.t / T.rmIn), down = 1 - ease((s.t - T.rmWake) / (T.rmTotal - T.rmWake))
            s.cover = s.t < T.rmWake ? up : down; s.stars = 0
            if s.t >= T.rmIn, !s.timeDone { nightSkip = s; morningArrives(sweep: false); s = nightSkip }
            if s.t >= T.rmWake, !s.woke { nightSkip = s; wakeForMorning(); s = nightSkip }
            if s.t >= T.rmTotal { s.cover = 0; s.active = false }
        } else {
            let t = s.t
            if t < T.dimEnd { s.cover = T.dimOpacity * ease(t / T.dimEnd); s.stars = 0 }
            else if t < T.sleepEnd { s.cover = T.dimOpacity; s.stars = 0 }
            else if t < T.starsEnd { let f = ease((t - T.sleepEnd) / (T.starsEnd - T.sleepEnd)); s.cover = T.dimOpacity + (1 - T.dimOpacity) * f; s.stars = f }
            else if t < T.starsFade { s.cover = 1; s.stars = 1 }
            else { let fl = (t - T.starsFade) / (T.total - T.starsFade); s.cover = 1 - ease(fl); s.stars = 1 - ease(fl / 0.45) }
            if t >= T.starsEnd - 0.2, !s.timeDone { nightSkip = s; putEveryoneDown() ; s = nightSkip }
            if t >= T.jumpAt, !s.timeDone { nightSkip = s; morningArrives(sweep: !fast); s = nightSkip }
            if t >= T.wakeAt, !s.woke { nightSkip = s; wakeForMorning(); s = nightSkip }
            if t >= T.total { s.cover = 0; s.stars = 0; s.active = false }
        }
        nightSkip = s
        if fast, s.timeDone, DayClock.shared.isLapsing { DayClock.shared.endLapse() }          // (a tap while the hidden sweep runs: the hour is already 7:00, stop drawing the sweep)
    }

    /// Anybody still on their feet lies down at once, while the cover hides it.
    private func putEveryoneDown() {
        for a in rosterActors { if let b = a.brain, !b.isSleeping, b.sleepEnabled { b.sleepBound = true } }          // (sleep anywhere: each lies where he stands; a later one yields to an earlier one's spot)
        defer { for a in rosterActors { a.brain?.sleepBound = false } }
        for a in rosterActors {
            guard let b = a.brain, !b.isSleeping, b.sleepEnabled else { continue }
            b.abortAll(a.sim, a.skinner); b.pending = nil
            b.sleepInstant(a.sim, a.skinner)
            nightRest.wanted.insert(a.id)
        }
        // a sleepover friend goes down with them (after the roster, so he joins the pile with the usual clearance); a day guest is not put to bed
        let g = guestBook
        if let v = guestBook.visit, v.kind == .sleepover, v.arrived, let a = g.actor, let b = a.brain, !b.isSleeping, b.sleepEnabled,
           g.phase == .here || g.phase == .walkingIn, !g.arrival.active, g.hugWait == nil {
            b.abortAll(a.sim, a.skinner); b.pending = nil
            b.sleepInstant(a.sim, a.skinner)
        }
    }

    /// The clock jumps to 7:00 on the next Day, and the night's worth of time catches the needs and dirt up gently.
    private func morningArrives(sweep: Bool) {
        guard !nightSkip.timeDone else { return }
        nightSkip.timeDone = true
        putEveryoneDown()
        let skippedHours = { let h = DayClock.shared.hour; return (h < GameClockTuning.wakeHour ? GameClockTuning.wakeHour : GameClockTuning.wakeHour + 24) - h }()          // game hours the jump covers (the clean day spends exactly these)
        DayClock.shared.skipToMorning(duration: NightSkipTuning.lapse, sweep: sweep)
        if !sweep { DayClock.shared.endLapse() }
        for j in jellies {
            j.needs.applyInAppTime(seconds: GameClockTuning.skippedNightAway); j.needs.save()
            j.grime.applyAway(seconds: GameClockTuning.skippedNightAway, cleanHoursPerSecond: skippedHours / GameClockTuning.skippedNightAway); j.grime.save()
            j.refreshLook(force: false)
        }
        // a sleepover guest leaves with the morning: the usual goodbye
        if let v = guestBook.visit, v.arrived, v.kind == .sleepover { guestBook.endNow(now: Date().timeIntervalSince1970) }
        nightSkip.skips += 1
    }

    /// The soft chime, and everybody wakes with the existing stretches and yawns.
    private func wakeForMorning() {
        guard !nightSkip.woke else { return }
        nightSkip.woke = true
        nightRest.wanted.removeAll(); nightRest.dayOnce.removeAll(); nightRest.nightWoken.removeAll()
        for a in rosterActors { if let b = a.brain, b.isSleeping { b.commandedGoodnight = false; b.sleepWake(groggy: true) } }
        noteInteraction()
    }
}
