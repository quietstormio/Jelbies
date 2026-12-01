//
//  VoiceNames.swift
//  Names every Jelly KNOWS from the start (no lesson): a registry keyed by Jelly id (0 Bob, 1 Pip, 2 Moss ... every character in JellyRoster.baseNames), their built-in pet forms and
//  recogniser near-misses, and the player's own nicknames (persisted per Jelly). Pure matching, no audio.
//
//  Matching is deliberately NOT generic edit distance for the short base names (a 3-4 letter name within 1 edit hits "bad", "bit", "mass",
//  "most", ...). Instead: the exact base, generated pet forms (Bobby, Bobbie, Bobo, Bobster, Bobbob ...), a curated near-miss list (Bab, Bop,
//  Pep, Pit, Moth, Mos ...), and a guarded phonetic key (first letter + vowel family + folded consonants) with a stoplist of real words that
//  share a key. Nicknames: exact, then edit distance 1 (5+ letters) or the same phonetic key (4+ letters).
//

import Foundation
import Observation

nonisolated struct JellyName: Equatable, Sendable {
    let id: Int
    let base: String
    /// Pet forms / diminutives (normalised, one token).
    let variants: Set<String>
    /// Things the recogniser tends to produce for this name.
    let nearMisses: Set<String>
    var display: String { base.prefix(1).uppercased() + base.dropFirst() }

    init(id: Int, base: String, extraVariants: [String] = [], nearMisses: [String]) {
        self.id = id; self.base = base
        var v: Set<String> = [base + base]
        let last = base.last.map(String.init) ?? ""
        let doubled = base.hasSuffix(last + last) ? base : base + last          // bob -> bobb, pip -> pipp, moss stays moss
        for suf in ["y", "ie", "o", "ster"] { v.insert(base + suf) }
        for suf in ["y", "ie", "o", "i"] { v.insert(doubled + suf) }
        v.formUnion(extraVariants)
        variants = v
        self.nearMisses = Set(nearMisses)
    }
}

nonisolated enum JellyNameRoster {
    /// Hand-curated entries (pet forms + recogniser near-misses). A character with no entry here still gets one built from his name.
    private static let curated: [Int: JellyName] = [
        0: JellyName(id: 0, base: "bob", extraVariants: ["bobbob", "bobbo", "bobs"], nearMisses: ["bab", "bop", "bahb", "baub", "bawb", "bobb"]),
        1: JellyName(id: 1, base: "pip", extraVariants: ["pipsqueak", "pipsqueaks", "pippip"], nearMisses: ["pep", "pit", "pipp", "peep", "pib"]),
        2: JellyName(id: 2, base: "moss", extraVariants: ["mossmoss", "mossa"], nearMisses: ["moth", "mos", "mauss", "moz", "mawss"]),
        3: JellyName(id: 3, base: "lavender", extraVariants: ["lav", "lavvy", "lavi", "lavenda"], nearMisses: ["lavander", "lavendar", "lavinder", "levender"]),
        4: JellyName(id: 4, base: "teddy", extraVariants: ["teddie", "teddo", "ted", "teds", "teddybear"], nearMisses: ["tetty", "tedi", "teddi", "taddy", "teady", "tady", "teddee"]),
        5: JellyName(id: 5, base: "pearl", extraVariants: ["pearls", "pearly", "pearlie", "purly"], nearMisses: ["purl", "perl", "pearle", "pirl", "burl", "poral", "purrl"]),
        6: JellyName(id: 6, base: "panda", extraVariants: ["pandy", "pandie", "pandas", "pando"], nearMisses: ["pander", "panta", "pandah", "banda", "pandar", "punda", "pannda"]),
    ]
    /// One entry for EVERY character `JellyRoster.baseNames` knows (so a new species is callable by name with no extra work).
    static let all: [JellyName] = JellyRoster.baseNames.enumerated().map { i, raw in
        let base = VoiceMatcher.normalise(raw).replacingOccurrences(of: " ", with: "")
        if let c = curated[i], c.base == base { return c }
        // the pre-rename name ("moo", "cotton candy") is still a spoken name: one token as a variant, the joined two-word form as a near miss (names-r1)
        let old = JellyRoster.legacyBaseNames[i].map { VoiceMatcher.normalise($0).replacingOccurrences(of: " ", with: "") }
        return JellyName(id: i, base: base, extraVariants: old.map { [$0] } ?? [], nearMisses: generatedNearMisses(base) + (old.map { [$0] } ?? []))
    }
    static func name(_ id: Int) -> JellyName? { all.first { $0.id == id } }
    /// The species that exist today (Bob ... Panda, ids below this) are ALWAYS callable by name, at home or not: a name said for one who is not at home gets the confused
    /// "not here" look (pinned by SetRosterTests). A species added later (Tiger, Berry ...) is a spoken name ONLY while one is at home, so its name can never take a word
    /// that is also in the catalog ("berry" the food) away from a player who does not own it. Tests lower this to stand in for a new species.
    nonisolated(unsafe) static var alwaysNamed = 7

    /// Common mishearings built from the spelling: one swapped voiced/unvoiced consonant (b/p, d/t, g/k), and the vowel family swapped (a/o/e/i/u).
    static func generatedNearMisses(_ base: String) -> [String] {
        var out: Set<String> = []
        let chars = Array(base)
        let pairs: [Character: Character] = ["b": "p", "p": "b", "d": "t", "t": "d", "g": "k", "k": "g"]
        for (i, c) in chars.enumerated() {
            guard let alt = pairs[c] else { continue }
            var w = chars; w[i] = alt; out.insert(String(w))
        }
        if base.count >= 5 {
            for (i, c) in chars.enumerated() where "aeiou".contains(c) {
                for v in "aeiou" where v != c { var w = chars; w[i] = v; out.insert(String(w)) }
            }
        }
        out.remove(base)
        return out.filter { !stoplist.contains($0) && $0.count >= 3 }.sorted()
    }

    /// Real words that share a phonetic key with a name and must never count as it.
    static let stoplist: Set<String> = ["boob", "boobs", "pipe", "pipes", "mass", "maze", "muse", "mouse", "moose", "mousse", "mess", "miss", "most", "boss", "toss", "loss", "tidy", "toady", "tiddy", "paddy", "patty", "panther", "panned", "panted", "pull", "poor"]

    /// First letter, then the vowel family (F front i/e/y, B back a/o/u) and folded consonants (b=p, d=t, g=k=c=q, s=z=th), repeats collapsed,
    /// a trailing silent e dropped. "bob" "bop" "bab" "bub" -> bBP; "pip" "pep" "peep" -> pFP; "moss" "mos" "moth" -> mBS.
    static func phoneticKey(_ word: String) -> String {
        var w = word.lowercased().filter { $0.isASCII && $0.isLetter }
        guard let first = w.first else { return "" }
        w = w.replacingOccurrences(of: "th", with: "s").replacingOccurrences(of: "ph", with: "f")
        if w.count > 3, w.hasSuffix("e") { w.removeLast() }
        var out = String(first)
        var lastClass: Character?
        for c in w.dropFirst() {
            let cls: Character
            switch c {
            case "i", "e", "y": cls = "F"
            case "a", "o", "u": cls = "B"
            case "b", "p": cls = "P"
            case "d", "t": cls = "T"
            case "g", "k", "c", "q": cls = "K"
            case "s", "z": cls = "S"
            case "h", "w": continue
            default: cls = Character(c.uppercased())
            }
            if cls == "F" || cls == "B" {            // adjacent vowels: back wins ("ou", "oo" are back; "ee" front)
                if lastClass == "F" || lastClass == "B" {
                    if cls == "B", lastClass == "F" { out.removeLast(); out.append("B"); lastClass = "B" }
                    continue
                }
            } else if cls == lastClass { continue }
            out.append(cls); lastClass = cls
        }
        return out
    }
}

/// How well a spoken token (or token pair) is a Jelly's name.
nonisolated struct NameHit: Equatable, Sendable {
    let id: Int
    let score: Float
    /// How many tokens it used (2 for a two-word nickname).
    let width: Int
}

@MainActor
@Observable
final class JellyNames {
    static let defaultsKey = "JellyNicknames.v1"
    static let maxNicknames = 5
    /// The app-wide registry (every Jelly's voice book uses it; tests with their own defaults make their own).
    static let shared = JellyNames()
    /// Nicknames per CHARACTER id (normalised, 1-2 tokens). The `id` the API takes and gives is the SLOT in the room (JellyRoster.current):
    /// a name resolves to the slot his character is in; a character who is not in the room resolves to `absentID` (never a slot), so the
    /// callers' "not here" paths run as before. With the default roster slot == character.
    private(set) var nicknames: [Int: [String]] = [:]
    /// The characters by slot: always the live JellyRoster.current (a new player's own Jelbie answers in the first session), unless a test set its own.
    @ObservationIgnored private var rosterOverride: [Int]?
    var roster: [Int] {
        get { rosterOverride ?? JellyRoster.current }
        set { rosterOverride = newValue }
    }
    /// The id handed out for a character who is not in the room: past every slot, so `care.jelly(id)` is nil.
    static func absentID(_ character: Int) -> Int { JellyRoster.maxCount + character }
    /// Slot of a character (or his absent id).
    func id(ofCharacter c: Int) -> Int { roster.firstIndex(of: c) ?? Self.absentID(c) }
    /// Slot answering to a SPECIES' base name ("bob"): with a duplicate, the Jelbie still called by the base name wins, else the first of that species in the room;
    /// the species id's absent id when none is in the room. (Each duplicate also has his own name, which `JellyRoster.suggestedName` keeps different.)
    func id(ofSpecies s: Int) -> Int {
        let slots = roster.indices.filter { JellyRoster.species(roster[$0]) == s }
        guard !slots.isEmpty else { return Self.absentID(s) }
        let base = JellyRoster.baseNames.indices.contains(s) ? JellyRoster.baseNames[s].lowercased() : ""
        return slots.first { VoiceMatcher.normalise(JellyRoster.nameOf(roster[$0])) == base } ?? slots[0]
    }
    /// Character of a slot (or of an absent id; a slot past the roster is the same-numbered character, as before the roster existed).
    func character(_ id: Int) -> Int {
        if roster.indices.contains(id) { return roster[id] }
        if id >= JellyRoster.maxCount, JellyRoster.isValid(id - JellyRoster.maxCount), !roster.contains(id - JellyRoster.maxCount) { return id - JellyRoster.maxCount }
        return min(max(id, 0), JellyRoster.knownCount - 1)
    }
    /// Whether a species' base name is a spoken name right now (see `JellyNameRoster.alwaysNamed`; only the three at home count as present).
    func speaks(_ n: JellyName) -> Bool { n.id < JellyNameRoster.alwaysNamed || roster.contains { JellyRoster.species($0) == n.id } }
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let key: String
    @ObservationIgnored private let persists: Bool

    @ObservationIgnored private var wipeObserver: NSObjectProtocol?

    nonisolated deinit {}

    init(defaults: UserDefaults = .standard, key: String = JellyNames.defaultsKey, persists: Bool = true) {
        self.defaults = defaults; self.key = key; self.persists = persists
        if persists {
            if defaults.bool(forKey: "VoiceReset") { defaults.removeObject(forKey: key) }
            if let d = defaults.data(forKey: key), let m = try? JSONDecoder().decode([String: [String]].self, from: d) {
                for (k, v) in m { if let id = Int(k) { nicknames[id] = v } }
            }
            // A wipe (new game) posts "JelbiesDidWipe": forget the old nicknames and read the (now empty) defaults again.
            wipeObserver = NotificationCenter.default.addObserver(forName: Notification.Name("JelbiesDidWipe"), object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.reloadNicknames() }
            }
        }
    }

    /// Re-reads the saved nicknames (after a wipe the defaults are empty, so every book clears).
    func reloadNicknames() {
        nicknames = [:]
        if let d = defaults.data(forKey: key), let m = try? JSONDecoder().decode([String: [String]].self, from: d) {
            for (k, v) in m { if let id = Int(k) { nicknames[id] = v } }
        }
    }

    /// The player's name for him (Adoption rename), else the species name.
    func displayName(_ id: Int) -> String {
        let c = character(id)
        return JellyRoster.nameOf(c)
    }
    /// Adoption-renamed characters: (character, normalised custom name) where it differs from the species name (which still matches as before).
    private var customNames: [(Int, String)] {
        (Array(0..<JellyRoster.knownCount) + JellyRoster.extraNames.keys.sorted()).filter { roster.contains($0) }.compactMap { c in          // every instance AT HOME (a name of one at Camp or not owned is not a spoken name: it could take a catalog word like "berry")
            let n = VoiceMatcher.normalise(JellyRoster.nameOf(c))
            return n.isEmpty || n == JellyRoster.baseNames[JellyRoster.species(c)].lowercased() ? nil : (c, n)
        }
    }
    func nicknames(for id: Int) -> [String] { nicknames[character(id)] ?? [] }
    /// The words that MUST reach the recogniser: every roster base name, the player's own names and nicknames. Kept ahead of everything else
    /// so the 100-string cap in SpeechInput can never cut a name.
    /// (each base name as it is said, e.g. "cotton candy", "lemon-lime"; matching keeps the joined one-token base)
    var priorityWords: [String] {
        var seen = Set<String>(), out: [String] = []
        let said = JellyNameRoster.all.filter(speaks).map({ JellyRoster.baseNames.indices.contains($0.id) ? JellyRoster.baseNames[$0.id].lowercased() : $0.base })
        for w in said + customNames.map(\.1) + nicknames.values.flatMap({ $0 }) where seen.insert(w).inserted { out.append(w) }
        return out
    }
    /// The words to hand the recogniser: the priority names first, then pet forms.
    var contextualWords: [String] {
        priorityWords + JellyNameRoster.all.filter(speaks).flatMap { Array($0.variants.sorted().prefix(6)) }
    }

    /// Adds a nickname for `id`. False = rejected (empty, too long, already a name of any Jelly, or the cap was reached).
    @discardableResult
    func addNickname(_ raw: String, for id: Int) -> Bool {
        let n = VoiceMatcher.normalise(raw)
        let toks = n.split(separator: " ")
        let c = character(id)
        guard JellyNameRoster.name(JellyRoster.species(c)) != nil, !toks.isEmpty, toks.count <= 2, n.count >= 2, n.count <= 16 else { return false }
        guard !nicknames(for: id).contains(n), nicknames(for: id).count < Self.maxNicknames else { return false }
        if toks.count == 1, let h = match(token: n), h.score >= 0.8 { return false }          // already one of the names
        if nicknames.values.contains(where: { $0.contains(n) }) { return false }               // another Jelly's nickname
        nicknames[c, default: []].append(n)
        save()
        return true
    }

    func removeNickname(_ raw: String, for id: Int) {
        let n = VoiceMatcher.normalise(raw)
        let c = character(id)
        nicknames[c]?.removeAll { $0 == n }
        if nicknames[c]?.isEmpty == true { nicknames[c] = nil }
        save()
    }

    func save() {
        guard persists else { return }
        var m: [String: [String]] = [:]
        for (k, v) in nicknames { m[String(k)] = v }
        if let d = try? JSONEncoder().encode(m) { defaults.set(d, forKey: key) }
    }

    // MARK: matching

    /// Best Jelly for one spoken token.
    func match(token t: String) -> NameHit? {
        if let h = matchOne(token: t) { return h }
        // plural / possessive of a name ("Bobbys" -> "Bobby")
        if t.count >= 4, t.hasSuffix("s"), let h = matchOne(token: String(t.dropLast())), h.score >= 0.85 { return NameHit(id: h.id, score: h.score - 0.05, width: 1) }
        return nil
    }
    private func matchOne(token t: String) -> NameHit? {
        guard !t.isEmpty else { return nil }
        var best: NameHit?
        func offer(_ id: Int, _ s: Float, _ w: Int = 1) { if s > (best?.score ?? 0) { best = NameHit(id: id, score: s, width: w) } }
        let key = JellyNameRoster.phoneticKey(t)
        let stop = JellyNameRoster.stoplist.contains(t)
        for n in JellyNameRoster.all where speaks(n) {
            let id = self.id(ofSpecies: n.id)
            if t == n.base { offer(id, 1); continue }
            if n.variants.contains(t) { offer(id, 0.9); continue }
            if n.nearMisses.contains(t) { offer(id, 0.8); continue }
            if !stop, t.count >= 3, abs(t.count - n.base.count) <= 1, key == JellyNameRoster.phoneticKey(n.base) { offer(id, 0.65) }
        }
        var books = nicknames.filter { roster.contains($0.key) }          // nicknames of the creatures at home
        for (c, n) in customNames { books[c, default: []].append(n) }
        for (c, list) in books {
            let id = self.id(ofCharacter: c)
            for nick in list where !nick.contains(" ") {
                if t == nick { offer(id, 1) }
                else if nick.count >= 5, t.count >= 4, VoiceMatcher.levenshtein(t, nick) <= 1 { offer(id, 0.85) }
                else if nick.count >= 4, t.count >= 4, !stop, abs(t.count - nick.count) <= 1,
                        JellyNameRoster.phoneticKey(t) == JellyNameRoster.phoneticKey(nick), t.first == nick.first { offer(id, 0.6) }
            }
        }
        return best
    }

    /// Two-word nicknames ("mister bob") against a token pair, and a long name the recogniser split in two ("pan da", "band a", "pear l").
    private func matchPair(_ a: String, _ b: String) -> NameHit? {
        let pair = a + " " + b
        var books = nicknames.filter { roster.contains($0.key) }
        for (c, n) in customNames { books[c, default: []].append(n) }
        for (c, list) in books { for nick in list where nick.contains(" ") {
            if pair == nick || VoiceMatcher.levenshtein(pair, nick) <= (nick.count >= 8 ? 1 : 0) { return NameHit(id: id(ofCharacter: c), score: pair == nick ? 1 : 0.85, width: 2) }
        } }
        let joined = a + b
        if joined.count >= 5, a.count >= 2, !JellyNameRoster.stoplist.contains(joined) {
            for n in JellyNameRoster.all where speaks(n) && n.base.count >= 5 && (joined == n.base || n.nearMisses.contains(joined)) {
                return NameHit(id: id(ofSpecies: n.id), score: 0.8, width: 2)
            }
        }
        return nil
    }

    /// The Jellies an utterance names, each once, in the order said ("Moss, Pip, come here" = [Moss, Pip]).
    func resolveIDs(tokens: [String]) -> [Int] {
        var ids: [Int] = []
        for h in resolve(tokens: tokens).all where !ids.contains(h.id) { ids.append(h.id) }
        return ids
    }

    /// Scans an utterance: the first name found (earliest) and every token that is not part of any name, in order.
    func resolve(tokens: [String]) -> (first: NameHit?, all: [NameHit], rest: [String]) {
        var rest: [String] = [], hits: [NameHit] = []
        var i = 0
        while i < tokens.count {
            if i + 1 < tokens.count, let h = matchPair(tokens[i], tokens[i + 1]) { hits.append(h); i += 2; if i < tokens.count, tokens[i] == "s" { i += 1 }; continue }
            if let h = match(token: tokens[i]) { hits.append(h); if i + 1 < tokens.count, tokens[i + 1] == "s" { i += 1 } }      // "Bobby's" -> "bobby s"
            else { rest.append(tokens[i]) }
            i += 1
        }
        return (hits.first, hits, rest)
    }
}
