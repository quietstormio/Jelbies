//
//  ParkBag.swift
//  The no-repeat rotation for the hand-written Park text (park-handwritten-r1). Names, personalities and every friend-line pool are drawn from a persisted
//  shuffle bag: an entry is not used again until the whole pool has been used once, and when a bag refills its first pick is never one of the last
//  `memory` picks. The bag is saved in UserDefaults per pool, so the order carries on across launches.
//

import Foundation

nonisolated struct ParkBag: Codable, Equatable, Sendable {
    /// The size of the pool the bag was made for (a bag for a different size is thrown away: the list changed).
    var count: Int
    var order: [Int] = []
    var pos = 0
    /// The last picks, oldest first (at most `memory`).
    var recent: [Int] = []
    static let memory = 20

    init(count: Int) { self.count = count }

    /// The next index, or nil when every remaining one is `avoiding` even after a refill. `avoiding` lets the caller skip entries that are in use (a name another visitor wears); a skipped entry stays in the bag.
    mutating func next(using rng: inout some RandomNumberGenerator, avoiding: (Int) -> Bool = { _ in false }) -> Int? {
        guard count > 0 else { return nil }
        for attempt in 0..<2 {
            if pos >= order.count || order.count != count { refill(using: &rng) }
            let fresh = pos == 0                         // a bag that has just been filled: its first pick must not be a recent one
            let lock = min(Self.memory, count - 1)
            let lastPicks = Set(recent.suffix(lock))
            var j: Int? = nil
            if fresh { j = (pos..<order.count).first { !avoiding(order[$0]) && !lastPicks.contains(order[$0]) } }
            if j == nil { j = (pos..<order.count).first { !avoiding(order[$0]) } }
            if let j {
                order.swapAt(pos, j)
                let v = order[pos]; pos += 1
                recent.append(v); if recent.count > Self.memory { recent.removeFirst(recent.count - Self.memory) }
                return v
            }
            if attempt == 0 { order = []; pos = 0 }          // everything left is in use: a fresh shuffle
        }
        return nil
    }
    private mutating func refill(using rng: inout some RandomNumberGenerator) {
        order = Array(0..<count).shuffled(using: &rng)
        pos = 0
    }
}

/// The bags, kept in UserDefaults (one JSON value per pool).
nonisolated enum ParkBags {
    static func key(_ pool: String) -> String { "ParkBag.v1." + pool }

    static func load(_ pool: String, count: Int, defaults: UserDefaults) -> ParkBag {
        if let d = defaults.data(forKey: key(pool)), let b = try? JSONDecoder().decode(ParkBag.self, from: d), b.count == count,
           b.order.count == (b.order.isEmpty ? 0 : count), b.pos <= b.order.count, Set(b.order).count == b.order.count, b.order.allSatisfy({ $0 >= 0 && $0 < count }) { return b }
        return ParkBag(count: count)
    }

    /// Draws the next index of `pool` (a pool of `count` entries) and saves the bag.
    static func draw(_ pool: String, count: Int, defaults: UserDefaults, using rng: inout some RandomNumberGenerator, avoiding: (Int) -> Bool = { _ in false }) -> Int? {
        var b = load(pool, count: count, defaults: defaults)
        let v = b.next(using: &rng, avoiding: avoiding)
        if let d = try? JSONEncoder().encode(b) { defaults.set(d, forKey: key(pool)) }
        return v
    }
    static func draw(_ pool: String, count: Int, defaults: UserDefaults, avoiding: (Int) -> Bool = { _ in false }) -> Int? {
        var rng = SystemRandomNumberGenerator()
        return draw(pool, count: count, defaults: defaults, using: &rng, avoiding: avoiding)
    }
}
