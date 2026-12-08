//
//  EarsDanceLeakTests.swift
//  ears-dance-r5 set the dancer's shared hop numbers (gait hop apex / air time) and the spin's (`spinRate`, `spinExact`) while a dance ran. The two-step (ears-twostep-r1) sets none,
//  but the reactor still puts them back for any brain that carries them, so this test poisons them mid-step (as r5's hops and spins did). Every way a dance can end or be
//  interrupted must put the defaults back, and a plain Hop / play spin / super spring afterwards must be the one a Jelmiko who never danced does (same apex, same timing).
//  Every interruption goes through the call the game makes: the music's end (`.musicStopped`), the locks a close-up / meal / bath / voice / race set (`tick`), the reactor's
//  `reset` (Ears switched off, app backgrounded, a voice command), and a Jelmiko dropping out of the reactor's list (removed from the row / roster).
//

import XCTest
import simd
@testable import BobV1

@MainActor
final class EarsDanceLeakTests: XCTestCase {
    typealias Room = EarsReactorTests.Room
    nonisolated(unsafe) static var keep: [AnyObject] = []

    private struct Trace: CustomStringConvertible {
        var launchApex: Float = 0, launchDur: Float = 0
        var apex: Float = 0, ticks = 0, air = 0, yaw: Float = 0
        var description: String { String(format: "launch(apex %.3f dur %.3f) rise %.3f ticks %d air %d yaw %.3f", launchApex, launchDur, apex, ticks, air, yaw) }
    }

    /// (Faces the camera first: the super spring begins by turning to it, so a dancer that an interruption left mid-spin would otherwise time a longer turn, which is not a leak.)
    private func settle(_ r: MotionRig, _ seconds: Float) { r.brain.yaw = r.brain.faceCameraYaw(); r.run(seconds) }

    /// The plain hop (startle / play hop: `startHop`): launch numbers it inherits, rise and air time.
    private func traceHop(_ r: MotionRig) -> Trace {
        settle(r, 2)
        let b = r.brain
        let y0 = r.sim.bodyPose(iterations: 3).centroid.y
        b.startHop(r.sim, distance: 0.3)
        var t = Trace(); t.launchApex = b.gait.hopApex; t.launchDur = b.gait.hopDuration
        for _ in 0..<240 {
            r.tick(); t.ticks += 1
            t.apex = max(t.apex, r.sim.bodyPose(iterations: 3).centroid.y - y0)
            if b.gait.phase == .air { t.air += 1 }
            if case .none = b.script, t.ticks > 10 { break }
        }
        return t
    }

    /// The play spin (`startSpin`): turns, the time it takes, the heading it ends on.
    private func traceSpin(_ r: MotionRig) -> Trace {
        settle(r, 2)
        let b = r.brain
        let yaw0 = b.yaw
        b.startSpin(sim: r.sim)
        var t = Trace(); t.launchApex = b.spinRate
        for _ in 0..<240 {
            r.tick(); t.ticks += 1
            if case .none = b.script { break }
        }
        t.yaw = wrapAngle(b.yaw - yaw0)
        return t
    }

    /// The super spring: apex of the body and time.
    private func traceSpring(_ r: MotionRig) -> Trace {
        settle(r, 2)
        let b = r.brain
        let y0 = r.sim.bodyPose(iterations: 3).centroid.y
        b.idleForced = true
        _ = b.idleStart(.superSpring, r.sim)
        var t = Trace()
        for _ in 0..<420 {
            r.tick(); t.ticks += 1
            t.apex = max(t.apex, r.sim.bodyPose(iterations: 3).centroid.y - y0)
            if b.gait.phase == .air { t.air += 1 }
            if b.idleState.kind == nil, t.ticks > 20 { break }
        }
        b.idleForced = false
        return t
    }

    private func freshDefaults() -> UserDefaults {
        let name = "earsleak-test-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }

    private func spinning(_ b: BlobBrain) -> Bool { if case .spin = b.script { return true } else { return false } }
    private func hopping(_ b: BlobBrain) -> Bool { if case .hopPlay = b.script { return true } else { return false } }

    private enum Moment { case midHop, midSpin }
    private let bpm: Float = 100

    /// Two dancers run the two-step until one is mid-step; the dance numbers of r5's hop (or spin) are then put on every dancer, as r5's moves did. Returns the room and the dancer's index.
    private func danceUntil(_ moment: Moment, _ file: StaticString = #filePath, _ line: UInt = #line) -> (Room, Int, Double)? {
        let room = Room(count: 2); Self.keep.append(room)
        let anchor = room.now + 0.2
        room.handle(.musicStarted(EarBeat(bpm: bpm, anchor: anchor, strength: 3)))
        for n in 0..<(60 * 150) {
            room.run(1.0 / 60 + 1e-6)
            if n % 30 == 29 { room.handle(.musicBeat(EarBeat(bpm: bpm, anchor: anchor, strength: 3))) }
            for (i, r) in room.rigs.enumerated() {
                let b = r.brain
                guard b.danceDrive != nil, b.feet.swinging else { continue }
                for q in room.rigs {          // (what r5's dance did to the brain it danced)
                    q.brain.gait.hopApex = 0.30; q.brain.gait.hopDuration = 0.40
                    if moment == .midSpin { q.brain.spinRate = 3.1; q.brain.spinExact = true }
                }
                return (room, i, anchor)
            }
        }
        XCTFail("no dancer reached \(moment)", file: file, line: line)
        return nil
    }

    private func assertDefaults(_ b: BlobBrain, _ tag: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(b.gait.hopApex, 0.10, "\(tag): hop apex", file: file, line: line)
        XCTAssertEqual(b.gait.hopDuration, 0.26, "\(tag): hop air time", file: file, line: line)
        XCTAssertEqual(b.spinRate, 5.5, "\(tag): spin rate", file: file, line: line)
        XCTAssertFalse(b.spinExact, "\(tag): spin exact", file: file, line: line)
        XCTAssertFalse(b.ears.dancing, "\(tag): still marked as dancing", file: file, line: line)
    }

    /// The control: a Jelmiko who never danced, its three moves, measured fresh.
    private func controls() -> (hop: Trace, spin: Trace, spring: Trace) {
        let c = MotionRig(game: true); c.brain.seed = 11; c.brain.amplitude = 1
        let h = traceHop(c), s = traceSpin(c), p = traceSpring(c)
        return (h, s, p)
    }

    private func assertSameMoves(_ r: MotionRig, _ ctl: (hop: Trace, spin: Trace, spring: Trace), _ tag: String, file: StaticString = #filePath, line: UInt = #line) {
        r.brain.amplitude = 1
        let h = traceHop(r), s = traceSpin(r), p = traceSpring(r)
        XCTAssertEqual(h.launchApex, ctl.hop.launchApex, "\(tag): Hop launch apex \(h) vs \(ctl.hop)", file: file, line: line)
        XCTAssertEqual(h.launchDur, ctl.hop.launchDur, "\(tag): Hop launch air time", file: file, line: line)
        XCTAssertEqual(h.apex, ctl.hop.apex, accuracy: 0.012, "\(tag): Hop rise \(h) vs \(ctl.hop)", file: file, line: line)
        XCTAssertEqual(Double(h.air), Double(ctl.hop.air), accuracy: 2, "\(tag): Hop air ticks", file: file, line: line)
        XCTAssertEqual(s.launchApex, ctl.spin.launchApex, "\(tag): play spin rate \(s) vs \(ctl.spin)", file: file, line: line)
        XCTAssertEqual(Double(s.ticks), Double(ctl.spin.ticks), accuracy: 1, "\(tag): play spin time \(s) vs \(ctl.spin)", file: file, line: line)
        XCTAssertEqual(s.yaw, ctl.spin.yaw, accuracy: 0.05, "\(tag): play spin heading", file: file, line: line)
        XCTAssertEqual(p.apex, ctl.spring.apex, accuracy: 0.02, "\(tag): super spring rise \(p) vs \(ctl.spring)", file: file, line: line)
        XCTAssertEqual(Double(p.ticks), Double(ctl.spring.ticks), accuracy: 4, "\(tag): super spring time", file: file, line: line)
    }

    /// One tick of the room with the reactor ticking only `list` (the rest of the rigs still run: they are bodies in the room).
    private func step(_ room: Room, list: [EarsReactor.Jelly], touched: Set<Int> = []) {
        for (i, r) in room.rigs.enumerated() { r.tick(touched: touched.contains(i)) }
        room.now += 1.0 / 60
        room.reactor.tick(jellies: list, dt: 1.0 / 60, now: room.now)
    }
    private func run(_ room: Room, _ seconds: Double, list: [EarsReactor.Jelly]? = nil, touched: Set<Int> = []) {
        let l = list ?? room.jellies
        for _ in 0..<Int(seconds * 60) { step(room, list: l, touched: touched) }
    }

    private typealias Interrupt = (name: String, apply: (Room, Int) -> [Int])      // returns the indices of the rigs that stay in the reactor's list

    private var interruptions: [Interrupt] {
        [
            ("music stops", { room, _ in room.handle(.musicStopped); self.run(room, EarsDance.tail + 1); return [0, 1] }),
            ("close-up / cuddle (focus lock)", { room, _ in room.reactor.locks.focus = true; self.run(room, 0.5); return [0, 1] }),
            ("player strokes the dancer", { room, i in self.run(room, 1.0, touched: [i]); room.handle(.musicStopped); self.run(room, EarsDance.tail + 1); return [0, 1] }),
            ("meal tray (meal lock)", { room, _ in room.reactor.locks.meal = true; self.run(room, 0.5); return [0, 1] }),
            ("bath (bath lock)", { room, _ in room.reactor.locks.bath = true; self.run(room, 0.5); return [0, 1] }),
            ("voice command (lock)", { room, _ in room.reactor.locks.voice = true; self.run(room, 0.5); return [0, 1] }),
            ("race / trip (race lock)", { room, _ in room.reactor.locks.race = true; self.run(room, 0.5); return [0, 1] }),
            ("bedtime: dancers fall asleep, music stops", { room, _ in
                room.nap(0); room.nap(1); room.handle(.musicStopped)
                let js = room.jellies
                for _ in 0..<Int((EarsDance.tail + 1) * 60) { room.now += 1.0 / 60; room.reactor.tick(jellies: js, dt: 1.0 / 60, now: room.now) }
                return [0, 1] }),
            ("Ears off / app backgrounded / voice command (reset)", { room, _ in room.reactor.reset(room.jellies); self.run(room, 0.5); return [0, 1] }),
            ("the dancer leaves the room / is removed (dropped from the list), then the dance ends", { room, i in
                let rest = room.jellies.filter { $0.id != i }
                self.run(room, 0.7, list: rest); room.handle(.musicStopped); self.run(room, EarsDance.tail + 1, list: rest)
                return [1 - i] }),
        ]
    }

    private func runInterruptions(at moment: Moment) {
        let ctl = controls()
        for it in interruptions {
            guard let (room, i, _) = danceUntil(moment) else { return }
            let tag = "[\(moment) / \(it.name)]"
            XCTAssertTrue(room.reactor.isDancing, "\(tag): dancing before")
            XCTAssertTrue(room.rigs[i].brain.gait.hopApex != 0.10 || room.rigs[i].brain.spinRate != 5.5, "\(tag): the numbers are changed (the test is real)")
            let stay = it.apply(room, i)
            XCTAssertFalse(room.reactor.isDancing, "\(tag): the dance is over")
            for k in stay { assertDefaults(room.rigs[k].brain, "\(tag) rig \(k)") }
            for k in [0, 1] where !stay.contains(k) { assertDefaults(room.rigs[k].brain, "\(tag) rig \(k) (left the room)") }
            for k in [0, 1] { assertSameMoves(room.rigs[k], ctl, "\(tag) rig \(k)") }
        }
    }

    func testEveryExitMidHopRestoresTheDefaultsAndTheNormalMoves() { runInterruptions(at: .midHop) }
    func testEveryExitMidSpinRestoresTheDefaultsAndTheNormalMoves() { runInterruptions(at: .midSpin) }

    /// A Jelmiko who was never in the dance does the same moves before and after one runs beside him (the numbers belong to each brain).
    func testANonDancerIsUntouched() {
        let bystander = MotionRig(game: true); bystander.brain.seed = 11; bystander.brain.amplitude = 1
        let before = (traceHop(bystander), traceSpin(bystander), traceSpring(bystander))
        guard let (room, _, _) = danceUntil(.midHop) else { return }
        room.handle(.musicStopped); run(room, EarsDance.tail + 1)
        let after = (traceHop(bystander), traceSpin(bystander), traceSpring(bystander))
        XCTAssertEqual(before.0.launchApex, after.0.launchApex); XCTAssertEqual(before.0.launchDur, after.0.launchDur)
        XCTAssertEqual(before.0.apex, after.0.apex, accuracy: 0.012); XCTAssertEqual(Double(before.0.air), Double(after.0.air), accuracy: 2)
        XCTAssertEqual(before.1.launchApex, after.1.launchApex); XCTAssertEqual(Double(before.1.ticks), Double(after.1.ticks), accuracy: 1)
        XCTAssertEqual(before.2.apex, after.2.apex, accuracy: 0.02); XCTAssertEqual(Double(before.2.ticks), Double(after.2.ticks), accuracy: 4)
    }

    /// dance-lineup-r1: every exit while the dancers are on their way into the formation puts everything back and leaves no walk request behind.
    func testEveryExitMidWalkToTheFormationLeavesNothingBehind() {
        let exits: [(String, (Room) -> Void)] = [
            ("music stops", { $0.handle(.musicStopped); self.run($0, EarsDance.tail + 1) }),
            ("meal lock", { $0.reactor.locks.meal = true; self.run($0, 0.5) }),
            ("close-up", { $0.reactor.locks.focus = true; self.run($0, 0.5) }),
            ("reset", { $0.reactor.reset($0.jellies); self.run($0, 0.5) }),
        ]
        for (name, apply) in exits {
            let room = Room(count: 3); Self.keep.append(room)
            for (i, q) in room.rigs.enumerated() {
                q.brain.wanderRect = (SIMD2(-3.2, -1), SIMD2(3.2, 4)); q.brain.wanderRectWide = q.brain.wanderRect; q.brain.homeRoom = true
                q.brain.resolve = { p, _ in p }
                let st = SIMD2<Float>((Float(i) - 1) * 1.4, 0.3 + Float(i % 2) * 0.5)
                q.brain.px = st.x; q.brain.pz = st.y; q.sim.teleport(toXZ: st); q.brain.currentPose(q.sim); q.run(0.3)
            }
            room.reactor.lineUpSpots = { n, _, reach in EarsLineUpTests.floorSpots(n, reach: reach) }
            let anchor = room.now + 0.2
            room.handle(.musicStarted(EarBeat(bpm: bpm, anchor: anchor, strength: 3)))
            var walking = false
            for n in 0..<(60 * 20) where !walking {
                room.run(1.0 / 60 + 1e-6)
                if n % 30 == 29 { room.handle(.musicBeat(EarBeat(bpm: bpm, anchor: anchor, strength: 3))) }
                walking = room.rigs.contains { if case .walk = $0.brain.script { return true } else { return false } } && !room.reactor.placing.isEmpty
            }
            XCTAssertTrue(walking, "\(name): reached the walk")
            apply(room)
            run(room, 6)
            XCTAssertFalse(room.reactor.isDancing, "\(name): over")
            XCTAssertTrue(room.reactor.placing.isEmpty, "\(name): no placing left")
            for (k, q) in room.rigs.enumerated() {
                assertDefaults(q.brain, "\(name) rig \(k)")
                if case .goTo? = q.brain.pending { XCTFail("\(name) rig \(k): a walk request is left") }
                XCTAssertNil(q.brain.danceDrive, "\(name) rig \(k): stepping over")
            }
        }
    }
}
