//
//  PackPageTests.swift
//  The premium pack page's pure parts (PackPageKit.swift) and the six pilot packs' table: the batch is exactly the 51 approved pieces (27 pilot + 24 of round 3), every piece has a picture,
//  the tile order, the one-per-slot try-on, the count line, the bar state for each StoreKit state, packs without tricks, a feet piece, and the camera handed back on close.
//

import XCTest
@testable import BobV1

@MainActor
final class PackPageTests: XCTestCase {
    override func setUp() async throws { PackAccess.reset() }
    override func tearDown() async throws { PackAccess.reset() }

    // MARK: the pack table

    func testThePacksAreExactlyThePilotBatch() {
        XCTAssertEqual(Packs.all.map(\.slug), ["capital", "hearts", "shades", "dapper", "chill", "showtime"])
        XCTAssertEqual(Packs.featured.slug, "capital")
        let all = Packs.all.flatMap(\.clothing)
        XCTAssertEqual(all.count, 51)
        XCTAssertEqual(Set(all).count, all.count, "no piece is in two packs")
        XCTAssertEqual(Set(all), WearLook.pack2Pilot.union(WearLook.pack3).subtracting(Packs.excludedLooks), "every pilot piece (and the round-3 pack pieces) except the excluded ones")
        XCTAssertTrue(WearLook.pack3.isSubset(of: WearLook.unlisted), "round-3 pack pieces are never sold in the coin Shop")
        XCTAssertTrue(Set(all).isDisjoint(with: Packs.excludedLooks))
        XCTAssertEqual(Packs.allLooks, Set(all))
        for l in all { XCTAssertNil(StoreCatalog.item(wearing: l), "\(l) is not a coin item") }
    }

    func testPacksWithoutTricksHideTheSwitchAndReadRight() {
        for slug in ["shades", "dapper", "chill", "showtime"] {
            let p = Packs.pack(slug: slug)!
            XCTAssertTrue(p.tricks.isEmpty, slug); XCTAssertFalse(p.hasTricks, slug)
            XCTAssertEqual(PackText.count(p), "\(p.clothing.count) clothes", slug)
        }
        XCTAssertTrue(Packs.featured.hasTricks); XCTAssertTrue(Packs.pack(slug: "hearts")!.hasTricks)
        XCTAssertEqual(Packs.pack(slug: "shades")!.clothing.count, 8)
        XCTAssertEqual(Packs.pack(slug: "shades")!.clothing.suffix(4), [.nerdGlasses, .browlineShades, .ovalSlim, .rimlessSunset])
        XCTAssertEqual(Packs.pack(slug: "shades")!.line, "Shades and specs for every kind of day.")
        XCTAssertEqual(Packs.pack(slug: "capital")!.clothing, [.snapbackDc, .mdCap, .vaCap, .watchSport, .beanieStarsBars, .sneakerCity, .braceletLink])
        XCTAssertEqual(Packs.pack(slug: "capital")!.line, "Caps, a beanie, city kicks, a watch and a bracelet for a day in the city.")
        XCTAssertTrue(Packs.excludedLooks.isEmpty, "nothing is excluded today")
        XCTAssertEqual(Packs.pack(slug: "chill")!.clothing, [.beanieChunky, .beanieEarflap, .bucketNavy, .bucketCamo, .clogsComfy, .skiGoggles, .bootsFuzzy, .earmuffsFluffy, .headbandKnit, .wristWarmers, .beanieStripeNavy, .beanieStripeIce, .beanieStripeForest, .beanieStripeGold])
        XCTAssertEqual(Packs.pack(slug: "chill")!.line, "Beanies, bucket hats, earmuffs, ski goggles and fuzzy boots for cozy days.")
        XCTAssertEqual(PackText.count(Packs.pack(slug: "chill")!), "14 clothes")
    }

    // MARK: the page's words, order and try-on

    func testCountLineSingularAndPlural() {
        XCTAssertEqual(PackText.count(clothes: 5, tricks: 2), "5 clothes \u{00B7} 2 tricks")
        XCTAssertEqual(PackText.count(clothes: 1, tricks: 1), "1 piece of clothing \u{00B7} 1 trick")
        XCTAssertEqual(PackText.count(clothes: 1, tricks: 0), "1 piece of clothing")
        XCTAssertEqual(PackText.count(clothes: 0, tricks: 3), "3 tricks")
        XCTAssertEqual(PackText.count(Packs.featured), "7 clothes \u{00B7} 2 tricks")
    }

    func testTileOrderIsTheDefaultTryOnFirstThenTheRestInPackOrder() {
        for p in Packs.all {
            let order = PackTiles.clothingOrder(p)
            XCTAssertEqual(Set(order), Set(p.clothing)); XCTAssertEqual(order.count, p.clothing.count)
            let n = p.defaultTryOn.count
            XCTAssertEqual(Set(order.prefix(n)), p.defaultTryOn, p.slug)
            XCTAssertEqual(Array(order.prefix(n)), p.clothing.filter { p.defaultTryOn.contains($0) }, "default pieces in pack order")
            XCTAssertEqual(Array(order.dropFirst(n)), p.clothing.filter { !p.defaultTryOn.contains($0) }, "the rest in pack order")
        }
        XCTAssertEqual(PackTiles.clothingOrder(Packs.featured), [.snapbackDc, .watchSport, .sneakerCity, .mdCap, .vaCap, .beanieStarsBars, .braceletLink])
    }

    func testTryOnIsOnePerSlotAndTappingTheOnePieceTakesItOff() {
        var shown = Packs.featured.defaultTryOn
        XCTAssertTrue(shown.contains(.snapbackDc))
        shown = PackTiles.toggledTryOn(shown, .mdCap)
        XCTAssertTrue(shown.contains(.mdCap)); XCTAssertFalse(shown.contains(.snapbackDc), "one piece per slot: the cap replaced the cap")
        XCTAssertTrue(shown.contains(.watchSport))
        XCTAssertEqual(Set(shown.map(\.slot)).count, shown.count)
        shown = PackTiles.toggledTryOn(shown, .watchSport)
        XCTAssertFalse(shown.contains(.watchSport), "tapping the one that is on takes it off")
        shown = PackTiles.toggledTryOn(shown, .mdCap)
        XCTAssertFalse(shown.contains(.mdCap))
    }

    // MARK: the bar

    func testBarStateForEachStoreKitState() {
        XCTAssertEqual(PackBarState.of(owned: true, pending: true, price: "$1.00", loaded: true), .owned, "owned wins")
        XCTAssertEqual(PackBarState.of(owned: false, pending: true, price: "$1.00", loaded: true), .pending)
        XCTAssertEqual(PackBarState.of(owned: false, pending: false, price: "$1.00", loaded: true), .buy(price: "$1.00"))
        XCTAssertEqual(PackBarState.of(owned: false, pending: false, price: nil, loaded: false), .loading)
        XCTAssertEqual(PackBarState.of(owned: false, pending: false, price: nil, loaded: true), .unavailable)
    }

    // MARK: the pictures

    func testEveryPackPieceHasARealPicture() {
        for l in Packs.allLooks {
            guard let img = PackArt.image(l), let cg = img.cgImage else { XCTFail("\(l) has no picture"); continue }
            XCTAssertGreaterThan(cg.width, 0, "\(l)")
            // not blank: some pixel is drawn
            let w = cg.width, h = cg.height
            var px = [UInt8](repeating: 0, count: w * h * 4)
            let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            ctx?.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            XCTAssertTrue(stride(from: 3, to: px.count, by: 4).contains { px[$0] > 40 }, "\(l)'s picture is empty")
        }
    }

    // MARK: a feet piece, and the camera

    func testAFeetPieceIsWornAndTakenOffLikeAnyOther() {
        PackAccess.set([Packs.pack(slug: "chill")!.productID], fromStoreKit: false)
        let b = StoreBook(wallet: DropsWallet(), persists: false)
        XCTAssertEqual(WearLook.clogsComfy.slot, .feet)
        XCTAssertTrue(b.wearPack(.clogsComfy, character: 2))
        XCTAssertEqual(b.wornPack(2, .feet), .clogsComfy)
        b.characterOf = { _ in 2 }
        XCTAssertEqual(b.worn(0, .feet), .clogsComfy, "the room's shoe renderer reads the same slot")
        XCTAssertTrue(b.saved.wearables.isEmpty)
        b.takeOffPack(.feet, character: 2)
        XCTAssertNil(b.wornPack(2, .feet))
        XCTAssertTrue(Packs.pack(slug: "chill")!.defaultTryOn.contains(.clogsComfy), "feet are one slot like the others in the try-on")
    }

    func testTheCameraIsHandedBackOnClose() {
        let roster = JellyRoster.current
        let cam = PackCamera()
        cam.engage()
        XCTAssertTrue(PhotoCam.active); XCTAssertEqual(PhotoCam.yaw, PackCamera.startYaw, accuracy: 1e-5)
        cam.drag(dx: 120, dy: 10); XCTAssertNotEqual(PhotoCam.yaw, PackCamera.startYaw)
        cam.release()
        XCTAssertFalse(PhotoCam.active); XCTAssertEqual(PhotoCam.yaw, 0); XCTAssertEqual(PhotoCam.zoom, 1); XCTAssertEqual(PhotoCam.pitch, 0)
        XCTAssertEqual(JellyRoster.current, roster, "the home roster is intact")
    }

    /// The store front feeds only the sideways part of a drag (no pitch); the camera turns, a double tap brings it back, and closing hands the game camera back exactly.
    func testTheStoreFrontTurnsSidewaysOnlyAndHandsTheCameraBack() {
        let cam = PackCamera()
        cam.engage()
        cam.drag(dx: 90, dy: 0)
        XCTAssertNotEqual(PhotoCam.yaw, PackCamera.startYaw, "a sideways drag turns him")
        XCTAssertEqual(PhotoCam.pitch, PackCamera.startPitch, accuracy: 1e-6, "no up / down tilt from the front's drag")
        cam.endDrag(); cam.returnToStart()
        cam.release()
        XCTAssertFalse(PhotoCam.active); XCTAssertEqual(PhotoCam.yaw, 0); XCTAssertEqual(PhotoCam.zoom, 1); XCTAssertEqual(PhotoCam.pitch, 0)
    }

    // MARK: the stage starts bare and the real outfit never changes

    private func sortedJSON(_ w: [String: [String: String]]) -> Data { let e = JSONEncoder(); e.outputFormatting = .sortedKeys; return try! e.encode(w) }

    func testTheStageStartsBareAndTryingOnNeverTouchesTheRealOutfit() {
        let name = "packpage-\(UUID().uuidString)"; let d = UserDefaults(suiteName: name)!
        defer { UserDefaults().removePersistentDomain(forName: name) }
        var seed = StoreBook.Saved(); seed.starterGiven = true; seed.unlistedRefunded = true; seed.gardenRefunded = true; seed.headbandsRefunded = true
        d.set(try! JSONEncoder().encode(seed), forKey: "t.book")
        let live = StoreBook(wallet: DropsWallet(), persists: true, defaults: d, key: "t.book")
        let own: [WearLook] = [.flowerCrown, .glassesRound, .sneakerMint, .bowtieSky]          // head, face, feet, neck
        for l in own { live.grant(StoreCatalog.item(wearing: l)!.id); XCTAssertTrue(live.wear(l, on: 0), "\(l)") }
        XCTAssertEqual(Set(own.map(\.slot)).count, 4)
        let before = sortedJSON(live.saved.worn), bytes = d.data(forKey: "t.book")
        let capital = Packs.featured

        // not owned: the base is empty and only the tried-on pack pieces are drawn
        let liveOutfit = live.saved.worn["0"] ?? [:]
        XCTAssertEqual(liveOutfit.count, 4)
        XCTAssertTrue(PackOutfit.base(owned: false, live: liveOutfit).isEmpty, "none of his own clothes in any slot")
        XCTAssertTrue(PackOutfit.looks(pack: capital, owned: false, shown: []).isEmpty, "no pack piece is pre-selected")
        let m = GameScreen.makeGameModel(jellyCount: 1, preview: true)
        PremiumDress.apply(m, base: PackOutfit.base(owned: false, live: liveOutfit), looks: PackOutfit.looks(pack: capital, owned: false, shown: []))
        for s in WearSlot.allCases { XCTAssertNil(m.care.store.worn(0, s), "bare in \(s)") }
        var shown: Set<WearLook> = []
        for l in [WearLook.snapbackDc, .watchSport] { shown = PackTiles.toggledTryOn(shown, l) }
        PremiumDress.apply(m, base: [:], looks: PackOutfit.looks(pack: capital, owned: false, shown: shown))
        XCTAssertEqual(m.care.store.worn(0, .head), .snapbackDc); XCTAssertEqual(m.care.store.worn(0, .hands), .watchSport); XCTAssertNil(m.care.store.worn(0, .feet))
        shown = PackTiles.toggledTryOn(shown, .snapbackDc)
        PremiumDress.apply(m, base: [:], looks: PackOutfit.looks(pack: capital, owned: false, shown: shown))
        XCTAssertNil(m.care.store.worn(0, .head), "the cap off leaves a bare head, never his own crown")

        // the real outfit, the live book and the saved bytes are exactly as they were
        XCTAssertEqual(sortedJSON(live.saved.worn), before)
        XCTAssertEqual(d.data(forKey: "t.book"), bytes)
        for l in own { XCTAssertEqual(live.worn(0, l.slot), l) }
        XCTAssertEqual(sortedJSON(StoreBook(wallet: DropsWallet(), persists: true, defaults: d, key: "t.book").saved.worn), before, "and after a reload")

        // owned: the stage shows his real, complete outfit
        XCTAssertEqual(PackOutfit.base(owned: true, live: liveOutfit), liveOutfit)
        XCTAssertTrue(PackOutfit.looks(pack: capital, owned: true, shown: [.mdCap]).isEmpty)
        // the store front's cover: the pack's default look, none of his own clothes
        XCTAssertEqual(Set(PackOutfit.looks(pack: nil, owned: false, shown: [])), Packs.featured.defaultTryOn)
    }

    // MARK: the pictures fill their discs

    func testEveryPiecePictureFillsItsDiscCentredAndInsideTheRoundEdge() {
        for l in Packs.all.flatMap(\.clothing) {
            guard let img = PackArt.image(l), let f = PackArtFill.fill(of: img) else { XCTFail("\(l) has no picture"); continue }
            XCTAssertGreaterThanOrEqual(max(f.w, f.h), 0.66, "\(l) is too small in its disc: \(f)")
            XCTAssertLessThanOrEqual(max(f.w, f.h), 0.80, "\(l) is too big: \(f)")
            XCTAssertLessThanOrEqual(hypot(f.w, f.h), 0.94, "\(l) reaches the disc's edge: \(f)")
            XCTAssertLessThanOrEqual(abs(f.dx), 0.03, "\(l) is off-centre: \(f)"); XCTAssertLessThanOrEqual(abs(f.dy), 0.03, "\(l) is off-centre: \(f)")
        }
    }

    func testTilesAreWideEnoughForTheirWidestWordAtEveryTextSizeAndNeverNarrowerThanBefore() {
        for p in Packs.all {
            for sc: CGFloat in [1, 1.35] {
                let w = PackTileMetrics.width(for: p, scale: sc)
                XCTAssertGreaterThanOrEqual(w, 104 * sc, p.slug)
                var f = UIFont.systemFont(ofSize: PackTileMetrics.labelSize(scale: sc), weight: .heavy)
                if let d = f.fontDescriptor.withDesign(.rounded) { f = UIFont(descriptor: d, size: f.pointSize) }
                for t in p.clothing.map(\.title) + p.tricks.map(\.title) {
                    for word in t.split(separator: " ") { XCTAssertLessThanOrEqual((String(word) as NSString).size(withAttributes: [.font: f]).width + 16 * sc, w, "\(t): \(word)") }
                }
            }
        }
        XCTAssertEqual(PackTileMetrics.width(for: Packs.featured, scale: 1), 104, "at the normal text size the tile is the mockup's 104")
    }
}
