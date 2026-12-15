//
//  SkinPackPageUITests.swift
//  The premium store's cash Jelly Spring: the store's bundle card opens it (not the cream sheet), the right arrow steps through all 18 on-sale Jelmiko and wraps, the five tab pills jump to their
//  first Jelmiko, each page's gold button reads "<Name> . price" at the table price (priced mode) or the unavailable label (the -TestAllSpeciesOff mode), the control is whole inside the window
//  and not covered by the About card, and Back returns to the store front. Run upright and sideways on any device.
//

import XCTest

final class SkinPackPageUITests: XCTestCase {
    private let tipsSeen = ["shop", "town", "feed", "clean", "tricks", "book", "dress", "play", "spring", "park", "trophies", "race", "show", "volley", "camp", "powerup", "styles"].flatMap { ["-Jelbies.tip.\($0).v1", "YES"] }
    private let names = ["Blue", "Lemon Drop", "Taro", "Matcha", "Berry", "Stargazer", "Teddy", "Panda", "Moomoo", "Sunset", "Ocean", "Sugar Cloud", "Ruby", "Sapphire", "Opal", "Pearl", "Goldie", "Rose Gold"]
    private let prices = ["$0.99", "$0.99", "$0.99", "$0.99", "$0.99", "$0.99", "$1.99", "$2.99", "$3.99", "$1.99", "$2.99", "$3.99", "$1.99", "$2.99", "$3.99", "$1.99", "$2.99", "$3.99"]
    private let firstOfTab = ["classics": "Blue", "critters": "Teddy", "fades": "Sunset", "gems": "Ruby", "shinies": "Pearl"]
    override func setUp() { continueAfterFailure = false; XCUIApplication().terminate() }          // (never inherit a running app from the previous test)
    override func tearDown() { XCUIDevice.shared.orientation = .portrait }
    private func el(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }
    private func tap(_ e: XCUIElement) { e.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }

    private func run(landscape: Bool, priced: Bool) {
        let app = XCUIApplication()
        app.launchArguments += ["-SetRoster", "pip,moss,lavender", "-MainMenu", "0", "-Intro", "0", "-Jelbies.started.v1", "YES", "-BlobDrops.v1", "5000", "-StoreSeed", "1", "-StoreOpen", "shop", "-Mute", "1", "-ClockHour", "12", "-BlobNoWander", "1", "-FullGame", "1", "-PremiumBannerPlayed", "1", "-PremiumBannerReset", "1"]  + (priced ? [] : ["-TestAllSpeciesOff", "1", "-SpringNoProducts", "1"]) + tipsSeen
        if landscape { XCUIDevice.shared.orientation = .landscapeLeft }
        app.launch()
        XCTAssertTrue(el(app, "shop-screen").waitForExistence(timeout: 180)); sleep(2)
        let entry = el(app, "premium-entry"); XCTAssertTrue(entry.waitForExistence(timeout: 10)); sleep(4)
        entry.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).tap()
        XCTAssertTrue(el(app, "premium-featured-open").waitForExistence(timeout: 30), "store front"); sleep(3)
        var card = el(app, "premium-card-bundle")
        for _ in 0..<6 where !card.exists || card.frame.midY > app.windows.firstMatch.frame.height - 40 { app.swipeUp(); sleep(1); card = el(app, "premium-card-bundle") }
        XCTAssertTrue(card.waitForExistence(timeout: 10), "bundle card"); tap(card)
        XCTAssertTrue(el(app, "skin-pack-page").waitForExistence(timeout: 20), "the skin pack page opens")
        XCTAssertFalse(el(app, "spring-bundle-sheet").exists, "no cream sheet")
        sleep(4)
        let window = app.windows.firstMatch.frame
        let cardFrame = { () -> CGRect in let c = self.el(app, "skin-pack-card"); return c.exists ? c.frame : CGRect(x: 0, y: window.height * 0.5, width: 1, height: 1) }          // (sideways the card is a scroll child without a lookup id: the name sits in the top half)
        func shownName() -> (String, XCUIElement)? {
            for n in names { let e = app.staticTexts[n].firstMatch; if e.exists && e.frame.height > 20 && e.frame.minY < cardFrame().minY { return (n, e) } }
            return nil
        }
        XCTAssertTrue(app.staticTexts["Blue"].firstMatch.waitForExistence(timeout: 10))
        // the right arrow steps through all 18 in order and wraps to the first; each page's gold button
        for i in 0...names.count {
            let shown = shownName()
            XCTAssertEqual(shown?.0, names[i % names.count], "page \(i)")
            if let e = shown?.1 { XCTAssertTrue(e.frame.minX >= window.minX && e.frame.maxX <= window.maxX, "the name is inside the window") }
            let buy = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND NOT label BEGINSWITH %@", "\u{00B7} $", "All 8")).firstMatch, unavailable = app.buttons["Not Available Right Now"].firstMatch
            let control = buy.exists ? buy : unavailable
            XCTAssertTrue(control.exists, "the buy control or the unavailable label shows (\(names[i % names.count]))")
            let f = control.frame
            XCTAssertTrue(f.minX >= window.minX - 0.5 && f.maxX <= window.maxX + 0.5 && f.minY >= window.minY - 0.5 && f.maxY <= window.maxY + 0.5, "the control is inside the window: \(f) in \(window)")
            if priced { XCTAssertEqual(buy.label, "\(names[i % names.count]) \u{00B7} \(prices[i % names.count])", "the button") } else { XCTAssertFalse(buy.exists, "no price when unavailable: \(buy.label) args \(app.launchArguments.suffix(6))") }
            let card2 = cardFrame()
            if self.el(app, "skin-pack-card").exists {
            if card2.maxY <= window.maxY { XCTAssertLessThanOrEqual(card2.maxY, f.minY + 0.5, "a card that fits sits above the control, not over it") }
            XCTAssertLessThan(card2.minY, f.minY - 20, "at least the card's first line shows above the buy bar")
            }
            if i < names.count { tap(app.buttons["Next Jelmiko"]); sleep(2) }
        }
        // the tab pills jump to their first Jelmiko
        for (tab, first) in firstOfTab.sorted(by: { $0.key < $1.key }) {
            tap(app.buttons[tab.capitalized].firstMatch); sleep(2)
            XCTAssertEqual(shownName()?.0, first, "tab \(tab)")
        }
        let window2 = window; _ = window2
        // Back returns to the store front
        tap(app.buttons["Back to All Packs"].firstMatch)
        XCTAssertTrue(el(app, "premium-featured-open").waitForExistence(timeout: 15), "back at the store front")
        XCTAssertFalse(el(app, "skin-pack-page").exists)
    }

    func testUpright() { run(landscape: false, priced: true) }
    func testSideways() { run(landscape: true, priced: true) }
    func testUnavailableUpright() { run(landscape: false, priced: false) }
}
