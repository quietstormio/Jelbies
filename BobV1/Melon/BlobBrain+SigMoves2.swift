//
//  BlobBrain+SigMoves2.swift
//  Wave 2 of the species signature moves (the held-back specials, ready for release) plus Berry, and the "now and then on their own" scheduler for EVERY signature move.
//    cosySnuggle   Cocoa     hugs itself and sways warmly, a soft warm glow, cocoa steam puffs up
//    rosyBlush     Rosie     a shy wiggle, the cheeks and body bloom pink, rose petals drift down
//    sunsetGlow    Sunset    a warm orange-to-pink sweep runs top-down over the body while it slowly sinks and rises like the sun
//    tideSway      Ocean     a light wave ripple travels through the body side to side as it sways, bubbles rise
//    lagoonGlow    Lagoon    soft water-caustic light ripples on the body while it bobs as if floating, a few motes rise
//    ribbonSwirl   Marble    pale ribbons turn round the body, a soft ribbon trail curls about it, a slow twist
//    mirrorShine   Silver    strikes a pose, a mirror-flash band sweeps across, then a sparkle blink
//    rubyGlow      Ruby      a deep red inner pulse like a slow heartbeat, three pulses, tiny hearts rise
//    zestyBounce   Fizzy Pop three fizzy bounces (the existing happy bounce: the one allowed hop) with soda bubbles popping up
//    cloverLuck    Clover    clover leaves twirl up round it, then a lucky little tap-step
//    sapphireGlow  Sapphire  a regal bow, then a faceted blue-white sparkle sweep
//    daydreamFloat Daydream  half-closed eyes, a slow float-bob, dreamy cloud puffs and sparkles drift about
//    pennyShine    Penny     Silver's mirror-shine band (copper-tinted) and a quick coin-spin wiggle, coins twinkle up
//    blueFlash     Blue      soft skin-matched waves of blues (sky, ocean, navy, teal, back to its own) roll up the body with a small happy bounce
//    berryBloom    Berry     the leafy top springs and twirls (a green glow on the top and a quick top-heavy twist), tiny cream seeds pop off
//  Same rules as wave 1: only the owner species (SigMoves.owner), feet planted (Fizzy's bounce is the one hop), arms direction-only, soft skin-matched body effects (FxSweep.h modes 5...17),
//  existing SFX only. The scheduler (`sigAutoMaybeStart`) lets every signature move happen on its own now and then at home and in the park.
//

import Foundation
import simd
import QuartzCore

extension SigMoves {
    /// The wave-2 kinds (and Berry): started through `sigBegin` / `runWave2`.
    static let wave2: Set<IdleKind> = [.cosySnuggle, .rosyBlush, .sunsetGlow, .tideSway, .lagoonGlow, .ribbonSwirl, .mirrorShine, .rubyGlow, .zestyBounce, .cloverLuck, .sapphireGlow, .daydreamFloat, .pennyShine, .berryBloom, .blueFlash, .titaniumShine]
    /// Every kind that counts as "a signature move is up" (the crowd rule: two Jelmiko never do theirs at the same moment).
    static var allSig: Set<IdleKind> { Set(owner.keys).union([.roar, .tailWag]) }
    /// What a species does on its own now and then (the scheduler): its new move, the bears' roar, Pip's tail wag. (Side-eye and Taro's flutter hop are in the ordinary pools already.)
    static func autoKinds(species sp: Int, canRoar: Bool) -> [IdleKind] {
        // One list for the Spring's Special Moves tab and the idle scheduler (owner 2026-12-04): the signature kinds the species page lists. (Ordinary idles on the page, like Sway or Twirl, have their own pools.)
        guard let info = SpeciesInfo.all.first(where: { $0.character == sp }) else { return [] }
        return info.moves.compactMap { m -> IdleKind? in
            guard case .idle(let k) = m.move, allSig.contains(k), k != .roar || canRoar else { return nil }
            return k
        }
    }
    /// The old numbers and gates (8-12 min gap, 4-7 min first wait, never in the evening / at night, nothing carried across a rebuilt brain) come back with `-SigAutoOld 1` / env `SIGAUTO_OLD=1`. Tests set it directly.
    nonisolated(unsafe) static var old: Bool = ProcessInfo.processInfo.environment["SIGAUTO_OLD"] == "1" || (DevArgs.enabled && UserDefaults.standard.integer(forKey: "SigAutoOld") == 1)
    /// `-SigLog 1` (dev builds): a line for every signature move that starts on its own.
    static let logOn: Bool = DevArgs.enabled && UserDefaults.standard.integer(forKey: "SigLog") == 1
    /// Seconds of idle between two of a Jelmiko's own signature moves (owner 2026-12-09: "a little more", 6-9 minutes; was 8-12 on 12-03).
    static var autoGap: ClosedRange<Float> { old ? 480...720 : 360...540 }
    /// The first wait of a brain that has no carried countdown (was 4-7 minutes).
    static var autoFirst: ClosedRange<Float> { old ? 240...420 : 75...150 }
    /// The countdown carried across a rebuilt room (adoption, a new session): Jelmiko's own roster id -> seconds left. In memory only: an app launch starts fresh. Never holds the "not started" value.
    nonisolated(unsafe) static var carry: [Int: Float] = [:]
    /// A restored countdown is never under this (no move the instant the room appears).
    static let carryMin: Float = 20
    static func resetCarry() { carry.removeAll() }
    /// Matcha's Hover on its own: the share of its now-and-then moves, and the least seconds between two.
    static let hoverShare: Float = 0.25, hoverGap: Double = 25 * 60, hoverGroupShare: Float = 0.5
    /// The unison Hover's start barrier: each member waits (after its turn to the camera) until all are ready, then they rise on the same tick.
    nonisolated(unsafe) static var hoverGroupMembers: Set<ObjectIdentifier> = [], hoverGroupReady: Set<ObjectIdentifier> = []
    nonisolated(unsafe) static var hoverGroupGo = false
    nonisolated(unsafe) static var hoverGroupLeader: ObjectIdentifier?
    nonisolated(unsafe) static var hoverGroupBeat: Float = 0
    /// The gather: the circle's radius (m), the pause once everyone has arrived and faces the centre, and the give-up time.
    static let gatherRadius: Float = 1.05, gatherArrive: Float = 0.40, gatherBeat: Float = 0.7, gatherTimeout: Float = 8
    nonisolated(unsafe) static var gather: HoverGather?
    /// A happy Jelmiko is a little more eager (x0.75: 6-9 minutes, never shorter); every other mood waits the full 8-12.
    static let happyFactor: Float = 0.75
    /// Household-wide: at most one signature move started anywhere (home or park) per this many seconds.
    static let householdGap: Double = 90
    nonisolated(unsafe) static var lastHouseholdStart: Double = -1e9
    /// The clock the household cap reads (tests drive it).
    nonisolated(unsafe) static var clock: () -> Double = { CACurrentMediaTime() }
}

extension BlobBrain {
    // MARK: the scheduler

    /// Quiet enough to do one on its own: at home (homeRoom: not on a trip, no tray, no bath) or in the park (outingPlay), awake, not grumpy, nothing else going on.
    var sigAutoAllowed: Bool {
        if case .none = script {} else { return false }          // (never mid-walk, mid-meal, mid-hop: only when nothing is going on)
        return sigAutoAwake && idleState.kind == nil && !commanded
    }
    /// The urge clock's condition: at home or in the park, awake and well (the clock runs while he does other things, like a park visitor always busy playing; the move itself waits for a quiet moment).
    var sigAutoAwake: Bool {
        (homeRoom || outingPlay) && autonomy && !held && attached && (!sleepLocked || outingPlay) && !sigTouchedNow && !chat.active && !race.active && !napping && !isSleeping
            && idleMood != .grumpy && sigNightOK && !idleBlocked && runMoveDemo == nil
    }
    /// Old: never in the evening or at night. New: an awake Jelmiko may at any hour, but not one who is ordered to bed or has a housemate settling down / asleep (bedtime is theirs).
    var sigNightOK: Bool {
        if SigMoves.old { return idleNight < 0.5 && idleDeepNight < 0.5 }
        return !commandedGoodnight && !bedtimeUnderway
    }

    /// The roster id reaches the brain here (GameCare.tickFeature): a countdown carried from an earlier room build continues (never under 20 s).
    func sigAdopt(_ key: Int) {
        guard sigKey != key else { return }
        sigKey = key
        guard !SigMoves.old, let v = SigMoves.carry[key] else { return }
        sigUrge = max(SigMoves.carryMin, v)
    }

    /// Counted down every tick while it would be allowed (flapHopTick's sibling): the idle seconds between two signature moves.
    func sigAutoCount(_ dt: Float) {
        hoverGatherTick(dt)
        guard sigAutoAwake else { return }
        if sigUrge == .greatestFiniteMagnitude {
            sigUrge = rand(SigMoves.autoFirst.lowerBound, SigMoves.autoFirst.upperBound) + Float(steerID % 5) * 7
            if DevArgs.enabled, UserDefaults.standard.double(forKey: "SigUrge") > 0 { sigUrge = Float(UserDefaults.standard.double(forKey: "SigUrge")) + Float(steerID % 4) * 4 }          // (capture aid: `-SigUrge 6` = the first signature move after 6 idle seconds)
        }          // (each Jelmiko its own first time)
        sigUrge -= dt
        if SigMoves.logOn { sigAwakeT += dt }
    }

    /// The scheduler hook (idleMaybeStart): a due urge starts the species' own move. Never while a friend's is up, never in a crowd of fast movers.
    func sigAutoMaybeStart(_ sim: SoftBody) -> Bool {
        guard sigUrge <= 0, sigAutoAllowed else { return false }
        let sp = JellyRoster.species(species)
        let kinds = SigMoves.autoKinds(species: sp, canRoar: canRoar).filter { !kindCooling.contains($0) }
        guard !kinds.isEmpty else { sigUrge = 30; return false }
        if socialOthers().contains(where: { $0 !== self && $0.idleState.kind.map { SigMoves.allSig.contains($0) } == true }) || fastOthers() >= 2 { sigUrge = rand(8, 20); return false }          // (the crowd rule: one at a time)
        if SigMoves.clock() - SigMoves.lastHouseholdStart < SigMoves.householdGap { sigUrge = rand(10, 25); return false }          // (the household cap: one signature move per 90 s anywhere)
        var pool = kinds
        let forceHover = DevArgs.enabled && UserDefaults.standard.integer(forKey: "HoverForce") > 0          // (capture aid: `-HoverForce 1` = Matcha's own move is the Hover; `-HoverForce 2` = and the group, when 2+ Matcha are free)
        let matchaMates = socialOthers().filter { $0 !== self && $0.species >= 0 && JellyRoster.species($0.species) == 2 }
        if pool.contains(.alienHover) {          // (Matcha's Hover is rare: about one in four of its own moves, never twice within 25 minutes anywhere in the household; the Spring's row still plays it on demand)
            let recent = ([hoverLast] + matchaMates.map(\.hoverLast)).max() ?? hoverLast
            if SigMoves.clock() - recent < SigMoves.hoverGap || (!forceHover && rand() >= SigMoves.hoverShare) || !pool.contains(.antennaShake) { pool.removeAll { $0 == .alienHover } }
            else { pool = [.alienHover] }
            if pool.isEmpty { sigUrge = 30; return false }
        }
        let k = pool[Int(rand() * Float(pool.count)) % pool.count]
        // Easter egg: two or three Matcha at home, all free: about one Hover in two is done by all of them together (never in the park, never dragging a busy one in)
        var group: [BlobBrain] = []
        if k == .alienHover, homeRoom, !outingPlay, !matchaMates.isEmpty { hoverLog("hover decided; mates free: \(matchaMates.map { $0.hoverMateFree })") }
        if k == .alienHover, homeRoom, !outingPlay, !matchaMates.isEmpty, (DevArgs.enabled && UserDefaults.standard.integer(forKey: "HoverForce") > 1) || rand() < SigMoves.hoverGroupShare,
           matchaMates.allSatisfy({ $0.hoverMateFree }) { group = matchaMates }
        if k == .alienHover, group.isEmpty, !matchaMates.isEmpty, DevArgs.enabled, UserDefaults.standard.integer(forKey: "HoverForce") > 1 { sigUrge = 0.5; return false }          // (capture aid: `-HoverForce 2` waits until every Matcha is free rather than hovering alone)
        sigUrge = rand(SigMoves.autoGap.lowerBound, SigMoves.autoGap.upperBound) * (idleMood == .happy ? SigMoves.happyFactor : 1.0)
        if group.isEmpty { guard idleStart(k, sim) else { sigUrge = 20; return false } }
        if SigMoves.logOn { print("[sig] start \(k) id \(sigKey ?? -1) hour \(String(format: "%.2f", DayClock.shared.hour)) game \(String(format: "%.0f", SigMoves.clock())) awake \(String(format: "%.0f", sigAwakeT)) s") }          // (a refused start tries again soon, not after a whole gap)
        if !group.isEmpty {
            // (the gather first: nobody hovers yet. Every free Matcha walks to its place on a small circle, then `hoverGatherTick` starts them all together. The Hover gap, the household cap and
            //  everyone's next urge are only stamped once the unison Hover really starts: a gather that cancels costs nobody their turn.)
            sigUrge = 5
            hoverGatherBegin([self] + group)
            hoverLog("gather begin: \(group.count + 1) Matcha")
            return true
        }
        SigMoves.lastHouseholdStart = SigMoves.clock()
        if k == .alienHover { hoverLast = SigMoves.clock() }
        if anticsEnabled { kindCooldownStart(k) }
        return true
    }

    // MARK: Fizzy: the existing happy bounce with soda bubbles

    /// From `sigBegin`: the three-hop bounce (the one hop of the family) under the species guard, with the bubble overlay riding `sigFX` (style 16, a wall-clock age: the bounce has its own clock).
    func zestyBegin(_ sim: SoftBody) -> Bool {
        guard sigAllowed(.zestyBounce), idleStart(.bounce, sim) else { return false }
        idleState.reps = 3
        sigFX = SigFXState(); sigFX.style = 16; sigFX.start = CACurrentMediaTime()
        SigBubbleHub.started()
        face(.excited, hold: 2.4)
        idleState.steps |= SigMoveSound.armedBit          // (the running .bounce is Fizzy's: its clip plays from idleBodyMoveTick, replacing the old bubble pop at the start)
        return true
    }

    // MARK: the wave-2 poses

    private func w2Once(_ bit: Int, _ t: Float, at t0: Float) -> Bool {
        guard t >= t0, idleState.steps & (1 << bit) == 0 else { return false }
        idleState.steps |= 1 << bit
        return true
    }
    private func w2Body(_ mode: Int, _ t: Float, _ T: Float) { sigFX.body = Float(mode * 10) + min(0.999, max(0, (t - 0.1) / (T - 0.3))) }

    func runWave2(_ kind: IdleKind, _ t: Float, _ env: Float, _ a: Float) {
        let T = SigMoves.length(kind)
        let tail = 1 - smooth01((t - (T - 0.5)) / 0.45)
        let intro = smooth01(t / 0.45)
        let arms = (t > 0.1 && t < T + 0.2) ? Float(1) : 0
        func pose(_ w: Float, el: Float, sa: Float, out: Float = 0.05) {
            armDirW = w; armDirOut = out
            for s in 0..<2 { armDirEl[s] = el; armDirSa[s] = s == 0 ? sa : -sa }
            armWalkWant = arms
        }
        func play(_ bit: Int, _ at: Float, _ sfx: SFX, _ vol: Float, _ rate: Float = 1) { if w2Once(bit, t, at: at) { AudioHub.shared.hapticOnly(sfx, volume: vol) } }          // (the old effect cue's beat keeps its haptic; the sound is the species' clip, SigMoveSound)
        switch kind {
        case .cosySnuggle:
            sigFX.style = 5; w2Body(14, t, T)
            let hug = smooth01((t - 0.2) / 0.5) * tail
            pose(hug * 0.8, el: 0.1, sa: 0.28)                                           // (both arms in across the front: a hug)
            squash *= 1 - 0.04 * hug * (0.5 - 0.5 * cosf(2 * .pi * 1.1 * t)) * a         // (two slow squeezes)
            roll += 0.07 * hug * sinf(2 * .pi * 0.8 * t) * a; pitch += 0.04 * hug * a
            if w2Once(0, t, at: 0) { face(.joyArc, hold: T); blushBump(hold: 2.4, peak: 0.5) }
            play(1, 0.4, .boop, 0.45, 0.9)
        case .rosyBlush:
            sigFX.style = 6; w2Body(13, t, T)
            twist = 0.17 * env * sinf(2 * .pi * 1.9 * t) * a                              // (a shy wiggle)
            roll += 0.05 * env * sinf(2 * .pi * 1.9 * t + 1.2) * a; pitch += 0.07 * intro * tail * a
            if w2Once(0, t, at: 0) { face(.happy, hold: T); blushBump(hold: T + 0.5, peak: 1.0) }
            play(1, 0.5, .sparkle, 0.45, 1.2)
        case .sunsetGlow:
            w2Body(5, t, T)
            let sink = sinf(.pi * min(1, max(0, (t - 0.3) / 2.1)))                       // (down and back up once, slowly, like the sun)
            squash *= 1 - 0.07 * sink * a; pitch += 0.02 * sink * a
            if w2Once(0, t, at: 0) { face(.happy, hold: T); blushBump(hold: 2.4, peak: 0.4) }
            play(1, 0.6, .sparkle, 0.4, 0.85)
        case .tideSway:
            sigFX.style = 8; w2Body(6, t, T)
            let sw = env * sinf(2 * .pi * 0.75 * t)
            roll += 0.11 * sw * a; twist = 0.07 * env * sinf(2 * .pi * 0.75 * t - 0.9) * a
            squash *= 1 + 0.025 * env * sinf(2 * .pi * 1.5 * t + 0.5) * a                // (a ripple through the height as it sways)
            if w2Once(0, t, at: 0) { face(.happy, hold: T) }
            play(1, 0.5, .bubblepop, 0.5, 0.9); play(2, 1.5, .bubblepop, 0.4, 1.2)
        case .lagoonGlow:
            sigFX.style = 17; w2Body(7, t, T)
            squash *= 1 + 0.03 * env * sinf(2 * .pi * 1.0 * t) * a                       // (floating: a slow bob)
            roll += 0.04 * env * sinf(2 * .pi * 0.5 * t) * a; twist = 0.04 * env * sinf(2 * .pi * 0.5 * t + 1) * a
            if w2Once(0, t, at: 0) { face(.hopeful, hold: T) }
            play(1, 0.5, .sparkle, 0.4, 0.8)
        case .ribbonSwirl:
            sigFX.style = 9; w2Body(8, t, T)
            twist = 0.34 * env * sinf(2 * .pi * 0.5 * t) * a; pitch += 0.02 * env * sinf(2 * .pi * 1.0 * t) * a
            if w2Once(0, t, at: 0) { face(.happy, hold: T) }
            play(1, 0.4, .sparkle, 0.45, 1.0); play(2, 1.6, .sparkle, 0.35, 1.3)
        case .mirrorShine, .titaniumShine:          // (Titanium: the very same mirror shine)
            sigFX.style = 10
            let p = sigBand2(t, 0.9, 1.9)
            sigFX.body = p > 0 ? 90 + p : 0
            pose(intro * tail * 0.7, el: 0.35, sa: 0.9, out: 0.08)                       // (hands out: the pose)
            squash *= 1 + 0.03 * intro * tail * a; pitch -= 0.07 * intro * tail * a; roll += 0.02 * intro * tail * sinf(2 * .pi * 0.8 * t) * a
            if w2Once(0, t, at: 0) { face(.focused, hold: 1.9) }
            if w2Once(1, t, at: 2.0) { face(.joyArc, hold: 1.0); blushBump(hold: 1.5, peak: 0.3) }
            play(2, 0.9, .sparkle, 0.5, 1.1); play(3, 2.0, .sparkle, 0.8, 1.6)
        case .rubyGlow:
            sigFX.style = 11; w2Body(10, t, T)
            let beat = powf(abs(sinf((t - 0.3) / 2.1 * 3 * .pi)), 6) * (t > 0.3 && t < 2.4 ? 1 : 0)          // (three slow heartbeats)
            squash *= 1 - 0.035 * beat * a; roll += 0.01 * beat * a
            if w2Once(0, t, at: 0) { face(.happy, hold: T); blushBump(hold: T, peak: 0.5) }
            for (i, tk) in [Float(0.3 + 0.35), 1.35, 2.05].enumerated() { play(1 + i, tk, .boop, 0.4, 0.8) }
        case .cloverLuck:
            sigFX.style = 12; w2Body(15, t, T)
            let tap = t > 1.7 ? expf(-(t - 1.7) / 0.55) * smooth01((t - 1.7) / 0.05) : 0
            roll += 0.09 * tap * sinf(2 * .pi * 3.0 * (t - 1.7)) * a                      // (the lucky tap-step: weight shifts foot to foot)
            squash *= 1 - 0.035 * tap * (0.5 - 0.5 * cosf(2 * .pi * 3.0 * (t - 1.7))) * a
            twist = 0.06 * env * sinf(2 * .pi * 1.2 * t) * a
            if w2Once(0, t, at: 0) { face(.excited, hold: T) }
            play(1, 0.3, .sparkle, 0.45, 1.3); play(2, 1.75, .boop, 0.5, 1.2); play(3, 2.1, .boop, 0.4, 1.4)
        case .sapphireGlow:
            sigFX.style = 13
            let p = sigBand2(t, 1.7, 2.8)
            sigFX.body = p > 0 ? 110 + p : 0
            let bow = smooth01((t - 0.25) / 0.6) * (1 - smooth01((t - 1.35) / 0.4))      // (a regal little bow, a held beat, up)
            pitch += 0.32 * bow * a; squash *= 1 - 0.02 * bow * a
            pose(bow * 0.5, el: 0.3, sa: 0.7)
            if w2Once(0, t, at: 0) { face(.focused, hold: 1.6) }
            if w2Once(1, t, at: 1.6) { face(.joyArc, hold: 1.4); blushBump(hold: 2, peak: 0.3) }
            play(2, 1.7, .sparkle, 0.6, 1.4)
        case .daydreamFloat:
            sigFX.style = 14; w2Body(16, t, T)
            squash *= 1 + 0.03 * env * sinf(2 * .pi * 0.7 * t) * a                       // (a slow float-bob)
            roll += 0.05 * env * sinf(2 * .pi * 0.35 * t) * a; pitch -= 0.03 * env * a
            if w2Once(0, t, at: 0) { face(.sleepy, hold: T) }
            play(1, 0.6, .sparkle, 0.35, 0.8)
        case .pennyShine:
            sigFX.style = 15
            let p = sigBand2(t, 0.8, 1.8)                                                  // (Silver's mirror-shine band, tinted copper)
            sigFX.body = p > 0 ? 120 + p : 0
            let spin = t > 0.4 && t < 1.5 ? sinf(.pi * (t - 0.4) / 1.1) : 0              // (the coin-spin: a quick turn about the feet and back)
            twist = 0.75 * spin * sinf(2 * .pi * 1.4 * (t - 0.4)) * a
            squash *= 1 + 0.03 * env * sinf(2 * .pi * 1.4 * t) * a
            if w2Once(0, t, at: 0) { face(.happy, hold: T) }
            if w2Once(3, t, at: 1.9) { blushBump(hold: 1.4, peak: 0.3) }
            play(1, 0.6, .coin, 0.55, 1.2); play(2, 1.9, .sparkle, 0.7, 1.6)
        case .blueFlash:
            sigFX.style = 0; w2Body(18, t, T)
            let hop = env * powf(abs(sinf(2 * .pi * 1.25 * t)), 1.0)                      // (a small happy bounce: squash pulses on the spot, feet planted)
            squash *= 1 + 0.05 * hop * a; roll += 0.025 * env * sinf(2 * .pi * 0.625 * t) * a
            if w2Once(0, t, at: 0) { face(.happy, hold: T) }
            play(1, 0.4, .sparkle, 0.4, 0.9); play(2, 1.7, .sparkle, 0.35, 1.1)
        case .berryBloom:
            sigFX.style = 18; w2Body(17, t, T)
            let spr = env * powf(abs(sinf(2 * .pi * 1.3 * t)), 1.0)                       // (the top springs: quick top-heavy twists and squash pulses, kept soft)
            twist = 0.4 * env * sinf(2 * .pi * 1.7 * t) * a
            squash *= 1 + 0.045 * spr * sinf(2 * .pi * 2.6 * t) * a; pitch += 0.04 * env * sinf(2 * .pi * 1.3 * t + 1) * a
            if w2Once(0, t, at: 0) { face(.excited, hold: T); blushBump(hold: 2.4, peak: 0.6) }
            play(1, 0.3, .boop, 0.5, 1.3); play(2, 1.1, .sparkle, 0.45, 1.5); play(3, 1.8, .boop, 0.4, 1.5)
        default: break
        }
    }

    private func sigBand2(_ t: Float, _ a: Float, _ b: Float) -> Float { t > a && t < b ? min(0.999, (t - a) / (b - a)) : 0 }
}

/// The Matcha trio's gather: who, where each stands on the circle, how long it has taken (per member: any of them can end a gather whose leader has stopped ticking).
final class HoverGather {
    nonisolated deinit {}          // (not an isolated deinit: it aborts on the iOS 26.2 runtime, see RoomSwitchTeardownTests)
    let members: [BlobBrain], slots: [SIMD2<Float>], centre: SIMD2<Float>
    var elapsed: Float = 0
    var ages: [ObjectIdentifier: Float] = [:]
    init(members: [BlobBrain], slots: [SIMD2<Float>], centre: SIMD2<Float>) { self.members = members; self.slots = slots; self.centre = centre }
}

extension BlobBrain {
    /// Capture / debug aid: `-HoverForce n` also logs the gather's decisions ("[hover] ...", read with `simctl spawn ... log show`).
    func hoverLog(_ s: @autoclosure () -> String) { if DevArgs.enabled, UserDefaults.standard.integer(forKey: "HoverForce") > 0 { NSLog("[hover] %@", s()) } }

    /// Free enough to be called to the circle: at home, awake and well, idle or on an ordinary wander (a meal, a command, a friend's session, a chat all say no).
    var hoverMateFree: Bool {
        guard homeRoom, !outingPlay, simRef != nil, sigAutoAwake, !hoverHold else { return false }
        return socialFree || socialWandering          // (idle, or out on an ordinary wander leg: the social system's own "nothing else owns him")
    }

    /// Standing at its place: no script, or only the little step-in-place that squares a body up after a walk (it can keep re-arming next to a friend; the Hover takes the body over anyway).
    var settledForHover: Bool { if case .stepInPlace = script { return true }; return scriptIsNone }

    /// Two or three free Matcha at home: walk to evenly spaced places on a small circle round their middle (the ordinary walk, with its own room avoidance).
    func hoverGatherBegin(_ ms: [BlobBrain]) {
        let n = ms.count
        let c = ms.reduce(SIMD2<Float>.zero) { $0 + $1.position } / Float(n)
        let R = SigMoves.gatherRadius
        // (places by angle: the Matcha nearest each place takes it, so nobody crosses the circle)
        let a0 = atan2f(ms[0].position.y - c.y, ms[0].position.x - c.x)
        let slots = (0..<n).map { c + R * SIMD2(cosf(a0 + 2 * .pi * Float($0) / Float(n)), sinf(a0 + 2 * .pi * Float($0) / Float(n))) }
        var free = Array(0..<n), order: [BlobBrain] = []
        for sl in slots { let j = free.min { simd_distance(ms[$0].position, sl) < simd_distance(ms[$1].position, sl) }!; free.removeAll { $0 == j }; order.append(ms[j]) }
        SigMoves.gather = HoverGather(members: order, slots: slots, centre: c)
        for (i, m) in order.enumerated() {
            m.hoverHold = true
            if m.idleState.kind != nil, let sk = m.skinnerRef { m.idleFinish(sk) }          // (a Matcha in the middle of a look stops it)
            m.requestNow(.goTo(slots[i]))          // (now: a mate in the middle of a wander leg drops it and goes)
        }
    }

    /// Ends the gather quietly: nobody hovers, everyone is released and waits a short while before its next urge.
    private func hoverGatherCancel(_ g: HoverGather, _ why: String) {
        hoverLog("gather cancelled after \(g.elapsed) s: \(why)")
        for m in g.members { m.hoverHold = false; if case .none = m.script {} else { m.requestNow(.goTo(m.position)) }; m.pending = nil; m.sigUrge = max(m.sigUrge, m.rand(60, 120)) }
        SigMoves.gather = nil
    }

    /// Run by every brain every tick. Any member ends a gather whose clock has run out (the leader may have stopped ticking); the first member does the rest: cancels quietly when anyone is
    /// blocked or it takes too long (6 s), starts the unison Hover once all stand on the circle.
    func hoverGatherTick(_ dt: Float) {
        guard let g = SigMoves.gather, g.members.contains(where: { $0 === self }) else { return }
        let me = ObjectIdentifier(self)
        g.ages[me, default: 0] += dt
        if g.ages[me]! > SigMoves.gatherTimeout + 1.5 { hoverGatherCancel(g, "no tick from the leader"); return }
        guard g.members.first === self else { return }
        g.elapsed += dt
        if g.elapsed > SigMoves.gatherTimeout { hoverGatherCancel(g, "took too long: " + g.members.enumerated().map { "\($0.offset): dist \(simd_distance($0.element.position, g.slots[$0.offset])) script \($0.element.script) kind \(String(describing: $0.element.idleState.kind))" }.joined(separator: "; ")); return }
        if let bad = g.members.firstIndex(where: { !$0.sigAutoAwake || $0.idleState.kind != nil || $0.simRef == nil }) { hoverGatherCancel(g, "member \(bad) blocked (awake \(g.members[bad].sigAutoAwake), kind \(String(describing: g.members[bad].idleState.kind)))"); return }
        let arrived = zip(g.members, g.slots).allSatisfy { m, sl in m.settledForHover && m.pending == nil && !m.feet.active && simd_distance(m.position, sl) < SigMoves.gatherArrive }
        guard arrived else { return }
        SigMoves.gather = nil
        for m in g.members { m.hoverHold = false }
        SigMoves.hoverGroupMembers = []; SigMoves.hoverGroupReady = []; SigMoves.hoverGroupGo = false
        let now = SigMoves.clock()
        for m in g.members {
            guard m.idleStart(.alienHover, m.simRef!) else { continue }
            m.idleState.goalYaw = atan2f(g.centre.x - m.position.x, g.centre.y - m.position.y)          // (facing the middle of the circle, not the camera)
            SigMoves.hoverGroupMembers.insert(ObjectIdentifier(m))
            m.hoverLast = now
            m.sigUrge = m.rand(SigMoves.autoGap.lowerBound, SigMoves.autoGap.upperBound) * (m.idleMood == .happy ? SigMoves.happyFactor : 1.0)
            if m.anticsEnabled { m.kindCooldownStart(.alienHover) }
        }
        SigMoves.lastHouseholdStart = now
        SigMoves.hoverGroupLeader = ObjectIdentifier(self); SigMoves.hoverGroupBeat = SigMoves.gatherBeat
        hoverLog("unison hover starts: \(SigMoves.hoverGroupMembers.count) Matcha after \(g.elapsed) s")
    }
}
