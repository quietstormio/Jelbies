//
//  SignatureAutoTests.swift
//  Signature moves on their own during play (owner 2026-12-02: "ensure they do their special moves sometimes during gameplay. Park and home and stuff"): BlobBrain+SigMoves2.swift's scheduler
//  (`sigAutoCount` / `sigAutoMaybeStart`). At home and in the park an idle, awake, not-grumpy Jelmiko does its OWN move now and then (about every 8-12 idle minutes, happier 6-9; at most one anywhere per 90 s);
//  never while something else is going on (held, asleep, racing, walking, a command, the night, a friend doing theirs); never two at the same moment.
//

import XCTest
import simd
import QuartzCore
@testable import BobV1

@MainActor
final class SignatureAutoTests: XCTestCase {
    override func setUp() { super.setUp(); EmoteFeetTests.reset(); simNow = 0; SigMoves.lastHouseholdStart = -1e9; SigMoves.clock = { [unowned self] in self.simNow } }
    override func tearDown() { SigMoves.clock = { CACurrentMediaTime() }; SigMoves.lastHouseholdStart = -1e9; EmoteFeetTests.reset(); super.tearDown() }
    private var simNow: Double = 0

    private func rig(_ species: Int, home: Bool = true, park: Bool = false, mood: IdleMood = .happy) -> MotionRig {
        let r = WaveInterruptTests.rig(JellyRoster.feature(species))
        r.brain.species = species; r.brain.autonomy = true
        r.brain.homeRoom = home; r.brain.outingPlay = park
        r.brain.idleMood = mood; r.brain.idleNight = 0; r.brain.idleDeepNight = 0
        r.brain.anticsEnabled = false          // (the rate test runs on the urge clock alone; the cooldown has its own test)
        return r
    }
    /// Species whose own scheduler move is a new SigMoves kind (the Roar family and Pip have theirs too: below).
    static var ownersSpecies: [Int] { Array(Set(SigMoves.owner.values)).sorted() }

    /// A simulated hour of idle time per species (one-second steps of the urge clock; each start is cut short): a few starts, never a flood.
    func testHomeIdleHourSeesEachSpeciesMoveAtAReasonableRate() {
        for sp in Self.ownersSpecies + [JellyRoster.teddyID, JellyRoster.pandaID, JellyRoster.tigerID, 1] {          // (1 = Pip: his own tail wag)
            let r = rig(sp); SigMoves.lastHouseholdStart = -1e9
            var starts: [IdleKind] = [], last: Float = -1000, gaps: [Float] = []
            for t in 0..<3600 {
                simNow = Double(t)
                r.brain.sigAutoCount(1)
                if r.brain.sigAutoMaybeStart(r.sim), let k = r.brain.idleState.kind {
                    starts.append(k); let now = Float(t); if last >= 0 { gaps.append(now - last) }; last = now
                    r.brain.idleFinish(r.skinner)
                }
            }
            XCTAssertGreaterThanOrEqual(starts.count, 5, "species \(sp): at least ~5 of its own moves in an idle hour (got \(starts.count))")
            XCTAssertLessThanOrEqual(starts.count, 12, "species \(sp): rare (got \(starts.count))")
            XCTAssertGreaterThanOrEqual(gaps.min() ?? 999, 355, "species \(sp): never twice within ~6 minutes (min gap \(gaps.min() ?? 0) s)")
            for k0 in starts { let k = (sp == JellyRoster.lemonLimeID && k0 == .bounce) ? IdleKind.zestyBounce : k0          // (Fizzy's zesty bounce runs as the happy bounce)
                XCTAssertTrue(SigMoves.autoKinds(species: sp, canRoar: r.brain.canRoar).contains(k) || SigMoves.owner[k] == sp, "species \(sp) started someone else's \(k)") }
        }
    }

    func testHappyIsABitMoreOftenAndGrumpyNever() {
        func count(_ mood: IdleMood) -> Int {
            let r = rig(JellyRoster.cocoaID, mood: mood); var n = 0; SigMoves.lastHouseholdStart = -1e9
            for s in 0..<7200 { simNow = Double(s); r.brain.sigAutoCount(1); if r.brain.sigAutoMaybeStart(r.sim) { n += 1; r.brain.idleFinish(r.skinner) } }
            return n
        }
        let happy = count(.happy), okay = count(.okay), grumpy = count(.grumpy)
        print("[auto] two idle hours: happy \(happy), okay \(okay), grumpy \(grumpy)")
        XCTAssertGreaterThan(happy, okay); XCTAssertGreaterThanOrEqual(okay, 6, "an okay Jelmiko still does it every 8-12 minutes"); XCTAssertEqual(grumpy, 0, "a grumpy Jelmiko never does it")
    }

    /// The cooldown: a move that just ran cannot start again at once (the kind cools for a minute with antics on).
    func testCooldownKeepsTheSameMoveFromRepeating() {
        let r = rig(JellyRoster.cocoaID); r.brain.anticsEnabled = true
        r.brain.sigUrge = 0
        XCTAssertTrue(r.brain.sigAutoMaybeStart(r.sim)); r.brain.idleFinish(r.skinner)
        simNow = 100          // (past the household's 90 s: it is the kind's own cooldown that refuses)
        r.brain.sigUrge = 0
        XCTAssertFalse(r.brain.sigAutoMaybeStart(r.sim), "the same move is cooling")
    }

    /// Nothing fires while anything else is going on.
    func testNothingFiresDuringBlockedActivities() {
        let blockers: [(String, (MotionRig) -> Void)] = [
            ("held (reserved: a meal, a game)", { $0.brain.reserved = true }), ("asleep (sleepLocked)", { $0.brain.sleepLocked = true }), ("napping", { $0.brain.napping = true }), ("sleeping", { _ = $0.brain.idleStart(.sleep, $0.sim) }),
            ("racing", { $0.brain.race.active = true }), ("night", { $0.brain.idleNight = 1 }), ("deep night", { $0.brain.idleDeepNight = 1 }), ("a command", { $0.brain.commanded = true }), ("a finger on him (cuddle / close-up)", { $0.brain.sigTouchedNow = true }), ("a cafe chat", { $0.brain.chat.hold = 1 }),
            ("a preview stage", { $0.brain.idleBlocked = true }), ("a demo run", { $0.brain.runMoveDemo = .sway }), ("grumpy", { $0.brain.idleMood = .grumpy }),
            ("not home, not in the park (a trip, the tray out, the bath)", { $0.brain.homeRoom = false; $0.brain.outingPlay = false }),
            ("mid-walk", { $0.brain.request(.goTo(SIMD2(1.4, 0.4))); for _ in 0..<5 { $0.tick() } }),
            ("a friend doing theirs", { r in let f = self.rig(JellyRoster.berryID); f.brain.idleForced = true; _ = f.brain.idleStart(.berryBloom, f.sim); r.brain.socialOthers = { [f.brain] }; self.keep.append(f) }),
        ]
        for (name, block) in blockers {
            let r = rig(JellyRoster.cocoaID)
            block(r)
            r.brain.sigUrge = 0
            let kindBefore = r.brain.idleState.kind
            XCTAssertFalse(r.brain.sigAutoMaybeStart(r.sim), "must not fire: \(name)")
            XCTAssertEqual(r.brain.idleState.kind, kindBefore, "\(name): nothing started")
            // and the clock does not run down while it is blocked (nothing is owed the moment the block lifts)
            r.brain.sigUrge = 100; r.brain.sigAutoCount(10)
            let waits = !(name.contains("friend") || name.contains("mid-walk") || name.contains("command"))          // (those only hold the START back: the clock runs while he does other things)
            if waits { XCTAssertGreaterThanOrEqual(r.brain.sigUrge, 99.9, "the urge clock waits while blocked: \(name)") }
        }
    }
    private var keep: [MotionRig] = []

    /// The park: visitors AND the player's Jelmiko of a species do theirs there (outingPlay), and two never at the same moment.
    func testParkVisitorsDoTheirMovesButNeverTwoAtOnce() {
        let a = rig(JellyRoster.berryID, home: false, park: true), b = rig(JellyRoster.rubyID, home: false, park: true), c = rig(JellyRoster.tigerID, home: false, park: true)
        for r in [a, b, c] { r.brain.sleepLocked = true }          // (the park's brains are sleep-locked: bedtime does not apply on an outing)
        let all = [a, b, c]
        for r in all { r.brain.socialOthers = { all.map(\.brain) } }
        var started: [Int: Int] = [:], overlap = 0, starts: [Double] = []
        for t in 0..<3600 {
            simNow = Double(t)
            for (i, r) in all.enumerated() {
                r.brain.sigAutoCount(1)
                if r.brain.sigAutoMaybeStart(r.sim) { started[i, default: 0] += 1; starts.append(Double(t)) }
            }
            let up = all.filter { $0.brain.idleState.kind.map { SigMoves.allSig.contains($0) } == true }.count
            if up > 1 { overlap += 1 }
            if t % 3 == 2 { for r in all where r.brain.idleState.kind != nil { r.brain.idleFinish(r.skinner) } }          // (each move lasts about 3 s)
        }
        print("[auto] park hour: \(started), overlaps \(overlap)")
        for i in 0..<3 { XCTAssertGreaterThanOrEqual(started[i] ?? 0, 3, "park Jelmiko \(i) does its move now and then") }
        XCTAssertEqual(overlap, 0, "two Jelmiko never do theirs at the same moment")
        XCTAssertGreaterThanOrEqual(zip(starts, starts.dropFirst()).map { $1 - $0 }.min() ?? 999, 90, "household cap: one signature move per 90 s across home and park")
    }

    /// The scheduler's hook is wired: a due urge starts through the ordinary idle scheduler (idleMaybeStart), not only through the test's direct call.
    func testTheIdleSchedulerStartsADueMove() {
        let r = rig(JellyRoster.berryID); r.brain.sigUrge = 0
        var started = false
        for _ in 0..<600 { r.tick(); if r.brain.idleState.kind == .berryBloom { started = true; break } }
        XCTAssertTrue(started, "pickAutonomous -> idleMaybeStart -> sigAutoMaybeStart")
    }
}
