//
//  PackPageGateUITests.swift
//  Capture aid, not a regression test (packs round 3 gate): the store front and every pack page, portrait / landscape, default / largest text, plus a few try-ons. Pictures go to PACKPAGE_OUT.
//

import XCTest

final class PackPageGateUITests: XCTestCase {
    static let out = ProcessInfo.processInfo.environment["PACKPAGE_OUT"] ?? "/tmp/packpage_gate_out"
    private let tipsSeen = ["shop", "town", "feed", "clean", "tricks", "book", "dress", "play", "spring", "park", "trophies", "race", "show", "volley", "camp", "powerup", "styles"].flatMap { ["-Jelbies.tip.\($0).v1", "YES"] }
    private let big = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
    private func base(_ roster: String) -> [String] { ["-SetRoster", roster, "-MainMenu", "0", "-Intro", "0", "-Jelbies.started.v1", "YES", "-BlobDrops.v1", "5000", "-StoreSeed", "1", "-StoreOpen", "shop", "-Mute", "1", "-ClockHour", "12", "-BlobNoWander", "1", "-FullGame", "1", "-PackCaptureNoRetry", "YES", "-WearList", "flowerCrown,glassesRound,sneakerMint,bowtieSky", "-WearWho", "0"] }

    override func setUp() {
        continueAfterFailure = true
        try? FileManager.default.createDirectory(atPath: Self.out, withIntermediateDirectories: true)
    }
    override func tearDown() { XCUIDevice.shared.orientation = .portrait }

    private func shot(_ name: String) { try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: Self.out + "/\(name).png")) }
    private func el(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    private func run(_ name: String, slug: String?, landscape: Bool, largest: Bool, steps: (XCUIApplication) -> Void = { _ in }) {
        let app = XCUIApplication()
        app.launchArguments += base("pip,moss,lavender") + tipsSeen + ["-PackCaptureBar", "buy", "-PackCapturePrice", "$2.99", "-Jelbies.firstPlayed.v1", "1"] + (largest ? big : [])
        app.launch()
        XCTAssertTrue(el(app, "shop-screen").waitForExistence(timeout: 180), "shop"); sleep(2)
        if landscape { XCUIDevice.shared.orientation = .landscapeLeft; sleep(3) }
        let b = el(app, "premium-entry"); XCTAssertTrue(b.waitForExistence(timeout: 10), "entry"); sleep(2); b.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).tap()
        XCTAssertTrue(el(app, "premium-featured-open").waitForExistence(timeout: 30), "store front"); sleep(3)
        if let slug {
            if slug == "capital" {
                el(app, "premium-featured-open").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap(); sleep(6)
                if !el(app, "premium-buy").exists {          // the button is below the fold of the front: scroll the front and tap it
                    let W = app.frame.width, H = app.frame.height
                    for _ in 0..<8 where !(el(app, "premium-featured-open").frame.midY > 60 && el(app, "premium-featured-open").frame.midY < H - 60) { self.drag(app, from: (W * 0.25, H * 0.8), to: (W * 0.25, H * 0.6)) }
                    el(app, "premium-featured-open").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap(); sleep(6)
                }
                if !el(app, "premium-buy").exists { let l = app.staticTexts["Look Inside"]; if l.exists { l.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap(); sleep(6) } }
                if !el(app, "premium-buy").exists { el(app, "premium-featured-open").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)).tap(); sleep(6) }
                sleep(3)
            }
            else {
                let f = el(app, "premium-card-\(slug)"); XCTAssertTrue(f.waitForExistence(timeout: 5), "card \(slug)")
                let H = app.frame.height
                for _ in 0..<12 {
                    let y = f.frame.midY
                    if y > 200 && y < H - 200 { break }
                    if y >= H - 200 { app.swipeUp() } else { app.swipeDown() }
                    sleep(2)
                }
                sleep(1)
                f.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap(); sleep(8)
                XCTAssertTrue(self.el(app, "premium-buy").exists, "page \(slug) opened")
            }
        }
        steps(app)
        shot(name)
        app.terminate()
    }
    private func scrollColumn(_ app: XCUIApplication) {
        let W = app.frame.width, H = app.frame.height
        if W > H { drag(app, from: (W * 0.75, H * 0.40), to: (W * 0.75, H * 0.15)) } else { drag(app, from: (W * 0.5, H * 0.45), to: (W * 0.5, H * 0.33)) }
    }
    private func drag(_ app: XCUIApplication, from: (CGFloat, CGFloat), to: (CGFloat, CGFloat)) {
        let W = app.frame.width, H = app.frame.height
        app.coordinate(withNormalizedOffset: CGVector(dx: from.0 / W, dy: from.1 / H)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: to.0 / W, dy: to.1 / H)))
        sleep(2)
    }
    /// Brings the tile into view (the page column up, the row of tiles left) and taps its middle by coordinate.
    private func tryTile(_ app: XCUIApplication, _ id: String) {
        let t = el(app, "premium-try-\(id)"); XCTAssertTrue(t.waitForExistence(timeout: 5), "tile \(id)")
        let W = app.frame.width, H = app.frame.height
        for _ in 0..<8 {
            let f = t.frame
            if f.midY > H - 130 || f.midY < 100 { scrollColumn(app); continue }
            if f.maxX > W - 24 { drag(app, from: (W * 0.85, f.midY), to: (W * 0.25, f.midY)); continue }
            break
        }
        t.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap(); sleep(2)
    }
    private func scrollRowToEnd(_ app: XCUIApplication) {
        let first = el(app, "premium-try-beanieChunky"); let W = app.frame.width, H = app.frame.height
        guard first.waitForExistence(timeout: 10) else { return }
        for _ in 0..<3 where first.frame.midY > H - 130 { scrollColumn(app) }
        let y = first.frame.midY
        guard y > 100 && y < H - 100 else { return }
        for _ in 0..<7 { drag(app, from: (W * 0.85, y), to: (W * 0.15, y)) }
    }

    private func page(_ slug: String) {
        for (land, lname) in [(false, "portrait"), (true, "landscape")] {
            for (large, sname) in [(false, "default"), (true, "largest")] {
                run("page_\(slug)_\(lname)_\(sname)", slug: slug, landscape: land, largest: large)
                if slug == "chill" { run("page_chill_\(lname)_\(sname)_end", slug: slug, landscape: land, largest: large) { self.scrollRowToEnd($0) } }
            }
        }
    }
    func testPageCapital() { page("capital") }
    func testPageHearts() { page("hearts") }
    func testPageShades() { page("shades") }
    func testPageDapper() { page("dapper") }
    func testPageChill() { page("chill") }
    func testPageShowtime() { page("showtime") }
    func testFront() {
        for (land, lname) in [(false, "portrait"), (true, "landscape")] {
            for (large, sname) in [(false, "default"), (true, "largest")] {
                run("storefront_\(lname)_\(sname)", slug: nil, landscape: land, largest: large)
            }
        }
    }
    func testTryOns() {
        run("tryon_dapper_head_neck_wrist", slug: "dapper", landscape: false, largest: false) { app in
            for id in ["bowtieSatin", "watchDress", "fedoraGrey"] { self.tryTile(app, id) }; sleep(2)
        }
        run("tryon_shades_face", slug: "shades", landscape: false, largest: false) { app in self.tryTile(app, "browlineShades"); sleep(2) }
        run("tryon_capital_feet", slug: "capital", landscape: false, largest: false) { app in self.tryTile(app, "sneakerCity"); sleep(2) }
        run("tryon_chill_wrist_head_pair", slug: "chill", landscape: false, largest: false) { app in
            for id in ["wristWarmers", "beanieStripeGold"] { self.tryTile(app, id) }; sleep(2)
        }
    }
}
