//
//  ParkHandWritten.swift
//  park-handwritten-r1: no model-written text in the Park. A save made by an older build may hold a name, a personality or level-up lines written by the on-device model;
//  `replaceModelText` swaps every one of them for a hand-written pick on load (names and personalities from the persisted no-repeat bags), keeping ids, colours,
//  friendships, levels and the introduced flag. Idempotent: a second run on its own output changes nothing.
//

import Foundation

nonisolated extension ParkWords {
    /// Every name the hand-written lists (and the original stock lists) can give; a saved name outside it was written by the model.
    static let knownNameKeys: Set<String> = Set((names + ParkNames.spare + extraNames + moreNames + lookNames + ["Opal", "Rosie", "Clover", "Buttons"]).map(ParkNames.key))
}

nonisolated extension ParkPool {
    static func blurbPool(_ s: ParkStyle) -> String { "blurb." + s.word.lowercased() }

    /// The next hand-written name from the persisted bag that nobody wears (`taken`: lower-case keys), or a numbered fallback.
    static func nextName(taken: Set<String>, defaults: UserDefaults, using rng: inout some RandomNumberGenerator) -> String {
        let all = ParkWords.allNames
        if let i = ParkBags.draw("names", count: all.count, defaults: defaults, using: &rng, avoiding: { taken.contains(ParkNames.key(all[$0])) }) { return all[i] }
        var k = 2
        while taken.contains(ParkNames.key("Friend \(k)")) { k += 1 }
        return "Friend \(k)"
    }
    static func nextBlurb(_ style: ParkStyle, avoiding used: Set<String> = [], defaults: UserDefaults, using rng: inout some RandomNumberGenerator) -> String {
        let l = ParkWords.blurbs(style)
        let i = ParkBags.draw(blurbPool(style), count: l.count, defaults: defaults, using: &rng, avoiding: { used.contains(l[$0]) })
        return l[i ?? ParkBags.draw(blurbPool(style), count: l.count, defaults: defaults, using: &rng) ?? 0]
    }
    /// The next level-up line of `level` (Pal / Friend / Best friend) from its persisted bag.
    static func nextLevelLine(_ level: ParkFriendLevel, defaults: UserDefaults, using rng: inout some RandomNumberGenerator) -> String {
        let l = ParkWords.levelLines(level)
        return l[ParkBags.draw("line." + String(level.rawValue), count: l.count, defaults: defaults, using: &rng) ?? 0]
    }

    /// Replaces text that is not hand-written. True when anything changed.
    @discardableResult
    static func replaceModelText(_ vs: inout [ParkVisitor], reserved: Set<String>, defaults: UserDefaults, using rng: inout some RandomNumberGenerator) -> Bool {
        var changed = false
        var taken = reserved
        for v in vs where v.mergedInto == nil { taken.insert(ParkNames.key(v.name)) }
        let blurbs = ParkWords.allBlurbs
        var usedBlurbs: [ParkStyle: Set<String>] = [:]          // personalities already worn, per style: a saved duplicate (old saves had 12 lines for 54 visitors) is re-picked while the list has a free one
        for i in vs.indices {
            if !ParkWords.knownNameKeys.contains(ParkNames.key(vs[i].name)) {
                let n = nextName(taken: taken, defaults: defaults, using: &rng)
                taken.insert(ParkNames.key(n)); vs[i].name = n; changed = true
            }
            if vs[i].mergedInto == nil {
                let used = usedBlurbs[vs[i].style] ?? [], room = used.count < ParkWords.blurbs(vs[i].style).count
                if !blurbs.contains(vs[i].blurb) || (used.contains(vs[i].blurb) && room) { vs[i].blurb = nextBlurb(vs[i].style, avoiding: used, defaults: defaults, using: &rng); changed = true }
                usedBlurbs[vs[i].style, default: []].insert(vs[i].blurb)
            }
            if !vs[i].levelLines.isEmpty { vs[i].levelLines = [:]; changed = true }          // only the model ever filled these
            if vs[i].written { vs[i].written = false; changed = true }
        }
        return changed
    }

    /// A fresh install: after the pool is built exactly as before (same RNG draws, so colours, wear and styles are untouched), every visitor is renamed from the persisted
    /// name bag. Names are unique across the pool and never a name in `reserved` (the player's own Jelmiko, the species / look names, the style words and colours).
    /// The stock name stays only as a fallback when the bag gives nothing. Looks and ids are never touched.
    static func renameFromBag(_ vs: inout [ParkVisitor], reserved: Set<String>, defaults: UserDefaults, using rng: inout some RandomNumberGenerator) {
        var taken = reserved
        let all = ParkWords.allNames
        for i in vs.indices {
            if let k = ParkBags.draw("names", count: all.count, defaults: defaults, using: &rng, avoiding: { taken.contains(ParkNames.key(all[$0])) }) {
                vs[i].name = all[k]
            } else if taken.contains(ParkNames.key(vs[i].name)) {
                vs[i].name = ParkNames.fresh(avoiding: taken, seed: vs[i].id)
            }
            taken.insert(ParkNames.key(vs[i].name))
        }
    }

    /// A fresh pool never repeats a personality line while the style's list has one left (the order stays fixed, so the pool is the same on every device).
    static func spreadBlurbs(_ vs: inout [ParkVisitor]) {
        var used: [ParkStyle: Set<String>] = [:]
        for i in vs.indices {
            let l = ParkWords.blurbs(vs[i].style)
            var u = used[vs[i].style] ?? []
            if u.contains(vs[i].blurb), let k = (0..<l.count).map({ (i + $0) % l.count }).first(where: { !u.contains(l[$0]) }) { vs[i].blurb = l[k] }
            u.insert(vs[i].blurb); used[vs[i].style] = u
        }
    }
}
