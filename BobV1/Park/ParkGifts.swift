//
//  ParkGifts.swift
//  The park's friends: how many come on a visit, and the gift a friend brings over on every third visit. Pure rules (no bodies): GameCare+Park.swift
//  drives the walk-over and the hand-off. Gifts are real store goods added to the bag (never Drops).
//

import Foundation

nonisolated enum ParkVisit {
    /// How many OTHER Jelmiko (visitors) come on a visit. Owner 12-18 (third time asked): "it doesn't have to be a full park every time ... some time it can just be one other or two or none".
    /// 0...room, where room = the park's five bodies at once less the player's Jelmiko that came (the soft-body solver is the CPU limit), plain weighted random, nothing saved:
    ///   room 4 (one brought): none 12 / one 28 / two 28 / three 18 / full 14 %;   room 3 (two brought): 14 / 32 / 34 / full 20 %;   room 2 (three brought): 30 / 50 / full 20 %.
    /// (The owner's 12 / 28 / 28 / 18 / 14 split needs four spare places; with fewer, "full" is only the top count, so the weights are spread to keep a full park to about one visit in five
    /// and a quiet one common: three brought is still 3, 4 or 5 bodies, mostly 4.) The old draw was 1...5 at 15 / 25 / 30 / 20 / 10 renormalised over the room: three brought made a FULL park 62 % of the time and never a quiet one.
    static func visitorWeights(room: Int) -> [Double] {
        switch room {
        case ...0: return [1]
        case 1: return [0.40, 0.60]
        case 2: return [0.30, 0.50, 0.20]
        case 3: return [0.14, 0.32, 0.34, 0.20]
        case 4: return [0.12, 0.28, 0.28, 0.18, 0.14]
        default: return [0.10, 0.24, 0.26, 0.18, 0.12, 0.10]          // (no Jelmiko of the player's along: a test case only)
        }
    }
    /// The draw before 12-18 (1...5 at 15 / 25 / 30 / 20 / 10 %, at least one), kept for the simulator baseline `-ParkVisitorsOld 1` and the tests that compare.
    static let oldVisitorWeights: [Double] = [0.15, 0.25, 0.30, 0.20, 0.10]
    #if targetEnvironment(simulator)
    nonisolated(unsafe) static var useOld = UserDefaults.standard.integer(forKey: "ParkVisitorsOld") != 0
    #else
    static let useOld = false
    #endif
    static func visitorCount(playerCount: Int, using rng: inout some RandomNumberGenerator) -> Int {
        if useOld {
            let room = min(max(ParkTuning.maxTotal - playerCount, 1), oldVisitorWeights.count)
            let w = oldVisitorWeights.prefix(room)
            var x = Double.random(in: 0..<w.reduce(0, +), using: &rng)
            for (i, v) in w.enumerated() { if x < v { return i + 1 }; x -= v }
            return room
        }
        let room = max(ParkTuning.maxTotal - playerCount, 0)
        let w = visitorWeights(room: room)
        var x = Double.random(in: 0..<w.reduce(0, +), using: &rng)
        for (i, v) in w.enumerated() { if x < v { return i }; x -= v }
        return w.count - 1
    }
}

nonisolated enum ParkGifts {
    /// parkfast-r1 (owner 12-14: "gifts should be once every three park visits only"): a gift can come on park visits 3, 6, 9 ... (counted per save, persisted in the ledger) and never more than one per visit.
    static let everyNthVisit = 3
    /// One visit in this share brings the nicer kind of gift.
    static let nicerShare = 0.10
    /// `visit` is the 1-based count of park visits in this save.
    static func isDue(visit: Int) -> Bool { visit > 0 && visit % everyNthVisit == 0 }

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
                // small toys only (one room spot), and only one the player does not have yet: a toy is owned once (toys-once)
                guard i.roomUnits == 1, i.decor?.category == .toys, count(i) == 0 else { continue }
                let w = 2.0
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
