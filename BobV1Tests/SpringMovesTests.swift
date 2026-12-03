//
//  SpringMovesTests.swift
//  The Jelly Spring's Tricks tab (owner, 2026-12-01: "when I click on one it doesn't move"). Every trick on every species page, tapped on a real preview brain, must START
//  that trick (never dropped, whatever the Jelmiko was doing), END with him idle again, on his pedestal mark, facing the camera, feet attached; a second tap replays it.
//

import XCTest
import simd
@testable import BobV1

@MainActor
final class SpringMovesTests: XCTestCase {
    override func setUp() { super.setUp(); EmoteFeetTests.reset() }
    override func tearDown() { EmoteFeetTests.reset(); super.tearDown() }

    private func rig(wings: Bool, tail: Bool = false, bear: Bool = false, species: Int = -1) -> MotionRig {
        _ = OnePieceInvariantTests.configured
        DecorField.shared.clear(); DecorField.shared.toys = ToyBook()
        let r = MotionRig(game: true, settle: 0.5)
        r.renderSamples = false
        r.brain.feature = wings ? .wings : (tail ? .spines : (bear ? .ears : .none))
        r.skinner.configureTail(MotionRig.renderMesh); r.skinner.tailOn = tail; r.brain.skinnerRef = r.skinner
        r.brain.seed = 8
        r.brain.species = species          // (the signature moves' guard)
        r.brain.wingsFolded = false
        r.brain.idleBlocked = true          // (a preview stage: no wandering of its own)
        return r
    }
    /// The stage's own per-step order (as OnePieceInvariantTests.run drives it), rendering every frame.
    private func go(_ r: MotionRig, _ seconds: Float, until: (() -> Bool)? = nil, each: (() -> Void)? = nil) {
        for _ in 0..<Int(seconds * 60) {
            r.brain.tick(sim: r.sim, skinner: r.skinner, dt: r.sim.stepDt, touched: false)
            r.skinner.jelly.tick(brain: r.brain, sim: r.sim, dt: r.sim.stepDt)
            r.sim.step(); r.t += r.sim.stepDt
            r.brain.refitBeans(r.sim, r.skinner)
            r.skinner.tickBlink(dt: r.sim.stepDt)
            r.render()
            each?()
            if let until, until() { break }
        }
    }
    private func busy(_ b: BlobBrain) -> Bool { if b.idleState.kind != nil { return true }; if case .none = b.script { return false }; return true }
    /// Taps `move`, returns whether the trick started within 1 s.
    private func tap(_ r: MotionRig, _ move: StageMove) -> Bool {
        guard let route = PreviewMove.route(move, feature: r.brain.feature, wingsFolded: r.brain.wingsFolded) else { XCTFail("\(move) is not a trick"); return false }
        r.brain.previewMoveReq = route
        var started = false
        go(r, 1.0, until: { started = self.busy(r.brain); return started })
        if case .idle(let k) = route, started { XCTAssertEqual(r.brain.idleState.kind, k, "\(move): the wrong trick started") }
        return started
    }
    /// Runs the trick to its end (at most 20 s), checks the feet in every airborne frame.
    private func finish(_ r: MotionRig, _ what: String) {
        var worstRatio = Float.infinity, worstJoin = Float.infinity
        go(r, 20, until: { !self.busy(r.brain) }, each: { if let s = EmoteFeetTests.sample(r, frame: 1) { worstRatio = min(worstRatio, s.ratio); worstJoin = min(worstJoin, s.join) } })
        XCTAssertFalse(busy(r.brain), "\(what): still busy after 20 s (stuck)")
        XCTAssertGreaterThanOrEqual(worstRatio, EmoteFeetTests.minRatio, "\(what): a foot's neck ring shrank")
        XCTAssertGreaterThanOrEqual(worstJoin, OnePieceInvariantTests.minNeck, "\(what): a foot's join opened")
    }
    private func assertOnMark(_ r: MotionRig, _ what: String, from: SIMD2<Float>) {
        func off() -> Float { simd_distance(SIMD2(r.brain.px, r.brain.pz), from) }
        func yawOff() -> Float { abs(atan2f(sinf(r.brain.yaw), cosf(r.brain.yaw))) }
        let atEnd = off(), yawEnd = yawOff()
        // the stage's own settle poll (AdoptionCenter.refaceSoon): walk back to the mark, then step round to face the camera (the rig has no GameCare, so the turn is asked the way `previewFaceCamera` asks it)
        for _ in 0..<40 {
            go(r, 0.5)
            if busy(r.brain) { continue }
            r.brain.previewSettle()
            if r.brain.pending == nil, yawOff() > 0.15 { r.brain.startTurn(to: 0, sim: r.sim) }
            if off() < 0.06, yawOff() < 0.1 { break }
        }
        XCTAssertLessThan(off(), 0.12, "\(what): off its pedestal mark (\(atEnd) m at the end of the move, yaw \(yawEnd); \(off()) m after facing)")
        XCTAssertLessThan(yawOff(), 0.15, "\(what): not facing the camera")
    }

    func testEveryMoveOfEverySpeciesStartsAndEndsOnItsMark() {
        var seen = Set<String>()
        for id in SpeciesInfo.pages(includingSpecial: true) {
            let info = SpeciesInfo.of(id)
            XCTAssertFalse(info.moves.isEmpty, "\(info.name) has no moves")
            let wings = info.moves.contains { $0.move == .idle(.flapHop) } || JellyRoster.feature(id) == .wings
            for m in info.moves {
                let key = "\(m.move)-\(wings)-\(info.moves.contains { $0.move == .idle(.roar) })-\(id)"
                guard seen.insert(key).inserted else { continue }          // (the same trick on the same body is the same test)
                let r = rig(wings: wings, tail: info.moves.contains { $0.move == .idle(.tailWag) }, bear: info.moves.contains { $0.move == .idle(.roar) }, species: id)
                let mark = SIMD2(r.brain.px, r.brain.pz)
                XCTAssertTrue(tap(r, m.move), "\(info.name) / \(m.title): the tap did not start the move")
                finish(r, "\(info.name) / \(m.title)")
                assertOnMark(r, "\(info.name) / \(m.title)", from: mark)
            }
        }
        XCTAssertFalse(seen.isEmpty)
    }

    func testATapWhileBusyStillPlaysAndASecondTapReplays() {
        let r = rig(wings: false)
        let mark = SIMD2(r.brain.px, r.brain.pz)
        XCTAssertTrue(tap(r, .idle(.stretch)))
        go(r, 0.6)
        XCTAssertTrue(busy(r.brain))
        XCTAssertTrue(tap(r, .hop), "a tap in the middle of another trick must still play")
        if case .hopPlay = r.brain.script {} else { XCTFail("not the hop") }
        go(r, 0.3)
        XCTAssertTrue(tap(r, .hop), "the same row tapped again replays it")
        finish(r, "hop replay")
        XCTAssertTrue(tap(r, .idle(.sway)))
        go(r, 0.5)
        XCTAssertTrue(tap(r, .idle(.sway)), "the same idle again restarts it")
        XCTAssertEqual(r.brain.idleState.kind, .sway)
        finish(r, "sway replay")
        assertOnMark(r, "after the taps", from: mark)
    }


    /// Owner 2026-12-02: the yellow one's "Tail wag" spun; it must only wag: no turn, no travel, 2-3 s.
    func testTailWagStaysPutFacingAndLastsTwoToThreeSeconds() {
        let r = rig(wings: false, tail: true)
        let p0 = SIMD2(r.brain.px, r.brain.pz), y0 = r.brain.yaw
        var maxYaw: Float = 0, maxMove: Float = 0, maxWag: Float = 0
        XCTAssertTrue(tap(r, .idle(.tailWag)))
        var frames = 0
        go(r, 8, until: { !self.busy(r.brain) }, each: {
            frames += 1
            var dy = r.brain.yaw - y0; dy = atan2f(sinf(dy), cosf(dy))
            maxYaw = max(maxYaw, abs(dy)); maxMove = max(maxMove, simd_distance(SIMD2(r.brain.px, r.brain.pz), p0))
            maxWag = max(maxWag, r.skinner.tailDrive.wagDeg)
        })
        let seconds = Float(frames) / 60 + 0.1          // (the tap's start poll consumed the first few frames)
        XCTAssertLessThan(maxYaw, 5 * .pi / 180, "the wag must not turn him (\(maxYaw) rad)")
        XCTAssertLessThan(maxMove, 0.03, "the wag must not move him (\(maxMove) m)")
        XCTAssertGreaterThan(maxWag, 30, "the tail actually wags")
        XCTAssertGreaterThanOrEqual(seconds, 2.0); XCTAssertLessThanOrEqual(seconds, 3.4, "lasts \(seconds) s")
    }

    func testAWavingBrainTakesATap() {
        let r = rig(wings: false)
        r.brain.playHeldWave()
        go(r, 0.5)
        XCTAssertTrue(tap(r, .hop), "a tap during the hello wave must play")
        finish(r, "hop over the wave")
        XCTAssertFalse(r.brain.armActive, "the wave's arm is let go")
    }

    func testNoTapLosesAMoveToTheRouter() {
        for id in SpeciesInfo.pages(includingSpecial: true) {
            for m in SpeciesInfo.of(id).moves {
                XCTAssertNotNil(PreviewMove.route(m.move, feature: .wings, wingsFolded: false), "\(m.title)")
            }
        }
        XCTAssertEqual(PreviewMove.route(.idle(.flapHop), feature: .none, wingsFolded: false), .hop)
        XCTAssertEqual(PreviewMove.route(.idle(.flapHop), feature: .wings, wingsFolded: true), .hop)
        XCTAssertEqual(PreviewMove.route(.idle(.tail), feature: .none, wingsFolded: false), .idle(.tail))

        XCTAssertEqual(PreviewMove.route(.idle(.tailWag), feature: .spines, wingsFolded: false), .idle(.tailWag))
        XCTAssertEqual(SpeciesInfo.of(1).moves.first?.title, "Tail wag")
        XCTAssertEqual(SpeciesInfo.of(1).moves.first?.move, .idle(.tailWag), "Lemon Drop's Tail wag must be the wag, not the spin")
        XCTAssertEqual(PickerTab.moves.title, "Special Moves")
    }
}
