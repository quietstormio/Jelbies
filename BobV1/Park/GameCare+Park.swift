//
//  GameCare+Park.swift
//  The park outing: the glue between the trip (Park/ParkTrip.swift), the park room (RoomCatalog.park, applied under the white fade WITHOUT moving in), the camera
//  (GameCamera.configurePark), the visitors (Park/ParkBook.swift; their bodies are the stage's `parkActors`) and the Jelbies that went.
//
//  Who is there: the Jelbies the player picked (1...3) and 2...4 visitors, never more than five. The other Jelbies stay home (hidden, still). Everybody roams with the
//  usual brains (variety, socials, greetings); the visitors' looks (a signature, a worn item) are ticked here with the same wardrobe and feature sets the Jelbies use.
//  Friendship: points for every second a Jelbie is near a visitor (faster while the two play together). Love: the Love need (the one petting fills) rises at twice the
//  petting rate while a Jelbie plays near a friend, with a daily cap. A best friend may bring a gift, once a day. All saved on the device (ParkBook); no network.
//

import Foundation
import QuartzCore
import simd

/// What GameCare keeps while the park trip is on.
@MainActor
final class ParkWork {
    /// Who was ASLEEP at home when the trip left (and so was never touched: no wake, no move). The way back keys on this set, not on who happens to be asleep then:
    /// a stay-home who was awake at departure was moved like everybody, and gets put back on the home floor even if he dozed off meanwhile (his sleep kept).
    var stayedAsleep: Set<Int> = []
    var homes: [Int: SIMD2<Float>] = [:]
    var autonomy: [Int: Bool] = [:]
    var arena: [Int: Float] = [:]
    var owed: [Int: Float] = [:]
    /// The visit's gift (ParkGifts.swift): 0 none planned, 1 waiting to start, 2 the friend is walking over. Who gives (index in the cast), to whom (roster slot), timers.
    var giftState = 0
    var giftWait: Float = 0, giftT: Float = 0
    var giftGiver = 0, giftSlot = 0
    var giftNicer = false
    var saveT: Float = 0
    /// Love (attention) of each Jelmiko who came, at the moment the trip left: the visit never ends below it (`ParkLove.keepAtLeast`, applied after the trip clock on the way home).
    var loveAtStart: [Int: Float] = [:]
    var homeT: Float = 0          // (capture aid `-ParkGoHomeAfter`)
    var loveLogVisit: Float = 0          // (capture aid `-ParkLoveLog 1`)
    /// The player's own toys that came along (ParkToys.ownToys): added to the park's decor list while the visit lasts.
    var ownToys: [PlacedDecor] = []
    /// Seconds into the visit until a visitor starts the first hopscotch turn (so it is never a long wait; nil = done / not planned). The others join by the court's own invitation.
    var hopHost: Float?
    /// The friendly social last paid its start bonus, by Jelbie slot (the session's identity).
    var friendSession: [Int: ObjectIdentifier] = [:]
    /// best-friend-r1: pairs (home body id * 100 + visitor body id) that have had their first greeting this visit, and seconds into the visit.
    var bondGreeted: Set<Int> = []
    var bondT: Float = 0
    /// Shared seesaw rides / hopscotch lines with a visitor (ParkSharedPlay.swift): the visit's awards so far.
    var shared = SharedPlayTracker()
    nonisolated deinit {}
}

extension GameCare {
    func wirePark() {
        park.onSwap = { [weak self] dest in self?.parkSwap(dest) }
        park.onRefresh = { [weak self] in self?.campRefresh() }          // (Camp: Park/GameCare+Camp.swift)
    }

    /// The bodies of the Jelbies that did not come along are away while the park is on.
    func parkHides(_ id: Int) -> Bool { (park.inScene && id < jellies.count && !parkBook.comers.contains(id)) || volleyHides(id) || groomHides(id) || raceHides(id) || showStaysHome(id) }

    // MARK: blockers and the request

    /// Why the park cannot be entered now (the friendly line); nil = it can.
    func parkBlocker() -> String? {
        if park.active { return CafeBlock.busy.message }
        guard let b = cafeBlocker(), b != .noDrops else { return nil }
        return b == .night ? "It's bedtime, so the park is closed. It opens in the morning!" : b.message
    }

    /// The special species (anything but the four starters) the player has UNLOCKED, as far as the park can tell: one is owned right now, or was owned on an earlier park visit (remembered in the defaults). Only these may come, rarely (`pickCast`).
    static func parkUnlockedSpecials(owned: [Int], defaults: UserDefaults = .standard) -> Set<Int> {
        var s = Set((defaults.array(forKey: "ParkSpecialsUnlocked") as? [Int] ?? []).filter { $0 >= JellyRoster.characterCount && $0 < JellyRoster.knownCount })
        s.formUnion(owned.filter { $0 >= JellyRoster.characterCount && $0 < JellyRoster.knownCount })
        defaults.set(Array(s).sorted(), forKey: "ParkSpecialsUnlocked")
        return s
    }

    #if targetEnvironment(simulator)
    nonisolated(unsafe) static var startParkPending = UserDefaults.standard.integer(forKey: "StartPark") != 0
    nonisolated(unsafe) static var startParkFrames = 0
    nonisolated(unsafe) static var parkLoopWait = false
    nonisolated(unsafe) static var parkLoopLeft = UserDefaults.standard.integer(forKey: "ParkLoop")
    /// Capture aid: `-StartHopscotch 1` has the first Jelbie who came start the hopscotch ~4 s into the park, `-StartSlide 1` the slide.
    nonisolated(unsafe) static var demoToys: [(key: String, kind: DecorKind, move: IdleKind)] = {
        let all: [(key: String, kind: DecorKind, move: IdleKind)] = [("StartHopscotch", DecorKind.hopscotch, IdleKind.decorHopscotch), ("StartSlide", DecorKind.slide, IdleKind.decorSlide)]
        var out = all.filter { UserDefaults.standard.integer(forKey: $0.key) != 0 }
        // `-StartToy <kind>`: the first Jelbie who came goes to that piece (bring it with `-ParkToys <kind>`; any DecorKind raw value)
        for n in (UserDefaults.standard.string(forKey: "StartToy") ?? "").split(separator: ",") {          // (a comma list: one after the other, ~12 s apart, each sent to a different Jelbie of the ones who came)
            if let k = DecorKind(rawValue: String(n)), let m = k.interaction { out.append((key: "StartToy", kind: k, move: m)) }
        }
        return out
    }()
    /// Capture aid: `-ParkSpots "x,z;x,z"` puts the Jelbies who came on these floor spots at the park's start (in the order they came) instead of the entry row.
    nonisolated(unsafe) static var demoSpots: [SIMD2<Float>] = (UserDefaults.standard.string(forKey: "ParkSpots") ?? "").split(separator: ";").compactMap { s in
        let v = s.split(separator: ",").compactMap { Float($0) }
        return v.count == 2 ? SIMD2<Float>(v[0], v[1]) : nil
    }
    nonisolated(unsafe) static var demoToyFrames = 0
    nonisolated(unsafe) static var demoToyServed = 0
    /// Capture aid: `-StartParkPlay ball|wand` opens Play mode with that toy ~5 s into the park (the picker needs a tap, which a command line cannot do).
    nonisolated(unsafe) static var demoPlay = UserDefaults.standard.string(forKey: "StartParkPlay")
    nonisolated(unsafe) static var demoPlayFrames = 0
    nonisolated(unsafe) static var demoGuestCard = UserDefaults.standard.integer(forKey: "GuestCard") != 0
    nonisolated(unsafe) static var demoGift = UserDefaults.standard.string(forKey: "StartParkGift")
    nonisolated(unsafe) static var demoGiftHold = UserDefaults.standard.integer(forKey: "StartParkGiftHold") != 0
    nonisolated(unsafe) static var demoGiftFrames = 0, demoGiftShown = false
    /// Capture aid (`-ParkTrace 1`): logs every change of what a Jelbie / visitor does with a piece (kind, piece, hopscotch square / slide stage), for the proof sequences.
    nonisolated(unsafe) static var traceLast: [Int: String] = [:]
    nonisolated(unsafe) static var traceOn = UserDefaults.standard.integer(forKey: "ParkTrace") != 0
    func parkTrace(_ bodies: [JellyActor]) {
        for a in bodies {
            guard let b = a.brain else { continue }
            var s = "-"
            if let k = b.idleState.kind, BlobBrain.decorKinds.contains(k) || k == .hopscotch {
                let pk = DecorField.shared.foot(b.idleState.decorUID)?.kind.rawValue ?? "?"
                s = "\(k) piece=\(pk)#\(b.idleState.decorUID)"
                if k == .decorHopscotch || k == .decorSlide { s += " stage=\(b.idleState.slideStage) step=\(b.idleState.slideStep)" }
                else { s += " phase=\(b.idleState.phase)" }
            }
            if Self.traceLast[a.id] != s { Self.traceLast[a.id] = s; NSLog("[trace] %.1f body=%d %@ at (%.1f,%.1f)", CACurrentMediaTime().truncatingRemainder(dividingBy: 10000), a.id, s, a.floor.x, a.floor.y) }
        }
        enum CrowdState { nonisolated(unsafe) static var last: Double = 0; nonisolated(unsafe) static var anchor: [Int: (t: Double, p: SIMD2<Float>)] = [:]; nonisolated(unsafe) static var stage: [Int: (stage: Int, since: Double)] = [:] }
        // `[crowd]` (park-crowd-r1): at most once a second, one line per pair closer than 0.80 x jellyGap and one per walker that has not moved 0.25 m in 3 s
        let now = CACurrentMediaTime()
        guard now - CrowdState.last >= 1 else { return }
        CrowdState.last = now
        let gap = MelonController.jellyGap
        for (i, a) in bodies.enumerated() {
            guard let b = a.brain else { continue }
            for c in bodies[(i + 1)...] {
                guard let d = c.brain else { continue }
                let dist = simd_distance(a.floor, c.floor)
                guard dist < 0.8 * gap else { continue }
                let soc = (b.social != nil && b.social === d.social) ? "\(b.social!.kind.rawValue)/\(b.social!.phase)" : "-"
                NSLog("[crowd] t %.0f pair %d-%d d=%.2f social=%@ pass=%d idle=%@/%@", now.truncatingRemainder(dividingBy: 10000), a.id, c.id, dist, soc, (b.socialBook.passThrough || d.socialBook.passThrough) ? 1 : 0, String(describing: b.idleState.kind), String(describing: d.idleState.kind))
            }
            var walking = b.activity == .walking || b.activity == .coming
            if case .walk = b.script { walking = true }
            if let old = CrowdState.anchor[a.id], now - old.t >= 3 {
                if walking, simd_distance(old.p, a.floor) < 0.25 { NSLog("[crowd] t %.0f stuck body=%d at (%.1f,%.1f) social=%@ idle=%@", now.truncatingRemainder(dividingBy: 10000), a.id, a.floor.x, a.floor.y, b.social.map { "\($0.kind.rawValue)/\($0.phase)" } ?? "-", String(describing: b.idleState.kind)) }
                CrowdState.anchor[a.id] = (now, a.floor)
            } else if CrowdState.anchor[a.id] == nil { CrowdState.anchor[a.id] = (now, a.floor) }
        }
        // `[crowd] slide` (park-crowd-r2): one line per second for every body on the slide: stage, phase, seconds in this stage, position, bodies within peerGap of the landing, nearest body
        if let sf = DecorField.shared.foot(ParkToys.slideUID) {
            let landing = sf.centre + sf.turned(SIMD2(0, BlobBrain.slideAt(BlobBrain.slideLength).z))
            for a in bodies {
                guard let b = a.brain, b.idleState.kind == .decorSlide else { CrowdState.stage[a.id] = nil; continue }
                let stg = b.idleState.slideStage
                if CrowdState.stage[a.id]?.stage != stg { CrowdState.stage[a.id] = (stg, now) }
                let others = bodies.filter { $0.id != a.id }
                let near = others.filter { simd_distance($0.floor, landing) < b.peerGap }.count
                let nearest = others.map { simd_distance($0.floor, a.floor) }.min() ?? 99
                NSLog("[crowd] slide t %.0f body=%d stage=%d phase=%d in_stage=%.0fs at (%.1f,%.1f) bodies_within_peerGap_of_landing=%d nearest=%.2f", now.truncatingRemainder(dividingBy: 10000), a.id, stg, b.idleState.phase, now - (CrowdState.stage[a.id]?.since ?? now), a.floor.x, a.floor.y, near, nearest)
            }
            // `[crowd] foot` (park-crowd-r4): every body within peerGap + 0.5 of the landing, once a second
            for a in bodies {
                guard let b = a.brain, simd_distance(a.floor, landing) < b.peerGap + 0.5 else { continue }
                NSLog("[crowd] foot id=%d pos=(%.2f,%.2f) script=%@ dLanding=%.2f dBox=%.2f asked=%@", a.id, a.floor.x, a.floor.y, b.scriptKindName, simd_distance(a.floor, landing), sf.distance(a.floor), BlobBrain.slideFootAsked[b.steerID].map { String(format: "%.1f", $0) } ?? "-")
            }
        }
    }
    #endif

    /// The Town's Park row: blocked = a friendly toast; else the picker (who comes along) opens.
    func requestPark() {
        if let why = parkBlocker() {
            park.say(why)
            AudioHub.shared.play(.notEnough)
            return
        }
        select.cancel(); cutWelcomeHome(); queued.removeAll(); callRunning = false
        voice.cancel()
        park.openPicker(all: Array(jellies.indices))
    }

    /// The picker's "Go to the park".
    func startPark() {
        guard park.picking, !park.picked.isEmpty else { return }
        select.cancel()
        let who = park.picked
        park.cancelPicker()
        let go = { [weak self] in
            guard let self else { return }
            let resume = { [weak self] in guard let self else { return }; self.park.resume(picked: who); for s in who { self.bondEarn(.park, slot: s) } }          // (the relationship: a park visit, for each who goes)
            if self.outingGate(who, again: resume) { return }
            resume()
        }
        if wakeForTrip(who, then: go) { return }          // by day a sleeper never refuses the trip: the short wake, then everybody runs out together (GameCare+Outing.swift)
        go()
    }

    var parkFadeBlocked: Bool {
        race.active || show.active || volley.active || raceWait != nil || showBook.wait != nil || bath.active || focus.isActive || trayOut || dining.phase != .absent || groupActive || arranging || cafe.active
            || (park.place == .park && parkBook.roster.contains { park.picked.contains($0.id) && $0.brain?.isSleeping == true })          // (only one who is GOING blocks the fade; a sleeper who stays home, like Camp's, just stays asleep, hidden)
    }

    // MARK: per fixed step

    /// Once per fixed step (the stage calls it with every Jelbie of the room, after the others).
    func tickPark(_ actors: [JellyActor], dt: Float) {
        parkBook.roster = actors
        tickGuest(actors, dt: dt)          // a friend over at home (GameCare+Guest.swift)
        #if targetEnvironment(simulator)
        tickCampStart()          // capture aid `-StartCamp 1` (Park/GameCare+Camp.swift)
        tickStartTrip()          // capture aid `-StartTrip race|show|cafe` (Park/ParkSlideProbe.swift)
        if Self.demoGuestCard, guestBook.present, !guestBook.card { guestBook.card = true }          // capture aid (w2-park): `-GuestCard 1` opens the guest's card at home as soon as the friend is over (with `-SeedFriends 12 -InviteGuest 1`)
        // capture aid: `-StartPark 1` goes straight to the park once the room is up. It RETRIES (every ~0.75 s, not while an outing is walking) until the park opens: a single shot at frame 90 failed
        // whenever parkBlocker() said no at that moment (a Jelbie mid-meal / asleep / the room moving / voice listening). The real gate rules are untouched; this only repeats the request.
        if Self.parkLoopWait, park.phase == .off { Self.parkLoopWait = false; Self.startParkPending = true; Self.startParkFrames = 0 }          // (capture aid `-ParkLoop`: the trip is over, go again)
        if Self.startParkPending {
            if park.phase != .off { Self.startParkPending = false }
            else {
                Self.startParkFrames += 1
                if Self.startParkFrames > 90, Self.startParkFrames % 45 == 0, !outing.running, !park.picking {
                    if let why = parkBlocker() { NSLog("[startpark] blocked at frame %d: %@", Self.startParkFrames, why) }
                    else { Self.startParkPending = false; requestPark(); startPark() }          // (issued once; only a BLOCKED request is retried)
                }
            }
        }
        #endif
        if park.active { for a in actors { a.brain?.sleepLocked = true } }
        // the pieces and toys are open to the ones who came and the visitors while the park plays (sleep and bedtime stay locked); cleared every step otherwise, so it never leaks home
        let playing = park.active && park.inScene && park.phase == .playing
        for (k, a) in actors.enumerated() { let was = a.brain?.outingPlay ?? false; a.brain?.outingPlay = playing && parkBook.comers.contains(k); if !was, a.brain?.outingPlay == true { a.brain?.parkVisitBegan(); if let ch = jelly(k)?.character { a.brain?.socialBook.parkFirst = !parkBook.visitors.contains { $0.level(with: ch) >= .friend } } } }          // (park-friend-r2: first friend still to come)
        for a in parkBook.actors { let was = a.brain?.outingPlay ?? false; a.brain?.outingPlay = playing; if !was, playing { a.brain?.parkVisitBegan() } }          // (parkfast-r1: the first social comes within a few seconds)
        park.step(dt: dt, blocked: park.phase == .goOut && parkFadeBlocked)
        guard park.active else { return }
        guard park.inScene else { return }
        #if targetEnvironment(simulator)
        if ParkSlideProbe.on, ParkSlideProbe.arriveT != nil, ParkSlideProbe.arriveTrip == "park" { parkArriveProbe(actors.enumerated().filter { parkBook.comers.contains($0.offset) }.map(\.element) + parkBook.actors, dt: dt) }          // (park-arrive-r1 capture aid)
        #endif
        let book = parkBook, work = book.work
        for (k, a) in actors.enumerated() {
            guard let b = a.brain else { continue }
            if book.comers.contains(k) { b.idleMood = .happy }
            else { b.autonomy = false; b.idleBlocked = true }
        }
        guard park.phase == .playing || park.phase == .arriveIn || (park.place == .camp && park.phase == .refreshIn) else { return }
        if park.place == .camp { tickCamp(dt: dt); return }          // (Camp: Park/GameCare+Camp.swift; no friendships, gifts, toys, save or bedtime call)
        tickVisitors(dt: dt)
        tickFriends(actors, dt: dt)
        tickBestFriendsPark(actors, dt: dt)          // (best-friend-r1)
        tickSharedPlay(actors, dt: dt)
        #if targetEnvironment(simulator)
        if !Self.demoToys.isEmpty, park.phase == .playing {
            Self.demoToyFrames += 1
            let sorted = book.comers.sorted()
            if Self.demoToyFrames == (Self.demoToyServed == 0 ? 240 : 720), !sorted.isEmpty, case let k = sorted[Self.demoToyServed % sorted.count], k < actors.count, let b = actors[k].brain {
                let d = Self.demoToys.removeFirst(); Self.demoToyFrames = 0; Self.demoToyServed += 1
                b.anticsEnabled = true; b.idleState.cooldown = 0
                if UserDefaults.standard.integer(forKey: "HopscotchJoin") != 0 { HopscotchTuning.joinChance = 1 }          // (a sure line for the capture)
                _ = b.startCommandedDecor(d.move, only: d.kind, actors[k].sim, actors[k].skinner)
            }
        }
        #endif
        #if targetEnvironment(simulator)
        if let m = Self.demoGift, park.phase == .playing {          // capture aid (w2-park): `-StartParkGift now` shows a friend's gift ~4 s into the park, `card` 1.5 s after a visitor's card opens; `-StartParkGiftHold 1` keeps it up
            Self.demoGiftFrames += 1
            let fire = m == "now" ? Self.demoGiftFrames == 240 : (park.card != nil && Self.demoGiftFrames > 90 && !Self.demoGiftShown)
            if fire {
                var rng = SystemRandomNumberGenerator()
                if let item = ParkGifts.pick(owns: { _ in false }, count: { _ in 0 }, nicer: false, using: &rng) { Self.demoGiftShown = true; park.showGift(friend: "Walnut", itemID: item.id) }
            }
            if Self.demoGiftHold, park.gift != nil { park.giftT = 0 }
        }
        #endif
        #if targetEnvironment(simulator)
        if ParkPosLog.on, park.phase == .playing { parkPosLog(actors.enumerated().filter { book.comers.contains($0.offset) }.map(\.element) + book.actors, dt: dt) }          // (park-open-r1 capture aid: Park/ParkPosLog.swift)
        if Self.traceOn, park.phase == .playing { parkTrace(actors.enumerated().filter { book.comers.contains($0.offset) }.map(\.element) + book.actors) }
        if ParkSlideProbe.busy, park.phase == .playing { parkSlideBusy(actors.enumerated().filter { book.comers.contains($0.offset) }.map(\.element) + book.actors) }          // (capture aid `-SlideBusy 1`)
        if ParkSlideProbe.on, park.phase == .playing || park.phase == .arriveIn { parkSlideProbe(actors.enumerated().filter { book.comers.contains($0.offset) }.map(\.element) + book.actors, dt: dt) }          // (park-slide-r3 capture aid: Park/ParkSlideProbe.swift)
        if let m = Self.demoPlay, park.phase == .playing {
            Self.demoPlayFrames += 1
            if m != "wand", play.active, play.phase == .inHand, play.camBlend > 0.95, Self.demoPlayFrames > 420, Self.demoPlayFrames % 240 == 0 {          // (a flick at the middle every 4 s: the ball flies, a Jelbie heads / kicks it back)
                let sz = play.viewSize, dx: CGFloat = [0, -0.18, 0.2, 0.05][(Self.demoPlayFrames / 240) % 4] * sz.width
                var vel = CGVector(dx: dx * 2, dy: -sz.height * 1.8)
                if UserDefaults.standard.integer(forKey: "PlayDemoAim") != 0 {          // (play-spread-r3 capture aid: aimed at one Jelmiko's head, like a real flick)
                    let line = play.jellies
                    if !line.isEmpty {
                        let who = line[(Self.demoPlayFrames / 240) % line.count]
                        if let head = GameCamera.screenPoint(floor: who.pos, y: who.headTop, size: sz) {
                            let from = CGPoint(x: sz.width * 0.5, y: sz.height * 0.83), ddx = head.x - from.x, ddy = head.y - from.y, L = hypot(ddx, ddy)
                            if L > 20 { let spd = (L / sz.height) / CGFloat(TossAim.reach); vel = CGVector(dx: ddx / L * spd * sz.height, dy: ddy / L * spd * sz.height) }
                        }
                    }
                }
                play.flick(from: CGPoint(x: sz.width * 0.5, y: sz.height * 0.83), velocity: vel)
            }
            if Self.demoPlayFrames == 300 { if m == "wand" { beginPlay(wand: BubbleWand.shared); BubbleWand.shared.startDemo(mode: 2, care: self) } else { beginPlay(ball: m == "beach" ? .beachball : (m == "soccer" ? .soccerball : .ball)) } }          // (play-spread-r3 capture aid: -StartParkPlay beach | soccer)
        }
        #endif
        if park.phase == .playing, let t = work.hopHost {          // the first hopscotch turn: a visitor who is free goes (the line's invitation brings the others)
            work.hopHost = t - dt
            if t - dt <= 0 {
                let free = book.actors.filter { a in a.brain.map { $0.idleState.kind == nil && $0.scriptIsNone && !$0.held } ?? false }
                if let a = free.randomElement(), let b = a.brain, b.startCommandedDecor(.decorHopscotch, only: .hopscotch, a.sim, a.skinner) { work.hopHost = nil } else { work.hopHost = 3 }
            }
        }
        work.saveT += dt
        if work.saveT >= ParkTuning.saveEvery { work.saveT = 0; book.save() }
        if park.phase == .playing, isBedtimeHours { park.homeLine = "It's getting late, let's head home."; park.goHome() }          // (the old "Time to go home!" line was up for 0.4 s at the park, then showed at home after the wipe: say what happened once they ARE home)
    }

    /// The visitors: their mood, their signature and worn item (the same wardrobe / feature sets the Jelbies use, keyed by their body id).
    private func tickVisitors(dt: Float) {
        let book = parkBook
        for (a, vid) in zip(book.actors, book.cast) {
            guard let v = book.visitor(vid) else { continue }
            visitorLook(a, v, dt: dt)
        }
    }

    /// One visitor's looks for this step (the park's visitors, and the guest at home).
    func visitorLook(_ a: JellyActor, _ v: ParkVisitor, dt: Float, sleepLocked: Bool = true, role: WearRaceRole = .none, outfit worn: [WearSlot: WearLook]? = nil) {
        guard let b = a.brain else { return }
        b.idleMood = .happy
        b.sleepLocked = sleepLocked
        b.feature = v.signature
        var outfit: [WearSlot: WearLook] = [:]
        if let worn { outfit = worn } else if let w = v.wear { outfit[w.slot] = w }          // (a Show rival wears her whole outfit)
        wardrobe.tick(id: a.id, brain: b, sim: a.sim, outfit: outfit, role: role, hideAll: false, dt: dt)
        features.setSpikeTint(a.id, JellyVariantBook.spikeTint(for: v.rareVariant))          // (classic, except a rare Amber Pip visitor: the Spring's russet spikes)
        features.setWingTint(a.id, v.species == JellyRoster.pearlID ? WhiteWing.wingTint : nil)
        features.tick(id: a.id, brain: b, sim: a.sim, feature: v.signature, worn: wornArt(a.id), hideAll: false, dt: dt)
        if let s = features.slot(a.id) {
            b.wingsFolded = v.signature == .wings && s.fit.folded
            b.wingFlapLimit = v.signature == .wings ? s.fit.flapMax : 75
            wardrobe.setArtOverride(a.id, s.fit.hatVariant)
        }
    }

    /// A visitor's looks are put away (the wardrobe and feature slots are by body id).
    func visitorPutAway(_ a: JellyActor) {
        guard let b = a.brain else { return }
        wardrobe.tick(id: a.id, brain: b, sim: a.sim, outfit: [:], role: .none, hideAll: true, dt: 1.0 / 60)
        features.tick(id: a.id, brain: b, sim: a.sim, feature: .none, worn: [], hideAll: true, dt: 1.0 / 60)
    }

    /// Friendship and love, from who stands near whom.
    private func tickFriends(_ actors: [JellyActor], dt: Float) {
        let book = parkBook, work = book.work
        let baseGain: Float = ParkPlayTuning.friendlierNew ? ParkPlayTuning.friendGain : 1          // (parkfriend-r1: friendships a little faster, park only)
        for k in book.comers {
            guard actors.indices.contains(k), let prof = jelly(k) else { continue }
            let first = ParkPlayTuning.firstVisitNew && actors[k].brain?.socialBook.parkFirst == true          // (park-friend-r2: no friend yet)
            let gain = first ? baseGain * ParkPlayTuning.firstGainMul : baseGain
            let me = actors[k]
            var nearest: ParkFriendLevel?
            for (a, vid) in zip(book.actors, book.cast) {
                guard simd_distance(me.floor, a.floor) < ParkTuning.nearRadius else { continue }
                var rate = ParkTuning.pointsPerSecond * dt * gain
                let before = book.visitor(vid)?.level(with: prof.character) ?? .stranger
                // how close they are shapes how often they do the friendly socials (BlobSocial+Friends.swift), both ways
                let closeness = FriendTuning.closeMul[before.rawValue]
                me.brain?.socialBook.close[a.id] = closeness; a.brain?.socialBook.close[me.id] = closeness
                if a.id != me.id, me.brain?.social?.involves(a.id) == true {          // playing together
                    if let s = me.brain?.social, s.kind.isFriendly, s.end == nil {
                        rate *= ParkTuning.friendlyMul
                        if work.friendSession[k] != ObjectIdentifier(s) {          // a new friendly social: a bonus
                            work.friendSession[k] = ObjectIdentifier(s)
                            if let up = book.add(points: ParkTuning.friendlyStartBonus * gain, visitor: vid, character: prof.character) { parkLevelUp(visitor: vid, slot: k, level: up, visitorBody: a); if up >= .friend { actors[k].brain?.socialBook.parkFirst = false } }
                        }
                    } else { rate *= ParkTuning.socialMul }
                }
                nearest = max(nearest ?? before, before)
                if let up = book.add(points: rate, visitor: vid, character: prof.character) { parkLevelUp(visitor: vid, slot: k, level: up, visitorBody: a); if up >= .friend { actors[k].brain?.socialBook.parkFirst = false } }
            }
            // love: twice the petting rate near a friend (less near a stranger), capped per day. 12-18: a park with nobody else there (or nobody near) still gives the stranger rate, so a quiet visit raises love too
            if case let lvl = nearest ?? ParkFriendLevel.stranger, prof.needs.level(.attention) < 0.999 {
                work.owed[k, default: 0] += dt * ParkTuning.loveMul[lvl.rawValue] * NeedsTuning.petRate
                if work.owed[k, default: 0] >= ParkTuning.loveChunk {
                    let amount = min(work.owed[k, default: 0], book.loveLeft(prof.character))
                    work.owed[k] = 0
                    if amount > 0 { prof.needs.gain(.attention, amount); book.spendLove(amount, character: prof.character) }
                }
            }
        }
        tickGift(actors, dt: dt)
        #if targetEnvironment(simulator)
        if DevArgs.enabled, case let homeAt = UserDefaults.standard.double(forKey: "ParkGoHomeAfter"), homeAt > 0 {          // capture aid `-ParkGoHomeAfter <s>`: Go Home after that many seconds of park time (no tap needed)
            work.homeT += dt
            if work.homeT >= Float(homeAt), work.homeT - dt < Float(homeAt) { park.goHome() }
        }
        if DevArgs.enabled, UserDefaults.standard.integer(forKey: "ParkLoveLog") != 0 {          // capture aid `-ParkLoveLog 1`: love (attention) of everyone who came, every 10 s of park time
            let before = work.loveLogVisit; work.loveLogVisit += dt
            if before == 0 || Int(before / 10) != Int(work.loveLogVisit / 10) { logLove("visit_s=\(Int(work.loveLogVisit))", book.comers) }
        }
        #endif
    }

    #if targetEnvironment(simulator)
    func logLove(_ tag: String, _ comers: [Int]) { NSLog("[parklove] %@ %@", tag, comers.sorted().compactMap { k in jelly(k).map { String(format: "slot%d=%.3f", k, $0.needs.level(.attention)) } }.joined(separator: " ")) }
    #endif

    /// A home Jelbie and a visitor on the same seesaw ride or in the same hopscotch line: a one-off friendship bonus (ParkSharedPlay.swift), a small heart over the home Jelbie.
    private func tickSharedPlay(_ actors: [JellyActor], dt: Float) {
        let book = parkBook, field = DecorField.shared
        var visitors: [Int: Int] = [:]          // body id -> index in the cast
        for (i, a) in book.actors.enumerated() where book.cast.indices.contains(i) { visitors[a.id] = i }
        let seesaws = field.feet.filter { $0.kind == .seesaw }.map { f in
            SharedSeesaw(uid: f.uid, mode: SeesawRide.shared.mode(f.uid), seats: (field.seatOccupant[f.uid] ?? [:]).sorted { $0.key < $1.key }.map(\.value))
        }
        let courts = field.feet.filter { $0.kind == .hopscotch }.map { f in
            SharedCourt(uid: f.uid, players: HopscotchLine.shared.players(f.uid).map { (id: $0.id, sq: $0.sq) })
        }
        let comers = Set(book.comers.filter { actors.indices.contains($0) && jelly($0) != nil })
        let awards = book.work.shared.step(dt: dt, seesaws: seesaws, courts: courts, isHome: { comers.contains($0) }, isVisitor: { visitors[$0] != nil })
        for w in awards {
            guard let i = visitors[w.visitor], let prof = jelly(w.home) else { continue }
            let vid = book.cast[i], a = book.actors[i], k = w.home
            if let up = book.add(points: w.points, visitor: vid, character: prof.character) { parkLevelUp(visitor: vid, slot: k, level: up, visitorBody: a) }
            let now = CACurrentMediaTime()
            if k == 0 { touchPlay?.spawnHeart(now: now) } else { bubbleHub.spawnHeart(for: k, now: now) }
            #if targetEnvironment(simulator)
            if Self.traceOn { NSLog("[pals] +%.0f %@ slot=%d visitor=%d total=%.1f", w.points, w.kind == .ride ? "ride" : "line", k, vid, book.visitor(vid)?.points(with: prof.character) ?? -1) }
            #endif
        }
    }

    func parkLevelUp(visitor vid: Int, slot: Int, level: ParkFriendLevel, visitorBody: JellyActor) {
        let book = parkBook
        guard let v = book.visitor(vid), let prof = jelly(slot) else { return }
        let line = book.levelUpLine(vid, level)
        let kind = level == .best ? "best friends" : level == .friend ? "friends" : "pals"
        park.say("\(prof.name) and \(v.name) are now \(kind)! \"\(line)\"")
        AudioHub.shared.chirp(jelly: slot, .happy, src: "park")
        AudioHub.shared.chirp(jelly: visitorBody.id, .happy, src: "park")
        touchPlay?.spawnHeart(now: CACurrentMediaTime())
        for brain in [parkBook.roster[slot].brain, visitorBody.brain] {
            guard let b = brain, b.commandedIdle == nil, b.idleState.kind == nil, case .none = b.script else { continue }
            b.face(.excited, hold: 2)
        }
        if let b = visitorBody.brain, b.commandedIdle == nil, b.idleState.kind == nil, case .none = b.script { b.startHopPlay(sim: visitorBody.sim, distance: 0.0001) }
    }

    /// Plans the visit's gift: due on every 3rd park visit (the count is saved in the ledger), the giver one of the visitors, the receiver one of the Jelbies that came.
    private func parkPlanGift() {
        let book = parkBook, work = book.work
        work.giftState = 0
        guard !book.actors.isEmpty, !book.comers.isEmpty else { return }          // (12-18: a quiet park, nobody else there, has no gift turn and does not use one up)
        let visitNumber = book.countGiftVisit()          // (parkfast-r1: every park visit counts, persisted)
        guard ParkGifts.isDue(visit: visitNumber) else { book.setLastVisitGifted(false); book.setDryVisits(book.dryVisits + 1); return }          // a gift only on every 3rd visit
        work.giftState = 1; work.giftT = 0
        work.giftWait = Float.random(in: ParkTuning.giftWait)
        work.giftGiver = Int.random(in: 0..<book.actors.count)
        work.giftSlot = book.comers.randomElement() ?? 0
        work.giftNicer = Double.random(in: 0..<1) < ParkGifts.nicerShare
    }

    /// The friend waits a while into the visit, trots over to the Jelbie, then hands the present over.
    private func tickGift(_ actors: [JellyActor], dt: Float) {
        let book = parkBook, work = book.work
        guard work.giftState != 0, park.phase == .playing, book.actors.indices.contains(work.giftGiver), actors.indices.contains(work.giftSlot),
              let gb = book.actors[work.giftGiver].brain, let rb = actors[work.giftSlot].brain else { return }
        work.giftT += dt
        if work.giftState == 1 {
            guard work.giftT >= work.giftWait, gb.scriptIsNone, rb.scriptIsNone else { return }
            let spot = gb.fixed(rb.position + SIMD2<Float>(0.9, 0.5))
            gb.request(.goTo(spot))
            work.giftState = 2; work.giftT = 0
        } else if simd_distance(gb.position, rb.position) < 1.8 || work.giftT > ParkTuning.giftWalkTimeout {
            work.giftState = 0
            parkGift(giverIndex: work.giftGiver, slot: work.giftSlot)
        }
    }

    /// The hand-off: a real store item into the bag (never Drops), a short toast with the present and the item art, a hop and a heart.
    private func parkGift(giverIndex gi: Int, slot: Int) {
        let book = parkBook, work = book.work
        guard book.cast.indices.contains(gi), let v = book.visitor(book.cast[gi]), let prof = jelly(slot) else { return }
        var rng = SystemRandomNumberGenerator()
        guard let item = ParkGifts.pick(owns: { self.store.owns($0) }, count: { self.store.count($0.id) }, nicer: work.giftNicer, using: &rng) else { return }
        store.grant(item.id)
        book.setLastVisitGifted(true)
        AudioHub.shared.play(.perkSparkle, volume: 0.9); AudioHub.shared.play(.sparkle)
        park.showGift(friend: v.name, itemID: item.id)
        A11yAnnounce.say("Gift from \(v.name)! \(item.name). Added to your bag.")
        touchPlay?.spawnHeart(now: CACurrentMediaTime())
        AudioHub.shared.chirp(jelly: slot, .happy, src: "park")
        if book.actors.indices.contains(gi), let b = book.actors[gi].brain { b.face(.joyArc, hold: 2.5); b.startHopPlay(sim: book.actors[gi].sim, distance: 0.0001) }
        if book.roster.indices.contains(slot), let rb = book.roster[slot].brain {          // the receiver cheers
            rb.face(.joyArc, hold: 2.5)
            if rb.scriptIsNone, rb.idleState.kind == nil { rb.startHopPlay(sim: book.roster[slot].sim, distance: 0.0001) }
        }
    }

    /// A tap in the park: a visitor's card (a body id), or nothing (closes it).
    func parkTapped(_ bodyID: Int?) {
        guard park.phase == .playing else { return }
        if park.place == .camp { campTapped(bodyID); return }          // (Camp: select a creature; Park/CampChrome.swift)
        let book = parkBook
        guard let id = bodyID, let k = book.actors.firstIndex(where: { $0.id == id }), book.cast.indices.contains(k) else { park.card = nil; return }
        let vid = book.cast[k]
        AudioHub.shared.uiTap()
        park.card = park.card == vid ? nil : vid
        if let b = book.actors[k].brain { b.face(.happy, hold: 1.5) }
    }
    func parkOpenCard(_ vid: Int) { AudioHub.shared.uiTap(); park.card = park.card == vid ? nil : vid }

    // MARK: the world swaps (under the white)

    private func parkSwap(_ dest: ParkTrip.Dest) {
        if park.place == .camp { campSwap(dest); return }          // (Camp: Park/GameCare+Camp.swift)
        let book = parkBook, work = book.work
        let roster = book.roster
        switch dest {
        case .park:
            work.homes = [:]; work.autonomy = [:]; work.arena = [:]; work.owed = [:]; work.giftState = 0; work.saveT = 0; work.friendSession = [:]; work.shared.reset(); work.stayedAsleep = []; work.bondGreeted = []; work.bondT = 0
            book.comers = park.picked.filter { roster.indices.contains($0) && $0 < jellies.count }
            if book.comers.isEmpty { book.comers = Array(roster.indices) }
            work.homeT = 0
            #if targetEnvironment(simulator)
            ParkPosLog.visit += 1; ParkPosLog.clock = 0; ParkPosLog.next = 0
            #endif
            work.loveAtStart = [:]; for k in book.comers { if let j = jelly(k) { work.loveAtStart[k] = j.needs.level(.attention) } }
            for a in roster {
                guard let brain = a.brain else { continue }
                work.homes[a.id] = a.floor; work.autonomy[a.id] = autonomySnapshot(a.id, brain); work.arena[a.id] = a.sim.arenaRadius
                if brain.isSleeping { work.stayedAsleep.insert(a.id); continue }          // a sleeper who stays home stays exactly as he is (the trip never woke him; the pick list left him out): not woken, not moved
                brain.abortAll(a.sim, a.skinner)
                brain.commandedIdle = nil; brain.commandedDecor = nil; brain.commandedFlip = false
            }
            HopscotchTuning.joinChance = ParkPlayTuning.hopscotchJoin
            work.ownToys = ParkToys.ownToys(from: store.placedDecor)
            let plan = ParkVisitPlan.begin(); work.hopHost = plan.hopscotch ? Float.random(in: ParkPlayTuning.toyRateNew ? ParkPlayTuning.hopHostAfterNew : ParkPlayTuning.hopHostAfter) : nil
            RoomLayout.apply(RoomCatalog.park)
            GameCamera.configurePark()
            if GameCamera.refreshRoam(aspect: GameCamera.aspect) != nil {
                for a in roster where a.sim.arenaRadius.isFinite { a.sim.arenaCenter = GameCamera.arenaCenter; a.sim.arenaRadius = GameCamera.arenaRadius }
            }
            syncDecor()
            // who is there: the Jelbies that came and 1...5 visitors (a different number each visit, a different mix), five bodies at most
            let comers = book.comers
            let characters = comers.compactMap { jelly($0)?.character }
            devSeedBestFriend()          // (capture aid `-BestFriend v:slot`; dev arguments only)
            var cast = book.planVisit(playerCount: comers.count, characters: characters, now: Date().timeIntervalSince1970, unlocked: Self.parkUnlockedSpecials(owned: (comers.compactMap { jelly($0)?.character } + roster.compactMap { $0.profile?.character }).map { JellyRoster.species($0) }))
            #if targetEnvironment(simulator)
            // capture aid: `-ParkCast 48,49,50` brings those pool visitors (ids) instead of the draw
            if let c = UserDefaults.standard.string(forKey: "ParkCast") { let ids = c.split(separator: ",").compactMap { Int($0) }; let chosen = ids.compactMap { book.visitor($0) }; if !chosen.isEmpty { cast = chosen } }
            #endif
            #if targetEnvironment(simulator)
            let planned = cast.count
            if DevArgs.enabled, UserDefaults.standard.object(forKey: "ParkCount") != nil { cast = Array(cast.prefix(max(UserDefaults.standard.integer(forKey: "ParkCount"), 0))) }          // capture aid `-ParkCount n`: at most n visitors (0 = a quiet park)
            #endif
            let spots = ParkLayout.spots(count: comers.count + cast.count)
            book.cast = cast.map(\.id)
            book.actors = book.spawn?(cast, Array(spots.dropFirst(comers.count))) ?? []
            if book.actors.count != cast.count { book.cast = Array(book.cast.prefix(book.actors.count)) }
            #if targetEnvironment(simulator)
            if DevArgs.enabled, UserDefaults.standard.integer(forKey: "ParkLoveLog") != 0 { NSLog("[parkcast] entry comers=%d planned_visitors=%d cast=%d spawned_bodies=%d total_bodies=%d", comers.count, planned, cast.count, book.actors.count, comers.count + book.actors.count) }
            #endif
            book.markSeen(book.cast, at: Date().timeIntervalSince1970)
            parkPlanGift()
            for (k, slot) in comers.enumerated() where roster.indices.contains(slot) {
                let a = roster[slot]
                var at = spots[k]
                #if targetEnvironment(simulator)
                if Self.demoSpots.indices.contains(k) { at = Self.demoSpots[k] }
                #endif
                rehome(a, at: at)
                outingLanded(a)          // (park-slide-r3: the run-out's lifted floor rules and hurry end at the swap, not 1.4 s into the park: GameCare+Outing.swift)
                guard let brain = a.brain else { continue }
                brain.autonomy = UserDefaults.standard.integer(forKey: "BlobNoWander") == 0; brain.idleBlocked = false; brain.restTimer = 1.2
                brain.startTurn(to: 0, sim: a.sim)
                brain.face(.excited, hold: 1.5)
            }
            for a in book.actors { a.brain?.face(.excited, hold: 1.5) }
            #if targetEnvironment(simulator)
            if ParkSlideProbe.on {          // (park-arrive-r1: watch the first 5 s; where each body stands against the walk's own floor rules right now)
                ParkSlideProbe.arriveT = 0; ParkSlideProbe.arriveSteps = 0; ParkSlideProbe.arriveWorst = [:]; ParkSlideProbe.arriveLastRoot = [:]; ParkSlideProbe.arriveLastStep = [:]; ParkSlideProbe.arriveTrip = "park"
                for (k, a) in roster.enumerated() where book.comers.contains(k) {
                    guard let b = a.brain else { continue }
                    let p = b.position, f = b.fixed(p), c = GameCamera.constrain(SIMD3(p.x, 0, p.y), radius: 0.8)
                    NSLog("[arrive] spot body=%d at=(%.2f,%.2f) walkRules=(%.2f,%.2f) moved=%.2f constrain08=(%.2f,%.2f) lifted=%d", a.id, p.x, p.y, f.x, f.y, simd_distance(p, f), c.x, c.z, outing.lifted.contains(a.id) ? 1 : 0)
                }
                for a in book.actors { guard let b = a.brain else { continue }; let p = b.position, f = b.fixed(p); NSLog("[arrive] spot body=%d (visitor) at=(%.2f,%.2f) walkRules=(%.2f,%.2f) moved=%.2f", a.id, p.x, p.y, f.x, f.y, simd_distance(p, f)) }
            }
            #endif
            if select.phase != .none { select.cancel() }
            park.card = nil
        case .home:
            // the visitors go: their looks are put away first (the wardrobe and feature slots are by body id), the Jelbies let go of any play with them
            for a in book.actors { visitorPutAway(a) }
            clearBestFriends(roster)          // (best-friend-r1)
            for a in roster where !work.stayedAsleep.contains(a.id) && a.brain?.isSleeping != true { a.brain?.abortAll(a.sim, a.skinner); a.brain?.commandedIdle = nil }          // (a sleeper who stayed home is left alone; one who dozed off during the trip keeps his sleep too)
            book.clear?()
            book.actors = []; book.cast = []
            book.save()
            HopscotchTuning.joinChance = 0.35
            work.ownToys = []; work.hopHost = nil
            RoomLayout.apply(RoomCatalog.def(store.currentRoom))
            GameCamera.endPark(count: max(jellies.count, 1))
            if GameCamera.refreshRoam(aspect: GameCamera.aspect) != nil {
                for a in roster where (work.arena[a.id] ?? a.sim.arenaRadius).isFinite { a.sim.arenaCenter = GameCamera.arenaCenter; a.sim.arenaRadius = GameCamera.arenaRadius }
            }
            syncDecor()
            var taken: [SIMD2<Float>] = []
            for a in roster {
                guard let brain = a.brain else { continue }
                if work.stayedAsleep.contains(a.id) { brain.autonomy = work.autonomy[a.id] ?? true; brain.idleBlocked = false; continue }          // (asleep at home through the whole trip: not moved, not woken)
                var spot = work.homes[a.id] ?? Self.greetSpot(a.id)
                if taken.contains(where: { simd_distance($0, spot) < 1.5 }) {
                    spot = [SIMD2<Float>(-1.6, 0.4), SIMD2(1.6, 0.4), SIMD2(0, -1.0), SIMD2(-1.8, -1.2)].first { s in !taken.contains { simd_distance($0, s) < 1.5 } } ?? spot
                }
                spot = brain.fixed(spot)
                taken.append(spot)
                brain.autonomy = work.autonomy[a.id] ?? true
                brain.idleBlocked = false
                if brain.isSleeping { rehomeAsleep(a, at: spot); continue }          // (dozed off during the trip: back on the home floor, still asleep: not stood up)
                rehome(a, at: spot)
                brain.restTimer = 2
            }
            work.stayedAsleep = []
            #if targetEnvironment(simulator)
            if DevArgs.enabled, UserDefaults.standard.integer(forKey: "ParkLoveLog") != 0 { logLove("leaving (before the trip clock)", book.comers) }
            #endif
            tripReturned(book.comers, extraThirst: TripClockTuning.parkThirst)
            for k in book.comers { if let j = jelly(k), let start = work.loveAtStart[k] { ParkLove.keepAtLeast(j.needs, start) } }          // (the trip clock's time-away step must not take love below where the visit began)
            work.loveAtStart = [:]
            #if targetEnvironment(simulator)
            if DevArgs.enabled, UserDefaults.standard.integer(forKey: "ParkLoveLog") != 0 { logLove("home (after the trip clock)", book.comers); work.loveLogVisit = 0 }
            #endif
            work.homes = [:]; work.autonomy = [:]; work.arena = [:]; work.owed = [:]
            book.comers = []
            park.card = nil
            #if targetEnvironment(simulator)
            if DevArgs.enabled, Self.parkLoopLeft > 0 { Self.parkLoopLeft -= 1; Self.parkLoopWait = true }          // capture aid `-ParkLoop n`: n more park entries after this one
            #endif
        }
    }
}

/// The park's love guarantee. The park raises love while they play near the visitors (`tickFriends`); the trip clock's step on the way home (`tripReturned`) takes a few
/// percent of attention off, which used to leave a Jelmiko who came in nearly full a little LOWER than he left. He now ends the visit at or above where it began.
enum ParkLove {
    @MainActor static func keepAtLeast(_ needs: BlobNeeds, _ start: Float) {
        let d = start - needs.level(.attention)
        if d > 0 { needs.gain(.attention, d) }
    }
}

/// Where everybody starts in the park: spread over the play zone (the roaming floor of the park's camera), the Jelbies who came in front.
enum ParkLayout {
    /// (x as a share of the half width, z as a share of the depth) for up to five.
    /// park-arrive-r2: slot 1 was (0.40, 0.72), 0.80 off the slide's box in portrait: Moss turning on that spot in his first second swayed his centre to 0.53 from it. 0.30 puts him
    /// ~1.1 off it in portrait, between the path and the slide, clear of slot 0 by the hopscotch court and of the bench at the back.
    static let oldSlots: [(Float, Float)] = [(-0.35, 0.62), (0.30, 0.72), (0.0, 0.46), (-0.60, 0.26), (0.62, 0.30)]
    /// park-open-r1: the slide stands further back and the middle is open: five spots scattered over it (no two nearer than about 2.0 on the 7 x 8 floor, none on the court, none by the slide's new box or its climb spot).
    static let openSlots: [(Float, Float)] = [(-0.30, 0.66), (0.62, 0.78), (0.35, 0.50), (-0.85, 0.14), (0.0, 0.92)]
    static var slots: [(Float, Float)] { ParkOpen.old ? oldSlots : openSlots }
    /// park-arrive-r2: no arrival spot starts nearer the slide's box than this (a wider screen spreads the shares: the spot is moved straight out from the box).
    static let slideClear: Float = 1.0

    static func spots(count: Int) -> [SIMD2<Float>] {
        (0..<max(count, 0)).map { k in
            let s = slots[k % slots.count]
            guard let f = GameCamera.roamFloor else { return SIMD2(s.0 * 3, -2 + s.1 * 5) }
            let z = f.minZ + s.1 * (f.maxZ - f.minZ)
            var q = GameCamera.constrain(SIMD3(s.0 * f.halfWidth(at: z), 0, z), radius: 0.8)
            if let sl = DecorField.shared.foot(ParkToys.slideUID) { q = clearOfSlide(q, sl) }
            return SIMD2(q.x, q.z)
        }
    }

    /// `p` moved straight out from the slide's box to `slideClear` (unchanged if it is that far already), then kept on the floor.
    static func clearOfSlide(_ p: SIMD3<Float>, _ sl: DecorFoot) -> SIMD3<Float> {
        let q = SIMD2(p.x, p.z), d = sl.distance(q)
        guard d < slideClear else { return p }
        let e: Float = 1e-3
        var g = SIMD2(sl.distance(q + SIMD2(e, 0)) - sl.distance(q - SIMD2(e, 0)), sl.distance(q + SIMD2(0, e)) - sl.distance(q - SIMD2(0, e)))
        g = simd_length(g) > 1e-6 ? simd_normalize(g) : SIMD2(-1, 0)
        let out = q + g * (slideClear - d + 0.02)
        return GameCamera.constrain(SIMD3(out.x, 0, out.y), radius: 0.8)
    }
}
