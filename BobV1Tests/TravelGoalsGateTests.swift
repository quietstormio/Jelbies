//
//  TravelGoalsGateTests.swift
//  travel-goals-r1 gate: the travel rules (clear start / leg / goal for a slide, zoomies, run, scoot; the 8 s end of a walk that has run on) belong to a FREE, autonomous body in the HOME room only.
//  Short and fast: no long sims. The park, a player's command, a toy / race game and the switch off all behave as on the base.
//

import XCTest
import simd
@testable import BobV1

@MainActor
final class TravelGoalsGateTests: XCTestCase {
    override func setUp() {
        GameCamera.configureRoom(count: 2, option: .A, wide: 2); _ = GameCamera.camera(aspect: 440 / 956)
        _ = GameCamera.refreshRoam(aspect: 440 / 956)
        RoomLayout.dynamicBoxes = []; RoomLayout.apply(RoomCatalog.home)
        MoveCrowd.travelOn = true
    }
    override func tearDown() {
        MoveCrowd.travelOn = true
        DecorField.shared.clear()
        GameCamera.configureRoom(count: 1); GameCamera.clearRoam(); RoomLayout.apply(RoomCatalog.home)
    }

    /// Two bodies at home, free, the second standing 1.2 u from the first (inside the 1.55 start clearance). No ticks after the placing.
    private func crowded() -> (SocialTests.Lab, BlobBrain, BlobBrain) {
        let lab = SocialTests.Lab(n: 2, positions: [SIMD2(-1.0, 3.0), SIMD2(1.0, 3.0)], quiet: true, seed: 11)
        let a = lab.rigs[0], b = lab.rigs[1]
        for r in lab.rigs { r.brain.homeRoom = true; r.brain.autonomy = true; r.brain.sleepEnabled = false }
        a.brain.currentPose(a.sim); b.brain.currentPose(b.sim)
        b.brain.px = a.brain.px + 1.2; b.brain.pz = a.brain.pz          // (the brain's own position is what the pick reads; the floor rules would push a real body out to 2 u)
        XCTAssertEqual(simd_distance(a.brain.position, b.brain.position), 1.2, accuracy: 0.05, "the setup: the other body stands 1.2 u away")
        return (lab, a.brain, b.brain)
    }

    // a. the pick filter: refused at home, untouched in the park
    func testCrowdedStartIsRefusedAtHomeButNotInThePark() {
        let (lab, a, _) = crowded()
        MoveCrowd.travelStats = (0, 0, 0, 0)
        XCTAssertFalse(a.idleStart(.run, lab.rigs[0].sim), "at home: a run from 1.2 u next to a standing body is refused")
        XCTAssertEqual(MoveCrowd.travelStats.picks, 1, "the home pick went through the travel filter")
        XCTAssertEqual(MoveCrowd.travelStats.refusedStart, 1, "and was refused for the start clearance")
        // the park visit: the same setup
        a.idleReset(lab.rigs[0].skinner); a.idleState.kind = nil
        a.homeRoom = false; a.outingPlay = true
        MoveCrowd.travelStats = (0, 0, 0, 0)
        _ = a.idleStart(.run, lab.rigs[0].sim)          // (whether the base pick finds a spot depends on the floor: only the travel filter's own counters are asserted)
        XCTAssertEqual(MoveCrowd.travelStats.picks, 0, "park: the pick never went through the travel filter")
        XCTAssertEqual(MoveCrowd.travelStats.refusedStart, 0, "park: nothing was refused for the start clearance")
    }

    // b. the player's command is never refused
    func testCommandedRunAndZoomiesBypassTheRule() {
        for kind in [IdleKind.run, .zoomies] {
            let (lab, a, _) = crowded()
            MoveCrowd.travelStats = (0, 0, 0, 0)
            a.startCommanded(kind, lab.rigs[0].sim, lab.rigs[0].skinner)
            XCTAssertEqual(MoveCrowd.travelStats.picks, 0, "\(kind): the commanded start never went through the travel filter")
            XCTAssertEqual(MoveCrowd.travelStats.refusedStart, 0, "\(kind): and was not refused for the start clearance")
            XCTAssertEqual(a.idleState.kind, kind, "\(kind): the run starts although a body stands 1.2 u away")
        }
    }

    // c. the 8 s end
    private func startedRun(_ lab: SocialTests.Lab) -> BlobBrain? {
        let a = lab.rigs[0].brain
        MoveCrowd.travelOn = false          // (start it without the pick rule: only the end rule is under test here)
        let ok = a.idleStart(.run, lab.rigs[0].sim)
        MoveCrowd.travelOn = true
        guard ok, case .walk = a.script else { return nil }
        a.scriptT = 9
        return a
    }
    private func ends(_ configure: (BlobBrain) -> Void, switchOn: Bool = true) -> Bool? {
        let lab = SocialTests.Lab(n: 2, positions: [SIMD2(-1.0, 3.0), SIMD2(2.5, -2.5)], quiet: true, seed: 11)
        for r in lab.rigs { r.brain.homeRoom = true; r.brain.autonomy = true; r.brain.sleepEnabled = false }
        guard let a = startedRun(lab) else { return nil }
        configure(a)
        MoveCrowd.travelOn = switchOn
        a.scriptT = 9
        a.idleGate(lab.rigs[0].sim, lab.rigs[0].skinner, 1.0 / 60)
        return a.idleState.kind == nil
    }
    func testTheEightSecondEndOnlyForAFreeBodyAtHome() {
        XCTAssertEqual(ends({ _ in }), true, "free at home: a run still walking after 9 s ends")
        XCTAssertEqual(ends({ $0.homeRoom = false; $0.outingPlay = true }), false, "park: it does not end")
        XCTAssertEqual(ends({ $0.commanded = true }), false, "commanded: it does not end")
        XCTAssertEqual(ends({ $0.race.active = true }), false, "race: it does not end")
        XCTAssertEqual(ends({ $0.toy.chaseSpot = SIMD2(0, 0) }), false, "toy chase: it does not end")
        XCTAssertEqual(ends({ _ in }, switchOn: false), false, "switch off: it does not end")
    }
}
