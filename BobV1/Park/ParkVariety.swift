//
//  ParkVariety.swift
//  Who comes on ONE park visit, planned so each visit feels different (park-variety-r1): a weighted visitor count (0...5, trimmed to the park's room; 12-18: a visit may have nobody else), about
//  half the visits bring one (rarely two) existing friends, and the rest are fresh faces drawn from a persisted no-repeat bag of strangers (nobody twice in a row,
//  and a mixed look: kind, colour and personality differ inside a visit when the pool allows). Pure rules plus a small saved state; the visit is planned once,
//  when the park opens, and the cast then lives in `ParkBook.cast` for the whole visit (no re-roll mid-visit; the save only decides the NEXT visit).
//  Hand-written names / lines are untouched: this only chooses pool ids.
//

import Foundation

nonisolated struct ParkVarietyState: Codable, Equatable, Sendable {
    /// Stranger ids not yet seen in the current pass through the pool (the bag).
    var remaining: [Int] = []
    /// Everyone who came on the last visit.
    var last: [Int] = []
    static let key = "ParkVariety.v1"

    static func load(_ defaults: UserDefaults) -> ParkVarietyState {
        guard let d = defaults.data(forKey: key), let s = try? JSONDecoder().decode(ParkVarietyState.self, from: d) else { return ParkVarietyState() }
        return s
    }
    func save(_ defaults: UserDefaults) { if let d = try? JSONEncoder().encode(self) { defaults.set(d, forKey: Self.key) } }
}

nonisolated enum ParkVariety {
    /// Chance that a visit includes existing friends at all, and (given that, with two friends available and room) that it brings two.
    static let friendChance = 0.45, twoFriendsChance = 0.12
    /// Best-friend reunions (owner 12-03: "a very slight bit more often"): x1.15 on a best friend's weight in the returning pick, and x1.15 on the chance that a visit
    /// brings friends at all while a best friend is among them. Strangers, the bag and the visitor count are untouched.
    static let bestReunionBoost = 1.15

    /// The whole plan for one visit. `playerCount` = the Jelmiko that came along (the visitor count is trimmed to the park's room).
    static func plan(pool: [ParkVisitor], characters: [Int], playerCount: Int, now: Double, unlocked: Set<Int> = [], state: inout ParkVarietyState,
                     using rng: inout some RandomNumberGenerator) -> [ParkVisitor] {
        let live = pool.filter { $0.mergedInto == nil }
        var n = ParkVisit.visitorCount(playerCount: playerCount, using: &rng)
        let lastSet = Set(state.last)
        var out: [ParkVisitor] = []

        // a special-species visitor (only once unlocked, about 1 visit in ten, at most one), counts toward the size
        let specials = live.filter { $0.species != nil && unlocked.contains($0.species!) }
        if n > 0, !specials.isEmpty, Double.random(in: 0..<1, using: &rng) < ParkPlayTuning.specialVisitChance {
            let fresh = specials.filter { !lastSet.contains($0.id) }
            let from = fresh.isEmpty ? specials : fresh
            out.append(from[Int(rng.next() % UInt64(from.count))]); n -= 1
        }
        let classic = live.filter { $0.species == nil }

        // friends: they come back so friendships can grow (and are the one kind of repeat that is allowed)
        let friends = classic.filter { $0.bestLevel(among: characters) != .stranger }
        if n > 0, !friends.isEmpty, Double.random(in: 0..<1, using: &rng) < (friends.contains { $0.bestLevel(among: characters) == .best } ? friendChance * bestReunionBoost : friendChance) {
            var want = (friends.count >= 2 && n >= 3 && Double.random(in: 0..<1, using: &rng) < twoFriendsChance) ? 2 : 1
            var left = friends
            while want > 0, n > 0, !left.isEmpty {
                // not the same friends as last time while others exist; otherwise weighted towards best friends / ones not seen for a while
                let fresh = left.filter { !lastSet.contains($0.id) }
                let from = fresh.isEmpty ? left : fresh
                let ws = from.map { weight($0, characters: characters, now: now) }
                var x = Double.random(in: 0..<max(ws.reduce(0, +), 0.0001), using: &rng)
                var k = from.count - 1
                for (i, w) in ws.enumerated() { if x < w { k = i; break }; x -= w }
                let f = from[k]
                out.append(f); left.removeAll { $0.id == f.id }; want -= 1; n -= 1
            }
        }

        // strangers from the persisted no-repeat bag
        let strangers = classic.filter { $0.bestLevel(among: characters) == .stranger }
        let eligible = Set(strangers.map(\.id))
        let byID = Dictionary(uniqueKeysWithValues: strangers.map { ($0.id, $0) })
        var bag = state.remaining.filter { eligible.contains($0) }
        while n > 0 {
            let taken = Set(out.map(\.id))
            func candidates(_ ids: [Int]) -> [ParkVisitor] { ids.filter { !taken.contains($0) && !lastSet.contains($0) }.compactMap { byID[$0] } }
            var cands = candidates(bag)
            if cands.isEmpty {                                          // the pass is used up (or only last visit's faces are left): the bag refills
                for id in strangers.map(\.id) where !bag.contains(id) { bag.append(id) }
                cands = candidates(bag)
            }
            if cands.isEmpty { cands = strangers.filter { !taken.contains($0.id) } }          // a tiny pool: anybody not here already
            guard !cands.isEmpty else { break }
            let kinds = Set(out.map(\.kind)), colours = Set(out.map(\.colour)), styles = Set(out.map(\.style))
            func score(_ v: ParkVisitor) -> Int { (kinds.contains(v.kind) ? 0 : 2) + (colours.contains(v.colour) ? 0 : 2) + (styles.contains(v.style) ? 0 : 1) }
            let best = cands.map(score).max() ?? 0
            let top = cands.filter { score($0) == best }
            let pick = top[Int(rng.next() % UInt64(top.count))]
            out.append(pick); bag.removeAll { $0 == pick.id }; n -= 1
        }

        // a stable, mixed order (friends are not always the first one in)
        out.shuffle(using: &rng)
        state.remaining = bag
        state.last = out.map(\.id)
        return out
    }

    /// Friend weighting (the same as the old draw: best friends and ones not seen for a while come back more).
    static func weight(_ v: ParkVisitor, characters: [Int], now: Double) -> Double {
        ParkPool.weight(v, characters: characters, now: now) * (v.bestLevel(among: characters) == .best ? bestReunionBoost : 1)
    }
}
