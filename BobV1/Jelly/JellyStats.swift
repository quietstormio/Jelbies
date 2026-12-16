//
//  JellyStats.swift
//  What a Jelly is GOOD at, kept per Jelly (persisted under his id, like needs and dirt):
//    waddle  0...1  how fast he waddles when raced: the stride of each step and the quickest step rate he trains to (RaceTuning).
//    focus   0...1  how well he keeps his mind on the track: a low focus now and then stops him to look around (player and rivals alike).
//  `waddle` is seeded from his care the first time he is seen (fed, watered, loved Jellies start a little quicker); it only rises by spending Upgrade points. `focus` starts in the middle. Pure model: nothing here knows about bodies or the screen.
//

import Foundation
import Observation

/// Persistent "condition" of a Jelly (what he has been eating and wearing: for the beauty contest later). Each 0...1, decays slowly, capped.
nonisolated enum ConditionKey: Int, CaseIterable, Codable, Sendable {
    case cute, cool, sparkle, sweet, sporty
    /// The one name used everywhere (the stat and the wear tag are both "Sparkly").
    var title: String { ["Cute", "Cool", "Sparkly", "Sweet", "Sporty"][rawValue] }
}

/// One meal in a Jelly's food diary (the Condition card's "last 8 meals").
nonisolated struct MealEntry: Codable, Equatable, Sendable {
    var food: String
    var at: Double
    /// What it raised, by stat index (ConditionKey.rawValue), in stat units.
    var gains: [Int: Float]
    var date: Date { Date(timeIntervalSince1970: at) }
}

nonisolated enum ConditionTuning {
    /// Lost per real hour (0.01 = a full bar takes 4 days to fade).
    static let decayPerHour: Float = 0.01
    static let cap: Float = 1
    /// show-ready-r1: what one serving adds to a jar is the food's listed number times this (fries: Cool +10 -> +25 shown). The listed numbers
    /// (0.05...0.14) read as +5...+14 on a 0...100 jar, so a meal barely moved the Food bar; now a matching serving is about +25 and about four fill a jar.
    static let mealScale: Float = 2.5
}

nonisolated enum StatTuning {
    static let defaultsKey = "BlobStats.v1"
    static let seedFocus: Float = 0.5
    /// First-seen waddle: 0.30 (all needs empty) ... 0.65 (all full).
    static let seedBase: Float = 0.30, seedCare: Float = 0.35
    static func seedWaddle(careLevels: [Float]) -> Float {
        let m = careLevels.isEmpty ? 0.7 : careLevels.reduce(0, +) / Float(careLevels.count)
        return min(max(seedBase + seedCare * min(max(m, 0), 1), 0), 1)
    }

    // MARK: pick-one-of-three seeds (JellyTraits)
    /// Jar index (Cute, Sweet, Sparkly, Cool, Sporty) -> the game's condition stat. (The enum's own order is cute, cool, sparkle, sweet, sporty: never assume they match.)
    static let jarKeys: [ConditionKey] = [.cute, .sweet, .sparkle, .cool, .sporty]
    /// A jar of 100 seeds a condition stat at this (= the Puddle rivals' main stat; Pond 0.45, Lagoon 0.65, Ocean 0.85).
    static let condSeedScale: Float = 0.25
    /// The condition never decays below this share of its seed: the personality does not fade away.
    static let innateShare: Float = 0.5
    struct TraitSeed: Equatable, Sendable {
        var waddle: Float, focus: Float
        /// By ConditionKey.rawValue.
        var cond: [Float]
        /// The innate floor, by ConditionKey.rawValue.
        var floor: [Float] { cond.map { $0 * StatTuning.innateShare } }
    }
    /// Starting waddle (0.30...0.65), focus (0.35...0.70) and condition stats of a Jelbie with these picker jars.
    static func seed(jars: [Int]) -> TraitSeed {
        let j = (0..<5).map { jars.indices.contains($0) ? Float(min(max(jars[$0], 0), 100)) : 50 }
        var cond = [Float](repeating: 0, count: ConditionKey.allCases.count)
        for (i, k) in jarKeys.enumerated() { cond[k.rawValue] = j[i] / 100 * condSeedScale }
        let cute = j[0], sweet = j[1], sparkly = j[2], cool = j[3], sporty = j[4]
        let f = (0.6 * sporty + 0.25 * cool + 0.15 * sparkly) / 100
        let g = (0.5 * cool + 0.3 * sweet + 0.2 * cute) / 100
        return TraitSeed(waddle: min(max(seedBase + seedCare * f, 0.30), 0.65), focus: min(max(0.35 + 0.35 * g, 0.35), 0.70), cond: cond)
    }
}

@MainActor
@Observable
final class JellyStats {
    private(set) var waddle: Float
    private(set) var focus: Float
    private(set) var races = 0
    private(set) var wins = 0
    /// The condition stats as last stored (use `condition(_:)`, which applies the decay since `condStamp`).
    @ObservationIgnored private var cond: [Float] = Array(repeating: 0, count: ConditionKey.allCases.count)
    @ObservationIgnored private var condStamp: Date
    /// The innate floor per condition stat (half of the picked Jelbie's seed; zeros for everyone else).
    @ObservationIgnored private let innateFloor: [Float]
    /// Bumped on a change (UI).
    private(set) var conditionRevision = 0
    /// The last `mealsKept` meals, newest first (the Condition card's food diary; the Jelly Show's "+1" droplets read the newest).
    private(set) var meals: [MealEntry] = []
    static let mealsKept = 8
    @ObservationIgnored private let now: () -> Date
    /// What he has learned to dance: 0...1 proficiency per dance (kept as saved; nothing raises it since training was removed).
    private(set) var dances: [DanceID: Float] = [:]
    /// Bumped on any dance change (UI).
    private(set) var trainingRevision = 0

    @ObservationIgnored private let persists: Bool
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let key: String

    nonisolated deinit {}

    /// `seedWaddle` is used only when nothing is saved under `key` yet.
    /// `traitSeed` (a picked Jelbie's JellyTraits record): when nothing is saved under `key` yet it replaces the care seed (waddle, focus, condition stats); always, half of its
    /// condition seed is the innate floor the stats never decay below.
    init(persists: Bool = true, defaults: UserDefaults = .standard, key: String = StatTuning.defaultsKey, seedWaddle: Float = 0.5, seedFocus: Float = StatTuning.seedFocus,
         traitSeed: StatTuning.TraitSeed? = nil, now: @escaping () -> Date = Date.init) {
        self.now = now; condStamp = now()
        self.persists = persists; self.defaults = defaults; self.key = key
        innateFloor = traitSeed?.floor ?? Array(repeating: 0, count: ConditionKey.allCases.count)
        waddle = min(max(seedWaddle, 0), 1); focus = min(max(seedFocus, 0), 1)
        if persists, let a = defaults.array(forKey: key) as? [Double], a.count >= 4 {
            waddle = min(max(Float(a[0]), 0), 1); focus = min(max(Float(a[1]), 0), 1); races = Int(a[2]); wins = Int(a[3])
        } else if persists {
            if let s = traitSeed {
                waddle = min(max(s.waddle, 0), 1); focus = min(max(s.focus, 0), 1)
                cond = s.cond; condStamp = now()
                saveCondition()          // (overwrites any stale ".cond" left under this key)
            }
            save()
        }
        if persists, let c = defaults.array(forKey: key + ".cond") as? [Double], c.count == ConditionKey.allCases.count + 1 {
            cond = c.prefix(ConditionKey.allCases.count).map { min(max(Float($0), 0), 1) }
            condStamp = Date(timeIntervalSince1970: c[ConditionKey.allCases.count])
        }
        if persists, let dd = defaults.dictionary(forKey: key + ".dances") as? [String: Double] {
            for (k, v) in dd { if let id = DanceID(rawValue: k) { dances[id] = min(max(Float(v), 0), 1) } }
        }
        if persists, let md = defaults.data(forKey: key + ".meals"), let m = try? JSONDecoder().decode([MealEntry].self, from: md) { meals = Array(m.prefix(Self.mealsKept)) }
    }

    // MARK: dances

    func proficiency(_ d: DanceID) -> Float { dances[d] ?? 0 }
    var knownDances: [DanceID] { DanceID.allCases.filter { (dances[$0] ?? 0) > 0 } }
    /// The dance he shows on stage: the one he knows best (nil = none learned, freestyle).
    var bestDance: DanceID? { knownDances.max { proficiency($0) < proficiency($1) } }
    /// Learning / practising a dance: raises its proficiency (capped at 1).
    func learn(_ d: DanceID, add: Float) {
        dances[d] = min(max((dances[d] ?? 0) + add, 0), 1)
        trainingRevision += 1
        saveTraining()
    }
    private func saveTraining() {
        guard persists else { return }
        defaults.set(Dictionary(uniqueKeysWithValues: dances.map { ($0.key.rawValue, Double($0.value)) }), forKey: key + ".dances")
    }

    // MARK: condition

    /// The stat now: the stored value less the slow decay since it was stored.
    func condition(_ k: ConditionKey) -> Float {
        let hours = Float(max(0, now().timeIntervalSince(condStamp)) / 3600)
        return min(max(cond[k.rawValue] - ConditionTuning.decayPerHour * hours, innateFloor[k.rawValue]), ConditionTuning.cap)
    }
    /// Eating (or wearing) nudges the stats up by `d`; capped at 1. Everything first takes its decay so the stamp can move.
    /// `food`: the meal's name, for the food diary (nil = not a meal: wearing shoes, tests).
    func nudge(_ d: [ConditionKey: Float], food: String? = nil) {
        let t = now()
        for k in ConditionKey.allCases { cond[k.rawValue] = condition(k) }
        condStamp = t
        var gains: [Int: Float] = [:]
        for (k, v) in d {
            let was = cond[k.rawValue]
            cond[k.rawValue] = min(max(cond[k.rawValue] + v, 0), ConditionTuning.cap)
            if cond[k.rawValue] - was > 1e-5 { gains[k.rawValue] = cond[k.rawValue] - was }
        }
        if let food {
            // the same food within a minute (one serving, several bites) is one diary line
            if let first = meals.first, first.food == food, t.timeIntervalSince(first.date) < 60 {
                meals[0].gains.merge(gains, uniquingKeysWith: +); meals[0].at = t.timeIntervalSince1970
            } else {
                meals.insert(MealEntry(food: food, at: t.timeIntervalSince1970, gains: gains), at: 0)
                if meals.count > Self.mealsKept { meals.removeLast(meals.count - Self.mealsKept) }
            }
        }
        conditionRevision += 1
        saveCondition()
    }
    private func saveCondition() {
        guard persists else { return }
        defaults.set(cond.map { Double($0) } + [condStamp.timeIntervalSince1970], forKey: key + ".cond")
        if let d = try? JSONEncoder().encode(meals) { defaults.set(d, forKey: key + ".meals") }
    }
    /// Test / tuning hook: sets a condition stat outright.
    func setCondition(_ k: ConditionKey, _ v: Float) {
        for c in ConditionKey.allCases { cond[c.rawValue] = condition(c) }
        condStamp = now()
        cond[k.rawValue] = min(max(v, 0), ConditionTuning.cap)
        conditionRevision += 1
        saveCondition()
    }

    func save() {
        guard persists else { return }
        defaults.set([Double(waddle), Double(focus), Double(races), Double(wins)], forKey: key)
    }

    /// Test / tuning hook.
    func set(waddle w: Float? = nil, focus f: Float? = nil) {
        if let w { waddle = min(max(w, 0), 1) }
        if let f { focus = min(max(f, 0), 1) }
        save()
    }

    /// A race is over: he placed `place` (1-based). Only the race and win counts move: skills rise by spending Upgrade points (Upgrade/UpgradeBook.swift), no longer by racing.
    func afterRace(place: Int) {
        races += 1
        if place == 1 { wins += 1 }
        save()
    }
}
