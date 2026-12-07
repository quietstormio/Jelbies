//
//  StoreSpinUITests.swift
//  Real touches on the premium store: the Jelmiko on the store front and on a pack's page turns when dragged sideways; on the front a vertical drag that starts on him still scrolls the list.
//  Pictures go to STORESPIN_OUT. The tests only check what a touch can see (the stage's picture changes); the pictures are meant to be looked at.
//

import XCTest

final class StoreSpinUITests: XCTestCase {
    static let out = ProcessInfo.processInfo.environment["STORESPIN_OUT"] ?? "/tmp/storespin_out"
    private let tipsSeen = ["shop", "town", "feed", "clean", "tricks", "book", "dress", "play", "spring", "park", "trophies", "race", "show", "volley", "camp", "powerup", "styles"].flatMap { ["-Jelbies.tip.\($0).v1", "YES"] }
    private let big = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]

    override func setUp() {
        continueAfterFailure = true
        try? FileManager.default.createDirectory(atPath: Self.out, withIntermediateDirectories: true)
    }
    override func tearDown() { XCUIDevice.shared.orientation = .portrait }

    private func shot(_ name: String) { try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: Self.out + "/\(name).png")) }
    private func el(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }
    private func stage(_ app: XCUIApplication) -> XCUIElement {
        let byId = el(app, "premium-stage")
        if byId.exists { return byId }
        return app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'wearing the'")).firstMatch
    }
    /// A picture of just the stage (the Jelmiko's area).
    private func stagePicture(_ app: XCUIApplication) -> UIImage { stage(app).screenshot().image }
    /// The share of the middle of the stage (where the Jelmiko stands) whose pixels differ clearly: idle motion and dust give a small share, a turned Jelmiko a large one.
    private func difference(_ a: UIImage, _ b: UIImage) -> Double {
        func grid(_ i: UIImage) -> [UInt8] {
            let n = 96; var px = [UInt8](repeating: 0, count: n * n * 4)
            guard let cg = i.cgImage, let ctx = CGContext(data: &px, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return px }
            let w = CGFloat(cg.width), h = CGFloat(cg.height)
            guard let mid = cg.cropping(to: CGRect(x: w * 0.2, y: h * 0.1, width: w * 0.6, height: h * 0.8)) else { return px }
            ctx.draw(mid, in: CGRect(x: 0, y: 0, width: n, height: n)); return px
        }
        let x = grid(a), y = grid(b); var d = 0
        for i in stride(from: 0, to: x.count, by: 4) where abs(Int(x[i]) - Int(y[i])) + abs(Int(x[i+1]) - Int(y[i+1])) + abs(Int(x[i+2]) - Int(y[i+2])) > 60 { d += 1 }
        return Double(d) / Double(x.count / 4)
    }

    private func open(_ app: XCUIApplication, slug: String?, landscape: Bool, largest: Bool = false) {
        app.launchArguments += ["-SetRoster", "pip,moss,lavender", "-MainMenu", "0", "-Intro", "0", "-Jelbies.started.v1", "YES", "-BlobDrops.v1", "5000", "-StoreSeed", "1", "-StoreOpen", "shop", "-Mute", "1", "-ClockHour", "12", "-BlobNoWander", "1", "-PackCaptureNoRetry", "YES", "-WearWho", "0", "-PackCaptureBar", "buy", "-PackCapturePrice", "$2.99", "-Jelbies.firstPlayed.v1", "1"] + tipsSeen + (largest ? big : [])
        app.launch()
        XCTAssertTrue(el(app, "shop-screen").waitForExistence(timeout: 180), "shop"); sleep(2)
        if landscape { XCUIDevice.shared.orientation = .landscapeLeft; sleep(3) }
        let b = el(app, "premium-entry"); XCTAssertTrue(b.waitForExistence(timeout: 10), "entry"); sleep(2); b.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).tap()
        XCTAssertTrue(el(app, "premium-featured-open").waitForExistence(timeout: 30), "store front"); sleep(4)
        guard let slug else { return }
        let f = el(app, "premium-card-\(slug)"); XCTAssertTrue(f.waitForExistence(timeout: 5), "card \(slug)")
        let H = app.frame.height
        for _ in 0..<12 {
            let y = f.frame.midY
            if y > 200 && y < H - 200 { break }
            if y >= H - 200 { app.swipeUp() } else { app.swipeDown() }
            sleep(2)
        }
        f.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap(); sleep(8)
        XCTAssertTrue(el(app, "premium-buy").exists, "page \(slug) opened")
    }

    private func drag(_ app: XCUIApplication, in e: XCUIElement, from a: CGVector, to b: CGVector) {
        e.coordinate(withNormalizedOffset: a).press(forDuration: 0.05, thenDragTo: e.coordinate(withNormalizedOffset: b))
        sleep(3)
    }
    /// Sideways across the Jelmiko; the stage's picture must change. Then a double tap brings the view back.
    @discardableResult private func spin(_ app: XCUIApplication, _ name: String, expectTurn: Bool = true) -> Bool {
        let s = stage(app); XCTAssertTrue(s.waitForExistence(timeout: 5), "stage")
        sleep(1)
        shot(name + "_a_before"); let before = stagePicture(app)
        sleep(3); let idle = stagePicture(app)          // control: the same view three seconds later, no touch
        drag(app, in: s, from: CGVector(dx: 0.30, dy: 0.45), to: CGVector(dx: 0.70, dy: 0.45))
        shot(name + "_b_after"); let after = stagePicture(app)
        let ctl = difference(before, idle), dd = difference(idle, after)
        let turned = dd > 0.08 && dd > ctl * 3
        NSLog("SPINMETRIC %@ control %.3f drag %.3f turned %d", name, ctl, dd, turned ? 1 : 0)
        if expectTurn { XCTAssertTrue(turned, "\(name): the stage did not turn (control \(ctl), drag \(dd))") }
        s.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)).doubleTap(); sleep(3)
        return turned
    }

    // MARK: store front

    private func front(landscape: Bool, largest: Bool = false) {
        let tag = (landscape ? "front_landscape" : "front_portrait") + (largest ? "_largest" : "")
        let app = XCUIApplication(); open(app, slug: nil, landscape: landscape, largest: largest)
        shot(tag + "_0_start")
        if largest { app.terminate(); return }
        spin(app, tag + "_1_sideways")
        // a vertical drag that starts on the Jelmiko: the list scrolls
        let s = stage(app), open0 = el(app, "premium-featured-open"), y0 = open0.frame.midY
        drag(app, in: s, from: CGVector(dx: 0.5, dy: 0.80), to: CGVector(dx: 0.5, dy: 0.10))
        shot(tag + "_2_vertical"); let y1 = open0.frame.midY
        XCTAssertLessThan(y1, y0 - 40, "the front did not scroll from a vertical drag on the Jelmiko (\(y0) -> \(y1))")
        app.terminate()
    }
    func testFrontPortrait() { front(landscape: false) }
    func testFrontLandscape() { front(landscape: true) }
    func testFrontLargestText() { front(landscape: false, largest: true) }

    // MARK: a pack's page

    private func page(landscape: Bool, slug: String) {
        let tag = "page_\(slug)_" + (landscape ? "landscape" : "portrait")
        let app = XCUIApplication(); open(app, slug: slug, landscape: landscape)
        let hasTricks = el(app, "premium-tab-1").waitForExistence(timeout: 6)
        spin(app, tag + "_1_bare")
        // after a piece is tried on
        if let t = firstTile(app, prefix: "premium-try-") { t.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap(); sleep(2) }
        spin(app, tag + "_2_tried_on")
        // another Jelmiko
        let who = el(app, "premium-who-1"); if who.exists { who.tap(); sleep(8); spin(app, tag + "_6_other_jelmiko") }
        XCUIDevice.shared.press(.home); sleep(3); app.activate(); sleep(5)
        spin(app, tag + "_5a_after_background_idle")
        if !hasTricks { app.terminate(); return }          // (the Chill pack has no tricks: only the clothes cases)
        // tricks: play one and let it finish
        el(app, "premium-tab-1").tap(); sleep(1)
        let plays = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'premium-play-'")).allElementsBoundByIndex.filter { $0.isHittable }
        if let p = plays.first { p.tap(); sleep(25) }
        spin(app, tag + "_3_after_trick")
        // a trick interrupted by another tile, then by the Clothes switch
        let plays2 = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'premium-play-'")).allElementsBoundByIndex.filter { $0.isHittable }
        if plays2.count > 1 { plays2[0].tap(); sleep(2); plays2[1].tap(); sleep(2) }
        el(app, "premium-tab-0").tap(); sleep(30)
        spin(app, tag + "_4_after_interrupted")
        // back from the background
        XCUIDevice.shared.press(.home); sleep(3); app.activate(); sleep(5)
        spin(app, tag + "_5_after_background")
        // a trick just started (2 s), then the Jelmiko is switched / the app goes away / the pack is left and opened again
        func startTrick() { el(app, "premium-tab-1").tap(); sleep(1); if let p = playTile(app) { p.tap(); sleep(2) } }
        startTrick(); if who.exists { el(app, "premium-who-0").tap(); sleep(8) }; el(app, "premium-tab-0").tap(); sleep(1)
        spin(app, tag + "_7_trick_then_switch_jelmiko")
        startTrick(); XCUIDevice.shared.press(.home); sleep(3); app.activate(); sleep(6); el(app, "premium-tab-0").tap(); sleep(1)
        spin(app, tag + "_8_trick_then_background")
        startTrick(); el(app, "premium-close").tap(); sleep(3)
        let f = el(app, "premium-card-\(slug)"); if f.waitForExistence(timeout: 5) { f.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap(); sleep(8) }
        spin(app, tag + "_9_trick_then_back_and_reopen")
        app.terminate()
    }
    private func playTile(_ app: XCUIApplication) -> XCUIElement? {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'premium-play-'")).allElementsBoundByIndex.first { $0.isHittable }
    }
    private func firstTile(_ app: XCUIApplication, prefix: String) -> XCUIElement? {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix)).allElementsBoundByIndex.first { $0.isHittable }
    }
    func testPageChillPortrait() { page(landscape: false, slug: "chill") }
    func testPageChillLandscape() { page(landscape: true, slug: "chill") }
    func testPageHeartsPortrait() { page(landscape: false, slug: "hearts") }
    func testPageHeartsLandscape() { page(landscape: true, slug: "hearts") }

    // MARK: the Jelly Spring's tab strip (a picture at whatever text size the simulator is set to: STORESPIN_NAME names it)
    func testSpringTabsPicture() {
        let app = XCUIApplication()
        app.launchArguments += ["-NewGame", "lavender", "-MainMenu", "0", "-PickerMode", "more", "-Intro", "0", "-Mute", "1"]
        app.launch(); sleep(25)
        shot(ProcessInfo.processInfo.environment["STORESPIN_NAME"] ?? "spring")
        app.terminate()
    }
}
