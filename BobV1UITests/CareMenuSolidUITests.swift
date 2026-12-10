//
//  CareMenuSolidUITests.swift
//  Real taps on the home care menu: the five rows must stay exactly where they are (and hittable) while Feed / Drink / Play open their options,
//  and the options (or the "No toys yet" pill) must sit inside the window and never cover a row or the X. Upright, then on its side.
//  Pictures go to CAREMENU_OUT (default /tmp/caremenu_ui).
//

import XCTest
import UIKit

final class CareMenuSolidUITests: XCTestCase {
    static let out = ProcessInfo.processInfo.environment["CAREMENU_OUT"] ?? "/tmp/caremenu_ui"
    private func save(_ name: String) {
        let shot = XCUIScreen.main.screenshot()
        let a = XCTAttachment(screenshot: shot); a.name = name; a.lifetime = .keepAlways; add(a)
        try? FileManager.default.createDirectory(atPath: Self.out, withIntermediateDirectories: true)
        try? shot.image.pngData()?.write(to: URL(fileURLWithPath: "\(Self.out)/\(name).png"))
    }
    private let rowIDs = ["care-feed", "care-water", "hud-play", "hud-bedtime", "hud-call-all"]

    @MainActor
    func testRowsStayPutWhileOptionsOpen() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-SetRoster", "pip,moss,lavender", "-FoodSeed", "1", "-Mute", "1", "-MainMenu", "0"]
        app.launch()
        let cont = app.buttons["Continue"]
        if cont.waitForExistence(timeout: 20) {
            for _ in 0..<6 where cont.exists { Thread.sleep(forTimeInterval: 2); cont.tap(); Thread.sleep(forTimeInterval: 1.5) }
        }
        for (orient, name) in [(UIDeviceOrientation.portrait, "portrait"), (.landscapeLeft, "landscape")] {
            XCUIDevice.shared.orientation = orient
            Thread.sleep(forTimeInterval: 5)
            let menu = app.buttons["care-menu"]
            XCTAssertTrue(menu.waitForExistence(timeout: 60), "the heart button is up (\(name))")
            menu.tap()
            XCTAssertTrue(app.buttons["care-feed"].waitForExistence(timeout: 5), "rows open (\(name))")
            Thread.sleep(forTimeInterval: 1.5)
            let window = app.windows.firstMatch.frame
            var rest: [String: CGRect] = [:]
            for id in rowIDs {
                let b = app.buttons[id]
                XCTAssertTrue(b.exists && window.contains(b.frame), "\(id) is there and inside the window at rest (\(name)): frame \(b.frame) window \(window)")
                rest[id] = b.frame
            }
            let x = menu.frame
            save("\(name)_0_rest")
            func check(_ step: String, options: XCUIElement) {
                Thread.sleep(forTimeInterval: 1.2)
                for id in rowIDs {
                    let b = app.buttons[id]
                    XCTAssertTrue(b.exists && window.contains(b.frame), "\(id) still inside the window after \(step) (\(name))")
                    let r = rest[id]!, f = b.frame
                    XCTAssertTrue(abs(f.minX - r.minX) < 1 && abs(f.minY - r.minY) < 1 && abs(f.width - r.width) < 1 && abs(f.height - r.height) < 1, "\(id) did not move after \(step) (\(name)): \(r) -> \(f)")
                }
                XCTAssertTrue(options.waitForExistence(timeout: 3), "options of \(step) show (\(name))")
                let o = options.frame
                XCTAssertTrue(window.insetBy(dx: 4, dy: 20).contains(o), "options of \(step) inside the window (\(name)): \(o) in \(window)")
                for id in rowIDs { XCTAssertFalse(o.intersects(rest[id]!), "options of \(step) cover \(id) (\(name))") }
                XCTAssertFalse(o.intersects(x), "options of \(step) cover the X (\(name))")
                save("\(name)_\(step)")
            }
            func tapMiddle(_ id: String) { app.buttons[id].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
            func first(_ prefix: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix)).firstMatch }
            tapMiddle("care-feed"); check("feed", options: first("care-food-"))
            tapMiddle("care-water"); check("drink", options: first("care-drink-"))
            tapMiddle("hud-play"); check("play", options: first("play-toy-").exists ? first("play-toy-") : app.buttons["play-toys-empty"])
            menu.tap()          // the X
            Thread.sleep(forTimeInterval: 1.0)
            XCTAssertFalse(app.buttons["care-feed"].exists, "the X closes the rows (\(name))")
            save("\(name)_closed")
        }
        app.terminate()
    }
}
