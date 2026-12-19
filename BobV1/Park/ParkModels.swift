//
//  ParkModels.swift
//  The Park's data: the visitor Jelbies (the same body in new colour x signature x worn-item combinations, generated on the device from a fixed seed), their
//  personalities, the friendship ladder (Stranger, Pal, Friend, Best friend) and the tunables. Pure values; nothing here touches the network or the sim.
//  Names, one-line personalities and greetings come from the hand-written lists below; no model writes any of it (park-handwritten-r1).
//

import Foundation
import simd

/// How a visitor behaves: borrows the idle / social weights of a starter (VarietyTuning.personality is keyed by the feature the starter grows).
nonisolated enum ParkStyle: String, Codable, CaseIterable, Sendable {
    case energetic, calm, playful, balanced
    var variety: JellyFeature {
        switch self { case .energetic: return .spines; case .calm: return .daisy; case .playful: return .wings; case .balanced: return .none }
    }
    var word: String {
        switch self { case .energetic: return "Zippy"; case .calm: return "Mellow"; case .playful: return "Silly"; case .balanced: return "Easygoing" }
    }
}

/// Body colours beyond the four starters (blue, yellow, green, lavender).
nonisolated enum ParkColour: String, Codable, CaseIterable, Sendable {
    case pink, orange, mint, teal, cream, grey, red, peach, lime, plum, coral, cocoa
    /// The four classic species colours (Bob blue, Pip yellow, Moss green, Lavender purple): what a visitor normally is. Declared last so `mutations` keeps the old order.
    case blue, yellow, green, lavender

    var isClassic: Bool { switch self { case .blue, .yellow, .green, .lavender: return true; default: return false } }
    static let classics: [ParkColour] = [.blue, .yellow, .green, .lavender]
    /// The variant colours a rare mutation visitor may have (the original twelve).
    static var mutations: [ParkColour] { allCases.filter { !$0.isClassic } }

    var title: String { rawValue.capitalized }
    /// The species signature for this colour. A signature belongs to a colour SPECIES, never to one character, and never appears on another colour
    /// (user decision 2026-10-26; see docs/Species.md): purple -> wings, green -> head daisy, yellow -> pointed tail + 7 spikes (`.spines`), all else none.
    /// No visitor colour is yellow today (cream / peach / orange stay plain), so the yellow case is reserved.
    var speciesFeature: JellyFeature {
        switch self {
        case .plum, .lavender: return .wings
        case .mint, .lime, .green: return .daisy
        case .yellow: return .spines
        default: return .none
        }
    }
    /// (flesh, deep) in the same units the starters' palettes use.
    var flesh: (SIMD3<Float>, SIMD3<Float>) {
        switch self {
        case .pink: return ([0.950, 0.700, 0.780], [0.800, 0.420, 0.560])
        case .orange: return ([0.980, 0.740, 0.460], [0.840, 0.500, 0.200])
        case .mint: return ([0.620, 0.900, 0.780], [0.300, 0.680, 0.550])
        case .teal: return ([0.450, 0.800, 0.820], [0.200, 0.580, 0.620])
        case .cream: return ([0.980, 0.930, 0.800], [0.850, 0.750, 0.550])
        case .grey: return ([0.800, 0.820, 0.860], [0.520, 0.550, 0.620])
        case .red: return ([0.940, 0.500, 0.480], [0.760, 0.240, 0.240])
        case .peach: return ([0.990, 0.800, 0.680], [0.860, 0.560, 0.420])
        case .lime: return ([0.820, 0.920, 0.480], [0.580, 0.740, 0.200])
        case .plum: return ([0.720, 0.520, 0.780], [0.520, 0.300, 0.600])
        case .coral: return ([0.990, 0.620, 0.580], [0.840, 0.380, 0.360])
        case .cocoa: return ([0.780, 0.620, 0.520], [0.550, 0.380, 0.300])
        // swatches of the real starters (JellyRoster.tint); their bodies use the starters' own palettes (JellyPalettes.park)
        case .blue: return ([0.70, 0.83, 0.945], [0.45, 0.64, 0.88])
        case .yellow: return ([0.99, 0.90, 0.62], [0.90, 0.72, 0.30])
        case .green: return ([0.70, 0.90, 0.66], [0.290, 0.650, 0.350])
        case .lavender: return ([0.80, 0.72, 0.93], [0.520, 0.410, 0.780])
        }
    }
    /// sRGB 0...1 swatch for the little dots and the card.
    var swatch: SIMD3<Float> { flesh.0 }
}

extension JellyPalettes {
    /// A visitor's body colours: the same soft matte treatment as Moss's green and Lavender.
    static func park(_ c: ParkColour) -> Palette {
        var p = parkUntagged(c)
        p.jellySpecies = c == .blue ? 0 : c == .yellow ? 1 : c == .green ? 2 : 3          // the jelly look: the four classic colours are their species, every other visitor colour gets the default look
        return p
    }
    private static func parkUntagged(_ c: ParkColour) -> Palette {
        switch c {
        case .blue: return PaletteKey.blue.palette
        case .yellow: return PaletteKey.yellow.palette
        case .green: return green
        case .lavender: return lavender
        default: break
        }
        let unused = SIMD3<Float>(0.5, 0.5, 0.5)
        let (f, d) = c.flesh
        return matte(Palette(name: c.title, flesh: f, fleshDeep: d, pale: unused, skin: unused, stripe: unused, seed: PaletteKey.blue.palette.seed,
                             shadowTint: d * 0.5 + f * 0.5, uiFlesh: f * 0.93))
    }
}

/// The friendship ladder of one visitor with one of the player's Jelbies (0...100 points).
nonisolated enum ParkFriendLevel: Int, Comparable, Sendable {
    case stranger, pal, friend, best
    static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
    static func of(_ points: Float) -> Self {
        points >= ParkTuning.bestAt ? .best : points >= ParkTuning.friendAt ? .friend : points >= ParkTuning.palAt ? .pal : .stranger
    }
    var title: String { switch self { case .stranger: return "Stranger"; case .pal: return "Pal"; case .friend: return "Friend"; case .best: return "Best Friend" } }
    var hearts: Int { rawValue }
}

/// best-friend-r1: THE definition of "the best friend at the Park" (the Profile's row and the game's pairing preference both read this, so they cannot disagree):
/// the live visitor with the most points with this character, at Friend level or better (the first one on a tie). nil = "Still finding out".
nonisolated enum ParkBestFriend {
    static func of(character: Int, in visitors: [ParkVisitor]) -> (ParkVisitor, Float)? {
        visitors.filter { $0.mergedInto == nil }
            .compactMap { v -> (ParkVisitor, Float)? in let pts = v.friendship["\(character)"] ?? 0; return ParkFriendLevel.of(pts) >= .friend ? (v, pts) : nil }
            .max { $0.1 < $1.1 }
    }
}

nonisolated struct ParkVisitor: Codable, Identifiable, Equatable, Sendable {
    /// Index in the pool (stable).
    let id: Int
    var name: String
    var colour: ParkColour
    var signature: JellyFeature
    /// A worn item (a hat, glasses, a bow ...), sometimes.
    var wear: WearLook?
    var style: ParkStyle
    /// One short line about them.
    var blurb: String
    /// Unused since park-no-greeting-r1 (always ""; kept so old saves still decode).
    var greeting: String
    /// Unused since park-handwritten-r1 (the lines come from the no-repeat bags; always empty, kept so old saves decode).
    var levelLines: [String: String] = [:]
    /// Friendship points (0...100) with each of the player's characters, by character id ("0"...).
    var friendship: [String: Float] = [:]
    /// Seconds since 1970 of the last visit (0 = never seen).
    var lastSeen: Double = 0
    /// Unused since park-handwritten-r1 (no model writes Park text; always false, kept so old saves decode).
    var written = false
    var introduced = false
    /// A true twin (same name AND colour) folded into another record by the 2026-11-05 migration (ParkNames.reconcile): the id of the survivor. nil = a live visitor.
    var mergedInto: Int? = nil
    /// Park-play-r1 ("all types of species at the park"): a visitor that is one of the special species (JellyRoster 4 Teddy, 5 Pearl, 6 Panda) has its own body, features and voice; nil = one of the four classic kinds by colour. Optional, so old saves decode.
    var species: Int? = nil

    /// The body kind (0 Bob, 1 Pip, 2 Moss, 3 Lavender: the species whose body and signature it has).
    var kind: Int { if let s = species { return s }; switch signature { case .spines: return 1; case .daisy: return 2; case .wings: return 3; default: return 0 } }
    /// The same numbering for a roster species (0 Bob, 1 Pip, 2 Moss, 3 Lavender; Teddy / Pearl / Panda are their own kinds 4 / 5 / 6).
    static func kindOfSpecies(_ species: Int) -> Int { species }

    /// park-cast-r2: about one in ten classic-coloured visitors, chosen by id (so a friend always looks the same), wears its kind's RARE jewel tone (the Spring's Sapphire / Amber / Emerald / Amethyst); name and personality unchanged.
    var rareLook: Bool { species == nil && colour.isClassic && ParkPool.isRareLook(id: id) }
    var rareVariant: JellyVariant? { rareLook ? JellyVariantBook.exclusives[kind] : nil }

    func points(with character: Int) -> Float { friendship[String(character)] ?? 0 }
    func level(with character: Int) -> ParkFriendLevel { .of(points(with: character)) }
    /// The best friendship over some characters (to weigh who comes back).
    func bestLevel(among characters: [Int]) -> ParkFriendLevel { characters.map { level(with: $0) }.max() ?? .stranger }
}

nonisolated enum ParkTuning {
    // The trip (the same feel as the café's fade)
    static let fadeOut: Float = 0.4, fadeIn: Float = 0.5, holdSteps = 3
    static let toastSeconds: Float = 3.2
    // The cast: at most five Jelbies in the park, the player's plus 0...5 visitors, 5 bodies in all at most (ParkVisit.visitorCount)
    static let maxTotal = 5, minVisitors = 0, maxVisitors = 5          // (12-18: a visit can have no visitor at all)
    /// A visitor's body solves with fewer substeps than a Jelbie's 10 (the same XPBD, a touch softer): the park runs up to 5 soft bodies, and the solver is ~all of its CPU.
    nonisolated(unsafe) static var visitorSubsteps: Int = { let k = UserDefaults.standard.integer(forKey: "ParkVisitorSubsteps"); return k > 0 ? k : 6 }()
    static let poolSize = 16
    /// Chance that a visitor is a MUTATION (one of the variant colours) instead of its species' classic colour; the Jelly Spring's rare rate.
    static let mutationRate: Double = VariantTuning.rareRate
    static let poolSeed: UInt64 = 0x9A2B_17C3_5D41
    // Friendship (points per second near each other; a social together is faster). Doubled on 2026-10-25 (friends come in a couple of visits, not ages):
    // a visit of ~5 minutes among the visitors is now worth ~20...40 points with each one met, the friendly socials a good deal more.
    // Slowed ~1.3x on 2026-11-06 (user: "friendships take a little longer to form, just a little longer more interactions and emotes"): passive proximity x0.6
    // (0.36 -> 0.216; socialMul stays 4 so the generic social follows), the friendly emotes x0.85 in effective rate (0.216 x 11.3 = 2.44/s vs 2.88/s) and their start lump 2.5 -> 2.1,
    // so standing about earns clearly less than doing things together. The thresholds (palAt...) are NOT touched: levels are live, so raising them would demote saved friendships.
    // Home visits: homeMul 0.7 -> 0.5, so a sleepover evening of play stays under "best friend" (ParkFriendSlowTests).
    static let nearRadius: Float = 3.2
    static let pointsPerSecond: Float = 0.2333          // 0.216 x 1.08 (owner 12-03: "They made friends too fast at park. Make it slightly slower." - was x1.2 on 12-02; thresholds and lines untouched)
    static let socialMul: Float = 4.0
    /// While the two do one of the friendly socials (chest bump, high five, hum, cheek squish, twirl, hop along): the rate multiplier (instead of `socialMul`) and a lump when one starts.
    static let friendlyMul: Float = 11.3
    static let friendlyStartBonus: Float = 2.27          // 2.1 x 1.08 (owner 12-03, see pointsPerSecond)
    static let palAt: Float = 20, friendAt: Float = 45, bestAt: Float = 75
    /// A home visit (a guest over to play): friendship points per second near a housemate, and the same friendly-social boost.
    static let homeMul: Float = 0.5
    // Love (the Love / attention need that petting fills at NeedsTuning.petRate per second): twice that while playing with a friend, a daily cap
    static let loveMul: [Float] = [0.5, 1.0, 2.0, 2.0]          // stranger, pal, friend, best friend (times petRate)
    static let loveDailyCap: Float = 0.8
    static let loveChunk: Float = 0.02
    // Gifts (ParkGifts.swift): a friend walks over on about 1 visit in 3 or 4, after this many seconds of play
    static let giftWait: ClosedRange<Float> = 12...30
    static let giftWalkTimeout: Float = 9
    static let giftCardSeconds: Float = 3.6
    // Saves
    static let saveEvery: Float = 20
    static let music: MusicScene = .park
}

/// The hand-written text: names, personalities, greetings, level-up lines. Everything works with these alone.
nonisolated enum ParkWords {
    static let names = ["Poppy", "Biscuit", "Tango", "Mochi", "Pickle", "Juniper", "Waffles", "Peppy", "Nimbus", "Pebble", "Sprout", "Marlo",
                        "Tilly", "Bean", "Dot", "Fig", "Olive", "Rumble", "Dolly", "Zinnia", "Taffy", "Bumble", "Noodle", "Sunny"]

    /// The one-line personalities of a style (ParkWordLists.swift).
    static func blurbs(_ s: ParkStyle) -> [String] {
        switch s { case .energetic: return energeticBlurbs; case .calm: return calmBlurbs; case .playful: return playfulBlurbs; case .balanced: return balancedBlurbs }
    }
    /// Every personality line that is hand-written (the style lists). Anything else in a saved visitor is replaced on load.
    static var allBlurbs: Set<String> { Set(ParkStyle.allCases.flatMap { blurbs($0) }) }
    static func blurb(_ s: ParkStyle, _ r: inout ParkRandom) -> String { r.pick(blurbs(s)) }
    /// (park-no-greeting-r1) Visitors no longer carry a greeting line: nothing is written. The one random draw it used to take stays, so every later pick of a visitor's colour / style / name is unchanged.
    static func greeting(_ name: String, _ s: ParkStyle, _ r: inout ParkRandom) -> String {
        _ = r.pick(["", "", ""])
        return ""
    }
    /// The level-up lines of a level (100+ each for Pal, Friend and Best friend; a Stranger only ever says hello).
    static func levelLines(_ level: ParkFriendLevel) -> [String] {
        switch level { case .stranger: return ["Hello!"]; case .pal: return palLines; case .friend: return friendLines; case .best: return bestLines }
    }
    /// The first line of a level (a fixed fallback; the Park draws the lines to show from the persisted no-repeat bags, see ParkBook.levelUpLine).
    static func levelLine(_ name: String, _ level: ParkFriendLevel) -> String { levelLines(level)[0] }

    /// Names a visitor may never take: the species and look names the game uses (a species' own name, a rare jewel tone, a lineup look) and the default pet name.
    static let lookNames = ["Blue", "Lemon Drop", "Matcha", "Taro", "Teddy", "Pearl", "Panda", "Opal", "Moomoo", "Sugar Cloud", "Goldie", "Stargazer", "Cocoa", "Rosie", "Sunset", "Ocean",
                            "Lagoon", "Marble", "Silver", "Ruby", "Fizzy Pop", "Clover", "Sapphire", "Daydream", "Penny", "Deep Sea", "Honey", "Jade", "Violet", "Bob",
                            "Amber", "Emerald", "Amethyst", "Gold", "Midnight", "Bronze", "Blush", "Moo", "Cotton Candy", "Lemon-Lime", "Rose Gold", "Titanium"]
    /// Every hand-written visitor name: the stock pool, the spare list, the extras and the 400+ in ParkWordLists, without the look names, no duplicates (compared lower case).
    static let allNames: [String] = {
        func letters(_ n: String) -> String { String(n.lowercased().filter { $0.isLetter }) }          // ("Jelly Bean" and "Jellybean" are one name)
        var seen = Set(lookNames.map(letters)), out: [String] = []
        for n in names + ParkNames.spare + extraNames + moreNames where seen.insert(letters(n)).inserted { out.append(n) }
        return out
    }()
}

/// A tiny seeded generator (splitmix64) so the pool is the same on every launch.
nonisolated struct ParkRandom: Sendable {
    var state: UInt64
    init(_ seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func unit() -> Float { Float(next() >> 40) / Float(1 << 24) }
    mutating func pick<T>(_ a: [T]) -> T { a[Int(next() % UInt64(a.count))] }
}

nonisolated enum ParkPool {
    /// Items a visitor may wear (none covers the mouth).
    static let wearables: [WearLook] = [.beanieHoney, .beaniePink, .bucketHat, .bucketHatPink, .partyHat, .catEars, .frogEars, .flowerClip,
                                        .sweatband, .bowtiePink, .bowtieSky, .bandanaCoral, .bandanaMint, .scarfSky, .glassesRound, .sunglassesStar, .bucketHatHoney, .beanieMint, .bandanaSun, .scarfPlum]

    /// A visitor's colour: normally its species' classic colour (blue / yellow / green / lavender, balanced round the pool), rarely (`ParkTuning.mutationRate`) the
    /// mutation colour drawn for it. Own seeded stream, so names, styles and wear are untouched.
    static func visitorColour(index i: Int, mutation: ParkColour, seed: UInt64) -> ParkColour {
        var c = ParkRandom(seed ^ 0xC0_1042 &+ UInt64(i) &* 0x9E37_79B9)
        _ = c.next()
        if Double(c.unit()) < ParkTuning.mutationRate { return mutation }
        return ParkColour.classics[(i + Int(seed % 4)) % 4]
    }

    /// The whole pool: `ParkTuning.poolSize` visitors, every colour used, signatures and items mixed. The same on every device.
    static func generate(count: Int = ParkTuning.poolSize, seed: UInt64 = ParkTuning.poolSeed, reserved: Set<String> = []) -> [ParkVisitor] {
        var r = ParkRandom(seed)
        var colours = ParkColour.mutations.filter { JellyVariantBook.parkEligible($0) }          // the Spring's exclusive variants never appear here
        for i in stride(from: colours.count - 1, to: 0, by: -1) { colours.swapAt(i, Int(r.next() % UInt64(i + 1))) }
        var names = ParkWords.names
        for i in stride(from: names.count - 1, to: 0, by: -1) { names.swapAt(i, Int(r.next() % UInt64(i + 1))) }
        // The signature follows the colour species (ParkColour.speciesFeature). The old random draw is still consumed so names, colours and wear stay identical.
        let signatures: [JellyFeature] = [.none, .none, .none, .spines, .daisy, .wings]
        var out: [ParkVisitor] = []
        for i in 0..<count {
            let style = ParkStyle.allCases[Int(r.next() % UInt64(ParkStyle.allCases.count))]
            _ = r.pick(signatures)
            let colour = visitorColour(index: i, mutation: colours[i % colours.count], seed: seed)
            let sig = colour.speciesFeature
            let wear: WearLook? = r.unit() < 0.45 ? r.pick(wearables) : nil
            let name = names[i % names.count]
            out.append(ParkVisitor(id: i, name: name, colour: colour, signature: sig, wear: wear, style: style,
                                   blurb: ParkWords.blurb(style, &r), greeting: ParkWords.greeting(name, style, &r)))
        }
        // never a name the book already forbids (a player Jelbie's, a personality word, a colour) and never twice (a no-op for the stock list)
        ParkNames.reconcile(&out, reserved: reserved.union(ParkNames.reserved(rosterNames: [])))
        return out
    }

    /// The Park friend who plays beside a lone Jelbie at the beach: ONE visitor per calendar day (`dayKey`), so the lobby and the match agree. Only a visitor with no signature feature
    /// (no wings, daisy or spikes) is picked: the lobby draws him on the Jelbie's body in his colour and item, and that is then exactly what plays.
    static func dailyFriend(dayKey: Int, pool: [ParkVisitor] = generate()) -> ParkVisitor {
        var r = ParkRandom(UInt64(bitPattern: Int64(dayKey)) &* 0x9E37_79B9 &+ 0x51ED)
        let plain = pool.filter { $0.signature == .none }
        let from = plain.isEmpty ? pool : plain
        return from[Int(r.next() % UInt64(max(from.count, 1)))]
    }

    /// Does visitor `id` wear its kind's rare colour? Seeded by the id alone: the same on every device and every visit.
    static func isRareLook(id: Int) -> Bool { var r = ParkRandom(UInt64(id) &* 0x9E37_79B9 &+ 0x4A7E_11); _ = r.next(); return Double(r.unit()) < ParkPlayTuning.rareLookShare }

    /// Who comes this time: `count` visitors drawn without repeats, weighted towards friends of the Jelbies that are coming and towards ones not seen for a while.
    /// `household`: the body kinds (`ParkVisitor.kind`) of the Jelbies that come and that live at home; with `ParkPlayTuning.spreadNew` a visitor of one of those kinds has a clearly lower weight (not zero: a friend still comes back),
    /// and within one visit a kind that is already present has a much lower weight while another kind is still available, so a visit looks mixed.
    static func pickCast(from pool: [ParkVisitor], count: Int, characters: [Int], now: Double, household: Set<Int> = [], unlocked: Set<Int> = [], using rng: inout some RandomNumberGenerator) -> [ParkVisitor] {
        // park-cast-r2 (owner: "no special Jelmikos at park, just the original four and mutations ... or very rarely after the user has unlocked the special ones"): the normal cast is the four classic kinds only. A special-species
        // visitor (Teddy, Pearl, Panda: every visitor with a `species`) can come only if the player has UNLOCKED that species, in about 1 visit in `ParkPlayTuning.specialVisitChance`, at most one per visit, drawn uniformly (no friend boost).
        var special: ParkVisitor?
        let specials = pool.filter { $0.mergedInto == nil && $0.species != nil && unlocked.contains($0.species!) }
        if !specials.isEmpty, count >= 1, Double.random(in: 0..<1, using: &rng) < ParkPlayTuning.specialVisitChance { special = specials[Int(rng.next() % UInt64(specials.count))] }
        var left = pool.filter { $0.mergedInto == nil && $0.species == nil }
        var out: [ParkVisitor] = []
        let count = special == nil ? count : count - 1
        while out.count < count, !left.isEmpty {
            var weights = left.map { weight($0, characters: characters, now: now) }
            if ParkPlayTuning.spreadNew {
                let present = Set(out.map(\.kind)), fresh = present.count < ParkPlayTuning.spreadKinds && left.contains { !present.contains($0.kind) }          // (the no-repeat rule holds until `spreadKinds` different kinds are here; after that the household weight decides)
                for (i, v) in left.enumerated() {
                    let friend = v.bestLevel(among: characters) != .stranger          // (a friend is never pushed out: only a stranger of the household's own kind is, and a friend of a kind already here only a little)
                    if fresh, present.contains(v.kind) { weights[i] *= friend ? ParkPlayTuning.spreadSeenFriendMul : 0 }
                    if !friend, household.contains(v.kind) { weights[i] *= ParkPlayTuning.spreadHouseholdMul }
                }
            }
            let total = weights.reduce(0, +)
            var x = Double.random(in: 0..<max(total, 0.0001), using: &rng)
            var k = left.count - 1
            for (i, w) in weights.enumerated() { if x < w { k = i; break }; x -= w }
            out.append(left.remove(at: k))
        }
        if let sp = special { out.insert(sp, at: Int(rng.next() % UInt64(out.count + 1))) }
        return out
    }
    static func weight(_ v: ParkVisitor, characters: [Int], now: Double) -> Double {
        let days = v.lastSeen <= 0 ? 14.0 : min(max((now - v.lastSeen) / 86_400, 0), 14)
        var w = 1.0 + days * 0.25
        switch v.bestLevel(among: characters) { case .stranger: break; case .pal: w += 0.5; case .friend: w += 1.0; case .best: w += 1.5 }
        return w
    }

    /// Re-checks saved visitor text (name, blurb, greeting, level lines) against the deny list. A failing name, blurb or greeting is replaced by the hand-written
    /// one from `stock` (the generated pool); a failing level line is dropped so the hand-written ParkWords line shows. True when anything changed.
    @discardableResult
    static func sanitizeSaved(_ vs: inout [ParkVisitor], stock: [ParkVisitor]) -> Bool {
        var changed = false
        for i in vs.indices {
            let s: ParkVisitor? = stock.indices.contains(vs[i].id) ? stock[vs[i].id] : nil
            if !ParkTextSafety.isSafe(vs[i].name, isName: true) { vs[i].name = s?.name ?? ParkWords.names[vs[i].id % ParkWords.names.count]; changed = true }
            if !ParkTextSafety.isSafe(vs[i].blurb) { var r = ParkRandom(UInt64(vs[i].id) &+ 0xB1); vs[i].blurb = s?.blurb ?? ParkWords.blurb(vs[i].style, &r); changed = true }
            vs[i].greeting = ""          // (the greeting line is gone: an old save's text is dropped)
            for (k, line) in vs[i].levelLines where !ParkTextSafety.isSafe(line) { vs[i].levelLines[k] = nil; changed = true }
        }
        return changed
    }

    /// Only plain Latin text is shown (the deny list is English): ASCII, Latin letters with accents and curly quotes. Emoji and other scripts are rejected.
    private static func allowedScalar(_ u: Unicode.Scalar) -> Bool {
        if u.value < 0x80 { return true }
        if u.properties.isEmojiPresentation { return false }
        return (0xC0...0x24F).contains(u.value) || (0x2018...0x201D).contains(u.value) || u.value == 0x2026
    }

    /// A line made safe to show: one short line of plain text that passes the deny list (ParkTextSafety). Names are letters and spaces only.
    /// nil means "use the hand-written words".
    static func clean(_ raw: String, limit: Int, isName: Bool = false) -> String? {
        var t = raw.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\r", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        t = t.trimmingCharacters(in: CharacterSet(charactersIn: "\"'`*"))
        t = t.split(whereSeparator: { $0 == " " }).joined(separator: " ")
        let cap = isName ? min(limit, 12) : min(limit, 60)
        guard !t.isEmpty, t.count <= cap, !t.lowercased().contains("http"), !t.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }),
              !t.unicodeScalars.contains(where: { !allowedScalar($0) }),
              ParkTextSafety.isSafe(t, isName: isName) else { return nil }
        return t
    }
}
