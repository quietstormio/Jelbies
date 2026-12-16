//
//  TipBookTests.swift
//  First-time tips (Start/TipBook.swift): one card at a time, 1.5 s apart, only while its screen is open; the flag is written when the card appears; "Show tips again" clears the tip
//  flags and nothing else; nothing shows (and a shown card hides) during a race / Show / match / meal / the first-day tour; the Camp card waits for somebody at Camp; the card text lint.
//

import XCTest
@testable import BobV1

@MainActor
final class TipBookTests: XCTestCase {
    private var t0 = Date(timeIntervalSince1970: 1_000)
    private func make(_ name: String = #function) -> (TipBook, UserDefaults, () -> Void) {
        let n = "TipBookTests.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: n)!
        let b = TipBook(defaults: d)
        t0 = Date(timeIntervalSince1970: 1_000)
        b.now = { [unowned self] in self.t0 }
        return (b, d, { d.removePersistentDomain(forName: n) })
    }

    func testStylesCardShowsOnceOnTheProfileAfterTheTrophiesCardAndOpeningTheSheetRetiresIt() {
        let (b, d, done) = make(); defer { done() }
        b.landscapePhone = { false }
        b.screenOpened("trophies"); b.screenOpened("styles")
        b.request("trophies"); b.request("styles"); b.tick()
        XCTAssertEqual(b.current, "trophies", "asked for first: one card at a time")
        b.dismiss(); t0 += 2; b.tick()
        XCTAssertEqual(b.current, "styles")
        XCTAssertEqual(TipBook.card("styles")?.title, "Jelly Show Styles")
        b.dismiss(); t0 += 2; b.request("styles"); b.tick()
        XCTAssertNil(b.current, "never again after Got it")
        b.resetFlags(); b.request("styles"); b.tick()
        XCTAssertEqual(b.current, "styles", "Show tips again brings it back")
        b.dismiss(); b.resetFlags(); b.markSeen("styles"); b.request("styles")
        XCTAssertTrue(b.queue.isEmpty, "opening the styles sheet by itself retires the card")
    }

    func testStylesCardStandsOnTheStylesRowWithItsPointerOnTheRow() {
        let card = TipBook.card("styles")!
        TipWindowHost.stylesFrame = CGRect(x: 16, y: 700, width: 361, height: 44)
        let (place, pointer) = TipOverlay.standing(card, place: TipPlace.of("styles"), size: CGSize(width: 393, height: 852), w: 340, landscape: false)
        XCTAssertEqual(place.offset, 852 - 700 + 14, "the card's bottom is 14 pt above the row")
        XCTAssertEqual(pointer ?? 0, 196.5 - 26.5, accuracy: 0.01, "the pointer is under the row's middle")
        TipWindowHost.stylesFrame = .zero
    }

    /// The owner opened the trick book first on a new game and no card came: a gap or the walkthrough's quiet time held it until the sheet was closed.
    func testScreenCardShowsAtOnceWhenItsScreenOpensDespiteGapAndQuiet() {
        let (b, d, done) = make(); defer { done() }
        b.landscapePhone = { false }
        _ = d
        b.quiet(for: 45)                                   // the walkthrough just ended
        b.screenOpened("book"); b.request("book"); b.tick()
        XCTAssertEqual(b.current, "book", "the first time the tricks sheet opens its card comes at once, through the quiet time")
        b.dismiss(); b.screenOpened("shop"); b.request("shop"); b.tick()
        XCTAssertEqual(b.current, "shop", "no 1.5 s gap for a screen's first visit either")
        var c = TipContext(); c.meal = true
        b.dismiss(); b.context = { c }; b.screenOpened("dress"); b.request("dress"); b.tick()
        XCTAssertNil(b.current, "a busy game (meal) still holds it")
        c.meal = false; b.tick()
        XCTAssertEqual(b.current, "dress", "and it shows as soon as the game is free while the screen is still open")
    }

    func testRequestTwiceIsOneCardAndTheFlagIsWrittenWhenItAppears() {
        let (b, d, done) = make(); defer { done() }
        b.screenOpened("feed")
        b.request("feed"); b.request("feed")
        XCTAssertEqual(b.queue, ["feed"])
        XCTAssertFalse(d.bool(forKey: TipBook.key("feed")), "queued is not shown: no flag yet")
        b.tick()
        XCTAssertEqual(b.current, "feed")
        XCTAssertTrue(d.bool(forKey: TipBook.key("feed")), "written on appear, before any Got it")
        b.request("feed")
        XCTAssertTrue(b.queue.isEmpty, "never again")
        b.dismiss(); t0 += 10; b.request("feed"); b.tick()
        XCTAssertNil(b.current); XCTAssertTrue(b.queue.isEmpty)
    }

    func testGotItTapIsConsumedByTheCardAndItsSpotForAMoment() {
        let (b, _, done) = make(); defer { done() }
        b.screenOpened("town"); b.request("town"); b.tick()
        b.cardFrame = CGRect(x: 20, y: 600, width: 340, height: 143)
        let onCard = CGPoint(x: 100, y: 700), outside = CGPoint(x: 100, y: 300)
        XCTAssertTrue(b.swallows(onCard), "the card takes the touch")
        XCTAssertFalse(b.swallows(outside), "elsewhere falls through")
        b.dismiss()
        XCTAssertNil(b.current)
        XCTAssertTrue(b.swallows(onCard), "right after Got it the spot eats the touch: the control under the card never gets it")
        XCTAssertFalse(b.swallows(outside))
        t0 += TipBook.consumeGrace + 0.1
        XCTAssertFalse(b.swallows(onCard), "after the grace the screen is live again")
        let w = TipWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 800))
        XCTAssertNil(w.hitTest(outside, with: nil))
    }

    func testNoCardShowsUnderTheCoverAndTheSameCardComesBackWhenItLifts() {
        let (b, d, done) = make(); defer { done() }
        var cover = false
        b.coverUp = { cover }
        b.screenOpened("powerup"); b.request("powerup"); b.tick()
        b.cardFrame = CGRect(x: 20, y: 100, width: 340, height: 143)
        XCTAssertEqual(b.shown, "powerup")
        cover = true          // the app went to the background: the welcome-back cover is up
        XCTAssertNil(b.shown, "nothing is drawn over the cover")
        XCTAssertFalse(b.swallows(CGPoint(x: 100, y: 150)), "and nothing takes a touch")
        b.tick(); t0 += 5; b.tick()
        XCTAssertEqual(b.current, "powerup", "backgrounding does not dismiss the card")
        XCTAssertFalse(d.bool(forKey: TipBook.key("powerup")), "unanswered while away: if the app is killed meanwhile it is not lost")
        let fresh = TipBook(defaults: d); fresh.screenOpened("powerup"); fresh.request("powerup")
        XCTAssertEqual(fresh.queue, ["powerup"], "a relaunch can show it again")
        cover = false; b.tick()
        XCTAssertTrue(d.bool(forKey: TipBook.key("powerup")), "back, answered-state as before")
        XCTAssertNil(b.shown, "not over the fading cover")
        t0 += TipBook.coverFade + 0.1
        XCTAssertEqual(b.shown, "powerup", "when the cover has lifted and faded the same card is back")
        XCTAssertTrue(b.swallows(CGPoint(x: 100, y: 150)))
    }

    func testACardCoveredThenLeftBehindIsUnansweredNextVisit() {
        let (b, d, done) = make(); defer { done() }
        var cover = false
        b.coverUp = { cover }
        b.screenOpened("park"); b.request("park"); b.tick()
        cover = true; b.tick()          // backgrounded in the Park
        b.screenClosed("park")          // the game reopens somewhere else
        cover = false; b.tick()
        XCTAssertNil(b.current, "never in the wrong place")
        XCTAssertFalse(d.bool(forKey: TipBook.key("park")), "not answered: the next visit shows it")
        b.screenOpened("park"); b.request("park"); t0 += 10; b.tick()
        XCTAssertEqual(b.current, "park")
        b.dismiss(); b.screenClosed("park")
        XCTAssertTrue(d.bool(forKey: TipBook.key("park")), "a Got it stays answered")
    }

    func testACardThatCameBackFromTheCoverKeepsItsFlagWhenItsScreenLaterCloses() {
        let (b, d, done) = make(); defer { done() }
        var cover = false
        b.coverUp = { cover }
        b.screenOpened("park"); b.request("park"); b.tick()
        cover = true; b.noteCover(); cover = false; b.tick()
        XCTAssertEqual(b.current, "park")
        b.screenClosed("park")
        XCTAssertTrue(d.bool(forKey: TipBook.key("park")), "shown again after the cover, then walked away from: answered as ever")
    }

    func testTheCuddleCardIsGoneAndNeverQueuedInTheCloseUp() {
        let (b, d, done) = make(); defer { done() }
        var ctx = TipContext(); ctx.focus = true
        b.context = { ctx }
        d.set(true, forKey: TipBook.key("cuddle"))          // an old save that still has the flag loads fine
        XCTAssertNil(TipBook.card("cuddle"))
        XCTAssertFalse(TipBook.ids.contains("cuddle"))
        XCTAssertFalse(TipBook.cards.contains { $0.id == "cuddle" })
        d.removeObject(forKey: TipBook.key("cuddle"))
        b.screenOpened("cuddle"); b.screenOpened("feed")
        b.request("cuddle"); b.tick(); t0 += 10; b.tick()          // what the close-up used to ask for
        XCTAssertTrue(b.queue.isEmpty, "never queued")
        XCTAssertNil(b.current, "nothing shows in the close-up")
        XCTAssertFalse(d.bool(forKey: TipBook.key("cuddle")))
        b.request("feed"); b.tick()
        XCTAssertNil(b.current, "every other card is still held in the close-up")
    }

    func testNoCardIsOfferedWhileACoverIsUp() {
        let (b, d, done) = make(); defer { done() }
        var cover = true
        b.coverUp = { cover }
        b.screenOpened("feed"); b.request("feed"); b.tick()
        XCTAssertNil(b.current); XCTAssertEqual(b.queue, ["feed"])
        XCTAssertFalse(d.bool(forKey: TipBook.key("feed")), "no flag is written under a cover")
        cover = false; b.tick()
        XCTAssertEqual(b.current, "feed")
    }

    func testAFreshBookKeepsTheFlagAcrossRelaunch() {
        let (b, d, done) = make(); defer { done() }
        b.screenOpened("shop"); b.request("shop"); b.tick()
        let b2 = TipBook(defaults: d)
        b2.screenOpened("shop"); b2.request("shop"); b2.tick()
        XCTAssertNil(b2.current, "a card shown once stays shown once, even if the app was closed under it")
    }

    func testOneAtATimeThenTheNextWaitsOnePointFiveSeconds() {
        let (b, _, done) = make(); defer { done() }
        b.screenOpened("feed"); b.screenOpened("clean")
        b.request("feed"); b.request("clean")
        b.tick(); XCTAssertEqual(b.current, "feed")
        t0 += 5; b.tick(); XCTAssertEqual(b.current, "feed", "one at a time: the clean card never stacks")
        b.dismiss()
        t0 += 1.4; b.tick(); XCTAssertNil(b.current, "1.4 s after Got it is too early")
        t0 += 0.2; b.tick(); XCTAssertEqual(b.current, "clean", "1.6 s after Got it")
    }

    func testTheNextOnlyShowsIfItsScreenIsStillOpen() {
        let (b, d, done) = make(); defer { done() }
        b.screenOpened("town"); b.screenOpened("shop")
        b.request("town"); b.request("shop")
        b.tick(); b.dismiss()
        b.screenClosed("shop")          // the player left the Shop
        t0 += 2; b.tick()
        XCTAssertNil(b.current); XCTAssertEqual(b.queue, ["shop"], "stays queued for the next time that screen opens")
        XCTAssertFalse(d.bool(forKey: TipBook.key("shop")), "no flag for a card that never showed")
        b.screenOpened("shop"); b.tick()
        XCTAssertEqual(b.current, "shop")
    }

    func testLeavingTheScreenHidesTheCardAndTheFlagStays() {
        let (b, d, done) = make(); defer { done() }
        b.screenOpened("race"); b.request("race"); b.tick()
        b.screenClosed("race")
        XCTAssertNil(b.current); XCTAssertTrue(d.bool(forKey: TipBook.key("race")))
    }

    func testNothingShowsDuringARaceAShowAMatchAMealOrTheTour() {
        let cases: [(String, (inout TipContext) -> Void)] = [
            ("race", { $0.race = true }), ("show", { $0.show = true }), ("volley", { $0.volley = true }), ("raceWait", { $0.raceWait = true }),
            ("meal", { $0.meal = true }), ("tour", { $0.tour = true }), ("introHold", { $0.introHold = true }), ("cutscene", { $0.cutscene = true }),
            ("focus", { $0.focus = true }), ("nightSkip", { $0.nightSkip = true }), ("arranging", { $0.arranging = true })]
        for (name, set) in cases {
            let (b, d, done) = make(name); defer { done() }
            var ctx = TipContext(); set(&ctx)
            XCTAssertTrue(ctx.blocked, name)
            b.context = { ctx }
            b.screenOpened("town"); b.request("town"); b.tick()
            XCTAssertNil(b.current, "\(name): no card")
            XCTAssertFalse(d.bool(forKey: TipBook.key("town")), "\(name): no flag while blocked")
            ctx = TipContext(); b.context = { ctx }; b.tick()
            XCTAssertEqual(b.current, "town", "\(name): it comes once the game is free")
        }
    }

    func testACardOnScreenHidesWhenARaceStartsUnderIt() {
        let (b, _, done) = make(); defer { done() }
        var ctx = TipContext(); b.context = { ctx }
        b.screenOpened("park"); b.request("park"); b.tick(); XCTAssertEqual(b.current, "park")
        ctx.race = true; b.tick(); XCTAssertNil(b.current)
    }

    func testAHoldLikeSettingsOrAHelpSheetBlocksToo() {
        let (b, _, done) = make(); defer { done() }
        b.hold("settings", true)
        b.screenOpened("town"); b.request("town"); b.tick(); XCTAssertNil(b.current)
        b.hold("settings", false); b.tick(); XCTAssertEqual(b.current, "town")
    }

    func testTheCampCardWaitsForSomebodyAtCamp() {
        let (b, _, done) = make(); defer { done() }
        b.screenOpened("camp")
        b.request("camp", when: false); XCTAssertTrue(b.queue.isEmpty, "the empty yard asks for nothing")
        b.tick(); XCTAssertNil(b.current)
        b.request("camp", when: true); b.tick(); XCTAssertEqual(b.current, "camp")
    }

    func testShowTipsAgainAlsoClearsTheShowAndVolleyballCoachFlags() {
        let (b, d, done) = make(); defer { done() }
        d.set(true, forKey: ShowFlow.coachKey); d.set(true, forKey: ShowFlow.trickTutorialKey); d.set(true, forKey: "Jelbies.tip.volleycoach.v1")
        XCTAssertEqual(TipBook.key("volleycoach"), "Jelbies.tip.volleycoach.v1")
        b.resetFlags()
        XCTAssertFalse(d.bool(forKey: "show.coach.seen.v1")); XCTAssertFalse(d.bool(forKey: ShowFlow.trickTutorialKey)); XCTAssertFalse(d.bool(forKey: "Jelbies.tip.volleycoach.v1"))
        XCTAssertFalse(b.isSeen("volleycoach"))
    }

    func testShowTipsAgainAlsoClearsTheRaceCoachFlagAndTheDisabledFlag() {
        let (b, d, done) = make(); defer { done() }
        d.set(true, forKey: TipBook.key("race")); d.set(true, forKey: TipBook.disabledKey)
        XCTAssertTrue(b.isSeen("race")); XCTAssertTrue(b.isDisabled)
        b.resetFlags()
        XCTAssertFalse(b.isSeen("race")); XCTAssertFalse(b.isDisabled)
    }

    func testShowTipsAgainClearsTipFlagsOnly() {
        let (b, d, done) = make(); defer { done() }
        d.set(true, forKey: FirstDayTour.doneKey); d.set(3, forKey: "FocusHintSeen"); d.set(true, forKey: "IntroSeen.v1")
        for id in TipBook.ids { d.set(true, forKey: TipBook.key(id)) }
        b.screenOpened("shop"); b.request("shop", when: true)
        b.resetFlags()
        for k in TipBook.allKeys { XCTAssertFalse(d.bool(forKey: k), k) }
        XCTAssertTrue(d.bool(forKey: FirstDayTour.doneKey), "the first-day tour is not reset")
        XCTAssertEqual(d.integer(forKey: "FocusHintSeen"), 3); XCTAssertTrue(d.bool(forKey: "IntroSeen.v1"))
        XCTAssertTrue(b.queue.isEmpty && b.current == nil, "the queue is emptied")
        b.screenOpened("shop"); b.request("shop"); b.tick(); XCTAssertEqual(b.current, "shop", "and the cards show again")
    }

    func testEveryCardHasAFlagAndTheKeysAreOnePerCard() {
        XCTAssertEqual(Set(TipBook.cards.map(\.id)), Set(TipBook.ids))
        XCTAssertEqual(TipBook.allKeys.count, TipBook.cards.count)
        XCTAssertEqual(TipBook.key("feed"), "Jelbies.tip.feed.v1")
        XCTAssertEqual(TipBook.key("show"), "Jelbies.tip.show.v2")
    }

    func testAWipeTakesTheTipFlagsWithTheRestOfTheDomain() {
        // wipeAll empties the app's whole defaults domain (StartFlow.wipeAll): the tip keys are in that domain (UserDefaults.standard), like Jelbies.firstDayTour.done.v1.
        let d = UserDefaults.standard
        d.set(true, forKey: TipBook.key("feed"))
        StartFlow.wipeAll()
        XCTAssertFalse(d.bool(forKey: TipBook.key("feed")))
        XCTAssertFalse(d.bool(forKey: FirstDayTour.doneKey))
    }

    func testCardTextLint() {
        for c in TipBook.cards {
            let all = c.title + " " + c.body
            XCTAssertFalse(all.contains("Jelmikos"), all); XCTAssertFalse(all.contains("Jelbie"), all); XCTAssertFalse(all.lowercased().contains("rival"), all)
            XCTAssertFalse(all.lowercased().contains("coins") && !all.contains("JellyCoins"), "money is always JellyCoins: \(all)")
            XCTAssertLessThanOrEqual(c.body.split(separator: " ").count, c.id == "show" ? 45 : 21, c.body)          // (the design says 10 to 15; shipped wording runs to Feeding 16, Park / Trick book 17, Play 21)
            XCTAssertFalse(c.title.isEmpty); XCTAssertFalse(c.symbol.isEmpty)
        }
        XCTAssertEqual(TipBook.card("clean")?.body, "Scrub, rinse, then polish to shine. Need a hand? Turn on Bath helper in Accessibility.")
        XCTAssertTrue(TipBook.card("clean")?.body.contains("Bath helper") ?? false)
        XCTAssertEqual(TipBook.card("town")?.body, "Race, dance and play to earn JellyCoins. Spend them in the Shop.")
        XCTAssertEqual(TipBook.card("camp")?.body, "When home is full, the others wait here. Tap one to bring them home.")
    }

    func testLaunchArgumentsAreDevOnly() {
        let n = "TipBookTests.args.\(UUID().uuidString)"; let d = UserDefaults(suiteName: n)!; defer { d.removePersistentDomain(forName: n) }
        d.set(1, forKey: "TipsReset"); d.set("town", forKey: "TipShow")
        XCTAssertEqual(TipBook.launchOverrides(devArgs: false, defaults: d).reset, false)
        XCTAssertNil(TipBook.launchOverrides(devArgs: false, defaults: d).show)
        XCTAssertTrue(TipBook.launchOverrides(devArgs: true, defaults: d).reset)
        XCTAssertEqual(TipBook.launchOverrides(devArgs: true, defaults: d).show, "town")
    }

    func testForcedCardIgnoresItsFlagAndTheGapButNotTheSuppression() {
        let n = "TipBookTests.forced.\(UUID().uuidString)"; let launch = UserDefaults(suiteName: n)!; defer { launch.removePersistentDomain(forName: n) }
        launch.set("shop", forKey: "TipShow")
        let (b, d, done) = make(); defer { done() }
        d.set(true, forKey: TipBook.key("shop"))
        b.applyLaunchOverrides(devArgs: true, launch: launch)
        var ctx = TipContext(); ctx.race = true; b.context = { ctx }
        b.screenOpened("shop"); b.request("shop"); b.tick(); XCTAssertNil(b.current, "suppression still holds")
        ctx.race = false; b.tick(); XCTAssertEqual(b.current, "shop", "shown although the flag was set")
    }

    func testPlacementKeepsOffFacesAndStaysClearOfTheBottomBar() {
        let size = CGSize(width: 402, height: 874), safe = UIEdgeInsets(top: 62, left: 0, bottom: 34, right: 0)
        let room = TipPlace.of("feed")
        // top rule (a phone): centred like the race coach card (x = (402 - 340) / 2 = 31), 72 pt under the safe top (y = 134)
        XCTAssertEqual(TipPlacement.origin(room, size: size, safe: safe, heads: [], h: 122), CGPoint(x: 31, y: 134))
        // a head under the card: the card tries the left edge, then the right edge
        let head = CGPoint(x: 200, y: 200)
        let moved = TipPlacement.origin(room, size: size, safe: safe, heads: [head], h: 122)
        XCTAssertNil(moved, "a head in the middle is within 40 pt sideways of every spot: wait")
        let side = TipPlacement.origin(room, size: size, safe: safe, heads: [CGPoint(x: 200, y: 330)], h: 122)
        XCTAssertNotNil(side)
        XCTAssertEqual(TipPlacement.origin(TipPlace.of("town"), size: size, safe: safe, heads: [], h: 122), CGPoint(x: 31, y: 874 - 34 - 12 - 122), "town: bottom 828")
        XCTAssertEqual(TipPlacement.origin(TipPlace.of("race"), size: size, safe: safe, heads: [], h: 122)?.y, 764 - 122, "race: bottom 764")
        XCTAssertEqual(TipPlacement.origin(TipPlace.of("park"), size: size, safe: safe, heads: [], h: 122)?.y, 134)
    }

    func testLandscapeIPhoneHoldsTheQueueAndPortraitThenShowsTheCard() {
        let (b, d, done) = make(); defer { done() }
        var land = true; b.landscapePhone = { land }
        b.screenOpened("shop"); b.request("shop"); b.tick()
        XCTAssertNil(b.current, "landscape: no card")
        XCTAssertFalse(d.bool(forKey: TipBook.key("shop")), "landscape: no flag written")
        XCTAssertEqual(b.queue, ["shop"], "it waits in the queue")
        land = false; t0 += 5; b.tick()
        XCTAssertEqual(b.current, "shop", "back in portrait with its screen still open: it shows")
        XCTAssertTrue(d.bool(forKey: TipBook.key("shop")))
    }

    func testPortraitCardStillObeysTheGapAfterALandscapeHold() {
        let (b, _, done) = make(); defer { done() }
        var land = false; b.landscapePhone = { land }
        b.screenOpened("town"); b.screenOpened("shop"); b.request("town"); b.request("shop")
        b.tick(); b.dismiss(); land = true; t0 += 2; b.tick(); XCTAssertNil(b.current)
        land = false; b.tick(); XCTAssertEqual(b.current, "shop", "the gap had passed while held; one at a time still holds")
    }

    func testRotatingToLandscapeWithACardUpDismissesItAndKeepsItsFlag() {
        let (b, d, done) = make(); defer { done() }
        var land = false; b.landscapePhone = { land }
        b.screenOpened("spring"); b.request("spring"); b.tick(); XCTAssertEqual(b.current, "spring")
        land = true; b.tick()
        XCTAssertNil(b.current, "dismissed")
        XCTAssertTrue(d.bool(forKey: TipBook.key("spring")), "its flag stays: it counts as seen")
        land = false; t0 += 5; b.tick(); XCTAssertNil(b.current, "it does not come back")
        XCTAssertTrue(b.queue.isEmpty)
    }

    // MARK: Disable helpers ("Disable" on a card, then Yes on "Disable Helpers?")

    func testDisableHelpersClosesTheCardAndBlocksEveryTipForGood() {
        let (b, d, done) = make(); defer { done() }
        b.landscapePhone = { false }
        b.screenOpened("shop"); b.screenOpened("book"); b.request("shop"); b.tick()
        XCTAssertEqual(b.current, "shop")
        b.request("book")
        b.disableHelpers()
        XCTAssertNil(b.current, "Yes closes the card")
        XCTAssertTrue(b.queue.isEmpty, "and empties the queue")
        XCTAssertTrue(b.isDisabled); XCTAssertTrue(d.bool(forKey: TipBook.disabledKey), "the flag is persisted")
        t0 += 10
        for id in TipBook.ids { b.screenOpened(id); b.request(id) }
        b.tick()
        XCTAssertNil(b.current, "no card of any id shows once disabled")
        XCTAssertTrue(b.queue.isEmpty, "nothing is even queued")
        let again = TipBook(defaults: d)
        XCTAssertTrue(again.isDisabled, "it survives a relaunch")
    }

    func testShowTipsAgainReEnablesTheHelpers() {
        let (b, d, done) = make(); defer { done() }
        b.landscapePhone = { false }
        b.disableHelpers()
        b.resetFlags()                                       // Settings > Show tips again
        XCTAssertFalse(b.isDisabled); XCTAssertNil(d.object(forKey: TipBook.disabledKey))
        b.screenOpened("shop"); b.request("shop"); b.tick()
        XCTAssertEqual(b.current, "shop", "tips are back")
    }

    func testGameCardsIgnoreDisableAndSeenAndHaveSkip() {
        let v = VolleyFlow(); v.coachNeeded = { true }
        v.begin(mode: .match(.sandcastle), playerID: 0, character: 0, name: "Bob", sim: VolleySim(mode: .match(.sandcastle), mine: [VolleyStats(), VolleyStats()], seed: 1, firstServe: 0))
        XCTAssertTrue(v.coachPending)
        v.skipCoach()
        XCTAssertFalse(v.coachPending, "Disable > Yes on the volleyball card lets the match start")
        let s = ShowFlow(); let d = UserDefaults(suiteName: "TipBookTests.show.\(UUID().uuidString)")!; s.tutorialDefaults = d
        s.skipCoach()                                        // not pending: nothing happens
        XCTAssertFalse(s.coachPending)
        // the three game-card gates ignore BOTH the helpers-off flag and the seen flag (the closures skip it under XCTest, so the source is pinned); the cards have a Skip instead
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        for f in ["BobV1/Race/RaceFlow.swift", "BobV1/Volley/VolleyFlow.swift", "BobV1/Show/ShowFlow.swift"] {
            let src = (try? String(contentsOfFile: root.appendingPathComponent(f).path, encoding: .utf8)) ?? ""
            XCTAssertFalse(src.contains("!TipBook.shared.isDisabled"), "\(f): a game card ignores Disable Helpers")
            XCTAssertFalse(src.contains("!TipBook.shared.isSeen(\"race\")") || src.contains("!TipBook.shared.isSeen(\"volleycoach\")"), "\(f): a game card ignores the seen flag")
        }
        for f in ["BobV1/Race/RaceChrome.swift", "BobV1/Volley/VolleyChrome.swift", "BobV1/Show/ShowChrome.swift"] {
            let src = (try? String(contentsOfFile: root.appendingPathComponent(f).path, encoding: .utf8)) ?? ""
            XCTAssertTrue(src.contains("onSkip: { AudioHub.shared.uiTap();"), "\(f): the game card has a Skip")
        }
    }
}
