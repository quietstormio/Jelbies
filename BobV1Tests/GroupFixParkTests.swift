//
//  GroupFixParkTests.swift
//  group-emotes-r1: the group fixes (GroupFix.swift / GroupLeave.swift) are for the HOME room only. A session that began with a member away from home (the Park: crews of five, visitors, the hopscotch court)
//  gets exactly the old contact rows, no outward hop, no gather shortcut and no leave window.
//

import XCTest
@testable import BobV1

@MainActor
final class GroupFixParkTests: XCTestCase {
    func testParkSessionsGetTheOldStanceRowsAndHomeSessionsTheFixedOnes() {
        let lab = SocialTests.Lab(seed: 3)
        let a = lab.rigs[0].brain, b = lab.rigs[1].brain, c = lab.rigs[2].brain
        let circleOld = ContactStance.table[.circleDance]!, hugOld = ContactStance.table[.groupHug]!
        for home in [false, true] {
            for r in lab.rigs { r.brain.homeRoom = home }
            let circle = lab.rigs[0].brain.newGroupSession(.circleDance, crew: [a, b, c], duration: 0)
            let hug = lab.rigs[0].brain.newGroupSession(.groupHug, crew: [a, b, c], duration: 0)
            XCTAssertEqual(circle.groupFix, home); XCTAssertEqual(hug.groupFix, home)
            let ec = ContactStance.entry(.circleDance, circle)!, eh = ContactStance.entry(.groupHug, hug)!
            if home {
                XCTAssertEqual(ec.steps.count, 1, "home circle dance: only keeps apart"); XCTAssertEqual(eh.steps.count, 3, "home hug: press, then apart in the break-apart")
            } else {
                XCTAssertEqual(ec.steps.count, circleOld.steps.count); XCTAssertEqual(eh.steps.count, hugOld.steps.count)
                XCTAssertEqual(ec.step(at: 2)?.target, circleOld.step(at: 2)?.target, "park circle dance: the old press row")
                XCTAssertEqual(eh.step(at: 3)?.target, hugOld.step(at: 3)?.target, "park hug: the old row (still pressing in phase 3)")
                XCTAssertFalse(a.gatherSettledShort(circle)); XCTAssertEqual(a.socialBook.leave.until, -1)
            }
            for r in lab.rigs { r.brain.social = nil }
        }
        XCTAssertEqual(ContactStance.entry(.circleDance)?.steps.count, circleOld.steps.count, "no session: the old table")
    }
}
