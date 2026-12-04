//
//  StoreBook+Looks.swift
//  wardrobe-redesign-r1: saved looks. The player saves what a Jelmiko wears now as a named look (up to `maxLooks`); tapping it wears every piece that can be worn.
//  Rules: one batch change and ONE save (the previews redraw once, not per piece); a piece that is not owned any more (sold / retired / refunded), was removed from the game, does not fit the
//  Jelmiko's species, or has every copy on another Jelmiko is skipped and counted as missing, never moved from its wearer and never duplicated, so wearers of a look never exceed its copies.
//

import Foundation

nonisolated struct LookApply: Equatable, Sendable {
    /// What went on (slot order).
    var worn: [WearLook] = []
    /// Pieces of the look that could not be worn.
    var missing = 0
    var applied: Bool { !worn.isEmpty }
    var note: String? { missing == 0 ? nil : missing == 1 ? "1 piece missing" : "\(missing) pieces missing" }
}

nonisolated enum SaveLookResult: Equatable, Sendable {
    case saved(SavedLook), empty, full, duplicate(SavedLook)
}

extension StoreBook {
    static let maxLooks = 8
    static let maxLookName = 14
    var looks: [SavedLook] { saved.looks ?? [] }

    /// "Look 1", "Look 2" ...: the lowest number no saved look is using.
    var nextLookName: String {
        let names = Set(looks.map(\.name))
        var n = 1
        while names.contains("Look \(n)") { n += 1 }
        return "Look \(n)"
    }

    /// Saves what `jelly` wears now (never the fitting try-on) as a new look.
    @discardableResult
    func saveLook(of jelly: Int, name: String? = nil) -> SaveLookResult {
        let key = "\(characterOf(jelly))"
        let pieces = (saved.worn[key] ?? [:]).filter { s, l in WearSlot(rawValue: s) != nil && WearLook(rawValue: l) != nil }
        guard !pieces.isEmpty else { return .empty }
        if let same = looks.first(where: { $0.pieces == pieces }) { return .duplicate(same) }
        guard looks.count < Self.maxLooks else { return .full }
        let clean = name.flatMap(Self.cleanLookName)
        let look = SavedLook(id: (looks.map(\.id).max() ?? 0) + 1, name: clean ?? nextLookName, pieces: pieces)
        saved.looks = looks + [look]
        save()
        return .saved(look)
    }

    /// A hand-typed name: whitespace trimmed and collapsed, at most `maxLookName` characters; nil when nothing is left.
    static func cleanLookName(_ raw: String) -> String? {
        let t = raw.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).joined(separator: " ")
        let cut = String(t.prefix(maxLookName)).trimmingCharacters(in: .whitespaces)
        return cut.isEmpty ? nil : cut
    }
    @discardableResult
    func renameLook(_ id: Int, to raw: String) -> Bool {
        guard let name = Self.cleanLookName(raw), var l = saved.looks, let i = l.firstIndex(where: { $0.id == id }) else { return false }
        l[i].name = name; saved.looks = l; save()
        return true
    }
    func deleteLook(_ id: Int) {
        guard var l = saved.looks, let i = l.firstIndex(where: { $0.id == id }) else { return }
        l.remove(at: i); saved.looks = l.isEmpty ? nil : l; save()
    }

    /// Which pieces of `look` `jelly` could wear right now (without moving anyone's), and how many could not. `fits`: a species rule (the game has none yet: everything fits every Jelmiko).
    func plan(_ look: SavedLook, for jelly: Int, fits: (WearLook) -> Bool = { _ in true }) -> (wear: [WearLook], missing: Int) {
        let me = "\(characterOf(jelly))"
        var wear: [WearLook] = [], missing = 0
        for (slotRaw, lookRaw) in look.pieces.sorted(by: { $0.key < $1.key }) {
            guard let l = WearLook(rawValue: lookRaw), WearLook.retired.contains(l) == false, l.slot.rawValue == slotRaw,
                  ownsLook(l), fits(l), saved.worn[me]?[slotRaw] == lookRaw || freeCopies(l) > 0 else { missing += 1; continue }
            wear.append(l)
        }
        return (wear.sorted { $0.slot.rawValue < $1.slot.rawValue }, missing)
    }

    /// Wears `look` on `jelly`: his outfit becomes exactly the pieces that can be worn (like the Show's last outfit, the rest comes off). When none can be worn, nothing changes.
    @discardableResult
    func apply(_ look: SavedLook, to jelly: Int, fits: (WearLook) -> Bool = { _ in true }) -> LookApply {
        let p = plan(look, for: jelly, fits: fits)
        guard !p.wear.isEmpty else { return LookApply(worn: [], missing: p.missing) }
        let me = "\(characterOf(jelly))", now = Date().timeIntervalSince1970
        let before = saved.worn[me] ?? [:]
        var out: [String: String] = [:]
        var at = saved.wornAt ?? [:]
        for s in WearSlot.allCases where before[s.rawValue] != nil { at["\(me)|\(s.rawValue)"] = nil }
        var used = saved.wornLookAt ?? [:]
        var tick = max(now, (at.values.max() ?? 0) + 0.001)
        for l in p.wear {
            out[l.slot.rawValue] = l.rawValue
            if before[l.slot.rawValue] == l.rawValue, let old = saved.wornAt?["\(me)|\(l.slot.rawValue)"] { at["\(me)|\(l.slot.rawValue)"] = old }
            else { at["\(me)|\(l.slot.rawValue)"] = tick; tick += 0.001 }
            used[l.rawValue] = now
        }
        saved.worn[me] = out
        saved.wornAt = at; saved.wornLookAt = used
        save()
        return LookApply(worn: p.wear, missing: p.missing)
    }

    /// Everything the Wear lists need to place a piece among "New" / "Worn lately" / "More".
    func wardrobeHistory() -> WardrobeHistory {
        var wornNow = Set<WearLook>()
        for (_, o) in saved.worn { for (_, l) in o { if let w = WearLook(rawValue: l) { wornNow.insert(w) } } }
        return WardrobeHistory(boughtAt: saved.boughtAt ?? [:], wornAt: saved.wornLookAt ?? [:], wornNow: wornNow)
    }

    /// An older save has no "worn lately" record: seed it from when each worn piece went on (`wornAt`), once. Never invents a purchase time.
    func seedWardrobeHistory() {
        guard saved.wornLookAt == nil, let at = saved.wornAt, !at.isEmpty else { return }
        var used: [String: Double] = [:]
        for (k, t) in at {
            let parts = k.split(separator: "|")
            guard parts.count == 2, let l = saved.worn[String(parts[0])]?[String(parts[1])] else { continue }
            used[l] = max(used[l] ?? 0, t)
        }
        if !used.isEmpty { saved.wornLookAt = used }
    }
}
