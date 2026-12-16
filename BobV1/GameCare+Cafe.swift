//
//  GameCare+Cafe.swift
//  The café outing: the glue between the trip (Cafe/CafeTrip.swift), the room (RoomCatalog.cafe, a visiting room applied under the white fade WITHOUT moving in),
//  the group serving (the home dining code with the café's treats and table) and the Jelbies.
//
//  ALL the Jelbies of the room come along. At the café nobody roams and the room's decor is away. The player picks a treat for each (Drops are charged once, at Order);
//  the usual group dining runs: each walks to his place and tosses his treat into his mouth, piece by piece (never an arm to the mouth). Café treats are never refused,
//  food fills hunger and a drink thirst (the home amount per piece), nudge condition, start the treat's perk (a longer one than the store's) and a whole outing is love (attention). Then a cheer and "Head home".
//  The outing costs nothing: hunger and thirst stand still from leaving until home (BlobNeeds.holdBodyNeeds) and no trip-clock time step is applied for it. Persisted: nothing new. Only Drops (DropsWallet), perks (JellyPerks), needs (BlobNeeds) and condition (JellyStats) change, in their own stores.
//

import Foundation
import QuartzCore
import simd

/// The callbacks the group serving takes while a café order is out (GameCare+Group.swift).
struct CafeServingHooks {
    var pay: (Int, Int) -> Void
    var seated: ([Int], [Int]) -> Void
}

/// What GameCare keeps while the café trip is on.
@MainActor
final class CafeBook {
    var actors: [JellyActor] = []
    var homes: [Int: SIMD2<Float>] = [:]
    var autonomy: [Int: Bool] = [:]
    var arena: [Int: Float] = [:]
    var hooks: CafeServingHooks?
    var plate: CafePlate?
    /// Pieces eaten this visit, by Jelbie.
    var ate: [Int: Int] = [:]
    /// What the order cost.
    var charged = 0
    /// Hunger / thirst at the moment the outing began, by Jelmiko: nobody comes home with less (the floor at the home swap).
    var needsAtLeave: [Int: [Float]] = [:]
    var needsAtLeaveAt = Date.distantPast
    /// Seconds until each Jelbie's arrival hop / cheer (by actor id).
    var hopIn: [Int: Float] = [:]
    var cheerIn: [Int: Float] = [:]
    /// Seconds of café zoomies left, by Jelbie (the baby latte), and how long past zero each has waited for a clean stop.
    var zoomT: [Int: Float] = [:]
    var zoomOver: [Int: Float] = [:]
    /// Latte drinkers whose burst already ran (during the serving): the cheer skips them.
    var zoomed: Set<Int> = []
    var serial = 0
    /// The café table (floor x, z), each Jelbie's stand at it (by actor id) and whether the table is out (arrival to the white fade home).
    var origin: SIMD2<Float> = .zero
    var stands: [Int: SIMD2<Float>] = [:]
    var tableOut = false
    /// A serving is open (ordered, not yet finished): leaving then cleans up and refunds when nothing was eaten.
    var servingOpen = false
    /// The table talk: seconds to the next line, who spoke last, replies due (by actor id, seconds), the thought bubbles up now and the wait for the next one.
    var chatT: Float = 1.5
    var lastSpeaker: Int?
    var replyIn: [Int: Float] = [:]
    var thought: CafeThought?
    var thoughtT: Float = 3
    /// The lounge began; seconds to each Jelbie's next calm idle.
    var lounged = false
    /// The regulars (Park friends at the bistro table and the counter): bodies, who they are, seconds to each one's next idle, and where each stands.
    var regularsPending = false
    /// cafe-regulars-r1: this visit's guest plan, the pair's table and their talk (GameCare+CafeRegulars.swift).
    let guests = CafeGuests()
    let crowd = CafeCrowdState()
    var regulars: [JellyActor] = []
    var regularVisitors: [ParkVisitor] = []
    var regularIdle: [Int: Float] = [:]
    var regularHome: [Int: SIMD2<Float>] = [:]
    /// 0 waiting (off the floor), 1 walking in, 2 at his table; seconds to his turn (-1 = not started); his own table.
    var regularState: [Int: Int] = [:]
    var regularWait: [Int: Float] = [:]
    var regularTable: [Int: DiningSet] = [:]
    /// The regulars' small tables and the meshes the room draws (the player's table frame is cached too, so the merge never loses it).
    var extraTables: [DiningSet] = []
    var extraFrames: [DiningFrame?] = []
    var mainFrame: DiningFrame?
    var forceDiningPush = false
    /// What each place had (place -> treat), kept for the lounge's cups.
    var lastTreatByPlace: [Int: CafeTreatID] = [:]
    var loungeIdle: [Int: Float] = [:]
    /// cafe-straw-r1: the yaw an END place faces (toward the other end); the middle one (and a table of one or two) is not in it and faces the room.
    var chatYaw: [Int: Float] = [:]
    var turnCool: [Int: Float] = [:]
    /// cafe-talk-r1: the player's table's conversation (CafeChat.swift), fresh at the start of the lounge.
    var chat = CafeChatState()
    nonisolated deinit {}
}

extension GameCare {
    func wireCafe() {
        cafe.onSwap = { [weak self] dest in self?.cafeSwap(dest) }
        let d = UserDefaults.standard
        if let s = d.string(forKey: "CafeSlowMo"), let v = Float(s), v > 0 { dining.timeScale = v }          // capture aid: slows the toss
    }

    // MARK: blockers and the request

    /// Why the café cannot be entered now (nil = it can). In order: see CafeBlock.
    func cafeBlocker() -> CafeBlock? {
        if cafe.active { return .busy }
        if isBedtimeHours { return .night }
        if outing.waking { return .waking }          // (a daytime trip is waking the house: park-wake-r1)
        if raceBusy || show.active { return .competition }
        if roomSwitch.active { return .moving }
        if let b = roomActivityBlocker() {
            switch b {
            case .trip: return .competition
            case .bath: return .bath
            case .focus: return .focus
            case .meal: return .meal
            case .arranging: return .arranging
            case .sleeping: break          // (by day a sleeper never refuses a trip: the trip wakes him first, `wakeForTrip`; only the night closure above says no)
            default: return .busy
            }
        }
        if voice.mode.phase != .idle || voice.voiceGoing || voice.comingNow { return .listening }
        if bath.wallet.count < CafeMenu.cheapest, !cafe.stamps.isFull { return .noDrops }          // (a full stamp card is a free order)
        return nil
    }

    /// The Go out menu's Café row. Blocked: a friendly toast and nothing else. Else the white fade starts (the swap happens between sim steps, in `tickCafe`).
    func requestCafe() {
        if let b = cafeBlocker() {
            cafe.showRefusal(b.message)
            AudioHub.shared.play(.notEnough)
            return
        }
        // the levels at the first tap (the wake and the run out below come first and cost nothing either); the retry after them keeps the first snapshot (within 60 s)
        if Date().timeIntervalSince(cafeBook.needsAtLeaveAt) > 60 || cafeBook.needsAtLeave.isEmpty {
            cafeBook.needsAtLeaveAt = Date()
            for j in jellies { cafeBook.needsAtLeave[j.id] = [j.needs.level(.hunger), j.needs.level(.thirst)] }
        }
        select.cancel(); cutWelcomeHome(); queued.removeAll(); callRunning = false
        voice.cancel()
        if wakeForTrip(Array(jellies.indices), then: { [weak self] in self?.requestCafe() }) { return }          // (a sleeper gets the short wake first, then everybody runs out together)
        if outingGate(Array(jellies.indices), again: { [weak self] in self?.requestCafe() }) { return }          // everybody runs out of the room first (GameCare+Outing.swift)
        cafe.begin()
    }

    /// Something that started under the fade out (the same checks as a room swap, less the café's own trip flag).
    private var cafeFadeBlocked: Bool {
        race.active || show.active || raceWait != nil || showBook.wait != nil || bath.active || focus.isActive || trayOut || dining.phase != .absent || groupActive || arranging
            || cafeBook.actors.contains { $0.brain?.isSleeping == true }
    }

    /// Today's special: the Show's daily theme picks the item that raises the theme's main stat the most (the Diet bar's stat).
    var cafeSpecial: CafeTreatID { CafeMenu.special(theme: ShowSchedule.theme(dayKey: Self.showDay), dayKey: Self.showDay) }
    /// Nobody in the room can eat food right now (the Town tile says "drinks only"; the menu still opens).
    var cafeNobodyHungry: Bool { !jellies.isEmpty && jellies.allSatisfy { needs(for: $0.id).tier(.hunger) == .full } }
    /// Whether Jelbie `id` can order food (the real hunger tier: not Full).
    func cafeCanEat(_ id: Int) -> Bool { CafeRules.canEatFood(needs(for: id).tier(.hunger)) }

    // MARK: per fixed step

    /// Once per fixed step (the stage calls it with every Jelbie, after the others).
    func tickCafe(_ actors: [JellyActor], dt: Float) {
        cafeBook.actors = actors
        #if targetEnvironment(simulator)
        tripArriveTick("cafe", actors, dt: dt)          // (park-arrive-r2 capture aid: Park/ParkSlideProbe.swift)
        #endif
        for a in actors { jelly(a.id)?.needs.holdBodyNeeds = cafe.active }          // (the outing costs nothing: hunger and thirst stand still until home)
        if cafe.active { for a in actors { a.brain?.sleepLocked = true } }
        cafe.step(dt: dt, blocked: cafe.phase == .goOut && cafeFadeBlocked)
        guard cafe.active else { return }
        let book = cafeBook
        if cafe.inScene {
            for a in actors { guard let b = a.brain else { continue }; b.autonomy = false; b.idleBlocked = true }
        }
        switch cafe.phase {
        case .arriveIn, .menu:
            for a in actors {
                guard var t = book.hopIn[a.id] else { continue }
                t -= dt
                if t <= 0 {
                    book.hopIn[a.id] = nil
                    if let b = a.brain, b.commandedIdle == nil, b.idleState.kind == nil, case .none = b.script { b.startHopPlay(sim: a.sim, distance: 0.0001) }
                } else { book.hopIn[a.id] = t }
            }
        case .eating:
            if actors.count == 1 { tickGroup(actors, dt: dt) }     // the stage only runs tickOthers (and so tickGroup) with 2+ Jelbies
            let finished = groupWanted == nil && !group.isActive && groupQueue.isEmpty          // (the café table stays out for the lounge)
            tickCafeZoomies(actors, dt: dt)          // (a latte drinker who is done and released dashes now; the others go on eating)
            if finished { cafeServingFinished() }
        case .cheer:
            tickCafeZoomies(actors, dt: dt)
            for a in actors {
                guard var t = book.cheerIn[a.id] else { continue }
                t -= dt
                if t <= 0 { book.cheerIn[a.id] = nil; cafeCheer(a) } else { book.cheerIn[a.id] = t }
            }
        case .lounge, .done:
            tickCafeLounge(actors, dt: dt)
        default: break
        }
        cafeHoldFinished(actors)
        CafeCalmProbe.shared.tick(self, actors, dt: dt)
        CafeTableProbe.shared.tick(self, dt: dt)
        if cafe.phase == .arriveIn || cafe.phase == .menu || cafe.phase == .eating || cafe.phase == .cheer || cafe.phase == .lounge || cafe.phase == .done { tickCafeTalk(actors, dt: dt); tickCafeCrowd(actors, dt: dt) }
    }

    // MARK: the world swaps (under the white)

    private func cafeSwap(_ dest: CafeTrip.Dest) {
        let book = cafeBook
        let actors = book.actors
        switch dest {
        case .cafe:
            #if targetEnvironment(simulator)
            tripArriveStart("cafe")
            #endif
            book.homes = [:]; book.autonomy = [:]; book.arena = [:]; book.ate = [:]; book.hopIn = [:]; book.cheerIn = [:]; book.zoomT = [:]; book.zoomOver = [:]; book.zoomed = []; book.charged = 0
            for a in actors {
                guard let brain = a.brain else { continue }
                book.homes[a.id] = a.floor; book.autonomy[a.id] = autonomySnapshot(a.id, brain); book.arena[a.id] = a.sim.arenaRadius
                brain.abortAll(a.sim, a.skinner)
                brain.commandedIdle = nil; brain.commandedDecor = nil; brain.commandedFlip = false
            }
            RoomLayout.apply(RoomCatalog.cafe)
            if GameCamera.refreshRoam(aspect: GameCamera.aspect) != nil {
                for a in actors where a.sim.arenaRadius.isFinite { a.sim.arenaCenter = GameCamera.arenaCenter; a.sim.arenaRadius = GameCamera.arenaRadius }
            }
            syncDecor()
            // the café table is out from the start, empty: the Jelbies already stand at it (the food is set down on it at Order)
            book.regularsPending = true; book.regulars = []; book.regularVisitors = []; book.regularIdle = [:]; book.regularHome = [:]; book.lastTreatByPlace = [:]
            book.thought = nil; book.thoughtT = 3; book.chatT = 1.5; book.lastSpeaker = nil; book.replyIn = [:]; book.lounged = false; book.loungeIdle = [:]; book.servingOpen = false
            cafe.special = cafeSpecial
            dining.reset()
            dining.tableSkin = { n in FoodMeshes.mesh(id: n == 3 && DiningLayout.ends ? "cafetable_ends" : "cafetable_\(n)") }          // (the ends table for the ends layout: tools/make_cafetable_ends)
            let diners = actors.filter { $0.brain != nil }.prefix(DiningGroup.maxDiners)
            let n = max(diners.count, 1)
            if n == 3, DiningGroup.cafeEnds { DiningLayout.ends = true; DiningLayout.sideX = 1.3; DiningLayout.reachFood = true; DiningLayout.endsYaw = DiningLayout.cafeEndsYaw }          // (the ENDS layout at the café too: `-CafeEnds 1`, see DiningGroup.cafeEnds)
            let layout = DiningLayout.make(n: n)
            // the table sits well back (portrait) or to the left (landscape) so the order card never covers the Jelbies
            let aspect = GameCamera.aspect
            let want: [SIMD2<Float>] = aspect < 1 ? [SIMD2(0, -1.35), SIMD2(0, -0.9), SIMD2(0, -0.4)] : [SIMD2(-2.1, 0.2), SIMD2(-1.8, 0.4), SIMD2(-1.5, 0.6), SIMD2(-1.2, 0.9)]
            // cafe-busy-r1: the table of this visit is drawn from the candidates that are clear and on screen (the middle one most often); the old first-clear spot is the fallback
            book.crowd.seed = Self.cafeSeedArg ?? UInt64.random(in: 1...UInt64.max)
            // cafe-tables-r1: a table whose end seat the floor rules would push sideways is no candidate: that Jelmiko ended up half inside it (a portrait left-hand table put an end seat 0.43 off the stand, 0.45 from the table)
            let seatsReachable: (SIMD2<Float>) -> Bool = { o in layout.places.allSatisfy { DiningSpot.placeReachable(o + $0.rel + SIMD2(0, GameCare.eatCloser)) } }
            let pick = Self.cafePlayerTable(landscape: aspect >= 1, seed: book.crowd.seed) { DiningSpot.isClear(origin: $0, layout: layout, of: SIMD2(99, 99), aspect: aspect) && seatsReachable($0) }
            book.crowd.playerTable = pick ?? -1
            book.origin = pick.map { CafeTables.playerTables(landscape: aspect >= 1)[$0].centre } ?? want.first { DiningSpot.isClear(origin: $0, layout: layout, of: SIMD2(99, 99), aspect: aspect) } ?? DiningSpot.choose(bob: SIMD2(99, 99), layout: layout)
            dining.spawn(serving: CafePlate.emptyTable, n: n, bobAt: SIMD2(99, 99), forcedOrigin: book.origin)
            book.tableOut = true
            let order: [Int] = n == 3 ? [1, 0, 2] : Array(0..<n)          // left, middle, right
            book.stands = [:]; book.chatYaw = [:]; book.turnCool = [:]
            for (k, a) in diners.enumerated() {
                let pl = layout.places[order[k]]
                var st = book.origin + pl.rel
                st.y += GameCare.eatCloser
                book.stands[a.id] = st
                book.chatYaw[a.id] = (DiningLayout.ends && order[k] != 0) || n < 3 ? pl.yaw : nil          // (cafe-straw-r1: the two ends keep facing each other across the table, also in the lounge)
                rehome(a, at: st)
                guard let brain = a.brain else { continue }
                brain.autonomy = false; brain.idleBlocked = true; brain.restTimer = 0.4
                brain.startTurn(to: pl.yaw, sim: a.sim)
                if DiningLayout.ends { brain.reserved = true; brain.mealFaceYaw = pl.yaw }          // (the ends layout: he keeps his three-quarter place yaw while he waits, instead of turning to the camera)
                brain.face(.excited, hold: 1.5)
                book.hopIn[a.id] = 0.35 + Float(k) * CafeTuning.arriveHopStagger
            }
            if select.phase != .none { select.cancel() }
        case .home:
            cafeRegularsLeave()
            // leaving at any point: an open serving is dropped (what was eaten stays paid; nothing eaten = the Drops come back), the café table goes
            if book.servingOpen {
                cancelGroup()
                let atePieces = book.ate.values.reduce(0, +)
                if CafeTuning.refundIfNothingEaten, atePieces == 0, book.charged > 0 { refundCafeOrder(book.charged) }
                for (id, n) in book.ate where n > 0 { needs(for: id).gain(.attention, CafeTuning.attentionBonus) }
                book.servingOpen = false
            }
            groupWanted = nil
            dining.reset()
            DiningLayout.ends = false; DiningLayout.sideX = 1.11; DiningLayout.reachFood = false; DiningLayout.endsYaw = DiningLayout.homeEndsYaw
            book.tableOut = false; book.stands = [:]; book.thought = nil; book.replyIn = [:]; book.lounged = false; book.loungeIdle = [:]
            RoomLayout.apply(RoomCatalog.def(store.currentRoom))
            if GameCamera.refreshRoam(aspect: GameCamera.aspect) != nil {
                for a in actors where (book.arena[a.id] ?? a.sim.arenaRadius).isFinite { a.sim.arenaCenter = GameCamera.arenaCenter; a.sim.arenaRadius = GameCamera.arenaRadius }
            }
            dining.tableSkin = nil
            syncDecor()
            var taken: [SIMD2<Float>] = []
            for a in actors {
                guard let brain = a.brain else { continue }
                brain.abortAll(a.sim, a.skinner)
                brain.reserved = false; brain.mealFaceYaw = nil; brain.mealYawHint = nil
                brain.commandedIdle = nil
                var spot = book.homes[a.id] ?? Self.greetSpot(a.id)
                if taken.contains(where: { simd_distance($0, spot) < 1.5 }) {
                    spot = [SIMD2<Float>(-1.6, 0.4), SIMD2(1.6, 0.4), SIMD2(0, -1.0), SIMD2(-1.8, -1.2)].first { s in !taken.contains { simd_distance($0, s) < 1.5 } } ?? spot
                }
                spot = brain.fixed(spot)
                taken.append(spot)
                rehome(a, at: spot)
                brain.autonomy = book.autonomy[a.id] ?? true
                brain.idleBlocked = false
                brain.restTimer = 2
            }
            for id in book.homes.keys {
                guard let n = jelly(id)?.needs else { continue }
                n.holdBodyNeeds = false
                if let was = book.needsAtLeave[id] { n.gain(.hunger, max(0, was[0] - n.level(.hunger))); n.gain(.thirst, max(0, was[1] - n.level(.thirst))) }          // (a floor: never lower than when he left)
            }
            book.needsAtLeave = [:]          // (no trip-clock time skip for the café: the outing costs nothing; the Park and the Spa keep theirs)
            book.homes = [:]; book.autonomy = [:]; book.arena = [:]; book.hopIn = [:]; book.cheerIn = [:]; book.zoomT = [:]; book.zoomOver = [:]; book.zoomed = []; cafe.holdCheer = false; book.hooks = nil; book.plate = nil; book.ate = [:]; book.charged = 0
        }
    }

    // MARK: ordering

    /// The Jelbies at the table (roster ids), in order.
    var cafeDinerIDs: [Int] {
        let ids = cafeBook.actors.filter { $0.brain != nil }.map(\.id)
        return ids.isEmpty ? jellies.map(\.id) : ids
    }

    /// Order for the table. Returns the friendly refusal when a full Jelbie ordered food or the Drops are short (nothing is charged, the card shows it); nil = ordered (or ignored: not at the menu).
    /// A full stamp card makes the order free (and the card starts again); any other order earns a stamp.
    @discardableResult
    func orderCafe(_ o: CafeOrder) -> String? {
        guard cafe.phase == .menu else { return nil }
        let ids = Array(cafeDinerIDs.prefix(DiningGroup.maxDiners))
        guard o.isComplete(jellies: ids) else { return nil }
        for id in ids {          // food is for the hungry: a full Jelbie can only have a drink (nothing is ever wasted)
            if let t = o.treat(for: id), !CafeRules.canOrder(t, tier: needs(for: id).tier(.hunger)) {
                AudioHub.shared.play(.notEnough)
                return "\(jelly(id)?.name ?? "Your Jelmiko")'s full. Pick a drink!"
            }
        }
        let free = cafe.stamps.isFull
        let total = free ? 0 : o.total(jellies: ids, special: cafeSpecial)
        if let why = CafeOrder.refusal(total: total, wallet: bath.wallet.count) { AudioHub.shared.play(.notEnough); return why }
        guard total == 0 || bath.wallet.spend(total) else { return nil }
        let book = cafeBook
        book.serial += 1
        book.charged = total; book.ate = [:]; book.servingOpen = true
        cafe.charged = total; cafe.wasFree = free; cafe.served = []
        cafe.stamps.recordOrder()          // (a free order resets the card; the others earn a stamp, with the chime)
        if !free { AudioHub.shared.play(.perkSparkle, volume: 0.8) }
        let plate = CafePlate(order: o, serial: book.serial)
        book.plate = plate
        book.hooks = CafeServingHooks(
            pay: { [weak self] id, k in
                guard let self else { return }
                let t = o.treat(for: id)
                let drink = t.map { CafeMenu.treat($0).category == .drink } ?? false
                self.needs(for: id).fill(drink ? .thirst : .hunger, pieces: k, remaining: max(CafeTuning.piecesPerTreat - self.cafeBook.ate[id, default: 0], 1))          // (the same amount per piece as at home: food fills hunger, a drink thirst)
                if let t { self.cafeAte(jelly: id, treat: t, pieces: k) }
            },
            seated: { ids, placeOf in
                var by: [Int: CafeTreatID] = [:]
                for (i, id) in ids.enumerated() where placeOf.indices.contains(i) { if let t = o.treat(for: id) { by[placeOf[i]] = t } }
                plate.treatByPlace = by
            })
        beginCafeServing(plate.consumable())
        cafe.ordered(o)
        return nil
    }

    /// Nothing was eaten: the Drops come back and so does the stamp this paid order earned (a free order charged 0, so never lands here).
    private func refundCafeOrder(_ charged: Int) {
        bath.wallet.add(charged, silent: true)
        cafe.stamps.set(cafe.stamps.card.count - 1)
    }

    /// A Jelbie ate `pieces` more of `treat`: condition, the perk (a longer one than the store's) and, for sugar-rush zoomies, the run once he is home. Never touches the bag.
    func cafeAte(jelly id: Int, treat: CafeTreatID, pieces: Int) {
        guard pieces > 0, let prof = jelly(id) else { return }
        let t = CafeMenu.treat(treat)
        let first = cafeBook.ate[id, default: 0] == 0
        cafeBook.ate[id, default: 0] += pieces
        if cafeBook.ate[id, default: 0] >= CafeTuning.piecesPerTreat {
            cafe.served.insert(id)
            if t.category == .food { needs(for: id).fill(.thirst, pieces: 1, remaining: 1) }          // (a finished food order also had the table's cup, so he is not thirsty at home: once per treat, the same full amount as a home drink)
        }
        let share = Float(pieces) / Float(CafeTuning.piecesPerTreat)
        prof.stats.nudge(t.condition.mapValues { $0 * ConditionTuning.mealScale * share }, food: t.name)
        if first {
            bondEarn(.meal, slot: id, story: ["where": "cafe"])          // (the relationship: a café treat is a meal, once per treat)
            let fresh = !prof.perks.isActive(t.perk)
            let dur = t.perk.raceOnly ? t.perk.duration : t.perk.duration * CafeTuning.perkDurationMul
            prof.perks.grant(t.perk, duration: max(dur, prof.perks.remaining(t.perk)))          // (never cuts a longer one short, as at home)
            if fresh { AudioHub.shared.play(.perkSparkle, volume: 0.9) }
            if t.perk == .zoomies { zoomiesDue.insert(id) }
            // (no café burst: they stay at their tables to sip and chat; the .zoomies perk brings the run once home)
        }
    }

    // MARK: the end of the serving, the cheer

    private func cafeServingFinished() {
        let book = cafeBook
        let atePieces = book.ate.values.reduce(0, +)
        for (id, n) in book.ate where n > 0 { needs(for: id).gain(.attention, CafeTuning.attentionBonus) }
        if CafeTuning.refundIfNothingEaten, atePieces == 0, book.charged > 0 { refundCafeOrder(book.charged) }
        if let p = book.plate { book.lastTreatByPlace = p.treatByPlace }
        book.hooks = nil; book.plate = nil; book.servingOpen = false
        for id in book.ate.keys where (book.ate[id] ?? 0) > 0 { cafe.served.insert(id) }
        cafe.servingEnded()
        book.cheerIn = [:]
        for (k, a) in book.actors.enumerated() where a.brain != nil && book.zoomT[a.id] == nil && !book.zoomed.contains(a.id) { book.cheerIn[a.id] = Float(k) * CafeTuning.cheerStagger }
        cafe.holdCheer = !book.zoomT.isEmpty
    }

    /// The baby latte's café zoomies: the Jelbie runs the usual zoomies dash again and again (each goal is a random spot on the café's walkable floor, so the
    /// colliders - booth, counter, bistro table - and the other Jelbies are avoided) for his 6...10 s, then sits back. The home path (syncPerks) is blocked
    /// during trips, so this is the café-safe twin; the .zoomies perk still brings the home run later.
    private func tickCafeZoomies(_ actors: [JellyActor], dt: Float) {
        let book = cafeBook
        for a in actors {
            guard var left = book.zoomT[a.id], let b = a.brain else { continue }
            // during the serving he starts the moment his own treat is down and he is released (not while still a held diner / waiting for a sitting)
            if cafe.phase == .eating, groupHolds(a.id) { continue }
            left -= dt
            let idle = b.commandedIdle == nil && b.idleState.kind == nil && { if case .none = b.script { return true } else { return false } }()
            if left > 0 {
                book.zoomT[a.id] = left
                if idle { b.commandedIdle = .zoomies }
            } else if idle || (book.zoomOver[a.id, default: 0] + dt) > 4 {          // (a dash in flight finishes first; never wait more than 4 s)
                book.zoomT[a.id] = nil; book.zoomOver[a.id] = nil; book.zoomed.insert(a.id)
                if !idle { b.abortAll(a.sim, a.skinner) }
                b.commandedIdle = .sit
                b.face(.excited, hold: 2)
                b.blushBump(hold: 2, peak: 0.6)
                touchPlay?.spawnHeart(now: CACurrentMediaTime())
                AudioHub.shared.chirp(jelly: a.id, .happy, src: "cafe")
            } else { book.zoomT[a.id] = left; book.zoomOver[a.id, default: 0] += dt }
        }
        cafe.holdCheer = !book.zoomT.isEmpty
    }

    /// A happy reaction: the jump for joy, a blush, an excited face, a heart and a chirp (existing moves only).
    private func cafeCheer(_ a: JellyActor) {
        guard let b = a.brain else { return }
        if Self.cafeCalmOff {
            b.abortAll(a.sim, a.skinner)
            b.commandedIdle = .joy
            b.postEvent(.joyJump)
        }          // (cafe-busy-r1: no jump, no abort: they stay seated and calm after the treat; the glow, face, heart and chirp remain)
        b.blushBump(hold: 3, peak: 0.8)
        b.face(.excited, hold: 2.5)
        touchPlay?.spawnHeart(now: CACurrentMediaTime())
        AudioHub.shared.chirp(jelly: a.id, .happy, src: "cafe")
    }
}
