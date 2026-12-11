import XCTest
@testable import BobV1

/// The spotlight lights the room and the Jelmiko only: fixed controls under the hole stay dimmed, except the step's own target.
final class SpotlightDimTests: XCTestCase {
    func testControlsUnderTheHoleAreDimmedButNotTheTarget() {
        let rail = CoachSpot(rect: CGRect(x: 8, y: 400, width: 56, height: 300))
        let top = CoachSpot(rect: CGRect(x: 10, y: 40, width: 100, height: 44))
        let heart = CoachSpot(rect: CGRect(x: 300, y: 600, width: 64, height: 64))
        let bob = CoachSpot(rect: CGRect(x: 20, y: 380, width: 120, height: 120))          // the Jelmiko's circle, overlapping the rail's top
        // 1. the Jelmiko is the target: the rail (touching) is dimmed, the far controls are not listed
        XCTAssertEqual(CoachSpot.dimmedControls([rail, top, heart], hole: bob, target: nil), [rail])
        // 2. the bag button sits in the rail and is the step's target: the rail is not tinted over it
        let bag = CoachSpot(rect: CGRect(x: 12, y: 450, width: 48, height: 48))
        XCTAssertEqual(CoachSpot.dimmedControls([rail, top, heart], hole: bag, target: bag), [])
        // 3. the heart is the target: it stays lit
        XCTAssertEqual(CoachSpot.dimmedControls([rail, top, heart], hole: heart, target: heart), [])
        // 4. a hole clear of every control dims nothing
        let room = CoachSpot(rect: CGRect(x: 150, y: 300, width: 100, height: 100))
        XCTAssertEqual(CoachSpot.dimmedControls([rail, top, heart], hole: room, target: nil), [])
    }
}
