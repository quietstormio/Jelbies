//
//  GameCare+BerryWelcome.swift
//  The welcome gift moment: a new player who takes Berry home as the free first pick sees Berry do its own Berry bloom once, a few seconds after the arrival and the first-day tour
//  are over, with a heart burst and the room's confetti rain. Nothing new: the move is `.berryBloom` (BlobBrain+SigMoves), the hearts are the welcome's hearts, the confetti is the
//  arrival's. One-shot (the flag is cleared the moment the move starts; a wipe clears it too). Other species, Spring adoptions and later launches are untouched.
//

import Foundation
import QuartzCore

enum BerryWelcome {
    static let key = "Jelbies.berryWelcome.pending.v1"
    /// Seconds the room must have been quiet (arrival + tour over, nothing going on) before the bloom starts.
    static let settle: Float = 3.0

    /// StartFlow.bringHome: only the first pick of a new game, only Berry.
    static func arm(species: Int, first: Bool, defaults d: UserDefaults = .standard) {
        guard first else { return }
        if species == JellyRoster.berryID { d.set(true, forKey: key) } else { d.removeObject(forKey: key) }
    }
    /// The wait: quiet seconds counted while nothing else is going on (reset by anything busy); true once `settle` quiet seconds have passed.
    struct Gate {
        var quiet: Float = 0
        mutating func tick(dt: Float, busy: Bool) -> Bool {
            if busy { quiet = 0; return false }
            quiet += dt
            return quiet >= BerryWelcome.settle
        }
    }
    static func pending(_ d: UserDefaults = .standard) -> Bool { d.bool(forKey: key) }
    static func clear(_ d: UserDefaults = .standard) { d.removeObject(forKey: key) }
}

extension BlobBrain {
    /// Starts Berry's bloom now, once, whatever the night gate / first-wait / mood rules say (they only pace the move on its own). Needs a quiet Berry at home. True = it started.
    func sigWelcomeStart(_ sim: SoftBody) -> Bool {
        guard JellyRoster.species(species) == JellyRoster.berryID, homeRoom, autonomy, !held, attached, !commanded, !isSleeping, !napping, pending == nil, idleState.kind == nil else { return false }
        if case .none = script {} else { return false }
        guard idleStart(.berryBloom, sim) else { return false }
        sigUrge = rand(SigMoves.autoGap.lowerBound, SigMoves.autoGap.upperBound)          // (the ordinary scheduler carries on from here: its next one is a full gap away)
        SigMoves.lastHouseholdStart = SigMoves.clock()
        return true
    }
}

extension GameCare {
    /// One tick, after `tickNewcomer`: waits for the arrival and the tour to be over and the room to be quiet for `BerryWelcome.settle` seconds, then starts the bloom.
    func tickBerryWelcome(_ actors: [JellyActor], dt: Float) {
        guard berryWelcomeLive, !isPreview else { return }
        guard jellies.count == 1, JellyRoster.species(jellies[0].character) == JellyRoster.berryID, actors.count == 1, let b = actors[0].brain else { berryWelcomeGate.quiet = 0; return }
        let busy = newcomer != nil || newcomerWelcome != nil || Self.newcomerPending || LaunchGate.shared.visible || FirstDayTour.shared.holdsGame || Self.introHold
            || greetBlocked || tripActive || raceBusy || select.isSelecting || select.sheetOpen || arranging || greeting || roomSwitch.dest != nil || dining.phase != .absent
        guard berryWelcomeGate.tick(dt: dt, busy: busy) else { return }
        guard b.sigWelcomeStart(actors[0].sim) else { return }          // (not quiet this tick: tries again the next)
        berryWelcomeLive = false; BerryWelcome.clear()
        let now = CACurrentMediaTime()
        bubbleHub.spawnHeart(for: 0, now: now, big: true, top: true)
        if !A11ySettings.shared.reduceMotion { guestBook.confettiActor = actors[0]; guestBook.confettiRain = now }
        NSLog("[berrywelcome] bloom started")
    }
}
