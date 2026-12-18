//
//  WelcomeHugCaptureUITests.swift
//  Real adoption by taps at the Jelly Spring with Bob (WH_ROSTER=bob) or Bob + Pip (WH_ROSTER=bob) already home: the housemates welcome the newcomer
//  (pair hug for the second Jelmiko, group hug for the third). WH_ROUNDS adoptions in a row (2 = a second then a third). Just drives the adoption(s) and then waits WH_WAIT seconds so the screen recording shows the welcome.
//

import XCTest

final class WelcomeHugCaptureUITests: XCTestCase {
    @MainActor func testAdoptAndWatchWelcome() {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        let env = ProcessInfo.processInfo.environment
        let roster = env["WH_ROSTER"] ?? "bob", rounds = Int(env["WH_ROUNDS"] ?? "1") ?? 1, wait = UInt32(env["WH_WAIT"] ?? "60") ?? 60
        app.launchArguments += ["-SetRoster", roster] + ["-Jelbies.started.v1", "YES", "-BlobDrops.v1", "5000", "-FullGame", "1", "-AdoptName", "Nugget"]
        app.launchArguments += ["-PickerMode", "more", "-PickerPage", "0", "-MainMenu", "0", "-Intro", "0", "-Mute", "1", "-ClockHour", "12",
                                "-Jelbies.tip.spring.v1", "YES", "-Jelbies.tip.town.v1", "YES", "-ForceOrientation", "portrait"]
        app.launch()
        let skip = app.buttons["Skip"]; if skip.waitForExistence(timeout: 8) { skip.tap() }
        for round in 0..<rounds {
            if round > 0 {          // back out of the room to the Town and into the Jelly Spring (the first round starts there)
                XCTAssertTrue(app.buttons["go-out"].waitForExistence(timeout: 30)); app.buttons["go-out"].tap()
                let adopt = app.descendants(matching: .any)["town-adopt"].firstMatch
                XCTAssertTrue(adopt.waitForExistence(timeout: 30))
                for _ in 0..<4 where !adopt.isHittable { app.swipeUp(); Thread.sleep(forTimeInterval: 0.5) }
                adopt.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            }
            let meet = app.buttons.matching(NSPredicate(format: "label CONTAINS 'JellyCoins' OR label ENDSWITH 'free'")).firstMatch
            XCTAssertTrue(meet.waitForExistence(timeout: 40))
            sleep(3)
            meet.tap()
            sleep(3)
            for _ in 0..<(round + 1) { app.coordinate(withNormalizedOffset: CGVector(dx: 0.91, dy: 0.42)).tap(); sleep(2) }          // (the right arrow: different looks, Pip then Moss, not three blues)
            let pick = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Choose'")).firstMatch; XCTAssertTrue(pick.waitForExistence(timeout: 30)); pick.tap()
            let field = app.textFields.firstMatch; XCTAssertTrue(field.waitForExistence(timeout: 20))
            sleep(2)
            let cont = app.buttons["Continue"]; if cont.waitForExistence(timeout: 3) { cont.tap(); sleep(1) }
            let bring = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Bring' OR label BEGINSWITH 'Send'")).firstMatch
            XCTAssertTrue(bring.waitForExistence(timeout: 5))
            if bring.isHittable { bring.tap() } else { field.typeText("\n") }
            NSLog("[wh] brought home round %d", round + 1)
            sleep(wait)
        }
        app.terminate()
    }
}
