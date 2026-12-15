//
//  ParkBook.swift
//  What the Park keeps: the visitors (the pool, their friendship with each of the player's Jelbies, their hand-written text), saved as JSON in UserDefaults on the device,
//  and the daily ledger that caps the love a visit can give and allows one gift a day. While a visit is on it also holds the cast (bodies, who came along).
//

import Foundation
import Observation

@MainActor
@Observable
final class ParkBook {
    static let key = "ParkVisitors.v1", ledgerKey = "ParkLedger.v1"

    /// The visitors change every step while friends play (points), so they are not observed: views read `revision`, which bumps when a card would look different.
    @ObservationIgnored private(set) var visitors: [ParkVisitor]
    /// Bumps when something a card shows changed (a level, the text, a name).
    private(set) var revision = 0
    /// The visit now: who is in the park (pool ids, in the order of `actors`), the bodies, and which of the player's slots came along.
    var cast: [Int] = []
    @ObservationIgnored var actors: [JellyActor] = []
    @ObservationIgnored var comers: [Int] = []
    /// The room's own Jelbies (set by the park tick each step), what the park keeps while a trip is on, and the stage's hooks for the visitor bodies.
    @ObservationIgnored var roster: [JellyActor] = []
    @ObservationIgnored let work = ParkWork()
    @ObservationIgnored var spawn: (([ParkVisitor], [SIMD2<Float>]) -> [JellyActor])?
    @ObservationIgnored var clear: (() -> Void)?
    @ObservationIgnored var soloWired = false
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var dirty = false

    nonisolated deinit {}

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let reserved = Self.reservedNames()
        #if targetEnvironment(simulator)
        if UserDefaults.standard.integer(forKey: "SeedDupSave") != 0 { Self.writeDuplicateSave(defaults) }          // capture aid: an old save with doubled names, loaded through the real path below
        #endif
        let full = ParkPool.all(reserved: reserved)
        if let v = SaveRecovery.decode([ParkVisitor].self, key: Self.key, defaults: defaults), !v.isEmpty, v.count <= full.count {
            // Colour-only migration: names, ids, friendship, wear and text stay; the colour (and so the signature) follows the species-consistent generator.
            var vs = v.map { var x = $0; if full.indices.contains(x.id) { x.colour = full[x.id].colour; x.species = full[x.id].species }; x.signature = x.species.map { JellyRoster.feature($0) } ?? x.colour.speciesFeature; return x }
            // Pool growth (2026-11-07): an old save of the stock 16 gets the extra visitors appended; everything it already holds stays.
            let grew = vs.count < full.count
            if grew { vs += full[vs.count...] }
            // Names (2026-11-05): twins merged, the other doubles and the Jelbie / personality-word names renamed (idempotent), saved right away.
            // Safety (2026-11-07): saved model text from earlier builds is checked again; failures fall back to the hand-written words and the save is rewritten.
            let cleaned = ParkPool.sanitizeSaved(&vs, stock: full)
            // No AI text (park-handwritten-r1): a name, personality or level line a model wrote is replaced by a hand-written pick; friendships and levels stay.
            // (the twins are merged first, by their saved names; then what is left that is not hand-written is replaced, and the names are reconciled once more)
            var rng = SystemRandomNumberGenerator()
            let reconciled = ParkNames.reconcile(&vs, reserved: reserved)
            let handWritten = ParkPool.replaceModelText(&vs, reserved: reserved, defaults: defaults, using: &rng)
            let again = handWritten && ParkNames.reconcile(&vs, reserved: reserved)
            if reconciled || again || cleaned || handWritten || grew {
                if let d = try? JSONEncoder().encode(vs) { defaults.set(d, forKey: Self.key) }
            }
            visitors = vs }
        else {
            // A save that decoded but does not fit the pool (empty, or longer than the pool) is also kept before the fresh pool overwrites it.
            if let raw = defaults.data(forKey: Self.key) { SaveRecovery.quarantine(raw, key: Self.key, defaults: defaults) }
            // A fresh install: the pool is built as ever (looks untouched), then every visitor is named from the persisted no-repeat name bag and the result is saved at once,
            // so the names are the same on the next launch. (The stock names are only the fallback when the bag gives nothing.)
            var vs = full
            var rng = SystemRandomNumberGenerator()
            ParkPool.renameFromBag(&vs, reserved: reserved, defaults: defaults, using: &rng)
            ParkNames.reconcile(&vs, reserved: reserved)
            if let d = try? JSONEncoder().encode(vs) { defaults.set(d, forKey: Self.key) }
            visitors = vs
        }
    }

    /// The names a visitor may not take: the player's species / roster Jelbies, the personality words, the colours (ParkNames.reserved).
    static func reservedNames() -> Set<String> { ParkNames.reserved(rosterNames: JellyRoster.baseNames + JellyRoster.names + Array(JellyRoster.extraNames.values)) }

    /// The record for an id; a merged twin answers with the record it was folded into.
    func visitor(_ id: Int) -> ParkVisitor? {
        guard visitors.indices.contains(id) else { return nil }
        if let m = visitors[id].mergedInto, visitors.indices.contains(m) { return visitors[m] }
        return visitors[id]
    }
    private func live(_ id: Int) -> Int? {
        guard visitors.indices.contains(id) else { return nil }
        if let m = visitors[id].mergedInto, visitors.indices.contains(m) { return m }
        return id
    }
    /// Capture / test aid: set a name directly (no uniqueness check).
    func setName(_ id: Int, _ name: String) {
        guard visitors.indices.contains(id) else { return }
        visitors[id].name = name
        ParkNames.reconcile(&visitors, reserved: Self.reservedNames())          // any way of putting a name in the book ends reconciled
        touch(); save()
    }

    #if targetEnvironment(simulator)
    /// Capture aid (`-SeedDupSave 1`): writes a pre-fix save: two different-colour visitors named "Zippy", one "Pip", personality words, a "Luma" pair; friends of every character.
    static func writeDuplicateSave(_ defaults: UserDefaults) {
        var vs = ParkPool.generate()
        let names = ["Zippy", "Zippy", "Pip", "Mellow", "Silly", "Luma", "Luma"]
        for (i, n) in names.enumerated() {
            vs[i].name = n; vs[i].introduced = true; vs[i].lastSeen = 1
            for c in 0..<7 { vs[i].friendship[String(c)] = [100, 60, 30, 0][(i + c) % 4] }
        }
        if let d = try? JSONEncoder().encode(vs) { defaults.set(d, forKey: key) }
    }
    #endif
    func save() {
        guard dirty else { return }
        dirty = false
        if let d = try? JSONEncoder().encode(visitors) { defaults.set(d, forKey: Self.key) }
    }
    private func touch() { dirty = true; revision &+= 1 }

    // MARK: friendship

    /// Adds points to a pair; returns the level now when it went up.
    @discardableResult
    func add(points: Float, visitor rawID: Int, character: Int) -> ParkFriendLevel? {
        guard let id = live(rawID) else { return nil }
        let before = visitors[id].points(with: character)
        let after = min(before + points, 100)
        guard after != before else { return nil }
        visitors[id].friendship[String(character)] = after
        dirty = true
        let was = ParkFriendLevel.of(before), now = ParkFriendLevel.of(after)
        if now > was { revision &+= 1; return now }
        return nil
    }
    func markSeen(_ ids: [Int], at now: Double) {
        for id in ids.compactMap({ live($0) }) { visitors[id].lastSeen = now; visitors[id].introduced = true }
        touch(); save()
    }
    /// The line a visitor says when a friendship reaches `level`: the next hand-written one from that level's persisted no-repeat bag (ParkBag), so no line comes round
    /// again before the whole list (100+ per level) has been used. Call once per level-up.
    func levelUpLine(_ id: Int, _ level: ParkFriendLevel) -> String {
        guard visitor(id) != nil else { return "" }
        var rng = SystemRandomNumberGenerator()
        return ParkPool.nextLevelLine(level, defaults: defaults, using: &rng)
    }

    // MARK: who comes

    func chooseCast(count: Int, characters: [Int], now: Double, household: Set<Int> = [], unlocked: Set<Int> = []) -> [ParkVisitor] {
        var rng = SystemRandomNumberGenerator()
        return ParkPool.pickCast(from: visitors.filter { $0.mergedInto == nil }, count: count, characters: characters, now: now, household: household, unlocked: unlocked, using: &rng)
    }

    /// park-variety-r1: the whole cast of ONE visit (count, friends, strangers from the persisted no-repeat bag), saved for the next visit's draw.
    func planVisit(playerCount: Int, characters: [Int], now: Double, unlocked: Set<Int> = []) -> [ParkVisitor] {
        var rng = SystemRandomNumberGenerator()
        var state = ParkVarietyState.load(defaults)
        let cast = ParkVariety.plan(pool: visitors, characters: characters, playerCount: playerCount, now: now, unlocked: unlocked, state: &state, using: &rng)
        state.save(defaults)
        return cast
    }

    // MARK: the daily ledger (love given, the gift)

    struct Ledger: Codable {
        var day = ""; var love: [String: Float] = [:]; var giftDay = ""; var lastVisitGifted: Bool?
        /// Visits since the last gift (park-variety-r1; absent in an old save = 0). Only visits that planned for a gift count.
        var dryVisits = 0
        /// parkfast-r1: park visits counted in this save (a gift can come on every 3rd; absent in an old save = 0).
        var giftVisits = 0
        init(day: String = "", love: [String: Float] = [:], giftDay: String = "", lastVisitGifted: Bool? = nil, dryVisits: Int = 0, giftVisits: Int = 0) { self.giftVisits = giftVisits; self.day = day; self.love = love; self.giftDay = giftDay; self.lastVisitGifted = lastVisitGifted; self.dryVisits = dryVisits }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            day = c.value(.day, ""); love = c.value(.love, [:]); giftDay = c.value(.giftDay, ""); lastVisitGifted = c.value(.lastVisitGifted, nil); dryVisits = c.value(.dryVisits, 0); giftVisits = c.value(.giftVisits, 0)
        }
    }
    @ObservationIgnored private var ledgerCache: Ledger?
    static func dayString(_ d: Date = Date()) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
        return "\(c.year ?? 0)-\(c.month ?? 0)-\(c.day ?? 0)"
    }
    var ledger: Ledger {
        get {
            var l = ledgerCache ?? (SaveRecovery.decode(Ledger.self, key: Self.ledgerKey, defaults: defaults) ?? Ledger())
            if l.day != Self.dayString() { l.day = Self.dayString(); l.love = [:] }
            return l
        }
        set { ledgerCache = newValue; if let d = try? JSONEncoder().encode(newValue) { defaults.set(d, forKey: Self.ledgerKey) } }
    }
    /// Love still allowed today for a character.
    func loveLeft(_ character: Int) -> Float { max(ParkTuning.loveDailyCap - (ledger.love[String(character)] ?? 0), 0) }
    func spendLove(_ amount: Float, character: Int) { var l = ledger; l.love[String(character), default: 0] += amount; ledger = l }
    /// The every-other-visit rhythm (kept across launches): did the last visit that planned for a gift give one?
    var lastVisitGifted: Bool { ledger.lastVisitGifted ?? false }
    func setLastVisitGifted(_ v: Bool) { var l = ledger; l.lastVisitGifted = v; if v { l.giftDay = Self.dayString(); l.dryVisits = 0 }; ledger = l }
    /// Counts one more park visit (persisted) and returns its number: 1, 2, 3 ...
    @discardableResult func countGiftVisit() -> Int { var l = ledger; l.giftVisits += 1; ledger = l; return l.giftVisits }
    var giftVisits: Int { ledger.giftVisits }
    /// Visits that planned for a gift and had none since the last one (the guarantee counter).
    var dryVisits: Int { ledger.dryVisits }
    func setDryVisits(_ n: Int) { var l = ledger; l.dryVisits = max(0, n); ledger = l }
}
