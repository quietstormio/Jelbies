//
//  WardrobeRedesignTests.swift
//  wardrobe-redesign-r1: saved looks (every edge case), the filter chips, the smart rows / style rows / "More" fold, the old-save migration, and the Dress up / Bag preview state rules.
//

import XCTest
@testable import BobV1

@MainActor
final class WardrobeRedesignTests: XCTestCase {
    nonisolated(unsafe) static var keep: [AnyObject] = []

    private func book(persists: Bool = false, defaults: UserDefaults = .standard, key: String = "WardrobeRedesignTests.book") -> StoreBook {
        let w = DropsWallet(persists: false); w.add(5000, silent: true)
        let b = StoreBook(wallet: w, persists: persists, defaults: defaults, key: key)
        Self.keep.append(b)
        return b
    }
    private func own(_ b: StoreBook, _ ls: [WearLook], copies n: Int = 1) { for l in ls { b.grant(StoreCatalog.item(wearing: l)?.id ?? "", n) } }
    private func dress(_ b: StoreBook, _ ls: [WearLook], on who: Int = 0) { for l in ls { _ = b.wear(l, on: who) } }
    private let outfit: [WearLook] = [.crownGold, .capeHero, .balletPink]

    // MARK: saved looks

    func testDefaultNamesAndTheCap() {
        let b = book(); own(b, WearLook.pieces.prefix(12).map { $0 })
        XCTAssertEqual(b.saveLook(of: 0), .empty, "nothing worn, nothing to save")
        var seen: [String] = []
        for (i, l) in WearLook.pieces.prefix(StoreBook.maxLooks).enumerated() {
            _ = i; for s in WearSlot.allCases { b.takeOff(s, from: 0) }; _ = b.wear(l, on: 0)
            guard case .saved(let sv) = b.saveLook(of: 0) else { return XCTFail("look \(i) should save") }
            seen.append(sv.name)
        }
        XCTAssertEqual(seen, (1...StoreBook.maxLooks).map { "Look \($0)" })
        for s in WearSlot.allCases { b.takeOff(s, from: 0) }; _ = b.wear(WearLook.pieces[StoreBook.maxLooks], on: 0)
        XCTAssertEqual(b.saveLook(of: 0), .full)
        XCTAssertEqual(b.looks.count, StoreBook.maxLooks)
        // a deleted number is the next default
        b.deleteLook(b.looks[2].id)
        XCTAssertEqual(b.nextLookName, "Look 3")
    }

    func testSavingTheSameOutfitTwiceKeepsOneLook() {
        let b = book(); own(b, outfit); dress(b, outfit)
        guard case .saved(let first) = b.saveLook(of: 0) else { return XCTFail() }
        XCTAssertEqual(b.saveLook(of: 0), .duplicate(first))
        XCTAssertEqual(b.looks.count, 1)
    }

    func testRenameIsTrimmedShortAndNeverEmpty() {
        let b = book(); own(b, outfit); dress(b, outfit)
        guard case .saved(let l) = b.saveLook(of: 0) else { return XCTFail() }
        XCTAssertTrue(b.renameLook(l.id, to: "  Gala   night\n"))
        XCTAssertEqual(b.looks[0].name, "Gala night")
        XCTAssertTrue(b.renameLook(l.id, to: String(repeating: "W", count: 40)))
        XCTAssertEqual(b.looks[0].name.count, StoreBook.maxLookName)
        XCTAssertFalse(b.renameLook(l.id, to: "   \n "), "an empty name keeps the old one")
        XCTAssertEqual(b.looks[0].name.count, StoreBook.maxLookName)
        XCTAssertFalse(b.renameLook(999, to: "x"))
    }

    func testDeleteAndPersistence() {
        let d = UserDefaults(suiteName: "WardrobeRedesignTests.persist")!; d.removePersistentDomain(forName: "WardrobeRedesignTests.persist")
        let b = book(persists: true, defaults: d, key: "k"); own(b, outfit); dress(b, outfit)
        guard case .saved(let l) = b.saveLook(of: 0, name: "Party") else { return XCTFail() }
        let again = book(persists: true, defaults: d, key: "k")
        XCTAssertEqual(again.looks, [l], "looks survive a relaunch")
        again.deleteLook(l.id)
        XCTAssertTrue(book(persists: true, defaults: d, key: "k").looks.isEmpty)
    }

    func testAnOldSaveWithoutLooksDecodesAndGetsSeeded() throws {
        // a save from before this feature: none of the new keys
        let old = #"{"counts":{},"pages":[],"wearables":["crownGold","capeHero"],"worn":{"0":{"head":"crownGold"}},"starterGiven":true,"newItems":0,"placed":[],"wornAt":{"0|head":1700000000}}"#
        let d = UserDefaults(suiteName: "WardrobeRedesignTests.old")!; d.removePersistentDomain(forName: "WardrobeRedesignTests.old")
        d.set(Data(old.utf8), forKey: "k")
        let b = book(persists: true, defaults: d, key: "k")
        XCTAssertTrue(b.looks.isEmpty)
        XCTAssertEqual(b.copies(.crownGold), 1)
        XCTAssertEqual(b.worn(0, .head), .crownGold)
        XCTAssertEqual(b.wardrobeHistory().wornAt["crownGold"], 1_700_000_000, "seeded from when the piece went on")
        XCTAssertNil(b.wardrobeHistory().boughtAt["capeHero"], "a purchase time is never invented")
    }

    func testTheShowsLastOutfitAlsoSurvivesARelaunch() {
        let d = UserDefaults(suiteName: "WardrobeRedesignTests.show")!; d.removePersistentDomain(forName: "WardrobeRedesignTests.show")
        let b = book(persists: true, defaults: d, key: "k")
        b.saved.lastShow = ["0": ["head": "crownGold"]]; b.saved.showWho = "0"; b.save()
        let again = book(persists: true, defaults: d, key: "k")
        XCTAssertEqual(again.saved.lastShow, ["0": ["head": "crownGold"]])
        XCTAssertEqual(again.saved.showWho, "0")
    }

    func testALookNamingAnUnknownPieceStillDecodes() throws {
        let json = #"{"id":3,"name":"Old","pieces":{"head":"crownGold","neck":"someLookFromTheFuture","zzz":"x"}}"#
        let l = try JSONDecoder().decode(SavedLook.self, from: Data(json.utf8))
        XCTAssertEqual(l.looks, [.crownGold])
    }

    // MARK: wearing a look

    private func saved(_ b: StoreBook, _ ls: [WearLook]) -> SavedLook {
        for s in WearSlot.allCases { b.takeOff(s, from: 0) }; dress(b, ls, on: 0)
        guard case .saved(let l) = b.saveLook(of: 0) else { fatalError("did not save") }
        return l
    }

    func testTappingALookWearsEveryPieceInOneSave() {
        let glasses = WearLook.looks(.face)[0]
        let b = book(); own(b, outfit + [glasses])
        let l = saved(b, outfit)
        dress(b, [glasses])
        let rev = b.revision
        let r = b.apply(l, to: 0)
        XCTAssertEqual(Set(r.worn), Set(outfit)); XCTAssertEqual(r.missing, 0); XCTAssertNil(r.note)
        XCTAssertEqual(b.revision, rev + 1, "one batch change = one save (the previews redraw once)")
        XCTAssertEqual(Set(b.outfit(0).values), Set(outfit))
        XCTAssertNil(b.worn(0, .face), "like the Show's last outfit: what the look does not have comes off")
    }

    func testASoldPieceIsMissingAndTheRestIsWorn() {
        let b = book(); own(b, outfit)
        let l = saved(b, outfit)
        XCTAssertNotNil(b.sell(StoreCatalog.item(wearing: .capeHero)!.id) ?? { b.takeOff(.body, from: 0); return b.sell(StoreCatalog.item(wearing: .capeHero)!.id) }())
        let r = b.apply(l, to: 0)
        XCTAssertEqual(r.missing, 1); XCTAssertEqual(r.note, "1 piece missing")
        XCTAssertEqual(Set(b.outfit(0).values), [.crownGold, .balletPink])
        XCTAssertEqual(b.copies(.capeHero), 0)
    }

    func testARetiredOrUnknownPieceIsMissing() {
        let b = book(); own(b, [.crownGold])
        let l = SavedLook(id: 1, name: "x", pieces: ["head": "crownGold", "neck": WearLook.pearls.rawValue, "body": "notAThing", "hands": "crownGold"])
        b.saved.looks = [l]
        let r = b.apply(l, to: 0)
        XCTAssertEqual(r.worn, [.crownGold]); XCTAssertEqual(r.missing, 3)
        XCTAssertEqual(r.note, "3 pieces missing")
        XCTAssertEqual(b.copies(.pearls), 0, "nothing is created for a missing piece")
    }

    func testAPieceOnAnotherJelmikoIsNotStolenWithOneCopy() {
        let b = book(); own(b, outfit)
        b.characterOf = { $0 + 10 }          // slots 0 and 1 are two different characters
        let l = saved(b, outfit)
        // Jelmiko 1 wears the cape: Jelmiko 0 gets the look
        for s in WearSlot.allCases { b.takeOff(s, from: 0) }
        _ = b.wear(.capeHero, on: 1)
        let r = b.apply(l, to: 0)
        XCTAssertEqual(r.missing, 1)
        XCTAssertEqual(b.worn(1, .body), .capeHero, "the other Jelmiko keeps his piece")
        XCTAssertNil(b.worn(0, .body))
        XCTAssertEqual(b.copies(.capeHero), 1, "copies unchanged")
        XCTAssertLessThanOrEqual(b.wearerCharacters(.capeHero).count, b.copies(.capeHero))
    }

    func testASecondCopyIsWornByBoth() {
        let b = book(); own(b, outfit); own(b, [.capeHero], copies: 2)
        b.characterOf = { $0 + 10 }
        _ = b.wear(.capeHero, on: 1)
        let l = SavedLook(id: 1, name: "x", pieces: ["body": "capeHero", "head": "crownGold"])
        let r = b.apply(l, to: 0)
        XCTAssertEqual(r.missing, 0)
        XCTAssertEqual(b.worn(0, .body), .capeHero); XCTAssertEqual(b.worn(1, .body), .capeHero)
        XCTAssertEqual(b.copies(.capeHero), 2); XCTAssertLessThanOrEqual(b.wearerCharacters(.capeHero).count, 2)
    }

    func testAPieceThatDoesNotFitTheSpeciesIsMissing() {
        let b = book(); own(b, outfit)
        let l = saved(b, outfit)
        for s in WearSlot.allCases { b.takeOff(s, from: 0) }
        let r = b.apply(l, to: 0, fits: { $0 != .crownGold })
        XCTAssertEqual(r.missing, 1)
        XCTAssertNil(b.worn(0, .head)); XCTAssertEqual(b.worn(0, .body), .capeHero)
    }

    func testALookWithNothingWearableChangesNothing() {
        let b = book(); own(b, [.sneakerMint]); dress(b, [.sneakerMint])
        let rev = b.revision
        let l = SavedLook(id: 1, name: "x", pieces: ["head": WearLook.tutuPink.rawValue])
        let r = b.apply(l, to: 0)
        XCTAssertFalse(r.applied); XCTAssertEqual(r.missing, 1)
        XCTAssertEqual(b.worn(0, .feet), .sneakerMint, "his outfit is not stripped for nothing")
        XCTAssertEqual(b.revision, rev, "and nothing is saved")
    }

    func testApplyingTwiceAndAcrossManyJelmikoNeverDuplicatesACopy() {
        let b = book(); own(b, outfit)
        let l = saved(b, outfit)
        for _ in 0..<3 { for who in 0..<3 { _ = b.apply(l, to: who) } }
        for look in outfit { XCTAssertEqual(b.wearerCharacters(look).count, 1, "\(look) has one copy and one wearer"); XCTAssertEqual(b.copies(look), 1) }
    }

    func testEveryLookOfEverySlotRoundTripsThroughALook() {
        let b = book()
        let one = WearSlot.allCases.compactMap { s in WearLook.looks(s).first { WearLook.pieces.contains($0) || $0.isShoe } }
        own(b, one)
        let l = saved(b, one)
        for s in WearSlot.allCases { b.takeOff(s, from: 0) }
        let r = b.apply(l, to: 0)
        XCTAssertEqual(Set(r.worn), Set(one)); XCTAssertEqual(r.missing, 0)
    }

    // MARK: filters

    func testAtMostFiveChipsAndEverySlotIsReachable() {
        XCTAssertLessThanOrEqual(WardrobeFilter.allCases.count, 5)
        for s in WearSlot.allCases { XCTAssertTrue(WardrobeFilter.allCases.contains { $0 != .all && $0.slots?.contains(s) == true }, "\(s) has a chip") }
        XCTAssertEqual(WardrobeFilter.available(owned: [.crownGold]), [.all, .hats])
        XCTAssertEqual(WardrobeFilter.available(owned: [.crownGold, .capeHero, .sneakerMint]), [.all, .hats, .shoes, .clothes])
        XCTAssertEqual(WardrobeFilter.available(owned: []), [.all])
        for f in WardrobeFilter.allCases where f != .all { XCTAssertTrue(WearLook.pieces.contains { f.includes($0) } || f == .shoes, "\(f) has goods in the game") }
    }

    func testFiltersNarrowTheRows() {
        let owned: [WearLook] = [.crownGold, .capeHero, .sneakerMint, .balletPink]
        let hats = WardrobeLayout.sections(owned: owned, filter: .hats, theme: nil, history: WardrobeHistory(), now: 0)
        XCTAssertEqual((hats.rows + (hats.more.map { [$0] } ?? [])).flatMap(\.looks), [.crownGold])
        let shoes = WardrobeLayout.sections(owned: owned, filter: .shoes, theme: nil, history: WardrobeHistory(), now: 0)
        XCTAssertEqual(Set(shoes.rows.flatMap(\.looks)), [.sneakerMint, .balletPink])
    }

    // MARK: rows

    private let now: Double = 1_800_000_000
    private func flat(_ s: (rows: [WardrobeSection], more: WardrobeSection?)) -> [WearLook] { (s.rows + (s.more.map { [$0] } ?? [])).flatMap(\.looks) }

    func testThemeRowHoldsTodaysMatchesOnly() {
        let theme = ShowTheme.allCases[0]
        let owned = WearLook.pieces + WearLook.shoes
        let s = WardrobeLayout.sections(owned: owned, filter: .all, theme: theme, history: WardrobeHistory(), now: now)
        guard let today = s.rows.first, today.kind == .today else { return XCTFail("the first row is today's theme") }
        XCTAssertEqual(today.title, "For today's theme")
        XCTAssertTrue(today.looks.allSatisfy { theme.match($0.tags) >= 1 })
        XCTAssertLessThanOrEqual(today.looks.count, WardrobeLayout.smartCap)
        XCTAssertFalse(s.rows.contains { $0.kind == .new || $0.kind == .lately })
    }

    func testEveryPieceIsInExactlyOneRow() {
        let owned = Array((WearLook.pieces + WearLook.shoes).prefix(40))
        var h = WardrobeHistory()
        for (i, l) in owned.enumerated() where i % 3 == 0 { h.boughtAt[l.rawValue] = now - 86_400 }
        for (i, l) in owned.enumerated() where i % 4 == 1 { h.wornAt[l.rawValue] = now - 2 * 86_400 }
        for theme in [nil, ShowTheme.allCases[1]] as [ShowTheme?] {
            let s = WardrobeLayout.sections(owned: owned, filter: .all, theme: theme, history: h, now: now)
            let all = flat(s)
            XCTAssertEqual(all.count, Set(all).count, "no piece twice")
            XCTAssertEqual(Set(all), Set(owned), "no piece lost")
            XCTAssertLessThanOrEqual(s.rows.filter { if case .style = $0.kind { return false } else { return true } }.count, 2)
        }
    }

    func testTheBagSmartRowsAreNewThenWornLately() {
        let owned: [WearLook] = [.crownGold, .capeHero, .sneakerMint, .balletPink]
        var h = WardrobeHistory()
        h.boughtAt[WearLook.crownGold.rawValue] = now - 3_600
        h.wornAt[WearLook.capeHero.rawValue] = now - 5 * 86_400
        h.boughtAt[WearLook.capeHero.rawValue] = now - 90 * 86_400
        let s = WardrobeLayout.sections(owned: owned, filter: .all, theme: nil, history: h, now: now)
        XCTAssertEqual(s.rows.map(\.kind).prefix(2), [.new, .lately])
        XCTAssertEqual(s.rows[0].looks, [.crownGold]); XCTAssertEqual(s.rows[1].looks, [.capeHero])
        XCTAssertEqual(s.rows[0].title, "New"); XCTAssertEqual(s.rows[1].title, "Worn lately")
    }

    func testASmallWardrobeIsNeverFolded() {
        let owned = Array(WearLook.pieces.prefix(WardrobeLayout.foldMinOwned))
        let s = WardrobeLayout.sections(owned: owned, filter: .all, theme: nil, history: WardrobeHistory(), now: now)
        XCTAssertNil(s.more)
    }

    func testABigWardrobeFoldsWhatIsOldIntoMoreAndKeepsSomethingOpen() {
        let owned = Array((WearLook.pieces + WearLook.shoes).prefix(30))
        var h = WardrobeHistory()
        for l in owned.prefix(3) { h.wornAt[l.rawValue] = now - 86_400 }
        for l in owned[3..<6] { h.boughtAt[l.rawValue] = now - 100 * 86_400 }          // bought long ago, never worn
        let s = WardrobeLayout.sections(owned: owned, filter: .all, theme: nil, history: h, now: now)
        guard let more = s.more else { return XCTFail("a big wardrobe folds") }
        XCTAssertEqual(more.title, "More")
        XCTAssertTrue(Set(owned.prefix(3)).isDisjoint(with: more.looks), "worn lately is never folded")
        XCTAssertGreaterThanOrEqual(s.rows.flatMap(\.looks).count, WardrobeLayout.minVisible)
        XCTAssertEqual(Set(flat(s)), Set(owned))
        // wearing one now brings it out of More
        h.wornNow = [more.looks[0]]
        XCTAssertFalse(WardrobeLayout.sections(owned: owned, filter: .all, theme: nil, history: h, now: now).more?.looks.contains(more.looks[0]) ?? false)
    }

    func testAnOldSavesWholeWardrobeStillShowsAtLeastSixOpen() {
        let owned = Array((WearLook.pieces + WearLook.shoes).prefix(25))
        let s = WardrobeLayout.sections(owned: owned, filter: .all, theme: nil, history: WardrobeHistory(), now: now)
        XCTAssertGreaterThanOrEqual(s.rows.flatMap(\.looks).count, WardrobeLayout.minVisible)
    }

    func testBuyingAndWearingLeavesAHistory() {
        let b = book()
        let item = StoreCatalog.item(wearing: .crownGold)!
        XCTAssertEqual(b.buy(item.id), .bought)
        XCTAssertNotNil(b.wardrobeHistory().boughtAt[WearLook.crownGold.rawValue])
        _ = b.wear(.crownGold, on: 0)
        XCTAssertNotNil(b.wardrobeHistory().wornAt[WearLook.crownGold.rawValue])
        XCTAssertTrue(b.wardrobeHistory().wornNow.contains(.crownGold))
    }

    // MARK: try-on never misses (wardrobe-redesign-r1)

    struct Call: Equatable { var look: WearLook; var who: Int; var character: Int; var outfit: [WearSlot: WearLook] }
    /// A care of species `s` (and `t`) whose stage is a fake: every picture it draws is a unique image and the call is logged with what it was asked for and what the Jelmiko wore at that moment.
    private func fakeCare(_ s: Int, _ t: Int? = nil, log: Box) -> GameCare {
        let care = GameCare(jellyCount: t == nil ? 1 : 2, roster: t.map { [s, $0] } ?? [s], persistent: false, defaults: UserDefaults(suiteName: "WardrobeRedesignTests.care.\(UUID().uuidString)")!)
        Self.keep.append(care)
        care.fittingProvider = { [weak care] look, who in
            guard let care else { return nil }
            log.calls.append(Call(look: look, who: who, character: care.jelly(who)?.character ?? -1, outfit: care.store.outfit(who)))
            return UIGraphicsImageRenderer(size: CGSize(width: log.calls.count, height: 1)).image { _ in }
        }
        return care
    }
    final class Box { var calls: [Call] = [] }
    private func call(_ img: UIImage, _ log: Box) -> Call { log.calls[Int(img.size.width) - 1] }

    func testEverySpeciesEverySlotTryOnIsDrawnForItsOwnJelmikoPieceAndOutfit() {
        for s in 0..<JellyRoster.knownCount {
            let log = Box(), care = fakeCare(s, (s + 1) % JellyRoster.knownCount, log: log)
            let cache = WearFittingCache.shared
            for slot in WearSlot.allCases {
                guard let a = WearLook.looks(slot).first(where: { WearLook.pieces.contains($0) || $0.isShoe }) else { continue }
                for who in 0..<2 {
                    let before = log.calls.count
                    guard let img = cache.render(a, who: who, care: care) else { return XCTFail("nothing drawn: species \(s) slot \(slot)") }
                    let c = call(img, log)
                    XCTAssertEqual(c.look, a); XCTAssertEqual(c.who, who)
                    XCTAssertEqual(c.character, care.jelly(who)?.character, "species \(s) slot \(slot) who \(who): the picture is of his own Jelmiko")
                    XCTAssertEqual(c.outfit, care.store.outfit(who), "the picture is of the outfit he wears now")
                    XCTAssertEqual(log.calls.count, before + 1)
                    XCTAssertTrue(cache.render(a, who: who, care: care) === img, "a repeat is the cached picture, not another draw")
                    XCTAssertEqual(log.calls.count, before + 1)
                }
                // the other Jelmiko's picture of the same piece is its own draw
                XCTAssertFalse(cache.render(a, who: 0, care: care) === cache.render(a, who: 1, care: care))
            }
            // wearing a piece changes the wardrobe: no old picture comes back, and the new one carries the new outfit
            let hat = WearLook.looks(.head).first { WearLook.pieces.contains($0) }!, shoe = WearLook.shoes[0]
            care.store.grant(StoreCatalog.item(wearing: hat)!.id); care.store.grant(StoreCatalog.item(wearing: shoe)!.id)
            let k0 = WearFittingCache.key(shoe, who: 0, care: care)
            let old = cache.render(shoe, who: 0, care: care)!
            XCTAssertTrue(care.store.wear(hat, on: 0))
            let k1 = WearFittingCache.key(shoe, who: 0, care: care)
            XCTAssertNotEqual(k0, k1, "a wear change is a new key")
            XCTAssertNil(cache.cached(shoe, who: 0, care: care), "the old picture is gone")
            let fresh = cache.render(shoe, who: 0, care: care)!
            XCTAssertFalse(fresh === old)
            XCTAssertEqual(call(fresh, log).outfit[.head], hat, "the picture shows the piece he put on")
            // the item sheet shows a picture only for the key it was drawn for
            XCTAssertNil(ItemPicture.shown(old, drawnFor: k0, key: k1))
            XCTAssertTrue(ItemPicture.shown(fresh, drawnFor: k1, key: k1) === fresh)
            XCTAssertNil(ItemPicture.shown(fresh, drawnFor: k1, key: WearFittingCache.key(shoe, who: 1, care: care)), "never another Jelmiko's picture")
            XCTAssertNil(ItemPicture.shown(fresh, drawnFor: k1, key: WearFittingCache.key(WearLook.shoes[1], who: 0, care: care)), "never another piece's picture")
        }
    }

    func testTryOnKeyIncludesTheCharacterInTheSlot() {
        let a = TryOnKey(look: .crownGold, who: 0, character: 1, revision: 4)
        XCTAssertNotEqual(a, TryOnKey(look: .crownGold, who: 0, character: 2, revision: 4), "an adoption that changes who stands in a slot is a new picture")
        XCTAssertNotEqual(a, TryOnKey(look: .crownGold, who: 1, character: 1, revision: 4))
        XCTAssertNotEqual(a, TryOnKey(look: .capeHero, who: 0, character: 1, revision: 4))
        XCTAssertNotEqual(a, TryOnKey(look: .crownGold, who: 0, character: 1, revision: 5))
    }

    func testAnActionShotIsNeverReusedAfterAWearOrForAnotherJelmiko() {
        for s in 0..<JellyRoster.knownCount {
            let care = GameCare(jellyCount: 2, roster: [s, (s + 1) % JellyRoster.knownCount], persistent: false, defaults: UserDefaults(suiteName: "WardrobeRedesignTests.shot.\(UUID().uuidString)")!)
            Self.keep.append(care)
            var n = 0
            care.headProvider = { _ in n += 1; return UIGraphicsImageRenderer(size: CGSize(width: n, height: 1)).image { _ in } }
            let cache = HeadPortraitCache.shared
            let k0 = HeadPortraitKey(jelly: 0, colour: nil, wear: nil, pose: 0), k1 = HeadPortraitKey(jelly: 1, colour: nil, wear: nil, pose: 0)
            let a = cache.render(k0, care: care)!, b = cache.render(k1, care: care)!
            XCTAssertFalse(a === b, "two Jelmiko, two pictures")
            XCTAssertTrue(cache.render(k0, care: care) === a)
            let hat = WearLook.looks(.head).first { WearLook.pieces.contains($0) }!
            care.store.grant(StoreCatalog.item(wearing: hat)!.id); _ = care.store.wear(hat, on: 0)
            XCTAssertNil(cache.cached(k0, care: care), "the outfit changed: the old action shot is gone (species \(s))")
            XCTAssertFalse(cache.render(k0, care: care) === a)
        }
    }
}
