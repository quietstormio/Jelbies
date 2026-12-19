//
//  GameCare+Guest.swift
//  A friend over at home (Park/GuestBook.swift holds the invitation and the rules). The guest's body is a park visitor's body (the stage's `parkActors`, the same
//  renderer slot after the roster's, so the room draws up to four), ticked by the same brain as everybody (variety, socials, the friendly socials, greetings, sleep).
//    arrive    the invitation is answered the next time the player is home and the room is free: he comes in at the back edge, walks to the front (the adopted
//              Jelbie's come-to-front walk, a wave to the camera at the end), the others hop and trot over
//    evening   (2026-11-05) a SLEEPOVER friend only comes from 17:00 on (GuestRules.canArrive); invited earlier he waits for the evening. A play date comes at any hour.
//              The Jelly Wash is closed while any friend is coming or here.
//    play      a play date lasts 10...15 minutes; the guest roams and plays with the Jelbies like a housemate (friendship grows a little at home too)
//    sleepover he goes to bed when the Jelbies do (the usual "goodnight": beside a sleeper, the pair-sleep arms / lean, the sleep fidgets) and wakes with the morning
//    goodbye   at the end he wakes if asleep, waves to the camera, waves again at the door and walks out
//    away      the visit lives on the wall clock: closed for the night, the app is back with him asleep (instantly, like the Jelbies); back after the end within the
//              grace he is waved off; back later, "<name> went home after the sleepover". An outing (race, café, show, park) sends the body away and he walks in again after.
//  He is not owned: no feeding, no clean-up, no wardrobe; a tap on him opens his card (name, hearts with each Jelbie, Say goodbye).
//

import Foundation
import QuartzCore
import simd

extension GameCare {
    // MARK: who can be asked

    /// The visitors the player is friends with (Friend level or better with at least one of the Jelbies), best friends first.
    func friendsToInvite() -> [ParkVisitor] {
        let chars = jellies.map(\.character)
        return parkBook.visitors
            .filter { $0.mergedInto == nil && $0.species == nil && $0.introduced && $0.bestLevel(among: chars) >= .friend }
            .sorted { a, b in
                let la = a.bestLevel(among: chars), lb = b.bestLevel(among: chars)
                if la != lb { return la > lb }
                let c = a.name.localizedCaseInsensitiveCompare(b.name)
                return c != .orderedSame ? c == .orderedAscending : a.id < b.id
            }
    }
    /// Why the Jelly Wash is closed while a friend is coming or here ("Not while Zippy is visiting"); nil = no friend is over.
    var groomGuestBlocker: String? {
        guard let cur = guestBook.visit else { return nil }
        return "Not while \(parkBook.visitor(cur.visitor)?.name ?? "your friend") is visiting"
    }
    /// "Zippy is coming for a sleepover this evening" / "Zippy is on the way" / "Zippy is visiting": the Friends screen's status line.
    func guestStatusText(hour hourIn: Double? = nil) -> String? {
        let hour = hourIn ?? DayClock.shared.hour
        guard let cur = guestBook.visit, let v = parkBook.visitor(cur.visitor) else { return nil }
        if cur.arrived { return "\(v.name) is visiting" }
        return GuestRules.canArrive(cur.kind, hour: hour) ? "\(v.name) is on the way" : "\(v.name) is coming for a sleepover \(GuestRules.when(hour: hour))"
    }
    func canInvite(_ vid: Int) -> Bool {
        guard guestBook.visit == nil, let v = parkBook.visitor(vid) else { return false }
        return v.bestLevel(among: jellies.map(\.character)) >= .friend
    }

    /// Ask a friend over. True = the invitation is kept (he comes the next time the player is home and the room is free).
    @discardableResult
    func inviteFriend(_ vid: Int, kind: GuestVisit.Kind) -> Bool {
        guard let v = parkBook.visitor(vid) else { return false }
        if let cur = guestBook.visit {
            let other = parkBook.visitor(cur.visitor)?.name ?? "A friend"
            park.say(cur.arrived ? "\(other) is visiting right now." : "\(other) is already on the way.")
            AudioHub.shared.play(.notEnough)
            return false
        }
        guard canInvite(vid) else { return false }
        guestBook.invite(visitor: vid, kind: kind, now: Date().timeIntervalSince1970)
        park.card = nil
        AudioHub.shared.play(.uiconfirm)
        AudioHub.shared.chirp(jelly: 0, .happy)
        if let line = Self.inviteLine(name: v.name, kind: kind, hour: DayClock.shared.hour, atPark: park.inScene) {
            // (sleepover-msg-r1: a room line on the message bar, not park.say: a line said under the Friends page is dropped when that page is left (5dcded56) and the park's is dropped on the way home (4308e859); a room line is held until the room is back)
            park.toast = line; park.toastSymbols = []; park.toastT = 0
            if DevArgs.enabled, UserDefaults.standard.bool(forKey: "OldInviteLine") { park.say(line); return true }          // (capture aid: the line the old way, for the before shot)
            GameMessageCenter.shared.post(line, icon: "house.fill", identifier: "guest-coming")
        }
        return true
    }
    /// The note for a visit that is arranged for LATER ("Zippy is coming for a sleepover this evening, once you are home!"); nil = he comes at once (nothing is said: the doorbell is the news).
    nonisolated static func inviteLine(name: String, kind: GuestVisit.Kind, hour: Double, atPark: Bool) -> String? {
        let later = atPark || !GuestRules.canArrive(kind, hour: hour)
        guard later else { return nil }
        if kind == .sleepover { return atPark ? "\(name) is coming for a sleepover \(GuestRules.when(hour: hour)), once you are home!" : "\(name) is coming for a sleepover \(GuestRules.when(hour: hour))!" }
        return "\(name) will come over when you get home!"
    }
    /// guest-rest-r1: the visit's own notes ("came over", "went home", "waved goodbye") are room lines like "guest-coming": a line said under a page is dropped when that page is left, and the park's goes with the outing, so they could be lost; this one is held until the room is on screen.
    func guestSay(_ line: String) {
        park.toast = line; park.toastSymbols = []; park.toastT = 0
        GameMessageCenter.shared.post(line, identifier: "guest-note")
    }
    func cancelInvite() {
        guard let v = guestBook.visit, !v.arrived else { return }
        let n = parkBook.visitor(v.visitor)?.name ?? "Your friend"
        guestBook.cancelInvite()
        park.say("\(n) will come another day.")
    }

    // MARK: the guest's card (a tap on him)

    func guestTapped(_ bodyID: Int) {
        guard guestBook.actor?.id == bodyID else { return }
        AudioHub.shared.uiTap()
        guestBook.card.toggle()
        if let b = guestBook.actor?.brain { b.face(.happy, hold: 1.5) }
    }
    /// The X on a visitor's card. The park's card is `park.card`; the guest's card AT HOME is `guestBook.card` (the X used to clear only `park.card`, so at home it did nothing).
    func closeVisitorCard(home: Bool) {
        if home { guestBook.card = false } else { park.card = nil }
    }
    /// "Say goodbye": the visit is over now (he wakes if asleep, waves and walks out).
    func guestSayGoodbye() {
        guestBook.card = false
        guestBook.endNow(now: Date().timeIntervalSince1970)
    }

    // MARK: per fixed step

    /// sleepover-fix-r1: a SLEEPOVER friend who is here gets the goodnight with the household (the Bedtime button, "Sleep until morning", a goodnight): the same brain path as the hosts' (`startGoodnight`).
    func guestGoesToBed() {
        guard let v = guestBook.visit, v.kind == .sleepover, v.arrived, guestBook.phase == .here, let b = guestBook.actor?.brain, !b.isSleeping, b.sleepEnabled else { return }
        guestBook.bedT = min(guestBook.bedT, 1.5)
        b.commandedGoodnight = true
    }
    /// True when the household is in bed (or on its way) at night: a friend restored by a relaunch, or made behind the curtain, is put down at once.
    func guestHouseholdInBed(_ actors: [JellyActor]) -> Bool {
        isBedtimeHours && (actors.contains { $0.brain?.isSleeping == true } || nightRest.arrivalAsleep || !nightRest.wanted.isEmpty)
    }
    /// The room is free for the body to be there: no outing, no veil, no curtain.
    private var guestOuting: Bool {
        if race.active || raceWait != nil || showBook.wait != nil || show.active || cafe.active || volley.active || volleyWork.wait != nil || groom.active { return true }          // (the beach: the guest's body is put away, 4 bodies at most; he walks in again after)
        if park.active, !park.picking, !(park.phase == .goOut && park.wipe < 0.8) { return true }
        return false
    }
    /// A quiet moment for the knock: nothing is being fed, washed or arranged and no close-up is open.
    private var guestRoomQuiet: Bool {
        !LaunchGate.shared.visible && !greetBlocked && !bath.active && !arranging && !park.active && !raceBusy && !select.isSelecting && !groom.picking
    }

    func tickGuest(_ actors: [JellyActor], dt: Float) {
        let g = guestBook
        // guest-rest-r1: a note kept back by the launch cover is said once it lifts (it used to sit BEHIND the "no visit, no body" return below, so it was never said)
        if let n = g.pendingNote, !LaunchGate.shared.visible { g.pendingNote = nil; guestSay(n) }
        if g.visit == nil, g.actor == nil { return }
        guard let visit = g.visit else { guestRemove(); return }
        guard let v = parkBook.visitor(visit.visitor) else { guestRemove(); g.finish(); return }
        if v.id != visit.visitor { g.repoint(to: v.id) }          // (a merged duplicate record: the visit follows the survivor)
        let now = Date().timeIntervalSince1970
        let gameNow = DayClock.shared.gameNow

        // the game clock (the wall clock when it follows the phone) decides whether the visit is over, also across a closed app
        switch GuestRules.verdict(visit, now: now, gameNow: gameNow) {
        case .dropped: guestRemove(); g.finish(); return
        case .wentHome where g.actor == nil && g.phase != .leaving:
            guestRemove(); g.finish()
            if !LaunchGate.shared.visible { guestSay(GuestRules.note(v.name, visit.kind)) } else { g.pendingNote = GuestRules.note(v.name, visit.kind) }
            return
        default: break
        }

        // an outing sends the body away (the visit goes on)
        if guestOuting {
            g.party.cancel()
            if g.arrival.active || g.arrivalCard != .hidden { guestArrivalCancel() }
            if g.actor != nil { guestRemove(); g.phase = .away }
            return
        }
        guard actors.count == max(jellies.count, 1), actors.allSatisfy({ $0.brain != nil }) else { return }

        if g.actor == nil {
            g.phase = .away
            if newcomerWelcome != nil { g.knockT = 0; return }          // a bought Jelbie's arrival and welcome is on: the friend knocks when it is over
            if g.arrival.active { guestArrivalStep(actors, v, visit, dt: dt); return }          // the arrival moment (Park/GuestArrival.swift): the body is made behind the card
            if g.restorePending, visit.arrived {          // a relaunch in the middle of the visit: he is already in the room (no knock, no walk-in, no party)
                guard parkBook.spawn != nil, g.spawnFailT <= 0 else { g.spawnFailT = max(0, g.spawnFailT - dt); return }
                guestSpawn(actors, v, visit, overdue: GuestRules.isOver(visit, now: now, gameNow: gameNow), restore: true)
                return
            }
            guard guestRoomQuiet, parkBook.spawn != nil else { g.knockT = 0; return }
            if !visit.arrived, !GuestRules.canArrive(visit.kind, hour: DayClock.shared.hour) { g.knockT = 0; return }          // a sleepover friend only comes in the evening (and the knock waits for the player to be home: the room-quiet guard above)
            g.knockT += dt
            g.spawnFailT = max(0, g.spawnFailT - dt)
            let overdue = GuestRules.isOver(visit, now: now, gameNow: gameNow)
            guard g.knockT >= GuestTuning.knock, g.spawnFailT <= 0 else { return }
            if !visit.arrived, guestWalksIn(actors, visit, overdue: overdue), guestArrivalBegin() { return }          // the first arrival: the doorbell, the card, the run-in
            guestSpawn(actors, v, visit, overdue: overdue)
            return
        }

        guard let a = g.actor, let b = a.brain else { return }
        tickBestFriendsHome(actors, guest: a, vid: v.id)          // (best-friend-r1: whose best friend he is, for the pairing / greeting / bedtime)
        g.phaseT += dt
        guestRestoreArena()
        visitorLook(a, v, dt: dt, sleepLocked: false)
        guestFriends(actors, a, v, dt: dt)
        if g.party.active { guestPartyStep(actors, a, dt: dt) }          // (the welcome party after the hug)
        if g.arrival.active || g.hugWait != nil { guestArrivalStep(actors, v, visit, dt: dt); return }          // the arrival moment drives him until it is done

        // the end of the visit
        if g.phase != .leaving, GuestRules.isOver(visit, now: now, gameNow: gameNow) { guestBeginLeaving(actors, a, v) }
        switch g.phase {
        case .walkingIn: guestArriving(actors, a, b, v, dt: dt)
        case .here: guestAtPlay(actors, a, b, visit, dt: dt)
        case .leaving: guestLeaving(actors, a, b, v, visit, dt: dt)
        case .away: break
        }
    }

    // MARK: body

    func guestRemove() {
        let g = guestBook
        if let a = g.actor { a.brain?.hurry = false; visitorPutAway(a); parkBook.clear?() }
        clearBestFriends(parkBook.roster)          // (best-friend-r1)
        g.actor = nil
        g.card = false
        g.party.cancel()
    }

    /// True = he comes in through the door (not already inside because the visit is over / the Jelbies are asleep).
    func guestWalksIn(_ actors: [JellyActor], _ visit: GuestVisit, overdue: Bool) -> Bool {
        let sleepingIn = visit.kind == .sleepover && visit.arrived && !overdue && guestHouseholdInBed(actors)
        return !(overdue || sleepingIn)
    }

    /// `arrival`: the arrival moment's body (Park/GuestArrival.swift): made off the left edge of the room, held still until the run-in.
    func guestSpawn(_ actors: [JellyActor], _ v: ParkVisitor, _ visit: GuestVisit, overdue: Bool, arrival: Bool = false, restore: Bool = false) {
        let g = guestBook
        let now = Date().timeIntervalSince1970
        let sleepingIn = visit.kind == .sleepover && visit.arrived && !overdue && guestHouseholdInBed(actors)
        var spot: SIMD2<Float> = (overdue || sleepingIn || restore) ? guestSpotNear(actors) : GuestEdge.offLeft(z: 0.5, aspect: GameCamera.aspect)          // (a walk-in after an outing: from the left edge of the screen too)
        if arrival { let t = guestSpotNear(actors); g.arrivalTarget = t; spot = guestArrivalEntry(toward: t, offScreen: true) }          // (really off the left edge of the screen, whatever the window)
        guard let a = (parkBook.spawn?([v], [spot]) ?? []).first(where: { $0.id == actors.count }), let b = a.brain else { g.spawnFailT = 3; return }
        g.actor = a
        if restore { g.restoreDone(); g.greeted = true }
        g.greeted = restore; g.settleT = 0; g.stage = 0; g.phaseT = 0; g.bedT = 1.5; g.wakeT = 0; g.friendSession = [:]
        b.sleepLocked = false
        b.hurry = false
        b.idleMood = .happy
        if !visit.arrived {
            g.markArrived(now: now, sleepoverSeconds: DayClock.shared.secondsToSleepoverEnd, endsGame: DayClock.shared.sleepoverEndGame)
            if !arrival { guestSay(visit.kind == .sleepover ? "\(v.name) came over for a sleepover!" : "\(v.name) came over to play!") }
        }
        if arrival {
            a.sim.arenaRadius = .infinity; g.arenaLifted = true          // (the round wall is lifted while he is out there; `guestRestoreArena`)
            b.autonomy = false
            g.phase = .walkingIn
            return
        }
        if sleepingIn {
            g.phase = .here
            b.abortAll(a.sim, a.skinner)
            b.sleepInstant(a.sim, a.skinner)
            return
        }
        if restore, !overdue {          // relaunched during the visit: standing in the room already, a normal housemate (no entrance, no party)
            g.phase = .here
            b.autonomy = true
            rehome(a, at: spot)
            return
        }
        if overdue {          // the app is back just after the end: he is still here, ready to go home
            g.phase = .here
            rehome(a, at: spot)
            return
        }
        if sleepingIn {
            g.phase = .here
            b.abortAll(a.sim, a.skinner)
            b.sleepInstant(a.sim, a.skinner)
            return
        }
        g.phase = .walkingIn
        a.sim.arenaRadius = .infinity; g.arenaLifted = true
        rehome(a, at: spot)
        b.requestNow(.come(to: VoiceCoordinator.comeSpot))          // the adopted Jelbie's walk to the front (and a wave to the camera at the end)
        AudioHub.shared.chirp(jelly: a.id, .babble)
    }

    /// Free floor near the Jelbies for a guest who is already inside.
    func guestSpotNear(_ actors: [JellyActor]) -> SIMD2<Float> {
        guard let b0 = actors.first?.brain else { return GuestTuning.door }
        let c = actors.reduce(SIMD2<Float>.zero) { $0 + $1.floor } / Float(max(actors.count, 1))
        for off in [SIMD2<Float>(1.6, 0.3), SIMD2(-1.6, 0.3), SIMD2(0, -1.5), SIMD2(0, 1.5), SIMD2(2.2, -0.8), SIMD2(-2.2, -0.8)] {
            let p = c + off
            let q = b0.fixed(p)
            if simd_distance(p, q) < 0.15, !actors.contains(where: { simd_distance($0.floor, q) < 1.3 }) { return q }
        }
        return b0.fixed(c + SIMD2(1.6, 0.3))
    }

    // MARK: arriving

    private func guestArriving(_ actors: [JellyActor], _ a: JellyActor, _ b: BlobBrain, _ v: ParkVisitor, dt: Float) {
        let g = guestBook
        let calm = b.activity == .idle || b.activity == .lookingAround || b.activity == .steppingInPlace
        g.settleT = (calm && g.phaseT > 0.8) ? g.settleT + dt : 0
        if g.settleT > 0.3 || g.phaseT > 14 {
            g.phase = .here; g.phaseT = 0
            guestWelcome(actors, a, b)
        }
    }

    /// The Jelbies hop and trot over; the guest hops back and a heart rises.
    private func guestWelcome(_ actors: [JellyActor], _ a: JellyActor, _ b: BlobBrain) {
        guard !guestBook.greeted else { return }
        guestBook.greeted = true
        b.startHopPlay(sim: a.sim, distance: 0.0001)
        b.face(.excited, hold: 2)
        AudioHub.shared.chirp(jelly: a.id, .happy)
        touchPlay?.spawnHeart(now: CACurrentMediaTime())
        var sent = 0
        func isFriend(_ r: JellyActor) -> Bool { r.brain.map { BondPairing.isBest($0, b) } ?? false }
        for r in actors.filter(isFriend) + actors.filter({ !isFriend($0) }) {          // (best-friend-r1: his best friend's Jelmiko first)
            guard let rb = r.brain, !rb.isSleeping, rb.commandedIdle == nil, !rb.commanded else { continue }
            rb.face(.excited, hold: 2)
            if sent < 2, rb.idleState.kind == nil, rb.scriptIsNone {
                let toward = rb.position + (b.position - rb.position) * 0.6
                let spot = rb.fixed(toward)
                if simd_distance(spot, b.position) > 1.2 { rb.request(.goTo(spot)); sent += 1 }
            }
            if sent == 0, rb.scriptIsNone, rb.idleState.kind == nil { rb.startHopPlay(sim: r.sim, distance: 0.0001); sent += 1 }
        }
    }

    // MARK: at play, at bed

    private func guestAtPlay(_ actors: [JellyActor], _ a: JellyActor, _ b: BlobBrain, _ visit: GuestVisit, dt: Float) {
        let g = guestBook
        // a group snack for the Jelbies includes him: he cheers with them when it ends (the tray seats the three Jelbies; he is not fed)
        let serving = group.isActive || groupWanted != nil
        if g.snack, !serving, !b.isSleeping, b.scriptIsNone, b.idleState.kind == nil, !b.commanded {
            b.startHopPlay(sim: a.sim, distance: 0.0001)
            b.face(.joyArc, hold: 1.5)
            AudioHub.shared.chirp(jelly: a.id, .happy)
            touchPlay?.spawnHeart(now: CACurrentMediaTime())
        }
        g.snack = serving
        guard visit.kind == .sleepover else { return }
        let rosterSleeping = actors.contains { $0.brain?.isSleeping == true }
        if b.bedtimeHours || isBedtimeHours, rosterSleeping, !b.isSleeping, !b.sleepLocked {
            // he goes to bed a little after the Jelbies do (the usual goodnight: beside a sleeper), retried until he lies down
            g.bedT -= dt
            if g.bedT <= 0 { b.commandedGoodnight = true; g.bedT = NightRestTuning.retry }
        } else if !rosterSleeping { g.bedT = Float.random(in: 1...4) }          // (staggered: he lies down 1...4 s after the Jelbies, the same sleep path and clearance)
        // everybody else was woken (the player's word): he wakes too, a moment later
        if b.isNapping, !rosterSleeping {
            g.wakeT += dt
            if g.wakeT > g.wakeAfter { g.wakeT = 0; g.wakeAfter = Float.random(in: 1...4); b.sleepWake(groggy: false) }          // (he wakes 1...4 s after the household)
        } else { g.wakeT = 0 }
    }

    // MARK: friendship at home

    private func guestFriends(_ actors: [JellyActor], _ a: JellyActor, _ v: ParkVisitor, dt: Float) {
        let g = guestBook, book = parkBook
        for (k, me) in actors.enumerated() {
            guard let prof = jelly(k), simd_distance(me.floor, a.floor) < ParkTuning.nearRadius else { continue }
            let before = v.level(with: prof.character)
            let closeness = max(FriendTuning.closeMul[before.rawValue], 1)
            me.brain?.socialBook.close[a.id] = closeness; a.brain?.socialBook.close[me.id] = closeness
            if me.brain?.isSleeping == true, a.brain?.isSleeping == true { continue }
            var rate = ParkTuning.pointsPerSecond * ParkTuning.homeMul * dt
            if a.id != me.id, me.brain?.social?.involves(a.id) == true {
                if let s = me.brain?.social, s.kind.isFriendly, s.end == nil {
                    rate *= ParkTuning.friendlyMul
                    if g.friendSession[k] != ObjectIdentifier(s) {
                        g.friendSession[k] = ObjectIdentifier(s)
                        if let up = book.add(points: ParkTuning.friendlyStartBonus, visitor: v.id, character: prof.character) { parkLevelUp(visitor: v.id, slot: k, level: up, visitorBody: a) }
                    }
                } else { rate *= ParkTuning.socialMul }
            }
            if let up = book.add(points: rate, visitor: v.id, character: prof.character) { parkLevelUp(visitor: v.id, slot: k, level: up, visitorBody: a) }
        }
    }

    // MARK: the goodbye

    /// Off the left edge of the screen, on a lane in front of the plant (the body's current depth, never behind z 0.5).
    func guestExitPoint(_ a: JellyActor) -> SIMD2<Float> {
        GuestEdge.offLeft(z: max(a.floor.y, 0.5), aspect: GameCamera.aspect)
    }

    /// The floor rules clamp a walk to the screen's sides: for the run-out they are open (the round wall lifted, the side clamp dropped), the furniture still counts.
    private func guestOpenExit(_ a: JellyActor, _ b: BlobBrain) {
        a.sim.arenaRadius = .infinity; guestBook.arenaLifted = false
        b.resolve = { p, r in
            var q = GameCamera.constrain(p, radius: r, lowPropScale: RoomLayout.lowPropRadiusScale, openSides: true)
            if p.x < q.x { q.x = p.x }          // (the side wall's push is dropped: he runs past it)
            return q
        }
        b.requestNow(.goTo(guestExitPoint(a)))
    }

    private func guestBeginLeaving(_ actors: [JellyActor], _ a: JellyActor, _ v: ParkVisitor) {
        let g = guestBook
        guard g.phase != .leaving else { return }
        g.phase = .leaving; g.stage = 0; g.phaseT = 0; g.card = false; g.party.cancel()
        a.brain?.abortAll(a.sim, a.skinner)
        a.brain?.autonomy = false
    }

    private func guestLeaving(_ actors: [JellyActor], _ a: JellyActor, _ b: BlobBrain, _ v: ParkVisitor, _ visit: GuestVisit, dt: Float) {
        let g = guestBook
        switch g.stage {
        case 0:          // wake up (a sleeper rolls over), then turn and wave
            if b.isSleeping {
                if !b.sleep.wakeAsked { b.sleepWake(groggy: false) }
                if g.phaseT < 8 { return }
            }
            guard g.phaseT > 0.4, b.scriptIsNone, b.idleState.kind == nil || g.phaseT > 8 else { return }
            b.requestNow(.wave)
            AudioHub.shared.chirp(jelly: a.id, .babble)
            for r in actors {          // the awake household waves back at the same time (a Jelbie mid-something just smiles)
                guard let rb = r.brain, !rb.isSleeping, rb.scriptIsNone else { continue }
                rb.face(.happy, hold: 2.5)
                if rb.idleState.kind == nil, !rb.commanded, rb.social == nil, rb.pending == nil { rb.requestNow(.wave) }
            }
            g.stage = 1; g.phaseT = 0
        case 1:          // the wave to the camera is over: head for the door
            let waving = b.isWaving || b.pending != nil || b.interruptScript
            if (!waving && g.phaseT > 0.8) || g.phaseT > 6 {
                b.hurry = true          // he RUNS out (the arrival's run gait, in reverse) through the LEFT edge of the screen
                guestOpenExit(a, b)
                g.stage = 2; g.phaseT = 0; g.exitT = 0
            }
        default:         // out through the left edge, removed only once he is fully off screen
            let hw = GameCamera.visibleHalfWidthAtBody(z: a.floor.y, aspect: GameCamera.aspect)
            let gone = a.floor.x < -(hw + 1.0)
            g.exitT += dt
            if !gone, b.scriptIsNone, g.exitT > 0.6 { g.exitT = 0; b.requestNow(.goTo(guestExitPoint(a))) }          // (a stall: set off again)
            if (gone && g.phaseT > 0.2) || g.phaseT > 30 {
                let name = v.name
                guestRemove()
                g.finish()
                guestSay(visit.kind == .sleepover ? "\(name) waved goodbye after the sleepover!" : "\(name) waved goodbye and went home!")
                AudioHub.shared.chirp(jelly: 0, .happy)
            }
        }
    }
}
