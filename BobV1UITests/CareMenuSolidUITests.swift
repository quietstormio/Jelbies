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

    // MARK: - w1a-caremenu: the trick / compete chips are an overlay strip (never in the column), and every row fits a 375 pt tall screen

    private func launchHome(_ extra: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-FoodSeed", "1", "-Mute", "1", "-MainMenu", "0", "-Intro", "0", "-Jelbies.started.v1", "YES", "-BlobDrops.v1", "300", "-BlobNoWander", "1"] + extra
        app.launch()
        let cont = app.buttons["Continue"]
        if cont.waitForExistence(timeout: 20) {
            for _ in 0..<6 where cont.exists { Thread.sleep(forTimeInterval: 2); cont.tap(); Thread.sleep(forTimeInterval: 1.5) }
        }
        return app
    }


    /// XCUI reports a row's frame even where a scroll view clips it away, so also LOOK: the pixel just inside the row's left end must be the cream of its capsule.
    private func drawnCream(_ shot: XCUIScreenshot, window: CGRect, frame f: CGRect) -> Bool {
        guard let cg = shot.image.cgImage else { return true }
        let w = CGFloat(cg.width), h = CGFloat(cg.height)
        let rotated = (w < h) != (window.width < window.height)          // a phone on its side comes back as a turned portrait picture
        let scale = rotated ? h / window.width : w / window.width
        let px = f.minX + min(10, f.width / 2), py = f.midY
        let ix = rotated ? w - py * scale : px * scale, iy = rotated ? px * scale : py * scale
        guard ix >= 0, iy >= 0, ix < w, iy < h else { return false }
        var rgba = [UInt8](repeating: 0, count: 4)
        guard let ctx = CGContext(data: &rgba, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let one = cg.cropping(to: CGRect(x: Int(ix), y: Int(iy), width: 1, height: 1)) else { return true }
        ctx.draw(one, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return rgba[0] > 205 && rgba[1] > 190 && rgba[2] > 165
    }

    /// Every row inside the window, at least 44 pt tall, and the pink X whole and inside the window.
    private func assertColumnInside(_ app: XCUIApplication, rows: [String], _ what: String) {
        let window = app.windows.firstMatch.frame
        let x = app.buttons["care-menu"]
        XCTAssertTrue(x.exists && window.contains(x.frame), "the X is whole and inside the window (\(what)): \(x.frame) in \(window)")
        var prev: CGRect?
        let shot = XCUIScreen.main.screenshot()
        print("FRAMES \(what): window \(window) X \(x.frame) " + rows.map { "\($0) \(app.buttons[$0].frame) hit=\(app.buttons[$0].isHittable)" }.joined(separator: " | "))
        for id in rows {
            let b = app.buttons[id]
            XCTAssertTrue(b.exists, "\(id) is there (\(what))")
            XCTAssertTrue(window.contains(b.frame), "\(id) is inside the window (\(what)): \(b.frame) in \(window)")
            XCTAssertGreaterThanOrEqual(b.frame.height, 43.5, "\(id) is a 44 pt tap target (\(what)): \(b.frame)")
            XCTAssertFalse(b.frame.intersects(x.frame), "\(id) does not touch the X (\(what))")
            XCTAssertTrue(drawnCream(shot, window: window, frame: b.frame), "\(id) is really drawn (not clipped away by the column's scroll) (\(what)): \(b.frame)")
            let bar = app.buttons["settings-button"].frame          // the top bar (the coin pill shares its row)
            XCTAssertGreaterThanOrEqual(b.frame.minY, bar.maxY - 1, "\(id) is below the top bar (\(what)): \(b.frame) bar \(bar)")
            if let p = prev { XCTAssertFalse(p.intersects(b.frame), "\(id) does not overlap the row above (\(what))") }
            prev = b.frame
        }
    }

    @MainActor
    func testGroupMenuAllRowsOnScreenDayAndNight() throws {
        for (hour, rows) in [("12", ["care-feed", "care-water", "hud-play", "hud-bedtime", "hud-call-all"]), ("22", ["care-feed", "care-water", "hud-play", "hud-bedtime", "hud-call-all"])] {
            let app = launchHome(["-SetRoster", "bob,pip,moss", "-ClockHour", hour])
            for (orient, name) in [(UIDeviceOrientation.portrait, "portrait"), (.landscapeLeft, "landscape")] {
                XCUIDevice.shared.orientation = orient
                Thread.sleep(forTimeInterval: 5)
                let menu = app.buttons["care-menu"]
                XCTAssertTrue(menu.waitForExistence(timeout: 60), "the heart button is up (\(name) \(hour))")
                menu.tap()
                XCTAssertTrue(app.buttons["care-feed"].waitForExistence(timeout: 5), "rows open (\(name) \(hour))")
                Thread.sleep(forTimeInterval: 1.5)
                assertColumnInside(app, rows: rows, "group \(name) hour \(hour)")
                save("group_h\(hour)_\(name)")
                menu.tap()
                Thread.sleep(forTimeInterval: 1)
            }
            app.terminate()
        }
    }

    @MainActor
    func testIndividualMenuStripsNeverMoveTheColumn() throws {
        let rows = ["hud-dress", "care-clean", "hud-tricks", "hud-compete", "hud-come"]
        for (orient, name) in [(UIDeviceOrientation.portrait, "portrait"), (.landscapeLeft, "landscape")] {
            let app = launchHome(["-SetRoster", "bob,pip,moss", "-ClockHour", "12", "-HUDHighlight", "0", "-GrantTrick", "strut"])          // (a fresh launch per orientation: the highlight is taken on launch)
            defer { app.terminate() }
            XCUIDevice.shared.orientation = orient
            Thread.sleep(forTimeInterval: 6)
            let menu = app.buttons["care-menu"]
            XCTAssertTrue(menu.waitForExistence(timeout: 60), "the heart / X button is up (\(name))")
            if !app.buttons["hud-tricks"].exists { menu.tap() }
            XCTAssertTrue(app.buttons["hud-tricks"].waitForExistence(timeout: 10), "his rows are open (\(name))")
            Thread.sleep(forTimeInterval: 1.5)
            let window = app.windows.firstMatch.frame
            assertColumnInside(app, rows: rows, "individual rest \(name)")
            var rest: [String: CGRect] = [:]
            for id in rows { rest[id] = app.buttons[id].frame }
            let x = menu.frame
            save("indiv_\(name)_0_rest")
            func check(_ step: String, chips: [String], first: String) {
                Thread.sleep(forTimeInterval: 1.5)
                assertColumnInside(app, rows: rows, "\(step) open \(name)")
                for id in rows {
                    let r = rest[id]!, f = app.buttons[id].frame
                    XCTAssertTrue(abs(f.minX - r.minX) < 1 && abs(f.minY - r.minY) < 1 && abs(f.width - r.width) < 1 && abs(f.height - r.height) < 1, "\(id) did not move for \(step) (\(name)): \(r) -> \(f)")
                }
                XCTAssertTrue(abs(menu.frame.minX - x.minX) < 1 && abs(menu.frame.minY - x.minY) < 1, "the X did not move for \(step) (\(name))")
                let c = app.buttons[first]
                XCTAssertTrue(c.waitForExistence(timeout: 3), "first chip of \(step) shows (\(name))")
                XCTAssertTrue(drawnCream(XCUIScreen.main.screenshot(), window: window, frame: c.frame), "first chip of \(step) is really drawn (\(name)): \(c.frame)")
                XCTAssertTrue(window.insetBy(dx: 4, dy: 20).contains(c.frame), "first chip of \(step) inside the window (\(name)): \(c.frame) in \(window)")
                for id in rows { XCTAssertFalse(c.frame.intersects(rest[id]!), "first chip of \(step) covers \(id) (\(name))") }
                XCTAssertFalse(c.frame.intersects(x), "first chip of \(step) covers the X (\(name))")
                for id in chips { XCTAssertTrue(app.buttons[id].exists, "chip \(id) is offered (\(name))") }
                save("indiv_\(name)_\(step)")
            }
            app.buttons["hud-tricks"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            check("tricks", chips: ["hud-trick-sit", "hud-trick-strut"], first: "hud-trick-sit")
            app.buttons["hud-compete"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            check("compete", chips: ["hud-compete-track", "hud-compete-show", "hud-compete-volley"], first: "hud-compete-track")
            app.buttons["hud-compete"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()   // folds the chips
            Thread.sleep(forTimeInterval: 1)
            XCTAssertFalse(app.buttons["hud-compete-track"].exists, "a second tap folds the compete chips (\(name))")
        }
    }
}
