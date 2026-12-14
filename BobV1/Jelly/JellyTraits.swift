//
//  JellyTraits.swift
//  "Pick one of three": the three Jelbies of a species the Adoption Center shows side by side. They differ by a personality word, the five trait jars,
//  a favourite snack and (ordinary species, Jelly Spring only) a slight colour shade. Everything here is a pure function of
//  (species, dayKey, classic, owned), so leaving the page and coming back the same day shows the same three.
//
//  The adopted one keeps a JellyTraits record per INSTANCE id ("JellyTraits.v1"). Its jars seed the Jelbie's starting condition stats the first time his
//  JellyStats is built (StatTuning.seed(jars:)), and half of that seed is an innate floor the condition never decays below.
//

import Foundation

nonisolated enum JellyPersonality: String, CaseIterable, Codable, Sendable {
    case bouncy, cuddly, curious, sleepy, giggly, brave, gentle, cheeky
    /// Appended later (raw values of the first eight stay as saved).
    case sunny, dreamy, zippy, chatty, fancy, clumsy, snacky, shy

    var title: String { self == .giggly ? "Jolly" : rawValue.prefix(1).uppercased() + rawValue.dropFirst() }          // (the saved id stays `giggly`; only the shown title is "Jolly")
    /// One kid line (at most 34 characters).
    var blurb: String {
        switch self {
        case .bouncy: return "Always up for a hop."
        case .cuddly: return "Loves a big squishy hug."
        case .curious: return "Pokes at everything."
        case .sleepy: return "Never far from a nap."
        case .giggly: return "Smiles at nothing at all."
        case .brave: return "Not scared of anything."
        case .gentle: return "Soft, calm and kind."
        case .cheeky: return "A little rascal."
        case .sunny: return "Brightens up every room."
        case .dreamy: return "Head up in the clouds."
        case .zippy: return "Never walks, always zooms."
        case .chatty: return "Always has something to say."
        case .fancy: return "Loves to look its best."
        case .clumsy: return "Trips over nothing at all."
        case .snacky: return "Always thinking about food."
        case .shy: return "Takes a little time to warm up."
        }
    }
    /// SF Symbol for the chip.
    var symbol: String {
        switch self {
        case .bouncy: return "bolt.fill"
        case .cuddly: return "heart.fill"
        case .curious: return "magnifyingglass"
        case .sleepy: return "moon.zzz.fill"
        case .giggly: return "face.smiling.fill"
        case .brave: return "shield.fill"
        case .gentle: return "leaf.fill"
        case .cheeky: return "sparkles"
        case .sunny: return "sun.max.fill"
        case .dreamy: return "cloud.fill"
        case .zippy: return "hare.fill"
        case .chatty: return "bubble.left.fill"
        case .fancy: return "crown.fill"
        case .clumsy: return "bandage.fill"
        case .snacky: return "fork.knife"
        case .shy: return "eye.fill"
        }
    }
    /// Jar tilt in the order Cute, Sweet, Sparkly, Cool, Sporty (SpeciesInfo.jarNames).
    var tilt: [Int] {
        switch self {
        case .bouncy: return [0, -4, 0, -8, 14]
        case .cuddly: return [10, 8, 0, -8, -8]
        case .curious: return [0, -4, 10, 6, -8]
        case .sleepy: return [2, 12, -4, 2, -14]
        case .giggly: return [8, 2, 10, -10, 0]
        case .brave: return [-8, -8, -2, 12, 12]
        case .gentle: return [4, 12, 2, -2, -14]
        case .cheeky: return [-4, -10, 8, 10, 4]
        case .sunny: return [4, 12, 2, -8, -10]
        case .dreamy: return [12, 6, 4, -8, -14]
        case .zippy: return [-2, -8, 2, -4, 12]
        case .chatty: return [0, -4, 6, 12, -14]
        case .fancy: return [-2, -6, 14, 4, -10]
        case .clumsy: return [-4, 2, -2, -8, 12]
        case .snacky: return [10, 6, -2, -6, -8]
        case .shy: return [2, 8, -2, 2, -10]
        }
    }
    /// The Jelly Show style this personality is strongest in: the largest `tilt` entry (the first one on a tie), named through SpeciesInfo.jarNames.
    var showStyleIndex: Int { tilt.indices.max(by: { tilt[$0] < tilt[$1] || (tilt[$0] == tilt[$1] && $0 > $1) }) ?? 0 }
    var showStyle: String { SpeciesInfo.jarNames[showStyleIndex] }
    /// Three store-food ids this personality likes.
    var snacks: [String] {
        switch self {
        case .bouncy: return ["donut", "fries", "taco"]
        case .cuddly: return ["cookie", "cupcake", "donut"]
        case .curious: return ["dumplings", "sushi", "sandwich"]
        case .sleepy: return ["cookie", "popsicle", "onigiri"]
        case .giggly: return ["cupcake", "pancakestack", "minipizza"]
        case .brave: return ["cheeseburger", "taco", "cinnamonroll"]
        case .gentle: return ["onigiri", "fruitskewer", "popsicle"]
        case .cheeky: return ["nuggets", "fries", "cakeslice"]
        case .sunny: return ["fruitskewer", "popsicle", "cinnamonroll"]
        case .dreamy: return ["cupcake", "popsicle", "pancakestack"]
        case .zippy: return ["taco", "sandwich", "nuggets"]
        case .chatty: return ["dumplings", "minipizza", "donut"]
        case .fancy: return ["sushi", "cakeslice", "cupcake"]
        case .clumsy: return ["pancakestack", "cookie", "fries"]
        case .snacky: return ["cheeseburger", "donut", "minipizza"]
        case .shy: return ["onigiri", "cookie", "fruitskewer"]
        }
    }
}

nonisolated struct JellyTraits: Codable, Equatable, Sendable {
    var personality: JellyPersonality
    /// Five jars 15...98 in the order Cute, Sweet, Sparkly, Cool, Sporty.
    var jars: [Int]
    /// A store food id.
    var snack: String
    /// The favourite snack as the store names it ("Bedtime cookie").
    var snackName: String { Consumables.with(id: snack)?.name ?? snack.capitalized }
    /// "Cuddly · Loves bedtime cookie" (the roster card and the Bag): "Loves" capitalised, the food lower-cased here only.
    var summary: String { "\(personality.title) · Loves \(snackName.lowercased(with: .current))" }
}

nonisolated struct JellyCandidate: Equatable, Sendable {
    /// Left-to-right position on the pick page (0...2).
    let index: Int
    let species: Int
    let traits: JellyTraits
    /// The slight shade (or the rare mutation); nil = the classic colour.
    let variant: JellyVariant?
    /// The scratch id its stage actor wears (JellyRoster.previewID(species:slot:)).
    let previewID: Int
}

nonisolated enum JellyTraitsTuning {
    static let seed: UInt64 = 0x4A_E1_B1_E5
    static let jarRange = 15...98
}

/// Where the three candidates stand on the stage. Candidates are shown left to right as 0, 1, 2; the middle stage slot (0) is the front one, slot 1 stands left, slot 2 right.
nonisolated enum PickerRow {
    /// candidate index -> stage slot
    static let slotOfCandidate = [1, 0, 2]
    static func slot(ofCandidate i: Int) -> Int { slotOfCandidate[min(max(i, 0), 2)] }
    static func candidate(ofSlot s: Int) -> Int { slotOfCandidate.firstIndex(of: s) ?? 0 }
}

nonisolated enum JellyCandidates {
    /// `classic` = the free first gift and the special species: no colour shades. `owned` = how many Jelbies of this species are already home.
    /// `rare`: the rare colour on offer for this species (nil = none); the default is the day's seed (`JellyVariantBook.offer`). The Spring passes `RareOffers.offer` (a full 24 hours from the first sighting).
    static func make(species: Int, dayKey: Int, classic: Bool, owned: Int, rare: JellyVariant?? = nil) -> [JellyCandidate] {
        var r = ParkRandom(JellyTraitsTuning.seed &+ UInt64(bitPattern: Int64(dayKey)) &* 0x9E37_79B9 &+ UInt64(max(species, 0)) &* 0x1F3D
                           &+ UInt64(classic ? 0x51 : 0xA7) &* 0xC2B2 &+ UInt64(max(owned, 0)) &* 0x7B1)
        _ = r.next()
        var words = JellyPersonality.allCases
        for i in stride(from: words.count - 1, to: 0, by: -1) { words.swapAt(i, Int(r.next() % UInt64(i + 1))) }
        let base = Self.baseJars(species)
        let shades: [JellyVariant?] = classic ? [nil, nil, nil] : JellyVariantBook.shades(species: species, dayKey: dayKey, owned: owned, rare: rare ?? JellyVariantBook.offer(species: species, dayKey: dayKey))
        var used: [String] = []
        var out: [JellyCandidate] = []
        for i in 0..<3 {
            let p = words[i]
            let jars = (0..<5).map { k in min(max(base[k] + p.tilt[k] + Int(r.next() % 7) - 3, JellyTraitsTuning.jarRange.lowerBound), JellyTraitsTuning.jarRange.upperBound) }
            var pool = p.snacks
            if let loved = lovedSnack(species) { pool.append(loved) }
            var k = Int(r.next() % UInt64(pool.count))
            var guardCount = 0
            while used.contains(pool[k]) && guardCount < pool.count { k = (k + 1) % pool.count; guardCount += 1 }
            used.append(pool[k])
            out.append(JellyCandidate(index: i, species: species, traits: JellyTraits(personality: p, jars: jars, snack: pool[k]),
                                      variant: shades[i], previewID: JellyRoster.previewID(species: species, slot: PickerRow.slot(ofCandidate: i))))
        }
        return out
    }

    /// The species' own jar profile (SpeciesInfo.traits, kept here so this file stays free of the UI types).
    static func baseJars(_ species: Int) -> [Int] {
        switch species {
        case 0: return [50, 45, 30, 85, 55]
        case 1: return [58, 60, 46, 28, 85]
        case 3: return [70, 55, 84, 40, 45]
        case 2: return [62, 82, 40, 50, 30]
        case JellyRoster.teddyID: return [88, 75, 40, 35, 40]
        case JellyRoster.pearlID: return [65, 60, 90, 45, 35]
        case JellyRoster.pandaID: return [70, 80, 35, 40, 55]
        case JellyRoster.opalID: return [72, 68, 90, 50, 38]
        case JellyRoster.mooID: return [74, 82, 38, 36, 50]
        case JellyRoster.tigerID: return [60, 52, 44, 72, 86]
        case JellyRoster.berryID: return [86, 78, 56, 32, 44]
        case JellyRoster.cocoaID: return [72, 84, 34, 40, 44]
        case JellyRoster.blushID: return [90, 72, 48, 30, 42]
        case JellyRoster.sunsetID: return [66, 62, 84, 44, 56]
        case JellyRoster.cottonCandyID: return [82, 86, 66, 34, 40]
        case JellyRoster.oceanID: return [56, 60, 62, 84, 46]
        case JellyRoster.lagoonID: return [68, 60, 86, 52, 44]
        case JellyRoster.marbleID: return [68, 66, 80, 48, 42]
        case JellyRoster.goldID: return [64, 58, 92, 46, 48]
        case JellyRoster.silverID: return [58, 62, 82, 70, 44]
        case JellyRoster.rubyID: return [76, 60, 88, 44, 52]
        case JellyRoster.midnightID: return [60, 70, 62, 82, 40]
        case JellyRoster.lemonLimeID: return [58, 60, 56, 40, 86]
        case JellyRoster.emeraldID: return [66, 76, 80, 52, 44]
        case JellyRoster.sapphireID: return [62, 66, 76, 80, 44]
        case JellyRoster.amethystID: return [70, 64, 88, 50, 42]
        case JellyRoster.bronzeID: return [66, 60, 62, 46, 82]
        case JellyRoster.roseGoldID: return [74, 86, 80, 42, 46]
        case JellyRoster.titaniumID: return [48, 54, 62, 78, 88]
        default: return [50, 50, 50, 50, 50]
        }
    }
    /// The species' "Loves" food as a store food id.
    static func lovedSnack(_ species: Int) -> String? {
        switch species {
        case 0: return "sushi"
        case 1, JellyRoster.pandaID, JellyRoster.mooID, JellyRoster.blushID, JellyRoster.sunsetID, JellyRoster.cottonCandyID, JellyRoster.berryID: return "donut"
        case JellyRoster.cocoaID: return "cookie"
        case JellyRoster.goldID, JellyRoster.rubyID, JellyRoster.bronzeID: return "donut"
        case JellyRoster.silverID, JellyRoster.sapphireID, JellyRoster.tigerID: return "sushi"
        case JellyRoster.midnightID, JellyRoster.amethystID: return "cookie"
        case JellyRoster.marbleID, JellyRoster.lemonLimeID, JellyRoster.roseGoldID: return "popsicle"
        case JellyRoster.emeraldID: return "onigiri"
        case JellyRoster.oceanID: return "sushi"
        case JellyRoster.lagoonID: return "popsicle"
        case 3, JellyRoster.teddyID: return "cookie"
        case 2, JellyRoster.pearlID, JellyRoster.titaniumID: return "onigiri"
        case JellyRoster.opalID: return "popsicle"          // the store's Ice pop
        default: return nil
        }
    }
}

/// The adopted Jelbies' traits, saved per INSTANCE id. No record = an old / default Jelbie, who behaves exactly as before.
nonisolated enum JellyTraitsBook {
    static let key = "JellyTraits.v1"
    nonisolated(unsafe) private(set) static var saved: [Int: JellyTraits] = load()

    static func load(_ d: UserDefaults = .standard) -> [Int: JellyTraits] {
        guard let raw = SaveRecovery.decode([String: JellyTraits].self, key: key, defaults: d) else { return [:] }
        var out: [Int: JellyTraits] = [:]
        var remapped = false
        for (k, var v) in raw where v.jars.count == 5 {
            if let i = Int(k), i >= 0, !JellyRoster.isPreview(i) {
                // a favourite that was a retired bowl / cup food becomes its hand-held replacement (StoreBook+RetiredFoods.swift), and the save is rewritten once
                if let now = RetiredFoods.map[v.snack] { v.snack = now; remapped = true }
                out[i] = v
            }
        }
        if remapped {
            var back: [String: JellyTraits] = [:]
            for (k, v) in out { back[String(k)] = v }
            if let data = try? JSONEncoder().encode(back) { d.set(data, forKey: key) }
        }
        return out
    }
    /// Re-reads the save (after a wipe, or in tests).
    static func reload(_ d: UserDefaults = .standard) { saved = load(d) }
    static func record(_ id: Int) -> JellyTraits? { saved[id] }
    /// Adopting Jelbie `id` with `t` (nil clears any old record). Saved to `d`. A preview scratch id is never recorded.
    static func adopt(_ id: Int, _ t: JellyTraits?, _ d: UserDefaults = .standard) {
        guard !JellyRoster.isPreview(id) else { return }
        saved[id] = t
        var raw: [String: JellyTraits] = [:]
        for (k, v) in saved { raw[String(k)] = v }
        if let data = try? JSONEncoder().encode(raw) { d.set(data, forKey: key) }
    }
}
