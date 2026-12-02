//
//  ShowModel.swift
//  The Jelly Show (the beauty contest): the second way to earn Drops. Pure rules, no bodies, no screen, so everything here runs headless in tests.
//
//    ShowRank        Puddle / Pond / Lagoon / Ocean: wear slots, prompt counts, timing kindness and the payout table.
//    ShowTheme       the five daily themes, each a MAIN stat and a FRIEND stat; ShowSchedule picks the day's theme from DayClock.dayKey.
//    ShowScoring     the three rounds' formulas (Look / Dance / Trick, 100 each), the Cheer meter and the Glow Burst.
//    ShowTrickInfo   which stat each trick counts as (a starter trick, the flip, also counts as Sparkly).
//    ShowDanceSim    the Dance round's prompt lane on the stage music's beat grid, judged from the audio clock like Rhythm Steps.
//
//  Words we do not use (Pokemon's): contest, appeal, hearts, sheen, spectacular, ribbon, and the Normal...Master rank names.
//

import Foundation
import simd

// MARK: - ranks

nonisolated enum ShowRank: String, CaseIterable, Codable, Sendable {
    case puddle, pond, lagoon, ocean

    var title: String { switch self { case .puddle: return "Puddle"; case .pond: return "Pond"; case .lagoon: return "Lagoon"; case .ocean: return "Ocean" } }
    var index: Int { ShowRank.allCases.firstIndex(of: self) ?? 0 }
    var below: ShowRank? { index > 0 ? ShowRank.allCases[index - 1] : nil }
    var above: ShowRank? { index + 1 < ShowRank.allCases.count ? ShowRank.allCases[index + 1] : nil }

    /// Wear slots the Look round scores (2 / 3 / 4 / 6).
    var slots: Int { switch self { case .puddle: return 2; case .pond: return 3; case .lagoon: return 4; case .ocean: return 6 } }
    /// Which slots those are, in order (the first `slots` of these).
    var slotOrder: [WearSlot] { Array(ShowRank.allSlotOrder.prefix(slots)) }
    static let allSlotOrder: [WearSlot] = [.head, .feet, .neck, .face, .body, .hands]
    /// Prompts in the Dance round: one short song at every rank (20 beats at 0.5 s on the 120 BPM grid = about 10 s). Ranks differ in timing, not length.
    var promptCount: Int { ShowScoring.dancePrompts }
    /// Puddle and Pond judge one notch kinder (Perfect within 80 ms instead of 60).
    var kindTiming: Bool { self == .puddle || self == .pond }
    var timing: ShowTiming { kindTiming ? .kind : .standard }

    /// Drops by place (1-based). The 1.0 economy table: Puddle 605 / 340 / 185 / 75, Pond 965 / 530 / 290 / 120, Lagoon 1270 / 695 / 380 / 160, Ocean 1355 / 760 / 410 / 160.
    func drops(place: Int) -> Int {
        let table: [Int]
        switch self {
        case .puddle: table = [605, 340, 185, 75]
        case .pond: table = [965, 530, 290, 120]
        case .lagoon: table = [1270, 695, 380, 160]
        case .ocean: table = [1355, 760, 410, 160]
        }
        return table[min(max(place, 1), 4) - 1]
    }
    /// What the rivals of this rank score on average, in words for the lobby.
    var rivalEstimate: Int { switch self { case .puddle: return 177; case .pond: return 206; case .lagoon: return 234; case .ocean: return 263 } }
}

/// The judging windows (seconds either side of the beat).
nonisolated struct ShowTiming: Equatable, Sendable {
    var perfect: Double, good: Double, miss: Double
    static let standard = ShowTiming(perfect: TrainingTuning.perfectWindow, good: TrainingTuning.goodWindow, miss: TrainingTuning.missWindow)
    static let kind = ShowTiming(perfect: 0.080, good: 0.150, miss: 0.220)
    /// Every window `k` times wider (the accessibility "relaxed timing").
    func scaled(_ k: Double) -> ShowTiming { ShowTiming(perfect: perfect * k, good: good * k, miss: miss * k) }
}

// MARK: - stats and tags

extension ConditionKey {
    /// The one name used everywhere: the stat and the wear tag are both "Sparkly".
    var tag: WearTag {
        switch self { case .cute: return .cute; case .cool: return .cool; case .sparkle: return .sparkly; case .sweet: return .sweet; case .sporty: return .sporty }
    }
    static func of(_ t: WearTag) -> ConditionKey {
        switch t { case .cute: return .cute; case .cool: return .cool; case .sparkly: return .sparkle; case .sweet: return .sweet; case .sporty: return .sporty }
    }
}

extension WearTag {
    var title: String { rawValue.capitalized }
    var condition: ConditionKey { ConditionKey.of(self) }
    /// The jar / chip colour (sRGB hex) of each stat: Cute pink, Sweet honey, Sparkly sky, Cool lavender, Sporty mint.
    var hex: UInt32 {
        switch self { case .cute: return 0xE98AA4; case .sweet: return 0xF9CC59; case .sparkly: return 0x6EB3D1; case .cool: return 0xB58BDB; case .sporty: return 0x9FD9B0 }
    }
    /// Jar order on the Condition card: Cute, Sweet, Sparkly, Cool, Sporty (neighbours are friends).
    static let jarOrder: [WearTag] = [.cute, .sweet, .sparkly, .cool, .sporty]
}

// MARK: - themes

nonisolated enum ShowTheme: Int, CaseIterable, Codable, Sendable {
    case sweetTeaParty, starlightGala, beachGames, coolCats, bunnyPicnic

    var title: String {
        switch self {
        case .sweetTeaParty: return "Sweet Tea Party"; case .starlightGala: return "Starlight Gala"; case .beachGames: return "Beach Games"
        case .coolCats: return "Cool Cats"; case .bunnyPicnic: return "Bunny Picnic"
        }
    }
    /// The stat that counts most, and its friend (30 % of the stat part, half an outfit match).
    var main: WearTag {
        switch self { case .sweetTeaParty: return .sweet; case .starlightGala: return .sparkly; case .beachGames: return .sporty; case .coolCats: return .cool; case .bunnyPicnic: return .cute }
    }
    var friend: WearTag {
        switch self { case .sweetTeaParty: return .cute; case .starlightGala: return .cool; case .beachGames: return .cute; case .coolCats: return .sporty; case .bunnyPicnic: return .sweet }
    }
    /// 1 for the main stat, 0.5 for the friend, 0.15 for anything else (an item counts once, at its best tag).
    func match(_ tags: [WearTag]) -> Float {
        if tags.contains(main) { return 1 }
        if tags.contains(friend) { return 0.5 }
        return 0.15
    }
    /// The Trick round's theme points: +6 for a main-stat trick, +3 for a friend one.
    func trickBonus(_ tags: [WearTag]) -> Int { tags.contains(main) ? 6 : tags.contains(friend) ? 3 : 0 }
}

/// Which theme is on which day. One theme a day for everybody, announced a day ahead, never the same two days running.
/// Deterministic from the calendar day (DayClock.dayKey, yyyymmdd) with plain integer mixing: no Hasher (its seed changes per process).
nonisolated enum ShowSchedule {
    /// yyyymmdd -> days since 1970-01-01 (proleptic Gregorian; the civil-from-days algorithm run backwards).
    static func dayOrdinal(_ dayKey: Int) -> Int {
        let y0 = dayKey / 10000, m = (dayKey / 100) % 100, d = dayKey % 100
        let y = m <= 2 ? y0 - 1 : y0
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let doy = (153 * (m + (m > 2 ? -3 : 9)) + 2) / 5 + d - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146097 + doe - 719468
    }
    /// days since 1970 -> yyyymmdd.
    static func dayKey(ordinal z0: Int) -> Int {
        let z = z0 + 719468
        let era = (z >= 0 ? z : z - 146096) / 146097
        let doe = z - era * 146097
        let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365
        let y = yoe + era * 400
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let d = doy - (153 * mp + 2) / 5 + 1
        let m = mp + (mp < 10 ? 3 : -9)
        return (m <= 2 ? y + 1 : y) * 10000 + m * 100 + d
    }
    /// splitmix64 finaliser.
    static func mix(_ x: UInt64) -> UInt64 {
        var z = x &+ 0x9E3779B97F4A7C15
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
    /// The five themes in a seeded order for a five-day block.
    private static func block(_ b: Int) -> [ShowTheme] {
        var order = ShowTheme.allCases
        var s = mix(UInt64(bitPattern: Int64(b)) &* 31 &+ 7)
        for i in stride(from: order.count - 1, to: 0, by: -1) {
            s = mix(s)
            order.swapAt(i, Int(s % UInt64(i + 1)))
        }
        return order
    }
    static func theme(ordinal n: Int) -> ShowTheme {
        let b = n >= 0 ? n / 5 : (n - 4) / 5
        let k = n - b * 5
        var order = block(b)
        // the first day of a block must not repeat the last day of the block before (the swap is applied for every day of the block, so the
        // block's order is one fixed list)
        if order[0] == block(b - 1).last! { order.swapAt(0, 1) }
        return order[k]
    }
    static func theme(dayKey: Int) -> ShowTheme { theme(ordinal: dayOrdinal(dayKey)) }
    static func tomorrow(dayKey: Int) -> ShowTheme { theme(ordinal: dayOrdinal(dayKey) + 1) }
    /// The seed the rivals of a day / rank are made from.
    static func rivalSeed(dayKey: Int, rank: ShowRank) -> UInt64 { mix(UInt64(dayKey) &* 8 &+ UInt64(rank.index) &+ 0x5A17) }
}

// MARK: - tricks

nonisolated enum ShowTrickInfo {
    /// What each trick counts as. The flip (a starter) also counts as Sparkly, so a new Jelbie can match a Sparkly show.
    static func tags(_ t: VoiceTrick) -> [WearTag] {
        switch t {
        case .spin: return [.sparkly]
        case .hop: return [.sporty]
        case .flip: return [.cool, .sparkly]
        case .jacks: return [.sporty]
        case .sit: return [.sweet]
        case .look: return [.cute]
        case .come: return [.sweet]
        case .run: return [.cool]
        case .showOff: return [.cute, .sparkly]
        case .strut: return [.cool]
        case .sing: return [.sweet, .cute]
        case .hula: return [.cute, .sweet]
        case .superSpring: return [.sporty]
        case .corkscrew: return [.sporty, .cool]
        case .oneLegSpin: return [.sparkly]
        case .moonwalk: return [.cool, .sparkly]
        case .backBounce: return [.sporty, .cute]
        case .headstand: return [.sporty, .cool]
        case .bow: return [.sweet, .cute]
        case .bellyDrum: return [.cute, .sporty]
        case .dizzySpin: return [.cute, .sparkly]
        case .hug: return [.sweet, .cute]
        }
    }
    /// The tricks a Jelbie can show on stage: everything learned but the come and the run (walks, not stage tricks: he would leave the spotlight).
    static let stageTricks: [VoiceTrick] = VoiceTrick.allCases.filter { $0 != .come && $0 != .run && $0 != .hug }
    /// The tricks every Jelbie has on the menu, learned or not.
    static let defaults: [VoiceTrick] = [.sit, .spin, .hop, .jacks]
    /// The menu: the defaults plus whatever else he has learned (and owns the page for), in the fixed stage order.
    static func menu(learned: some Collection<VoiceTrick>) -> [VoiceTrick] {
        stageTricks.filter { defaults.contains($0) || learned.contains($0) }
    }
    /// Difficulty in stars, 1...3: harder tricks score more and slip more often.
    static func difficulty(_ t: VoiceTrick) -> Int {
        switch t {
        case .sit, .hop, .look, .come, .run, .strut, .sing, .hula, .bow, .hug: return 1
        case .jacks, .spin, .superSpring, .corkscrew, .oneLegSpin, .backBounce, .bellyDrum, .dizzySpin: return 2
        case .flip, .showOff, .moonwalk, .headstand: return 3
        }
    }
    /// The moves with their OWN fail variant (the Jelly Show sets `idleState.trickFailNext` instead of cutting the move short into a wobble).
    static let ownsFlop: Set<VoiceTrick> = [.hula, .superSpring, .corkscrew, .oneLegSpin, .moonwalk, .backBounce, .headstand]
    static func symbol(_ t: VoiceTrick) -> String {
        switch t {
        case .spin: return "arrow.triangle.2.circlepath"; case .hop: return "arrow.up.to.line"
        case .flip: return "arrow.uturn.up"; case .jacks: return "figure.jumprope"; case .sit: return "chair.fill"; case .look: return "eye.fill"
        case .come: return "figure.walk"; case .run: return "figure.run"
        case .showOff: return "crown.fill"; case .strut: return "figure.walk.motion"; case .sing: return "music.note"; case .hula: return "figure.dance"; case .superSpring: return "arrow.up.to.line.circle.fill"; case .corkscrew: return "tornado"; case .oneLegSpin: return "figure.skating"
        case .moonwalk: return "moon.stars.fill"; case .backBounce: return "figure.fall"; case .headstand: return "figure.yoga"
        case .bow: return "person.fill.turn.down"; case .bellyDrum: return "circle.circle.fill"; case .dizzySpin: return "sparkles"; case .hug: return "heart.fill"
        }
    }
    /// How long the stage gives a trick to play out (seconds). The move runs to its own end; the old fixed 2.6 s cut the longer ones short.
    static func seconds(_ t: VoiceTrick) -> Float {
        switch t {
        case .showOff, .strut: return 3.2
        case .sing: return 3.6
        case .hula: return 3.8
        case .superSpring: return 2.8
        case .corkscrew: return 2.4
        case .oneLegSpin: return 2.8
        case .moonwalk: return 7.0
        case .backBounce: return 3.0
        case .headstand: return 3.6
        case .bow: return 3.4
        case .bellyDrum: return 3.6
        case .dizzySpin: return 6.0
        default: return 2.6
        }
    }
}

// MARK: - scoring

/// One entrant's three round scores (0...100 each).
nonisolated struct ShowScores: Equatable, Codable, Sendable {
    var look: Float = 0, dance: Float = 0, trick: Float = 0
    var total: Float { look + dance + trick }
    /// Whole points for the screen (each round rounded, the total is their sum so the bars add up).
    var lookPts: Int { Int(look.rounded()) }
    var dancePts: Int { Int(dance.rounded()) }
    var trickPts: Int { Int(trick.rounded()) }
    var totalPts: Int { lookPts + dancePts + trickPts }
}

/// Every number of the Trick menu in one place.
nonisolated enum ShowTuning {
    /// The Look's 100 points: outfit match, the theme stats (0.7 main + 0.3 friend), Glow.
    static let lookOutfit: Float = 45, lookStats: Float = 35, lookGlow: Float = 20
    /// Base points for 1 / 2 / 3 stars.
    static let basePoints = [12, 18, 24]
    /// A trick already shown this show scores this share of its base.
    static let repeatFactor: Float = 2.0 / 3.0
    /// The cute flop's points.
    static let flopPoints = 8
    /// Chance to slip at 1 / 2 / 3 stars for a Jelbie with no care at all (halved for a perfectly cared-for one).
    static let missChance: [Float] = [0.03, 0.08, 0.15]
    /// The rivals count as this well cared for.
    static let rivalCare: Float = 0.7
    static let turnMax = 30
}

nonisolated enum ShowScoring {
    // MARK: Look
    /// Σ m(item) / slots, capped at 1: m = 1 main tag, 0.5 friend tag, 0.15 anything else.
    static func outfitMatch(items: [[WearTag]], slots: Int, theme: ShowTheme) -> Float {
        guard slots > 0 else { return 0 }
        return min(1, items.reduce(0) { $0 + theme.match($1) } / Float(slots))
    }
    /// Look = lookOutfit x outfit match + lookStats x (0.7 main + 0.3 friend) + lookGlow x glow x (1 - 0.5 dirt) (weights in ShowTuning, sum 100).
    static func look(outfit: Float, main: Float, friend: Float, glow: Float, dirt: Float) -> Float {
        let p = lookParts(outfit: outfit, main: main, friend: friend, glow: glow, dirt: dirt)
        return p.outfit + p.stats + p.glow
    }
    enum LookPart { case outfit, stats, glow }
    /// The Look part with the most points still on the table (its weight minus what it scored); ties go outfit, stats, glow.
    static func weakestLookPart(_ p: (outfit: Float, stats: Float, glow: Float)) -> LookPart {
        let o = ShowTuning.lookOutfit - p.outfit, s = ShowTuning.lookStats - p.stats, g = ShowTuning.lookGlow - p.glow
        if o >= s && o >= g { return .outfit }
        return s >= g ? .stats : .glow
    }
    /// The three parts, for the breakdown.
    static func lookParts(outfit: Float, main: Float, friend: Float, glow: Float, dirt: Float) -> (outfit: Float, stats: Float, glow: Float) {
        (ShowTuning.lookOutfit * clamp01(outfit), ShowTuning.lookStats * (0.7 * clamp01(main) + 0.3 * clamp01(friend)), ShowTuning.lookGlow * clamp01(glow) * (1 - 0.5 * clamp01(dirt)))
    }

    // MARK: Dance
    /// Prompts in every Dance round (about 10 s at 120 BPM).
    static let dancePrompts = 20
    /// Dance = 100 x accuracy (Perfect 1, Good 0.6, Slip 0).
    static func dance(accuracy: Float) -> Float { 100 * clamp01(accuracy) }
    /// Perfect 1, Good 0.6, Slip 0.
    static func gradeValue(_ g: DrillGrade) -> Float { switch g { case .perfect: return 1; case .good: return 0.6; case .miss: return 0 } }
    /// The Cheer meter: +1/8 per Perfect, +1/16 per Good, -1/16 per Slip, clamped 0...1.
    static func cheer(_ c: Float, after g: DrillGrade) -> Float {
        switch g { case .perfect: return min(1, c + 1.0 / 8); case .good: return min(1, c + 1.0 / 16); case .miss: return max(0, c - 1.0 / 16) }
    }

    // MARK: Trick
    static let turns = 3
    static let turnMax = ShowTuning.turnMax
    static let burstPoints = 10
    static let burstCheer: Float = 0.75, burstGlow: Float = 0.5
    /// Base points of a trick by its stars (a repeat of the same trick in the same show is worth `repeatFactor` of it).
    static func basePoints(difficulty d: Int, repeated: Bool) -> Int {
        let base = ShowTuning.basePoints[min(max(d, 1), 3) - 1]
        return repeated ? Int((Float(base) * ShowTuning.repeatFactor).rounded()) : base
    }
    /// Chance the trick slips into the cute flop: grows with the stars, drops for a well-cared-for Jelbie (care 0...1): x (0.5 + 0.5 x (1 - care)).
    static func missChance(difficulty d: Int, care: Float) -> Float {
        ShowTuning.missChance[min(max(d, 1), 3) - 1] * (0.5 + 0.5 * (1 - clamp01(care)))
    }
    /// Points of one turn (max 30): base by stars (a repeat is worth less) + theme 6 / 3; a cute flop scores `flopPoints` + the theme points.
    static func turn(difficulty d: Int, success: Bool, repeated: Bool, tags: [WearTag], theme: ShowTheme) -> Int {
        let base = success ? basePoints(difficulty: d, repeated: repeated) : ShowTuning.flopPoints
        return min(turnMax, base + theme.trickBonus(tags))
    }
    /// The one-time Glow Burst (+10) is on offer when the crowd is cheering and he is shiny.
    static func burstReady(cheer: Float, glow: Float) -> Bool { cheer >= burstCheer && glow >= burstGlow }

    // MARK: placings
    /// Places by total, descending; ties share the place (both get the higher place's payout). Returns a place per entrant index.
    static func places(totals: [Float]) -> [Int] {
        totals.map { t in 1 + totals.filter { $0 > t + 1e-4 }.count }
    }

    static func clamp01(_ v: Float) -> Float { min(max(v, 0), 1) }
}

// MARK: - the dance lane

/// A beat grid: beat n is at `firstBeat + n * period` seconds of song time. The two show tracks are 120 BPM (music_pick/picks.json).
nonisolated struct ShowBeat: Equatable, Sendable {
    var firstBeat: Double
    var period: Double
    /// contest_stage_2: beats at 0.277 s + n x 0.5; the 16-bar loop starts on beat 68 (34.277 s), so the grid holds across the seam.
    static let stage = ShowBeat(firstBeat: 0.277, period: 0.5)
    /// studio_practice_1: beats at 0.023 s + n x 0.5; its loop starts at 28.021 s (beat 56).
    static let studio = ShowBeat(firstBeat: 0.023, period: 0.5)
    static func grid(for t: SceneTrack) -> ShowBeat { t == .studioPractice ? .studio : .stage }

    func time(ofBeat n: Int) -> Double { firstBeat + Double(n) * period }
    func beat(atOrAfter t: Double) -> Int { Int(((t - firstBeat) / period).rounded(.up)) }
}

/// How a song's prompts are laid out: `old` = one on every beat, left / right alternating (the comparison and the way back), `calm` = rests, `lively` = rests and quick doubles
/// half a beat apart. Puddle and Pond play calm, Lagoon and Ocean lively; `-DancePattern old|calm|lively` forces one (dev builds only).
nonisolated enum DancePattern: String, CaseIterable, Sendable {
    case old, calm, lively
    static func forRank(_ r: ShowRank) -> DancePattern { r == .puddle || r == .pond ? .calm : .lively }
    /// The pattern a show of `rank` plays: the dev argument when given (and allowed), else by rank.
    static func resolve(rank: ShowRank, override: String? = DevArgs.enabled ? UserDefaults.standard.string(forKey: "DancePattern") : nil) -> DancePattern {
        override.flatMap(DancePattern.init(rawValue:)) ?? forRank(rank)
    }
}

/// One prompt of a pattern: `slot` counts half beats on the song's grid (even = on a beat), `foot` 0 = left (bass), 1 = right (clap).
nonisolated struct DancePrompt: Equatable, Sendable {
    var slot: Int
    var foot: Int
    /// "8L 10R 11L": `<slot><L|R>` words.
    static func parse(_ words: String) -> [DancePrompt] {
        words.split(separator: " ").compactMap { w in
            guard let f = w.last, f == "L" || f == "R", let s = Int(w.dropLast()) else { return nil }
            return DancePrompt(slot: s, foot: f == "L" ? 0 : 1)
        }
    }
}

/// One of the four dance songs the Jelly Show plays once (show_dance_1...4.m4a). `grid` is the song's MEASURED beat grid in seconds of the file (the
/// decoded audio, AAC priming removed, as AVAudioFile reads it): beat 0 is the first bar downbeat, the period is the measured one (120, 112, 120 and
/// 95 BPM: the earlier grids were 0.2 % too slow and the prompts drifted 20 to 29 ms late by the last beat). The prompts sit on beats
/// `firstPromptBeat...lastBeat`, one per beat; `lastBeat` is the final downbeat. If a song file changes, BobV1Tests/DanceSongGridTests.swift fails and
/// its `measuredGrid` line prints the grid to use.
nonisolated struct DanceSong: Equatable, Sendable {
    var song: Int
    var title: String
    var grid: ShowBeat
    /// The beat index of the song's final downbeat (the last prompt).
    var lastBeat: Int
    /// The first prompt: four beats in, like the old 20-beat dance.
    static let firstPromptBeat = 4
    /// Seconds the dance runs on after the last prompt: the song's faded ring-out.
    static let ringOut = 0.6

    var track: SceneTrack { SceneTrack.danceSongs[min(max(song, 1), SceneTrack.danceSongs.count) - 1] }
    /// The prompts of `pattern` on this song: slot (half beats on the grid) and foot, from `DancePatternData` (generated from scripts/dance/patterns.json).
    func prompts(_ pattern: DancePattern) -> [DancePrompt] { DancePrompt.parse(DancePatternData.words[song]?[pattern.rawValue] ?? "") }
    func promptCount(_ pattern: DancePattern) -> Int { prompts(pattern).count }
    /// The song time of a prompt slot (half beats): `grid.firstBeat + slot * period / 2`.
    func time(ofSlot slot: Int) -> Double { grid.firstBeat + Double(slot) * grid.period / 2 }
    var bpm: Double { 60 / grid.period }

    static let all: [DanceSong] = [
        DanceSong(song: 1, title: "Bubble Pop Stage", grid: ShowBeat(firstBeat: 0.0202, period: 0.50002), lastBeat: 24),
        DanceSong(song: 2, title: "Groove On The One", grid: ShowBeat(firstBeat: 0.0554, period: 0.53578), lastBeat: 24),
        DanceSong(song: 3, title: "Pixel Party", grid: ShowBeat(firstBeat: 0.0188, period: 0.50005), lastBeat: 24),
        DanceSong(song: 4, title: "Block Party", grid: ShowBeat(firstBeat: 0.0435, period: 0.63159), lastBeat: 16),
    ]
    static func song(_ n: Int) -> DanceSong { all.first { $0.song == n } ?? all[0] }
    /// The song for a show's seed (deterministic).
    static func pick(seed: UInt64) -> DanceSong { all[Int((seed &* 0x9E3779B97F4A7C15) >> 33) % all.count] }
}

/// One dance: `count` L / R prompts on the beat grid, each judged Perfect / Good / Slip from the tap's SONG time. Nothing fails: a Slip is just 0 points.
nonisolated struct ShowDanceSim: Sendable {
    nonisolated struct Prompt: Equatable, Sendable {
        var index: Int
        /// 0 = left, 1 = right.
        var foot: Int
        var beat: Int
        var time: Double
        /// Half beats on the song's grid (0 for the old fixed grid dance).
        var slot: Int = 0
        var grade: DrillGrade?
    }
    nonisolated enum Event: Equatable, Sendable { case hit(index: Int, foot: Int, grade: DrillGrade), slip(index: Int, foot: Int), stray, finished }

    private(set) var prompts: [Prompt] = []
    private(set) var songTime: Double
    private(set) var perfects = 0, goods = 0, misses = 0, strays = 0
    private(set) var streak = 0, bestStreak = 0
    private(set) var cheer: Float = 0
    private(set) var events: [Event] = []
    private(set) var finished = false
    let grid: ShowBeat
    let timing: ShowTiming
    static let leadInBeats = 4
    static let latencyOffset = TrainingTuning.latencyOffset
    static let visibleBeats = 5
    /// A song's dance: seconds the dance runs on after the last prompt is judged (the song's ring-out). 0 = the beat-grid drill.
    private(set) var endHold: Double = 0

    var total: Int { prompts.count }
    var judged: Int { perfects + goods + misses }
    /// Σ grade values / prompts, a little off for stray taps (mashing).
    var accuracy: Float {
        guard total > 0 else { return 0 }
        return min(max((Float(perfects) + 0.6 * Float(goods) - 0.5 * Float(strays)) / Float(total), 0), 1)
    }
    var endTime: Double { (prompts.last?.time ?? songTime) + timing.good }

    /// `songTime`: song time at GO; the first prompt is `leadInBeats` later, on the grid. Feet alternate from a seeded start.
    init(count: Int, grid: ShowBeat, timing: ShowTiming, seed: UInt64, songTime: Double) {
        self.grid = grid; self.timing = timing.scaled(ShowAssist.windowScale); self.songTime = songTime
        var rng = RaceRNG(seed: seed &* 0x9E3779B97F4A7C15 &+ 0xD17)
        var beat = grid.beat(atOrAfter: songTime + Double(Self.leadInBeats) * grid.period)
        var foot = Int(rng.next() * 2) % 2
        for i in 0..<max(count, 0) {
            prompts.append(Prompt(index: i, foot: foot, beat: beat, time: grid.time(ofBeat: beat)))
            foot = 1 - foot; beat += 1
        }
    }

    /// A song's dance: the prompts of `pattern` on the song's measured grid (song time 0 = the file's first sample): a prompt's time is `firstBeat + slot * period / 2`, its foot
    /// is the pattern's (no mirroring: left is the bass in songs 2 and 4). `seed` is not used any more (the pattern is the song's).
    init(song: DanceSong, pattern: DancePattern, timing: ShowTiming, seed: UInt64, songTime: Double) {
        self.grid = song.grid; self.timing = timing.scaled(ShowAssist.windowScale); self.songTime = songTime; self.endHold = DanceSong.ringOut
        for (i, p) in song.prompts(pattern).enumerated() {
            prompts.append(Prompt(index: i, foot: p.foot, beat: p.slot / 2, time: song.time(ofSlot: p.slot), slot: p.slot))
        }
    }
    /// A quick double (two prompts about half a beat apart) is in this dance.
    var hasQuickDoubles: Bool { zip(prompts, prompts.dropFirst()).contains { $1.time - $0.time < grid.period * 0.75 } }

    /// The prompt nearest to song time `t` (a tap's judged time), graded or not: (index, time).
    func nearestPrompt(to t: Double) -> (index: Int, time: Double)? {
        prompts.indices.min { abs(prompts[$0].time - t) < abs(prompts[$1].time - t) }.map { ($0, prompts[$0].time) }
    }
    /// The song time a tap at clock `t` is judged at.
    static func judgedTime(_ t: Double) -> Double { t - latencyOffset }

    mutating func takeEvents() -> [Event] { let e = events; events.removeAll(keepingCapacity: true); return e }
    private var judgedTime: Double { songTime - Self.latencyOffset }

    /// Prompts on screen: (prompt, beats ahead of now).
    func visible(at t: Double? = nil) -> [(prompt: Prompt, ahead: Double)] {
        let now = (t ?? songTime) - Self.latencyOffset
        let span = Double(Self.visibleBeats) * grid.period
        return prompts.filter { $0.grade == nil && $0.time - now < span && $0.time - now > -timing.good - 0.05 }.map { ($0, ($0.time - now) / grid.period) }
    }

    mutating func tick(songTime t: Double) {
        guard !finished else { return }
        songTime = max(songTime, t)
        for i in prompts.indices where prompts[i].grade == nil && judgedTime > prompts[i].time + timing.good { judge(i, .miss) }
        if !prompts.contains(where: { $0.grade == nil }), !finished, judgedTime >= (prompts.last?.time ?? 0) + endHold { finished = true; events.append(.finished) }
    }

    mutating func tap(foot: Int, at t: Double) {
        guard !finished else { return }
        tick(songTime: t)
        tap(foot: foot)
    }

    mutating func tap(foot: Int) {
        guard !finished else { return }
        let f = foot == 0 ? 0 : 1
        let now = judgedTime
        var best: Int?
        for i in prompts.indices where prompts[i].grade == nil {
            let d = abs(prompts[i].time - now)
            if d <= timing.miss, best == nil || d < abs(prompts[best!].time - now) { best = i }
            if prompts[i].time - now > timing.miss { break }
        }
        guard let i = best else {
            if endHold > 0, !prompts.contains(where: { $0.grade == nil }) { return }          // the song's last prompt is judged: a late tap in the ring-out is not a stray
            strays += 1; events.append(.stray); return
        }
        let err = abs(prompts[i].time - now)
        if prompts[i].foot != f, !ShowAssist.anyFoot { judge(i, .miss); return }
        if err <= timing.perfect { judge(i, .perfect) } else if err <= timing.good { judge(i, .good) } else { judge(i, .miss) }
    }

    private mutating func judge(_ i: Int, _ g: DrillGrade) {
        prompts[i].grade = g
        switch g {
        case .perfect: perfects += 1; streak += 1
        case .good: goods += 1; streak += 1
        case .miss: misses += 1; streak = 0
        }
        bestStreak = max(bestStreak, streak)
        cheer = ShowScoring.cheer(cheer, after: g)
        if g == .miss { events.append(.slip(index: i, foot: prompts[i].foot)) } else { events.append(.hit(index: i, foot: prompts[i].foot, grade: g)) }
        if judged == total, !finished, endHold == 0 { finished = true; events.append(.finished) }
    }
}
