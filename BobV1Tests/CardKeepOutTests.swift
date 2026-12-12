//
//  CardKeepOutTests.swift
//  A tour / tip card over the home room: nobody's on-screen body stands under it (GameCare+CardKeepOut.swift). The geometry (inside / outside by 8 pt, the exit point on the floor),
//  and the OFF cases: no card, a meal, another scene, too little floor left.
//

import XCTest
import simd
@testable import BobV1

@MainActor
final class CardKeepOutTests: XCTestCase {
    let size = CGSize(width: 440, height: 956)
    var aspect: Float { Float(size.width / size.height) }
    override func setUp() {
        RoomLayout.dynamicBoxes = []
        GameCamera.configureRoom(count: 1, option: .A, wide: 2); _ = GameCamera.camera(aspect: aspect); GameCamera.refreshRoam(aspect: aspect)
        Tutorial.shared.cardFrame = .zero
        GameCare.tourProbe = { ("intro", "jelmiko", false) }          // (the first-day intro card is up unless a test says otherwise)
        CardKeepOutFeed.valid = false
        TutorialSignals.shared.townOpen = false
    }
    override func tearDown() {
        Tutorial.shared.cardFrame = .zero; CardKeepOutFeed.valid = false
        GameCare.tourProbe = { (Tutorial.shared.shownStep?.id, Tutorial.shared.shownStep?.target, Tutorial.shared.isHint) }
        GameCamera.clearRoam(); GameCamera.configureRoom(count: 1); _ = GameCamera.camera(aspect: aspect)
    }

    private func floorRule(_ p: SIMD2<Float>) -> Bool {
        let q = GameCamera.constrain(SIMD3(p.x, 0, p.y), radius: 0.55, lowPropScale: RoomLayout.lowPropRadiusScale)
        return abs(q.x - p.x) < 0.04 && abs(q.z - p.y) < 0.04
    }
    private func field(card: CGRect) -> CardKeepOutField {
        let cam = GameCamera.camera(aspect: aspect)
        return CardKeepOutField(viewProj: cam.viewProj, size: size, card: card, bounds: GameCamera.roamRectWide, onFloor: floorRule)
    }
    private func gap(_ r: CGRect, _ c: CGRect) -> CGFloat { max(max(c.minX - r.maxX, r.minX - c.maxX), max(c.minY - r.maxY, r.minY - c.maxY)) }
    /// A card pinned across the upper part of the room: over the head of a body standing in the middle of the floor and everything behind it.
    private var card: CGRect {
        let cam = GameCamera.camera(aspect: aspect)
        let f = CardKeepOutField(viewProj: cam.viewProj, size: size, card: .zero, bounds: GameCamera.roamRectWide, onFloor: floorRule)
        let r = f.bodyRect(at: SIMD2(0, 0))!
        return CGRect(x: 20, y: max(r.minY - 200, 0), width: 400, height: 200 + r.height * 0.45)
    }

    func testInsideMeansTheBodyBoxTouchesTheCardGrownBy8() throws {
        let card = self.card, f = field(card: card)
        XCTAssertGreaterThan(f.floor.filter { $0 }.count, 500, "the roaming floor was found")
        var inside = 0, outside = 0, nearMiss = 0, clearByEight = 0
        for j in 0..<f.nz { for i in 0..<f.nx {
            let p = SIMD2(f.lo.x + (Float(i) + 0.5) * CardKeepOutTuning.cell, f.lo.y + (Float(j) + 0.5) * CardKeepOutTuning.cell)
            guard floorRule(p), let r = f.bodyRect(at: p) else { continue }
            let g = gap(r, card)
            XCTAssertEqual(f.contains(p), g < 8, "cell \(p): gap \(g)")
            if f.contains(p) { inside += 1 } else { outside += 1 }
            if g >= 0 && g < 8 { nearMiss += 1 }          // a box that clears the card by less than 8 pt is still inside
            if g >= 8 { clearByEight += 1 }
        } }
        XCTAssertGreaterThan(inside, 20); XCTAssertGreaterThan(outside, 200); XCTAssertGreaterThan(clearByEight, 100)
        _ = nearMiss
    }

    func testExitIsOutsideAndOnTheFloor() throws {
        let f = field(card: card)
        var tested = 0
        for j in 0..<f.nz { for i in 0..<f.nx {
            let p = SIMD2(f.lo.x + (Float(i) + 0.5) * CardKeepOutTuning.cell, f.lo.y + (Float(j) + 0.5) * CardKeepOutTuning.cell)
            guard f.contains(p) else { continue }
            let e = try XCTUnwrap(f.exit(p), "an exit for \(p)")
            XCTAssertFalse(f.contains(e), "exit \(e) of \(p) is outside the keep-out")
            XCTAssertTrue(floorRule(e), "exit \(e) of \(p) is on the floor")
            tested += 1
        } }
        XCTAssertGreaterThan(tested, 20)
    }

    func testTooLittleFloorLeftIsTheValve() {
        XCTAssertTrue(field(card: card).hasEnoughFloor, "a normal top card leaves the floor")
        XCTAssertFalse(field(card: CGRect(x: -10, y: -10, width: 460, height: 980)).hasEnoughFloor, "a card over the whole screen leaves no floor: off")
    }

    // MARK: the OFF cases through GameCare

    private func care() -> GameCare {
        let c = GameCare(voice: nil, jellyCount: 1, persistent: false, defaults: UserDefaults(suiteName: "CardKeepOut.1")!)
        let cam = GameCamera.camera(aspect: aspect)
        CardKeepOutFeed.viewProj = cam.viewProj; CardKeepOutFeed.size = size; CardKeepOutFeed.valid = true
        return c
    }

    /// The release abort: a GameCare that owns the keep-out state must be releasable (the implicit isolated deinit of that state aborted on the iOS 26.2 runtime). Real releases, 50 times, with a card set and cleared.
    func testAGameCareWithTheKeepOutStateTouchedReleasesFiftyTimes() {
        let cam = GameCamera.camera(aspect: aspect)
        CardKeepOutFeed.viewProj = cam.viewProj; CardKeepOutFeed.size = size; CardKeepOutFeed.valid = true
        for i in 0..<50 {
            autoreleasepool {
                let c = GameCare(voice: nil, jellyCount: 1, persistent: false, defaults: UserDefaults(suiteName: "CardKeepOut.rel")!)
                Tutorial.shared.cardFrame = CGRect(x: 50, y: 124, width: 340, height: 130)
                _ = c.cardKeepOutField()
                c.cardKO.insetNow = 0.1
                Tutorial.shared.cardFrame = .zero
                _ = c.cardKeepOutField()
                _ = i
            }
        }
        XCTAssertTrue(true, "fifty GameCare released without an abort")
    }

    // MARK: the scope: first-day tour steps only

    func testTheScopeIsExactlyTheFirstDayTourSteps() {
        let first = ["arrive", "intro", "cuddle.tap", "cuddle.come", "cuddle.rub", "cuddle.release", "care.heart", "care.menu", "out.go", "out.town", "bag.show", "finale"]
        XCTAssertEqual(Tutorial.homeSteps.map(\.id), first, "the home step list changed: the keep-out scope must be looked at again")
        XCTAssertEqual(GameCare.tourStepIDs, Set(first))
        let frame = CGRect(x: 20, y: 100, width: 300, height: 200)
        for id in first { XCTAssertTrue(GameCare.tourCardCounts(stepID: id, isHint: false, frame: frame), "\(id) is a tour step") }
        for id in (Tutorial.hungrySteps + [Tutorial.hungryFood, Tutorial.hungryNoFood]).map(\.id) {
            XCTAssertFalse(GameCare.tourCardCounts(stepID: id, isHint: true, frame: frame), "\(id): the first-hungry reminder never turns it on")
            XCTAssertFalse(GameCare.tourCardCounts(stepID: id, isHint: false, frame: frame), "\(id): not on even without the hint flag")
        }
        XCTAssertFalse(GameCare.tourCardCounts(stepID: "intro", isHint: true, frame: frame), "a hint-style run is never the first-day tour")
        XCTAssertFalse(GameCare.tourCardCounts(stepID: nil, isHint: false, frame: frame), "no step: a tip card or nothing")
        XCTAssertFalse(GameCare.tourCardCounts(stepID: "intro", isHint: false, frame: .zero), "no frame yet")
    }

    func testAHungryStepOrATipCardLeavesTheKeepOutOff() {
        let c = care()
        Tutorial.shared.cardFrame = card
        XCTAssertNotNil(c.cardKeepOutField(), "an intro card: on")
        for id in (Tutorial.hungrySteps + [Tutorial.hungryFood, Tutorial.hungryNoFood]).map(\.id) {
            GameCare.tourProbe = { (id, nil, true) }
            XCTAssertNil(c.cardFrameNow(), id); XCTAssertNil(c.cardKeepOutField(), "\(id): off")
        }
        GameCare.tourProbe = { (nil, nil, false) }          // (a tip card is up: no tour step at all)
        XCTAssertNil(c.cardKeepOutField(), "a tip card: off")
    }

    // MARK: the cuddle close-up keeps clear of the card

    private func envelope(_ pose: (eye: SIMD3<Float>, target: SIMD3<Float>), aspect: Float) -> CGRect {
        let vp = M4.mul(M4.perspective(fovy: GameCamera.fovY, aspect: aspect, near: 0.3, far: 60), M4.lookAt(eye: pose.eye, at: pose.target, up: SIMD3(0, 1, 0)))
        var lo = CGPoint(x: 9, y: 9), hi = CGPoint(x: -9, y: -9)
        let spot = GameCamera.callSpot
        for dx in [-(BobShape.R + GameCamera.focusArmReach), BobShape.R + GameCamera.focusArmReach] { for y in [Float(0), BobShape.H + GameCamera.focusHeadNow] {
            let c = vp * SIMD4<Float>(spot.x + dx, y, spot.y, 1)
            let fx = CGFloat(c.x / c.w * 0.5 + 0.5), fy = CGFloat(0.5 - c.y / c.w * 0.5)
            lo.x = min(lo.x, fx); lo.y = min(lo.y, fy); hi.x = max(hi.x, fx); hi.y = max(hi.y, fy)
        } }
        return CGRect(x: lo.x, y: lo.y, width: hi.x - lo.x, height: hi.y - lo.y)
    }
    func testTheCloseUpBodyStaysOutOfTheCardAndIsThePlainPoseWithoutOne() {
        defer { GameCamera.focusAvoid = .zero; GameCamera.focusAvoidW = 0; GameCamera.focusHeadNow = 0.02 }
        let cases: [(aspect: Float, card: CGRect)] = [(0.46, CGRect(x: 0.01, y: 0.13, width: 0.98, height: 0.165)),          // a phone upright: the card across the top
                                                     (2.17, CGRect(x: 0.60, y: 0.15, width: 0.32, height: 0.75))]          // a phone on its side: the card on the right
        for head in [Float(0.02), 0.36] { GameCamera.focusHeadNow = head          // (a plain head, then Matcha's antennas)
        for c in cases {
            GameCamera.focusAvoid = .zero; GameCamera.focusAvoidW = 0
            let plain = GameCamera.focusPose(aspect: c.aspect)
            GameCamera.focusAvoid = c.card; GameCamera.focusAvoidW = 0
            let off = GameCamera.focusPose(aspect: c.aspect)
            XCTAssertEqual(off.eye, plain.eye); XCTAssertEqual(off.target, plain.target, "weight 0: exactly the plain close-up (aspect \(c.aspect))")
            GameCamera.focusAvoidW = 1
            let on = GameCamera.focusPose(aspect: c.aspect)
            let E = envelope(on, aspect: c.aspect)
            XCTAssertFalse(E.intersects(c.card), "aspect \(c.aspect): body \(E) clear of card \(c.card)")
            XCTAssertGreaterThan(E.height, envelope(plain, aspect: c.aspect).height * 0.55, "not smaller than the floor of the scale")
            XCTAssertLessThanOrEqual(E.maxY, CGFloat(GameCamera.focusFeetLimit) + 0.01, "feet above the dock")
        } }
    }

    func testTheRoomFramedUnderAHugeCardFitsTheFreeRectangleAndIsThePlainPoseAtWeightZero() {
        defer { GameCamera.roomFrame = .zero; GameCamera.roomFrameW = 0; GameCamera.roomFrameRing = .zero; GameCamera.roomFrameHeadFree = false }
        let e0 = SIMD3<Float>(0, 3.0, 9.0), t0 = SIMD3<Float>(0, 0.6, 0.5)
        let cases: [(aspect: Float, free: CGRect, ring: CGSize)] = [(2.173, CGRect(x: 0.136, y: 0.575, width: 0.77, height: 0.405), CGSize(width: 0.09, height: 0.2)),          // Pro Max sideways: under a card 64..241 pt of 440
                                                                    (1.779, CGRect(x: 0.195, y: 0.63, width: 0.67, height: 0.35), CGSize(width: 0.12, height: 0.2))]          // SE sideways
        for c in cases {
            GameCamera.roomFrame = c.free; GameCamera.roomFrameRing = c.ring; GameCamera.roomFrameW = 0; GameCamera.roomFrameHeadFree = c.ring.height * 2 > c.free.height - 0.01          // (the ring cannot fit the band: feet and the body's middle must)
            let plain = GameCamera.roomFramePose(aspect: c.aspect, e: e0, t: t0)
            XCTAssertEqual(plain.eye, e0); XCTAssertEqual(plain.target, t0, "weight 0: the plain pose exactly")
            GameCamera.roomFrameW = 1
            let p = GameCamera.roomFramePose(aspect: c.aspect, e: e0, t: t0)
            let E = GameCamera.roomFrameEnvelope(aspect: c.aspect, e: p.eye, t: p.target)!, E0 = GameCamera.roomFrameEnvelope(aspect: c.aspect, e: e0, t: t0)!
            XCTAssertGreaterThan(E.midY, E0.midY, "aspect \(c.aspect): the rug Jelmiko moves down the screen, towards the free band")
            XCTAssertLessThanOrEqual(simd_length(p.eye - p.target), simd_length(e0 - t0) / GameCamera.roomFrameMinScale + 1e-3, "never pulled back past the scale limit (no black)")
            XCTAssertGreaterThanOrEqual(simd_length(p.eye - p.target), simd_length(e0 - t0) - 1e-3)
        }
    }

    func testOffWithoutACard() {
        let c = care()
        XCTAssertNil(c.cardKeepOutField())
        XCTAssertEqual(c.applyCardKeepOut(SIMD3(0, 0, 1), id: 0, brain: nil), SIMD3(0, 0, 1), "no card: the point is untouched")
    }

    func testOnWithACardAndOffInOtherScenesOrAMeal() {
        let c = care()
        Tutorial.shared.cardFrame = card
        XCTAssertNotNil(c.cardKeepOutField(), "a card over the home room: on")
        // a point whose body is under the card is moved; one far from it is not
        let f = c.cardKeepOutField()!
        var under: SIMD2<Float>?
        for j in 0..<f.nz { for i in 0..<f.nx where under == nil {
            let p = SIMD2(f.lo.x + (Float(i) + 0.5) * CardKeepOutTuning.cell, f.lo.y + (Float(j) + 0.5) * CardKeepOutTuning.cell)
            if f.contains(p) { under = p }
        } }
        let u = under!
        let moved = c.applyCardKeepOut(SIMD3(u.x, 0, u.y), id: 0, brain: nil)
        XCTAssertFalse(f.contains(SIMD2(moved.x, moved.z)), "pushed out from under the card")
        c.arranging = true
        XCTAssertNil(c.cardKeepOutField(), "arranging the room: off")
        c.arranging = false
        TutorialSignals.shared.townOpen = true
        XCTAssertNil(c.cardKeepOutField(), "a Town screen over the room: off")
        TutorialSignals.shared.townOpen = false
        XCTAssertNotNil(c.cardKeepOutField())
        c.beginCafeServing(Consumables.water)
        XCTAssertNil(c.cardKeepOutField(), "a meal (tray out): off, feeding behaves as before")
        XCTAssertEqual(c.applyCardKeepOut(SIMD3(u.x, 0, u.y), id: 0, brain: nil), SIMD3(u.x, 0, u.y), "a meal: nobody is moved")
    }

    func testValveOffWhenTheCardLeavesNoFloor() {
        let c = care()
        Tutorial.shared.cardFrame = CGRect(x: -10, y: -10, width: 460, height: 980)
        XCTAssertNil(c.cardKeepOutField(), "too little floor left: the keep-out is off")
    }

    // MARK: the ring rule and the order of the rules

    func testRingRuleIsCircleVersusCardPlus12() {
        let cam = GameCamera.camera(aspect: aspect)
        let d = min(size.width, size.height) * 0.34          // (the circle GameScreen.installTutorial draws)
        let r = d / 2 + Coach.ringGap + SidewaysTour.ringReach + SidewaysTour.gap
        let top = CGRect(x: 50, y: 124, width: 340, height: 310)          // (the intro card on a Pro Max upright)
        let f = CardKeepOutField(viewProj: cam.viewProj, size: size, card: top, bounds: GameCamera.roamRectWide, onFloor: floorRule, ring: (r, d))
        XCTAssertTrue(f.ringOK, "portrait phone: the ring rule leaves a 1.0 x 0.8 m patch")
        var blockedCells = 0
        for j in 0..<f.nz { for i in 0..<f.nx {
            let p = SIMD2(f.lo.x + (Float(i) + 0.5) * CardKeepOutTuning.cell, f.lo.y + (Float(j) + 0.5) * CardKeepOutTuning.cell)
            guard floorRule(p), let g = f.ringGap(at: p) else { continue }
            XCTAssertEqual(f.contains(p, ring: true), g < 0, "ring cell \(p): gap \(g)")
            if g < 0 { blockedCells += 1 }
        } }
        XCTAssertGreaterThan(blockedCells, 10)
    }

    func testRulesStayOnInOrderRingThenBodyThenOff() {
        let cam = GameCamera.camera(aspect: aspect)
        // a ring that can never clear: the ring rule cannot hold, the body rule takes over (still on)
        let huge = CardKeepOutField(viewProj: cam.viewProj, size: size, card: card, bounds: GameCamera.roamRectWide, onFloor: floorRule, ring: (2000, 150))
        XCTAssertFalse(huge.ringOK); XCTAssertTrue(huge.bodyOK); XCTAssertTrue(huge.hasEnoughFloor)
        for j in 0..<huge.nz { for i in 0..<huge.nx {
            let p = SIMD2(huge.lo.x + (Float(i) + 0.5) * CardKeepOutTuning.cell, huge.lo.y + (Float(j) + 0.5) * CardKeepOutTuning.cell)
            XCTAssertEqual(huge.contains(p, ring: true), huge.contains(p), "ring unavailable: the body box answers")
        } }
        // no free patch at all: off
        let none = field(card: CGRect(x: -10, y: -10, width: 460, height: 980))
        XCTAssertFalse(none.hasEnoughFloor)
        XCTAssertFalse(none.contains(SIMD2(0, 0)))
    }

    func testSettledCardIgnoresATransientSwell() {
        let c = care()
        let rest = CGRect(x: 50, y: 124, width: 340, height: 300), swell = rest.insetBy(dx: -30, dy: -20)
        XCTAssertEqual(c.settledCard(rest), rest, "the first frame counts")
        XCTAssertEqual(c.settledCard(swell), rest, "a moving frame: the last settled one")
        XCTAssertEqual(c.settledCard(rest), rest)
        Thread.sleep(forTimeInterval: 0.35)
        XCTAssertEqual(c.settledCard(rest), rest)
        XCTAssertEqual(c.settledCard(swell), rest, "just moved: still the resting frame")
        Thread.sleep(forTimeInterval: 0.35)
        XCTAssertEqual(c.settledCard(swell), swell, "stable for 0.3 s: the new resting frame")
    }
}
