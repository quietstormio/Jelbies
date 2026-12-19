//
//  NeedsCore.swift
//  The pure, UI-free half of the needs and grime rules, compiled into BOTH the app and the widget extension (Shared/ is a synchronized
//  folder of both targets), so the widget projects "time away" with exactly the arithmetic the app uses:
//  tiers, tunables, the away-decay curve and its floor, the away dirt / sparkle rules, mood and the wanted need.
//  Everything here is `nonisolated` so both modules (the app defaults to MainActor, the widget does not) see the same isolation.
//

import Foundation

nonisolated enum NeedKind: Int, CaseIterable, Sendable {
    case hunger, thirst, attention

    var title: String {
        switch self { case .hunger: return "Food"; case .thirst: return "Drink"; case .attention: return "Love" }
    }
}


nonisolated enum BlobMood: String, Sendable {
    case happy, okay, grumpy
    var word: String { switch self { case .happy: return "Happy"; case .okay: return "Okay"; case .grumpy: return "Grumpy" } }
}

/// How a need reads: Full > Normal > Hungry > Famished (the words differ per need).
nonisolated enum NeedTier: Int, CaseIterable, Sendable {
    case full, normal, hungry, famished
    func word(_ k: NeedKind) -> String {
        switch (k, self) {
        case (.hunger, .full): return "Full"
        case (.hunger, .hungry): return "Hungry"
        case (.hunger, .famished): return "Famished"
        case (.thirst, .full): return "Quenched"
        case (.thirst, .hungry): return "Thirsty"
        case (.thirst, .famished): return "Parched"
        case (.attention, .full): return "Content"
        case (.attention, .hungry): return "Lonely"
        case (.attention, .famished): return "Very lonely"
        default: return "Normal"
        }
    }
    static func of(level: Float) -> NeedTier {
        if level >= NeedsTuning.fullFrom { return .full }
        if level >= NeedsTuning.normalFrom { return .normal }
        return level >= NeedsTuning.famishedBelow ? .hungry : .famished
    }
}

/// Every tunable of the needs in one place.
nonisolated enum NeedsTuning {
    /// Real hours for a full need to run empty. A game day is 24 real minutes (GameClockTuning), and he should be hungry about TWICE a day: he WANTS food
    /// (level < 0.3, i.e. 0.7 of the way down) every ~12 real minutes = 12 game hours, so hunger empties in 0.3 h (was 3 h) and thirst, kept at 2/3 of it, in 0.2 h (was 2 h).
    static func hoursToEmpty(_ k: NeedKind) -> Double {
        switch k { case .hunger: return 0.3; case .thirst: return 0.2; case .attention: return 8 }          // attention (love) 4 -> 8 h: half as fast (2026-11-16)
    }
    /// Time AWAY has its own, gentler curve (the in-app rates above are unchanged): real hours for a full need to fall to empty, linearly
    /// (the floor stops it first). One-line changes: the six numbers below.
    /// Awake at leave: after 3 h away hunger 0.85, thirst 0.8125, attention 0.75; after 8 h hunger 0.60, thirst 0.50, attention 0.35 (its own floor) (daytime).
    static let awakeAwayHours: [Double] = [20, 16, 12]          // hunger, thirst, attention
    /// Asleep when the player left (napping or tucked in): food and water run down three times slower again; attention is unchanged so they still greet happily.
    static let asleepAwayHours: [Double] = [60, 48, 12]
    /// The rates for time that passes INSIDE the app (the trip clock, the skipped night): the old away curve, unchanged. Only a player leaving the game uses the
    /// awake / asleep numbers above. Named apart so the two cannot drift together.
    static let inAppAwayHours: [Double] = [10, 8, 12]
    static func awayHoursToEmpty(_ k: NeedKind, asleep: Bool = false, inApp: Bool = false) -> Double {
        (inApp ? inAppAwayHours : asleep ? asleepAwayHours : awakeAwayHours)[k.rawValue]
    }
    /// Named tiers (Nintendogs style): at or above `fullFrom` Full, at or above `normalFrom` Normal, at or above `famishedBelow` Hungry, else Famished.
    static let fullFrom: Float = 0.85
    static let normalFrom: Float = 0.5
    /// The Hungry / Famished boundary. The away floor IS this constant, so being away can never make him Famished / Parched / Neglected:
    /// that tier is reachable only by in-app neglect or exertion.
    static let famishedBelow: Float = 0.2
    /// Away decay never takes a need below this (and never raises one that was already lower).
    static let awayFloor: Float = famishedBelow
    /// Love's own away floor (2026-11-16): just above `wanting`, so time away alone never leaves them lonely-grumpy. In-app decay can still take it lower.
    static let attentionAwayFloor: Float = 0.35
    static func awayFloor(for k: NeedKind) -> Float { k == .attention ? attentionAwayFloor : awayFloor }
    /// Their own social sessions (a pair or group emote that ends well) give each of the player's own Jelmiko this much love, but only up to `socialLoveCap`.
    static let socialLoveGain: Float = 0.03
    static let socialLoveCap: Float = 0.8
    /// Hunger and thirst drain this many times faster while he hurries / runs / does zoomies, slide or scoot (a stand-in for walks and contests).
    static let exertionDrain: Double = 3
    /// Hunger and thirst drain this many times slower while he naps at night.
    static let napDrain: Float = 0.5
    /// Below this a need is "wanting" (bubble, grumpy).
    static let wanting: Float = 0.3
    /// All needs at or above this: happy.
    static let happy: Float = 0.6
    /// Attention per second while petting, and during the purr.
    static let petRate: Float = 0.05
    static let purrRate: Float = 0.15
    /// First launch ever: hunger is seeded wanting, the rest comfortably full.
    static let seedHunger: Float = 0.2
    static let seedOthers: Float = 0.85
    /// A Jelmiko that comes home NEW (the first gift, a Spring adoption, a first arrival from Camp's list) or comes back from Camp arrives with every need at the top:
    /// the Profile reads Full / Quenched / Content, no need bubble, no "needs you" dot. Needs then fall at the normal rate from that moment.
    static let seedArrival: Float = 1
    /// Seconds between automatic saves while playing.
    static let saveEvery: Float = 15
    static let defaultsKey = "BlobNeeds.v1"
}


/// Every tunable of the grime in one place.
nonisolated enum GrimeTuning {
    /// Dirt gained per 5 minutes of NORMAL roaming, and the world units that is (measured average roaming speed 0.198 u/s x 300 s, see TimeAwayTests; was 0.149 / 45 before the 2026-10-21 room-movement round, so the dirt per MINUTE is unchanged; 11-05: 0.02 -> 0.014 so they stay clean about 40% longer;
    /// 2026-11-15: 0.014 -> 0.0119, the user's "They get dirty too fast make it 15% slower": the first smudge (dirt 0.05) comes after about 21 minutes of normal roaming, was about 18. Time away is not touched).
    /// Exertion (run / zoomies / slide / scoot) is `exertionMul` times faster per unit walked.
    /// 2026-12-09, the user: "They also get dirty too fast, make it a little slower": every walking / running gain is divided by `dirtSlowdown` (1.4: each tier takes 1.4x as long; first smudge after about 29 minutes of normal roaming).
    /// The ONE knob for active dirt: dirtPerUnit, the exertion gain, WashQuality.roamSeconds all follow. Time away (awayDirt / awayDirtMax) is a separate rule and is not scaled.
    static let dirtSlowdown: Float = 1.4
    static let dirtPer5Min: Float = 0.0119 / dirtSlowdown
    /// 2026-12-12, the owner: "they get dirty too fast still. Let me get at least a day of clean after a bath, slow it down a little more", then "No make it last two days in the game" (48 game hours).
    /// After a wash he stays fully clean for `cleanDayHours` game hours (x the wash tier's cleanMul, so better washes still last proportionally longer; BlobGrime.cleanLeft),
    /// then walking / running dirt builds at `afterCleanDayMul` of the old rate (about 48 minutes of normal roaming to the first smudge after a plain bath, was 29). Time away's own rate is untouched.
    static let cleanDayHours: Double = 48
    static let afterCleanDayMul: Float = 0.3
    /// 2026-12-18, the owner: still too fast, "half": dirt after the clean time builds at HALF of the 12-12 rate (afterCleanDayMul 0.6 -> 0.3: about 96 minutes of normal roaming to the first smudge after a plain bath, was 48),
    /// and time away's dirt (awayDirt / awayDirtMax below) is halved the same way. The clean time and the wash tiers' proportions are untouched.
    static let roamUnitsPer5Min: Float = 60
    static let dirtPerUnit: Float = dirtPer5Min / roamUnitsPer5Min
    static let exertionMul: Float = 3
    /// Time away: +0.025 dirt per 2 h, at most +0.075 from one absence (12-18: half of the old +0.05 / +0.15).
    static let awayEvery: TimeInterval = 2 * 3600
    static let awayDirt: Float = 0.025
    static let awayDirtMax: Float = 0.075
    /// Coat tiers by dirt: below `cleanBelow` he is Clean / Beautiful; then Normal below `normalBelow`, Dirty below `dirtyBelow`, else Filthy.
    static let cleanBelow: Float = 0.05
    static let normalBelow: Float = 0.35
    static let dirtyBelow: Float = 0.7
    /// Seconds for a full room sparkle to fade out on its own (wall clock: the same rate in the room and away). It also ends when dirt reaches `cleanBelow`.
    static let sparkleFade: Float = 600
    static let saveEvery: Float = 15
    static let defaultsKey = "BlobGrime.v1"
}

/// How dirty he looks (the named tier of dirt + sparkle). `BlobGrime.CoatTier` is an alias of this.
nonisolated enum JellyCoatTier: Int, CaseIterable, Sendable {
    case beautiful, clean, normal, dirty, filthy
    var word: String { ["Beautiful", "Clean", "Normal", "Dirty", "Really dirty"][rawValue] }
    static func of(dirt: Float, sparkle: Float) -> JellyCoatTier {
        if dirt < GrimeTuning.cleanBelow { return sparkle > 0 ? .beautiful : .clean }
        if dirt < GrimeTuning.normalBelow { return .normal }
        return dirt < GrimeTuning.dirtyBelow ? .dirty : .filthy
    }
}

/// The away arithmetic, in one place. `BlobNeeds.applyAway` / `BlobGrime.applyAway` call these; the widget calls the same ones to project forward.
nonisolated enum AwayMath {
    /// Each need falls linearly on the away curve, stops at the floor, and a need already below the floor is left alone.
    /// `asleep`: the creature was asleep when the player left (hunger / thirst use the asleep rates). `attentionSeconds`: the seconds the attention
    /// need feels when they differ from `seconds` (an asleep creature's food and water count the whole absence; its attention keeps the night rule).
    static func needLevels(_ v: [Float], seconds: TimeInterval, attentionSeconds: TimeInterval? = nil, asleep: Bool = false, inApp: Bool = false) -> [Float] {
        var v = v
        for k in NeedKind.allCases where k.rawValue < v.count {
            let i = k.rawValue
            let s = k == .attention ? (attentionSeconds ?? seconds) : seconds
            let drop = Float(TimeAway.clamp(s) / (NeedsTuning.awayHoursToEmpty(k, asleep: asleep, inApp: inApp) * 3600))
            v[i] = max(min(max(v[i], 0), 1) - drop, min(v[i], NeedsTuning.awayFloor(for: k)))
            v[i] = min(max(v[i], 0), 1)
        }
        return v
    }
    /// Night hours (21:00-06:00) count `nightAwayFactor` on the needs: he slept through them, so an overnight absence is gentle.
    static let nightAwayFactor = 0.5
    /// Seconds of [from, to] that fall between 21:00 and 06:00 local time.
    static func nightSeconds(from: Date, to: Date, calendar cal: Calendar = .current) -> TimeInterval {
        guard to > from else { return 0 }
        var total: TimeInterval = 0
        var day = cal.startOfDay(for: from)
        var guardN = 0
        while day < to && guardN < 40 {
            guardN += 1
            guard let next = cal.date(byAdding: .day, value: 1, to: day),
                  let six = cal.date(byAdding: .hour, value: 6, to: day),
                  let nine = cal.date(byAdding: .hour, value: 21, to: day) else { break }
            for (a, b) in [(day, six), (nine, next)] {
                let lo = max(a, from), hi = min(b, to)
                if hi > lo { total += hi.timeIntervalSince(lo) }
            }
            day = next
        }
        return total
    }
    /// The away seconds the needs feel: the night part at half weight.
    static func needSeconds(from: Date, to: Date, calendar: Calendar = .current) -> TimeInterval {
        let total = max(0, to.timeIntervalSince(from))
        return total - nightSeconds(from: from, to: to, calendar: calendar) * (1 - nightAwayFactor)
    }
    /// Levels after the absence [from, to]. Awake at leave: night hours (21:00-06:00) count half on every need. Asleep at leave: food and water use the
    /// asleep rates over the WHOLE absence (no night discount on top); attention keeps today's night rule.
    static func needLevels(_ v: [Float], from: Date, to: Date, calendar: Calendar = .current, asleep: Bool = false) -> [Float] {
        let night = needSeconds(from: from, to: to, calendar: calendar)
        if asleep { return needLevels(v, seconds: max(0, to.timeIntervalSince(from)), attentionSeconds: night, asleep: true) }
        return needLevels(v, seconds: night)
    }
    /// Dirt gained from one absence: +0.05 per 2 h, at most +0.15.
    static func dirtGain(awaySeconds: TimeInterval) -> Float {
        min(GrimeTuning.awayDirtMax, Float(TimeAway.clamp(awaySeconds) / GrimeTuning.awayEvery) * GrimeTuning.awayDirt)
    }
    /// The room sparkle fades at the wall-clock rate.
    static func sparkle(_ s: Float, awaySeconds: TimeInterval) -> Float {
        max(0, s - Float(TimeAway.clamp(awaySeconds)) / GrimeTuning.sparkleFade)
    }
    static func mood(of levels: [Float]) -> BlobMood {
        if levels.contains(where: { $0 < NeedsTuning.wanting }) { return .grumpy }
        return levels.allSatisfy({ $0 >= NeedsTuning.happy }) ? .happy : .okay
    }
    static func wanted(in levels: [Float]) -> NeedKind? {
        var best: NeedKind?
        for k in NeedKind.allCases where levels[k.rawValue] < NeedsTuning.wanting {
            if best == nil || levels[k.rawValue] < levels[best!.rawValue] { best = k }
        }
        return best
    }
    /// Dirt and sparkle after `seconds` away (dirt grows, sparkle fades and ends once he is no longer clean).
    /// The clean day (GrimeTuning.cleanDayHours) is spent first, at `rate` game hours per away second (0 on the game clock: it stands still while the app is closed;
    /// 1 / 3600 while "Follow real clock" is on); returns the away seconds left to fade the Glow / dirty him and the game hours left. BlobGrime.applyAway uses this too.
    static func afterCleanDay(away: TimeInterval, cleanLeft: Double, rate: Double) -> (away: TimeInterval, cleanLeft: Double) {
        guard cleanLeft > 0 else { return (away, 0) }
        guard rate > 0 else { return (0, cleanLeft) }
        let used = min(away, cleanLeft / rate)
        let left = cleanLeft - used * rate
        return (away - used, left < 1e-9 ? 0 : left)
    }
    static func coat(dirt: Float, sparkle: Float, awaySeconds: TimeInterval, cleanLeft: Double = 0, cleanRate: Double = 0) -> (dirt: Float, sparkle: Float) {
        let awaySeconds = afterCleanDay(away: TimeAway.clamp(awaySeconds), cleanLeft: cleanLeft, rate: cleanRate).away
        var s = Self.sparkle(sparkle, awaySeconds: awaySeconds)
        let d = min(1, max(0, dirt + dirtGain(awaySeconds: awaySeconds)))
        if d >= GrimeTuning.cleanBelow { s = 0 }
        return (d, s)
    }
}
