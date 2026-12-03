//
//  GameCare+CafeGuestLife.swift
//  cafe-lively-r1: what a seated café customer does. He is no longer a statue at his cup: every 4...11 s he takes a sip (the same `.sip` request, straw and gulps the meal uses: he leans in, the straw
//  comes to his mouth, one or two gulps, he sits back), looks round the room, or glances at the player's table. A pair keeps talking in place (the talk waits while one of them sips).
//  Voices: the happy chirp / babble only. Nothing walks, nothing turns on the spot (the sip stand IS the guest's stand), nothing here touches the walk code or the shared meal code.
//

import Foundation
import simd

extension GameCare {
    /// The cups of a customer table: a cup + straw at each OCCUPIED place; `active` places have the straw at the mouth (a sip is running). The id changes with the picks and the active set (the table rebuilds on it).
    static func guestSips(_ byPlace: [Int: CafeTreatID], active: Set<Int>) -> Consumable {
        let key = byPlace.sorted { $0.key < $1.key }.map { "\($0.key)\($0.value.rawValue)" }.joined(separator: "-") + "|" + active.sorted().map(String.init).joined(separator: ",")
        var c = Consumable(id: "cafe-guestsip-\(key)", name: "Café cups", kind: .drink, eatStyle: .sip, symbol: "cup.and.saucer.fill", palette: Consumables.cafeCocoa.palette, benefits: [:],
                           serving: { b, _, _, L in
                               for i in 0..<L.n { guard let t = byPlace[i] else { continue }; CafeFoodModels.strawCup(b, L, place: i, treat: CafeMenu.treat(t).category == .drink ? t : .cocoa, sipping: active.contains(i)) }
                           })
        c.placeServing = c.serving
        c.placeStraw = { L, i in CafeFoodModels.mouthStraw(L, place: i, rimHeight: CafeFoodModels.cupHeight(byPlace[i] ?? .cocoa)) }
        return c
    }

    /// Once per step for a seated customer.
    func crowdSeatedLife(_ g: CafeLiveGroup, _ m: CafeMember, dt: Float) {
        guard let b = m.actor.brain, g.phase == .seated else { return }
        let cs = cafeBook.crowd
        let tbl = g.table.table
        let pl = g.table.placeOf[m.index]
        let gap = crowdCupGap(g, m)
        if m.sipping { m.gapSip = min(m.gapSip, gap) } else if m.sips > 0, cs.clock - m.sipEndedAt > 2.5, Self.cafeSeatCanPlay(b), simd_distance(Self.floorPos(b, m.actor.sim), g.table.stands[m.index]) < 0.15 { m.gapRest = min(m.gapRest, gap) }          // (rest: once he has settled in)
        if m.sipping {
            m.sipT += dt
            if b.dineIsSipping, b.dinePhaseName == "chew", let tip = tbl.strawTip(place: pl) { m.mouthMin = min(m.mouthMin, simd_distance(b.mouthWorld(sim: m.actor.sim), tip)) }
            if m.sipDone || m.sipT > 12 { crowdEndSip(g, m, aborted: !m.sipDone) }
            return
        }
        m.lifeT -= dt
        guard m.lifeT <= 0 else { return }
        guard Self.cafeSeatCanPlay(b), tbl.phase == .present else { m.lifeT = 0.4; return }
        let pair = g.members.count == 2
        if pair { guard g.chat.events.isEmpty, !g.members.contains(where: { $0 !== m && $0.sipping }) else { m.lifeT = 0.5; return } }
        var r = m.life.next()
        m.lifeT = m.life.range(4, 11)
        var place = tbl.places[pl]
        // (cafe-tables-r1: no `sipCloser` shift: the guest's stand behind his table IS the player's own middle-place stand, so he rests at the same clearance as the player's Jelmiko; the sip leans from there)
        if r < (pair ? 0.75 : 0.5), simd_distance(Self.floorPos(b, m.actor.sim), b.fixed(place.stand)) > 0.25 { r = 0.8; m.sipSkips += 1 }          // (nowhere near his sip stand: a look instead; a few cm of settling in is the sip's own walk)
        if r < (pair ? 0.75 : 0.5) {
            let gulps = m.life.chance(0.5) ? 1 : 2
            m.sipping = true; m.sipDone = false; m.sipT = 0; m.mouthMin = .infinity; m.gapSip = .infinity; m.sipGulps = gulps; m.sipStartedAt = cs.clock
            crowdSetCups(g, quiet: true)          // (the straw comes to his mouth)
            b.dineHooks = Self.hooks(for: tbl.serving, tray: tbl, place: pl)
            var plan = BlobBrain.DinePlan(); plan.levelSpan = Float(gulps) / Float(DiningTiming.gulpsPerDrink)
            b.dinePlan = plan
            b.onFinished = { [weak m] req in if case .sip = req { m?.sipDone = true } }
            b.commandedIdle = nil
            b.requestNow(.sip(place: place, gulps: gulps))
        } else if r < (pair ? 0.9 : 0.78) {
            m.looks += 1
            b.commandedIdle = .look          // (a look round the room)
        } else if !pair {
            m.glances += 1          // (a glance at the player's table, a happy face, a quiet chirp now and then)
            let d = cafeBook.origin - g.table.stands[m.index]
            let bear = Self.wrapAngle(atan2f(d.x, d.y) - g.table.yaws[m.index])
            b.chatPose(lean: 0.03, toward: bear, look: bear * 0.15, bob: 0, hold: 1.8)
            b.face(.happy, hold: 1.4)
            if m.life.chance(0.35) { AudioHub.shared.chirp(character: Self.regularVoiceCharacter(m.visitor), m.life.chance(0.5) ? .happy : .babble, quiet: true) }
        }
    }

    func crowdEndSip(_ g: CafeLiveGroup, _ m: CafeMember, aborted: Bool) {
        let cs = cafeBook.crowd
        m.sipping = false; m.sipEndedAt = cs.clock
        if let b = m.actor.brain {
            b.onFinished = nil
            if aborted { b.abortAll(m.actor.sim, m.actor.skinner) }
        }
        crowdSetCups(g, quiet: true)          // (the straw rests again, the cup is full again)
        m.sips += 1
        Self.crowdLog(String(format: "t=%.1f SIP member %d gulps %d took %.1f s mouthToStraw=%@ cupGapSip=%.3f cupGapRest=%.3f slot=%d%@", cs.clock, m.actor.id, m.sipGulps, cs.clock - m.sipStartedAt, m.mouthMin.isFinite ? String(format: "%.3f", m.mouthMin) : "-", m.gapSip, m.gapRest, g.table.slot, aborted ? " ABORTED" : ""))
    }

    /// The distance (world units) from the nearest part of the guest's simulated body, at cup height, to the surface of his cup: negative = the body is inside the cup. Logged per sip.
    func crowdCupGap(_ g: CafeLiveGroup, _ m: CafeMember) -> Float {
        let tbl = g.table.table, L = tbl.layout, pl = g.table.placeOf[m.index]
        let drinks: [CafeTreatID] = [.cocoa, .latte, .juice]
        let t = drinks[(m.index + m.actor.id) % drinks.count]
        let c = tbl.origin + CafeFoodModels.cupCentre(L, place: pl)
        let s = CafeFoodModels.cupScale * L.scale
        let r = 0.0385 * s, top = DiningDims.trayTop + CafeFoodModels.cupHeight(t) * s + 0.05
        var best: Float = .infinity
        let x = m.actor.sim.x
        var i = 0
        while i + 2 < x.count {
            let y = x[i + 1]
            if y > DiningDims.trayTop - 0.03 && y < top { best = min(best, simd_distance(SIMD2(x[i], x[i + 2]), c) - r) }
            i += 3
        }
        return best
    }
}
