//
//  ParkGifts.swift
//  The park's friends: how many come on a visit, and the gift a friend brings over on about every other visit. Pure rules (no bodies): GameCare+Park.swift
//  drives the walk-over and the hand-off. Gifts are real store goods added to the bag (never Drops).
//

import Foundation

nonisolated enum ParkVisit {
    /// How many NPC friends come (park-variety-r1): 1...5 with weights 15 / 25 / 30 / 20 / 10 %, drawn only from the counts that FIT the room left (`maxTotal` less the Jelbies that came; at least 1), the weights
    /// renormalised over 1...room (one Jelmiko: 17 / 28 / 33 / 22 %; two: 21 / 36 / 43 %; three: 38 / 62 %). Nothing is clamped, so the top allowed count is not piled up.
    static let visitorWeights: [Double] = [0.15, 0.25, 0.30, 0.20, 0.10]
    static func visitorCount(playerCount: Int, using rng: inout some RandomNumberGenerator) -> Int {
        let room = min(max(ParkTuning.maxTotal - playerCount, 1), visitorWeights.count)
        let w = visitorWeights.prefix(room)
        var x = Double.random(in: 0..<w.reduce(0, +), using: &rng)
        for (i, v) in w.enumerated() { if x < v { return i + 1 }; x -= v }
        return room
    }
}

nonisolated enum ParkGifts {
    /// A gift is due on this share of visits (was 85 % after a visit with none, about every other visit; now about 1 in 3 or 4), and always after `guaranteeAfterDry` visits without one, so it never feels dead.
    /// (0.25 per visit with the guarantee works out at about 30 % of visits and never more than 4 dry visits in a row.)
    static let chance = 0.25, guaranteeAfterDry = 4
    /// One visit in this share brings the nicer kind of gift.
    static let nicerShare = 0.10
    static func isDue(dryVisits: Int, using rng: inout some RandomNumberGenerator) -> Bool {
        dryVisits >= guaranteeAfterDry || Double.random(in: 0..<1, using: &rng) < chance
    }

    /// What the player already has: for foods and toys a count (more is fine, a stack), for one-of-a-kind goods whether they own it.
    static func pick(owns: (StoreItem) -> Bool, count: (StoreItem) -> Int, nicer: Bool, using rng: inout some RandomNumberGenerator) -> StoreItem? {
        var pool: [(StoreItem, Double)] = []
        for i in StoreCatalog.items where i.price > 0 && !i.awarded {
            switch i.kind {
            case .food, .treat:
                if !nicer, i.price <= 18 { pool.append((i, 3)) }
                else if nicer, i.price > 14 { pool.append((i, 2)) }
            case .shoes, .wear:
                guard !owns(i) else { continue }
                if !nicer, i.price <= 40 { pool.append((i, 2 * 30.0 / Double(i.price))) }
                else if nicer, i.price > 40, i.price <= 60 { pool.append((i, 1)) }
            case .decor:
                // small toys only (one room spot), a stack of up to two so decor limits are never pressed
                guard i.roomUnits == 1, i.decor?.category == .toys, count(i) < 2 else { continue }
                let w = count(i) == 0 ? 2.0 : 0.6
                if !nicer, i.price <= 35 { pool.append((i, w)) }
                else if nicer, i.price > 35, i.price <= 50 { pool.append((i, w)) }
            default: break
            }
        }
        if pool.isEmpty, nicer { return pick(owns: owns, count: count, nicer: false, using: &rng) }
        let total = pool.reduce(0) { $0 + $1.1 }
        guard total > 0 else { return nil }
        var x = Double.random(in: 0..<total, using: &rng)
        for (i, w) in pool { if x < w { return i }; x -= w }
        return pool.last?.0
    }
}
