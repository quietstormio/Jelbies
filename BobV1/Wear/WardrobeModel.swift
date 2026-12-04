//
//  WardrobeModel.swift
//  wardrobe-redesign-r1: the pure side of the redesigned clothing pickers (the Bag's Wear tab and the Jelly Show's Dress up share it). What the filter chips are, how the owned pieces
//  split into rows (a smart top row, one row per style, a closed "More" at the bottom) and what a saved look is. No views, no game state: the tests drive it directly.
//

import Foundation

/// A named outfit the player saved: slot (WearSlot raw value) -> look (WearLook raw value). Raw strings, so a piece that has left the game still decodes and is only "missing" when the look is worn.
nonisolated struct SavedLook: Codable, Equatable, Identifiable, Sendable {
    var id: Int
    var name: String
    var pieces: [String: String]
    /// The pieces that still exist as a look of the slot they are filed under, in slot order.
    var looks: [WearLook] {
        WearSlot.allCases.compactMap { s in pieces[s.rawValue].flatMap(WearLook.init(rawValue:)).flatMap { $0.slot == s ? $0 : nil } }
    }
}

/// The filter chips: at most five (All and four groups of slots). Neck, hands and body pieces share "Clothes".
nonisolated enum WardrobeFilter: String, CaseIterable, Sendable {
    case all, hats, faces, shoes, clothes
    var title: String { switch self { case .all: return "All"; case .hats: return "Hats"; case .faces: return "Faces"; case .shoes: return "Shoes"; case .clothes: return "Clothes" } }
    var symbol: String { switch self { case .all: return "square.grid.2x2.fill"; case .hats: return "crown.fill"; case .faces: return "eyeglasses"; case .shoes: return "shoeprints.fill"; case .clothes: return "tshirt.fill" } }
    var slots: Set<WearSlot>? {
        switch self { case .all: return nil; case .hats: return [.head]; case .faces: return [.face]; case .shoes: return [.feet]; case .clothes: return [.neck, .hands, .body] }
    }
    func includes(_ l: WearLook) -> Bool { slots.map { $0.contains(l.slot) } ?? true }
    /// All, plus every group that has an owned piece.
    static func available(owned: [WearLook]) -> [WardrobeFilter] { allCases.filter { $0 == .all || owned.contains(where: $0.includes) } }
}

/// One row of the picker.
nonisolated struct WardrobeSection: Identifiable, Equatable, Sendable {
    enum Kind: Equatable, Sendable { case today, new, lately, style(WearTag), more }
    var kind: Kind
    var looks: [WearLook]
    var id: String { switch kind { case .today: return "today"; case .new: return "new"; case .lately: return "lately"; case .style(let t): return "style-\(t.rawValue)"; case .more: return "more" } }
    var title: String {
        switch kind { case .today: return "For today's theme"; case .new: return "New"; case .lately: return "Worn lately"; case .style(let t): return t.title; case .more: return "More" }
    }
}

nonisolated struct WardrobeHistory: Sendable {
    var boughtAt: [String: Double] = [:]
    var wornAt: [String: Double] = [:]
    /// Pieces on a Jelmiko right now (always "recent").
    var wornNow: Set<WearLook> = []
    func touched(_ l: WearLook) -> Double? {
        if wornNow.contains(l) { return .infinity }
        let t = max(wornAt[l.rawValue] ?? -1, boughtAt[l.rawValue] ?? -1)
        return t < 0 ? nil : t
    }
}

nonisolated enum WardrobeLayout {
    /// Nothing folds away until the wardrobe is bigger than this (a small wardrobe is never hidden), and at least `minVisible` pieces always stay in the open rows.
    static let foldMinOwned = 12, minVisible = 6
    static let newWindow: Double = 7 * 86_400, latelyWindow: Double = 14 * 86_400, oldAfter: Double = 30 * 86_400
    static let smartCap = 8

    /// The open rows (smart row(s) first, then one per style) and the closed "More" (nil when nothing folds).
    /// `theme` non-nil (Dress up): the first row is "For today's theme". Nil (the Bag): "New" then "Worn lately".
    /// A piece sits in exactly ONE row; a style row is the piece's first tag.
    static func sections(owned: [WearLook], filter: WardrobeFilter, theme: ShowTheme?, history: WardrobeHistory, now: Double) -> (rows: [WardrobeSection], more: WardrobeSection?) {
        var seen = Set<WearLook>()
        let all = owned.filter { seen.insert($0).inserted }
        let list = all.filter(filter.includes)
        var rows: [WardrobeSection] = []
        var taken = Set<WearLook>()
        func add(_ kind: WardrobeSection.Kind, _ looks: [WearLook]) {
            let l = Array(looks.prefix(smartCap)).filter { taken.insert($0).inserted }
            if !l.isEmpty { rows.append(WardrobeSection(kind: kind, looks: l)) }
        }
        if let theme {
            add(.today, list.filter { theme.match($0.tags) >= 1 })
        } else {
            add(.new, list.filter { l in history.boughtAt[l.rawValue].map { now - $0 < newWindow } ?? false }.sorted { (history.boughtAt[$0.rawValue] ?? 0) > (history.boughtAt[$1.rawValue] ?? 0) })
            add(.lately, list.filter { l in !taken.contains(l) && (history.touched(l).map { $0 == .infinity || now - $0 < latelyWindow } ?? false) }
                .sorted { (history.touched($0) ?? 0) > (history.touched($1) ?? 0) })
        }
        let rest = list.filter { !taken.contains($0) }
        // fold what is old: never worn / not touched for a month, only in a big wardrobe, and never so much that fewer than `minVisible` stay open
        var folded: [WearLook] = []
        if all.count > foldMinOwned {
            let old = rest.filter { l in history.touched(l).map { now - $0 > oldAfter } ?? true }
                .sorted { (history.touched($0) ?? -1) < (history.touched($1) ?? -1) }          // the oldest first
            let canFold = max(0, list.count - minVisible)
            folded = Array(old.prefix(canFold))
        }
        let foldSet = Set(folded)
        let open = rest.filter { !foldSet.contains($0) }
        for tag in WearTag.allCases {
            let l = open.filter { ($0.tags.first ?? .cute) == tag }
            if !l.isEmpty { rows.append(WardrobeSection(kind: .style(tag), looks: l)) }
        }
        let more = folded.isEmpty ? nil : WardrobeSection(kind: .more, looks: rest.filter { foldSet.contains($0) })
        return (rows, more)
    }
}
