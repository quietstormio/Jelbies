//
//  ShowRivalOutfit.swift
//  What a Show rival WEARS (show-rivals-dress-r1). A rival's outfit used to be a bare number (`ShowRivalStats.outfit`, 0...1); now the number is a real outfit from the
//  sold catalogue and the score is the outfit's own match, so what the player sees on the stage is what is scored. Pure and deterministic: the same (target, persona, rank,
//  theme, seed) always gives the same pieces. It draws from its OWN generator (never the rival table's), so no name, trick plan or Trick roll moves.
//
//  The search: each scored slot of the rank (Puddle head + feet, Pond + neck, Lagoon + face, Ocean + body + hands) is empty (0) or holds a piece of a tier the catalogue has for
//  that slot and theme (main tag 1, friend 0.5, anything else 0.15: ShowTheme.match). Every combination (at most 4^6) is scored like the player's (ShowScoring.outfitMatch)
//  and the closest to the target wins; ties go to the Poser's fuller outfit, else to a seeded pick, so the three rivals do not dress alike.
//

import Foundation

nonisolated enum ShowRivalOutfit {
    /// The pieces a rival may wear: what the shop sells (no retired / unlisted look), minus the never-sold winner medal.
    static func pool(_ slot: WearSlot) -> [WearLook] {
        WearGenerated.rows.filter { $0.slot == slot && !WearLook.unlisted.contains($0.look) && !WearLook.retired.contains($0.look) && $0.look != .medalGold }.map(\.look)
    }

    /// The match of an outfit as the Look round scores it: Σ m / slots over the rank's scored slots, capped at 1.
    static func score(_ outfit: [WearSlot: WearLook], rank: ShowRank, theme: ShowTheme) -> Float {
        ShowScoring.outfitMatch(items: rank.slotOrder.compactMap { outfit[$0]?.tags }, slots: rank.slots, theme: theme)
    }

    /// The closest outfit to `target` the catalogue allows (see the file header).
    static func derive(target: Float, persona: ShowPersona, rank: ShowRank, theme: ShowTheme, seed: UInt64) -> [WearSlot: WearLook] {
        let slots = rank.slotOrder
        // per slot: the tiers (in hundredths) that have at least one piece, each with its pieces
        var options: [[(units: Int, looks: [WearLook])]] = []
        for s in slots {
            var tiers: [(units: Int, looks: [WearLook])] = [(0, [])]
            let all = pool(s)
            for (u, f) in [(15, 0.15 as Float), (50, 0.5), (100, 1)] {
                let l = all.filter { theme.match($0.tags) == f }
                if !l.isEmpty { tiers.append((u, l)) }
            }
            options.append(tiers)
        }
        let goal = Int((min(max(target, 0), 1) * 100).rounded())
        var best = Int.max
        var ties: [[Int]] = []
        var pick = [Int](repeating: 0, count: slots.count)
        func walk(_ k: Int, _ sum: Int) {
            if k == slots.count {
                let v = min(100, (sum + slots.count / 2) / max(slots.count, 1))          // (the match in hundredths, rounded)
                let err = abs(v - goal)
                if err < best { best = err; ties = [pick] } else if err == best { ties.append(pick) }
                return
            }
            for i in options[k].indices { pick[k] = i; walk(k + 1, sum + options[k][i].units) }
        }
        walk(0, 0)
        var g = RaceRNG(seed: seed)
        func filled(_ p: [Int]) -> Int { p.filter { $0 > 0 }.count }
        if persona == .poser, let most = ties.map(filled).max() { ties = ties.filter { filled($0) == most } }          // (the best-dressed: every slot she can)
        let chosen = ties[Int(g.next() * Float(ties.count)) % ties.count]
        var out: [WearSlot: WearLook] = [:]
        for (k, s) in slots.enumerated() where chosen[k] > 0 {
            let l = options[k][chosen[k]].looks
            out[s] = l[Int(g.next() * Float(l.count)) % l.count]
        }
        return out
    }
}
