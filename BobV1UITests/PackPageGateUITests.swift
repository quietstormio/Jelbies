//
//  PackPageGateUITests.swift
//  Capture aid, not a regression test (packs round 3 gate): the store front and every pack page, portrait / landscape, default / largest text, plus a few try-ons. Pictures go to PACKPAGE_OUT.
//

import XCTest

final class PackPageGateUITests: XCTestCase {
    static let out = ProcessInfo.processInfo.environment["PACKPAGE_OUT"] ?? "/tmp/packpage_gate_out"
    private let tipsSeen = ["shop", "town", "feed", "clean", "tricks", "book", "dress", "play", "spring", "park", "trophies", "race", "show", "volley", "camp", "powerup", "styles"].flatMap { ["-Jelbies.tip.\($0).v1", "YES"] }
    private let big = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
    private func base(_ roster: String) -> [String] { ["-SetRoster", roster, "-MainMenu", "0", "-Intro", "0", "-Jelbies.started.v1", "YES", "-BlobDrops.v1", "5000", "-StoreSeed", "1", "-StoreOpen", "shop", "-Mute", "1", "-ClockHour", "12", "-BlobNoWander", "1", "-PackCaptureNoRetry", "YES", "-WearList", "flowerCrown,glassesRound,sneakerMint,bowtieSky", "-WearWho", "0"] }

    override func setUp() {
        continueAfterFailure = true
        try? FileManager.default.createDirectory(atPath: Self.out, withIntermediateDirectories: true)
    }
    override func tearDown() { XCUIDevice.shared.orientation = .portrait }

    private func shot(_ name: String) { try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: Self.out + "/\(name).png")) }
    private func el(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    private func run(_ name: String, slug: String?, landscape: Bool, largest: Bool, steps: (XCUIApplication) -> Void = { _ in }) {
        let app = XCUIApplication()
        app.launchArguments += base("pip,moss,lavender") + tipsSeen + ["-PackCaptureBar", "buy", "-PackCapturePrice", "$2.99"] + (largest ? big : [])
        app.launch()
        XCTAssertTrue(el(app, "shop-screen").waitForExistence(timeout: 180), "shop"); sleep(2)
        if landscape { XCUIDevice.shared.orientation = .landscapeLeft; sleep(3) }
        let b = el(app, "premium-entry"); XCTAssertTrue(b.waitForExistence(timeout: 10), "entry"); b.tap()
        XCTAssertTrue(el(app, "premium-featured-open").waitForExistence(timeout: 30), "store front"); sleep(3)
        if let slug {
            let f = el(app, "premium-card-\(slug)"); XCTAssertTrue(f.waitForExistence(timeout: 5), "card \(slug)")
            var n = 0
            while !f.isHittable && n < 10 { app.swipeUp(); n += 1 }
            f.tap(); sleep(8)
        }
        steps(app)
        shot(name)
        app.terminate()
    }
    private func tryTile(_ app: XCUIApplication, _ id: String) {
        let t = el(app, "premium-try-\(id)"); var n = 0
        while !t.isHittable && n < 8 { el(app, "premium-try-\(id)").exists ? app.swipeLeft() : (); n += 1 }
        XCTAssertTrue(t.exists, "tile \(id)")
        t.tap(); sleep(2)
    }
    private func scrollRowToEnd(_ app: XCUIApplication) {
        let tiles = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'premium-try-'"))
        guard tiles.count > 0 else { return }
        for _ in 0..<6 { tiles.element(boundBy: 0).swipeLeft(); sleep(1) }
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
            for id in ["fedoraGrey", "bowtieSatin", "watchDress"] { self.tryTile(app, id) }; sleep(2)
        }
        run("tryon_shades_face", slug: "shades", landscape: false, largest: false) { app in self.tryTile(app, "browlineShades"); sleep(2) }
        run("tryon_capital_feet", slug: "capital", landscape: false, largest: false) { app in self.tryTile(app, "sneakerCity"); sleep(2) }
        run("tryon_chill_wrist_head_pair", slug: "chill", landscape: false, largest: false) { app in
            for id in ["wristWarmers", "beanieStripeGold"] { self.tryTile(app, id) }; sleep(2)
        }
    }
}
