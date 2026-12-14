import XCTest
@testable import BobV1

/// The welcome gift: a first-pick Berry does its Berry bloom once after the tour, nobody else does, and it never repeats.
@MainActor final class BerryWelcomeTests: XCTestCase {
    private func suite(_ n: String) -> UserDefaults {
        let d = UserDefaults(suiteName: "BerryWelcomeTests.\(n)")!
        d.removePersistentDomain(forName: "BerryWelcomeTests.\(n)")
        return d
    }
    private func rig(_ species: Int) -> MotionRig {
        let r = WaveInterruptTests.rig(JellyRoster.feature(species))
        r.brain.species = species; r.brain.autonomy = true
        r.brain.homeRoom = true; r.brain.outingPlay = false
        r.brain.idleMood = .grumpy; r.brain.idleNight = 1; r.brain.idleDeepNight = 1          // (the ordinary rules would refuse: grumpy, deep night)
        return r
    }

    func testOnlyTheFirstPickBerryArms() {
        let d = suite("arm")
        BerryWelcome.arm(species: JellyRoster.berryID, first: true, defaults: d)
        XCTAssertTrue(BerryWelcome.pending(d), "first-pick Berry")
        BerryWelcome.clear(d)
        BerryWelcome.arm(species: 3, first: true, defaults: d)
        XCTAssertFalse(BerryWelcome.pending(d), "first-pick Taro: no forced bloom")
        BerryWelcome.arm(species: JellyRoster.berryID, first: false, defaults: d)
        XCTAssertFalse(BerryWelcome.pending(d), "a Spring-adopted Berry: no forced bloom")
    }

    func testRealBringHomeArmsFirstPickBerryOnly() {
        let saved = (JellyRoster.current, JellyRoster.names, GameCare.newcomerPending, GameCare.newcomerWithOthers)
        defer { JellyRoster.current = saved.0; JellyRoster.names = saved.1; GameCare.newcomerPending = saved.2; GameCare.newcomerWithOthers = saved.3; FirstDayTour.shared.reset() }
        let first = suite("flowFirst"), taro = suite("flowTaro"), spring = suite("flowSpring")
        let a = StartFlow(); a.phase = .adopt(.first)
        a.bringHome(species: JellyRoster.berryID, name: "Berry", defaults: first)
        XCTAssertTrue(BerryWelcome.pending(first), "the free first pick Berry")
        let b = StartFlow(); b.phase = .adopt(.first)
        b.bringHome(species: 3, name: "Taro", defaults: taro)
        XCTAssertFalse(BerryWelcome.pending(taro), "Taro first pick")
        spring.set([0], forKey: JellyRoster.rosterKey)
        let c = StartFlow(); c.phase = .adopt(.more)
        c.bringHome(species: JellyRoster.berryID, name: "Berry", defaults: spring)
        XCTAssertFalse(BerryWelcome.pending(spring), "Spring adoption")
    }

    func testBloomStartsOnceThroughNightAndGrumpy() {
        let r = rig(JellyRoster.berryID)
        XCTAssertFalse(r.brain.sigAutoAwake, "the ordinary rules refuse right now")
        XCTAssertTrue(r.brain.sigWelcomeStart(r.sim))
        XCTAssertEqual(r.brain.idleState.kind, .berryBloom)
        XCTAssertFalse(r.brain.sigWelcomeStart(r.sim), "not twice while it plays")
        for _ in 0..<(60 * 6) { r.tick() }
        XCTAssertNotEqual(r.brain.idleState.kind, .berryBloom, "it ran its three seconds and ended")
    }

    func testOtherSpeciesNeverForced() {
        let r = rig(3)
        XCTAssertFalse(r.brain.sigWelcomeStart(r.sim))
        XCTAssertNil(r.brain.idleState.kind)
    }

    func testGateWaitsForQuietThenFiresInSeconds() {
        var g = BerryWelcome.Gate()
        for _ in 0..<600 { XCTAssertFalse(g.tick(dt: 0.1, busy: true)) }          // (the tour card is up for a minute)
        var t: Float = 0, fired = false
        while t < 10, !fired { fired = g.tick(dt: 0.1, busy: false); t += 0.1 }
        XCTAssertTrue(fired)
        XCTAssertEqual(t, BerryWelcome.settle, accuracy: 0.25, "about three seconds after the room goes quiet")
        XCTAssertFalse({ var h = BerryWelcome.Gate(); _ = h.tick(dt: 2, busy: false); return h.tick(dt: 0.5, busy: true) }(), "anything busy restarts the wait")
    }

    func testSecondLaunchDoesNotRepeat() {
        let d = suite("relaunch")
        BerryWelcome.arm(species: JellyRoster.berryID, first: true, defaults: d)
        XCTAssertTrue(BerryWelcome.pending(d))
        BerryWelcome.clear(d)          // (what GameCare does the tick the bloom starts)
        XCTAssertFalse(BerryWelcome.pending(d), "a relaunch reads no flag: no bloom")
    }
}
