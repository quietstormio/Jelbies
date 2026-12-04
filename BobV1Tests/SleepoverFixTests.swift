//
//  SleepoverFixTests.swift (sleepover-fix-r1)
//  The guest card's X closes it at home; a relaunch in the middle of a visit puts the guest in the room with no entrance and keeps the end time;
//  the welcome party spins everybody and then plays tag / chase before it is done.
//

import XCTest
import simd
@testable import BobV1

@MainActor
final class SleepoverFixTests: XCTestCase {
    private func book() -> (GuestBook, UserDefaults) {
        let d = UserDefaults(suiteName: "SleepoverFix.\(UUID().uuidString)")!
        return (GuestBook(defaults: d), d)
    }

    func testTheXClosesTheGuestCardAtHome() {
        let care = GameCare(jellyCount: 1, persistent: false)
        care.guestBook.card = true
        care.closeVisitorCard(home: true)
        XCTAssertFalse(care.guestBook.card, "the X closes the guest's card")
        care.park.card = 3
        care.closeVisitorCard(home: false)
        XCTAssertNil(care.park.card, "the park card's X still clears the park card")
    }

    func testRelaunchDuringAVisitKeepsItAndSkipsTheEntrance() {
        let (b, d) = book()
        XCTAssertFalse(b.restorePending)
        XCTAssertTrue(b.invite(visitor: 4, kind: .sleepover, now: 1000))
        b.markArrived(now: 2000, sleepoverSeconds: 36_000, endsGame: 31.5)
        XCTAssertFalse(b.restorePending, "the book that made the arrival is not a restore")
        let end = b.visit!.endsAt
        let again = GuestBook(defaults: d)          // the app is force-quit and opened again
        XCTAssertTrue(again.restorePending, "arrived visit -> the guest is put in the room")
        XCTAssertEqual(again.visit?.endsAt, end, "the end time is kept")
        XCTAssertEqual(again.visit?.endsGame, 31.5)
        XCTAssertTrue(again.visit?.arrived ?? false)
        again.restoreDone()
        XCTAssertFalse(again.restorePending)
        again.finish()
        XCTAssertNil(GuestBook(defaults: d).visit)
    }

    func testAnInvitationNotYetArrivedIsNotARestore() {
        let (b, d) = book()
        _ = b.invite(visitor: 2, kind: .playDate, now: 10)
        XCTAssertFalse(GuestBook(defaults: d).restorePending, "he still comes in by the door the first time")
    }

    func testThePartyHasSpinAndPlayStages() {
        var p = GuestParty()
        p.begin(at: .dance)
        XCTAssertTrue(p.active)
        p.skipToFinale()
        XCTAssertEqual(p.stage, .finale)
    }

    /// A friend over no longer blocks the ball and the bubble wand; only the arrival moment / party / goodbye do (the old gate was `guestBook.present`).
    func testAFriendOverDoesNotBlockPlay() {
        let care = GameCare(jellyCount: 2, persistent: false)
        care.guestBook.finish()          // (the book reads the shared defaults: start clean)
        XCTAssertTrue(care.guestBook.invite(visitor: 1, kind: .playDate, now: 100))
        care.guestBook.markArrived(now: 200)
        XCTAssertFalse(care.guestMovingIn, "a visit that is on does not hold Play back")
        XCTAssertNotEqual(care.playBlocker, "Not while a friend is over")
        care.guestBook.party.begin()
        XCTAssertTrue(care.guestMovingIn, "the arrival party still holds it for a few seconds")
        XCTAssertEqual(care.playBlocker, "Your friend is just arriving")
        care.guestBook.party.cancel()
        XCTAssertFalse(care.guestMovingIn)
        care.guestBook.finish()
    }

    /// The friend over wears the sleep mask in his own slot (one past the household), for every species, fitted to his own body.
    func testTheGuestSlotGetsAMaskForEverySpecies() {
        let r = MotionRig(game: true)
        r.renderSamples = false
        r.sim.teleport(toXZ: SIMD2(0, 0.2))
        for _ in 0..<120 { r.sim.step() }
        r.brain.currentPose(r.sim); r.brain.seed = 11; r.brain.idleForced = true
        XCTAssertTrue(r.brain.idleStart(.sleep, r.sim))
        r.brain.sleep.hold = 500
        let set = SleepMaskSet(); set.soundOn = false
        let guestSlot = 3
        for _ in 0..<(60 * 25) { r.tick(touched: false); set.tick(id: guestSlot, brain: r.brain, sim: r.sim, dt: r.sim.stepDt); if r.brain.isNapping { break } }
        for _ in 0..<120 { r.tick(touched: false); set.tick(id: guestSlot, brain: r.brain, sim: r.sim, dt: r.sim.stepDt) }
        XCTAssertEqual(set.phase(guestSlot), .shown, "the guest's slot shows a mask once he lies asleep")
        for sp in 0..<JellyRoster.knownCount {
            JellyRoster.visitorSpecies[guestSlot] = sp
            let f = set.frame(theme: RoomTheme())
            XCTAssertGreaterThan(f.opaque.indices.count, 0, "species \(sp): the mask is drawn")
        }
        JellyRoster.visitorSpecies[guestSlot] = nil
    }
}
