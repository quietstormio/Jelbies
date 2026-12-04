//
//  TrickFavourites.swift
//  pickers-tricks-spring-r1 (2026-12-04). The Trick book's pinned tricks: up to `cap` (6) stars at the top in a "Favourites" section, everything else under "All tricks"
//  sorted by star level. Saved in the StoreBook (`Saved.favouriteTricks`, VoiceTrick raw values; optional, so a save from before decodes without it and starts empty).
//  Pure logic lives in `TrickFavourites` so it is tested without a view; voice commands never read it.
//

import Foundation

nonisolated enum TrickFavourites {
    static let cap = 6
    /// The one short line shown when a 7th star is tried.
    static let fullMessage = "Six favourites already. Unstar one first."

    enum Toggle: Equatable, Sendable { case added, removed, full }

    /// Stars or unstars `t` in `list` (order kept = the order they were pinned). A 7th is refused and the list left alone.
    static func toggle(_ t: VoiceTrick, in list: [String]) -> (list: [String], result: Toggle) {
        if list.contains(t.rawValue) { return (list.filter { $0 != t.rawValue }, .removed) }
        guard list.count < cap else { return (list, .full) }
        return (list + [t.rawValue], .added)
    }

    /// A stored list made safe: unknown raw values (a trick renamed or removed in a later build), duplicates and anything past the cap are dropped.
    static func sanitised(_ raw: [String]?) -> [String] {
        var seen = Set<String>(), out: [String] = []
        for r in raw ?? [] where VoiceTrick(rawValue: r) != nil && seen.insert(r).inserted { out.append(r) }
        return Array(out.prefix(cap))
    }

    /// Splits the tricks a Jelmiko knows: the pinned ones he knows (in pin order), then the rest by star level (fewest first), ties in the book's usual order.
    static func sections(known: [VoiceTrick], favourites: [String]) -> (favourites: [VoiceTrick], rest: [VoiceTrick]) {
        let favs = sanitised(favourites).compactMap(VoiceTrick.init(rawValue:)).filter { known.contains($0) }
        let rest = known.enumerated().filter { !favs.contains($0.element) }
            .sorted { a, b in
                let sa = ShowTrickInfo.difficulty(a.element), sb = ShowTrickInfo.difficulty(b.element)
                return sa != sb ? sa < sb : a.offset < b.offset
            }.map(\.element)
        return (favs, rest)
    }
}

extension StoreBook {
    /// The pinned tricks (raw values), always safe to read.
    var favouriteTricks: [String] { TrickFavourites.sanitised(saved.favouriteTricks) }
    func isFavourite(_ t: VoiceTrick) -> Bool { favouriteTricks.contains(t.rawValue) }
    /// Stars / unstars; `.full` (nothing saved) when a 7th is tried.
    @discardableResult
    func toggleFavourite(_ t: VoiceTrick) -> TrickFavourites.Toggle {
        let r = TrickFavourites.toggle(t, in: favouriteTricks)
        if r.result != .full { saved.favouriteTricks = r.list; save() }
        return r.result
    }
}
