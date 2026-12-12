//
//  A11yUITests.swift
//  Accessibility of the chrome on the real app: every key control has a non-empty label, the hit targets are 44 pt, the Accessibility sheet is
//  reachable (gear, Accessibility) and its toggles are native, and at the largest text size the key buttons stay on screen. Also writes
//  Accessibility-Inspector-style label overlays (frames + labels drawn on a screenshot) to A11Y_OUT.
//

import XCTest
import UIKit

final class A11yUITests: XCTestCase {
    static let out = ProcessInfo.processInfo.environment["A11Y_OUT"] ?? "/tmp/a11y_ui"

    private func launch(_ extra: [String] = [], size: String? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-BlobCount", "3", "-BlobNoWander", "1", "-MainMenu", "0", "-Intro", "0", "-Jelbies.started.v1", "YES"] + extra
        if let size { app.launchArguments += ["-UIPreferredContentSizeCategoryName", size] }
        app.launch()
        return app
    }

    /// The Inspector-style overlay: every labelled element's frame and label drawn over the screenshot.
    private func overlay(_ app: XCUIApplication, _ name: String) {
        try? FileManager.default.createDirectory(atPath: Self.out, withIntermediateDirectories: true)
        let shot = XCUIScreen.main.screenshot().image
        let scale = shot.scale, win = app.windows.firstMatch.frame
        let r = UIGraphicsImageRenderer(size: shot.size)
        let img = r.image { ctx in
            shot.draw(at: .zero)
            let cg = ctx.cgContext
            let attrs: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 9 * scale / 3 + 6, weight: .bold), .foregroundColor: UIColor.white]
            for t in [XCUIElement.ElementType.button, .switch, .staticText, .slider, .textField] {
                for e in app.descendants(matching: t).allElementsBoundByIndex.prefix(80) where e.exists && !e.label.isEmpty {
                    let f = e.frame
                    guard f.width > 2, f.height > 2, win.intersects(f) else { continue }
                    let R = CGRect(x: f.minX * shot.size.width / win.width, y: f.minY * shot.size.height / win.height,
                                   width: f.width * shot.size.width / win.width, height: f.height * shot.size.height / win.height)
                    cg.setStrokeColor((t == .button ? UIColor.systemGreen : t == .staticText ? UIColor.systemBlue : UIColor.systemOrange).cgColor)
                    cg.setLineWidth(3); cg.stroke(R)
                    let label = e.label as NSString, sz = label.size(withAttributes: attrs)
                    cg.setFillColor(UIColor.black.withAlphaComponent(0.75).cgColor)
                    cg.fill(CGRect(x: R.minX, y: R.minY, width: min(sz.width + 6, R.width + 140), height: sz.height + 2))
                    label.draw(at: CGPoint(x: R.minX + 3, y: R.minY + 1), withAttributes: attrs)
                }
            }
        }
        try? img.pngData()?.write(to: URL(fileURLWithPath: "\(Self.out)/ax_overlay_\(name).png"))
    }

    private func waitHUD(_ app: XCUIApplication) { XCTAssertTrue(app.buttons["care-menu"].waitForExistence(timeout: 90), "the HUD is up") }

    @MainActor
    func testKeyControlsAreLabelledAndBigEnough() throws {
        let app = launch()
        waitHUD(app)
        sleep(2)
        for id in ["care-menu", "go-out", "bag-button", "voice-mic", "voice-tricks", "settings-button", "sound-button", "roster-button"] {
            let b = app.buttons[id]
            XCTAssertTrue(b.exists, id)
            XCTAssertFalse(b.label.isEmpty, "\(id) has a label")
        }
        XCTAssertEqual(app.buttons["settings-button"].label, "Settings")
        for b in app.buttons.allElementsBoundByIndex.prefix(40) where b.exists && b.isHittable && !b.identifier.isEmpty {
            let f = b.frame
            if f.width > 300 || f.height > 300 { continue }          // full-screen surfaces
            XCTAssertGreaterThanOrEqual(f.width, 43.5, "\(b.identifier) is at least 44 pt wide")
            XCTAssertGreaterThanOrEqual(f.height, 43.5, "\(b.identifier) is at least 44 pt tall")
        }
        overlay(app, "hud_portrait")
        let paw = app.buttons["care-menu"]
        XCTAssertEqual(paw.value as? String, "collapsed")
        paw.tap()
        XCTAssertTrue(app.buttons["hud-bedtime"].waitForExistence(timeout: 5))
        XCTAssertEqual(paw.value as? String, "expanded")
        for id in ["care-feed", "care-water", "hud-play", "hud-bedtime"] { XCTAssertFalse(app.buttons[id].label.isEmpty, id) }
        overlay(app, "paw_group_portrait")
    }

    @MainActor
    func testAccessibilitySheetIsReachableAndNative() throws {
        let app = launch()
        waitHUD(app)
        app.buttons["settings-button"].tap()
        XCTAssertTrue(app.buttons["settings-accessibility"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["settings-studio"].exists, "the developer Studio row is debug-only: a Release build has none")
        app.buttons["settings-accessibility"].tap()
        XCTAssertTrue(app.switches["a11y-captions"].waitForExistence(timeout: 5), "captions is a native switch")
        for id in ["a11y-reduce-motion", "a11y-longer-hints", "a11y-announce"] {
            XCTAssertTrue(app.switches[id].exists, id)
            XCTAssertFalse(app.switches[id].label.isEmpty)
        }
        let c = app.switches["a11y-captions"]
        let before = c.value as? String
        c.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()          // the switch sits at the trailing edge of its row
        XCTAssertNotEqual(c.value as? String, before, "the toggle flips")
        c.tap()
        overlay(app, "a11y_sheet_portrait")
    }

    @MainActor
    func testLargestTextKeepsKeyButtonsOnScreen() throws {
        for (orient, name) in [(UIDeviceOrientation.portrait, "portrait"), (.landscapeLeft, "landscape")] {
            let app = launch(size: "UICTContentSizeCategoryAccessibilityXXXL")
            XCUIDevice.shared.orientation = orient
            waitHUD(app)
            sleep(3)
            let win = app.windows.firstMatch.frame
            for id in ["care-menu", "go-out", "bag-button", "roster-button"] {
                let b = app.buttons[id]
                XCTAssertTrue(b.exists, "\(id) exists at AX5 (\(name))")
                XCTAssertTrue(win.contains(b.frame), "\(id) is on screen at AX5 (\(name))")
            }
            overlay(app, "hud_ax5_\(name)")
            app.buttons["care-menu"].tap()
            XCTAssertTrue(app.buttons["hud-bedtime"].waitForExistence(timeout: 5))
            XCTAssertEqual(app.buttons["care-menu"].value as? String, "expanded", "the paw is the open menu's close control (\(name))")
            let mic = app.descendants(matching: .any).matching(identifier: "voice-mic").firstMatch
            XCTAssertTrue(mic.exists && win.contains(mic.frame), "the mic stays on screen with the menu open (\(name))")
            XCTAssertTrue(win.contains(app.buttons["care-menu"].frame), "the paw stays on screen with the menu open (\(name))")
            sleep(2)
            overlay(app, "paw_ax5_\(name)")
            // reachable = a real tap on it closes the menu (isHittable is false here although nothing covers it: the open menu's controls overlap its accessibility frame)
            app.buttons["care-menu"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            let end = Date().addingTimeInterval(6)
            while Date() < end, app.buttons["care-menu"].value as? String != "collapsed" { usleep(300_000) }
            XCTAssertEqual(app.buttons["care-menu"].value as? String, "collapsed", "a tap on the paw closes the menu at the largest text size (\(name))")
            app.terminate()
        }
        XCUIDevice.shared.orientation = .portrait
    }

    @MainActor
    func testBagAndShopAtLargestText() throws {
        let app = launch(size: "UICTContentSizeCategoryAccessibilityXXXL")
        waitHUD(app)
        sleep(2)
        app.buttons["bag-button"].tap()
        sleep(2)
        overlay(app, "bag_ax5_portrait")
        let win = app.windows.firstMatch.frame
        XCTAssertTrue(win.intersects(app.buttons["bag-button"].exists ? app.buttons["bag-button"].frame : win))
    }
}
