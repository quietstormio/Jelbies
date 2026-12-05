//
//  ShoeTuckStillTests.swift  (shoes-fit-r1 follow-up)
//  The spin-move shoe tuck (GameCare+ShoeTuck.swift) is a per-brain state eased on sim.time. A still picture is drawn through RestStand with the SAME brain at the SAME sim time while the
//  live body may be mid-flip: that call must not write the state (it used to reset the ramp, so the live shoes came back whole for a few frames in the middle of the flip).
//

import XCTest
import simd
@testable import BobV1

@MainActor
final class ShoeTuckStillTests: XCTestCase {
    nonisolated(unsafe) static var keep: [AnyObject] = []
    static let look = WearLook.sneakerMint
    override func setUp() { GameCare.shoeTuckMode = .eased }

    struct Snap: Equatable { var time: UInt32; var amount: [UInt32]; var down: [UInt32]; var scale: [UInt32]; var valid: Bool }
    func snap(_ b: BlobBrain) -> Snap? {
        guard let s = GameCare.shoeTucks.object(forKey: b) else { return nil }
        return Snap(time: s.time.bitPattern, amount: s.amount.map(\.bitPattern), down: s.down.map(\.bitPattern), scale: s.scale.map(\.bitPattern), valid: s.valid)
    }

    func makeRig() -> MotionRig {
        _ = OnePieceInvariantTests.configured
        let r = MotionRig(game: true, settle: 0.5)
        Self.keep.append(r)
        r.renderSamples = false
        r.brain.shoesWorn = true; r.skinner.legBlendShoes = true
        r.brain.startFlip(sim: r.sim)
        return r
    }
    /// One live frame in the stage's order (a step, refit, skin, then the shoe's beans from the DRAWN buffer); returns the left foot's tuck scale as drawn.
    @discardableResult
    func liveFrame(_ r: MotionRig) -> [Float] {
        r.brain.tick(sim: r.sim, skinner: r.skinner, dt: r.sim.stepDt, touched: false)
        r.skinner.jelly.tick(brain: r.brain, sim: r.sim, dt: r.sim.stepDt)
        r.sim.step()
        r.brain.refitBeans(r.sim, r.skinner)
        r.render()
        return scales(r)
    }
    /// The scale the live shoe gets this frame: bean distance from hip to sole, as footBeans returns it after the tuck.
    func scales(_ r: MotionRig) -> [Float] {
        guard let w = r.dyn.withUnsafeBufferPointer({ GameCare.footBeans(brain: r.brain, sim: r.sim, skinner: r.skinner, drawn: $0.baseAddress) }) else { return [1, 1] }
        return (0..<2).map { s in
            let drawn = (0..<2).map { k -> [SIMD3<Float>] in let f = r.skinner.beanFirst[k]; return (0..<FootBean.vertexCount).map { i in let o = 6 * (f + i); return SIMD3(r.dyn[o], r.dyn[o + 1], r.dyn[o + 2]) } }
            let a = simd_length(w[s][0] - w[s][FootBean.vertexCount - 1]), b = max(simd_length(drawn[s][0] - drawn[s][FootBean.vertexCount - 1]), 1e-6)
            return a / b
        }
    }
    /// Advance until the left foot's tuck amount satisfies `until` (at most 3 s).
    func advance(_ r: MotionRig, until: (Float) -> Bool) {
        for _ in 0..<180 {
            liveFrame(r)
            if let s = GameCare.shoeTucks.object(forKey: r.brain), until(s.amount[0]) { return }
        }
        XCTFail("the flip never reached the wanted tuck amount")
    }
    /// The shoe shell of the still picture, built the way MelonStage.renderSnapshot builds it (RestStand, rest skin, shoeFrame's beans from the drawn buffer); live state put back after.
    func pictureShell(_ r: MotionRig) -> [SIMD3<Float>] {
        let c0 = r.sim.bodyPose(iterations: 3).centroid
        let restore = RestStand.enter(sim: r.sim, skinner: r.skinner, brain: r.brain, xz: SIMD2(c0.x, c0.z))
        defer { restore() }
        var pic = [Float](repeating: 0, count: r.dyn.count)
        r.skinner.withRestArms { r.skinner.withNeutralFace { r.skinner.update(x: r.sim.x, index: MotionRig.renderMesh.index, into: &pic) } }
        guard let w = pic.withUnsafeBufferPointer({ GameCare.footBeans(brain: r.brain, sim: r.sim, skinner: r.skinner, drawn: $0.baseAddress) }) else { XCTFail("no beans in the picture"); return [] }
        var out: [SIMD3<Float>] = []
        for s in 0..<2 {
            let b = RoomMeshBuilder(); b.material = .plain
            ShoeModel.buildShell(Self.look, bean: w[s], floorY: r.sim.floorY, body: SIMD3(0.35, 0.5, 0.9), time: 0, gpuPaint: true, side: s, into: b)
            out += b.mesh.vertices.map { SIMD3($0.pos.x, $0.pos.y, $0.pos.z) }
        }
        return out
    }
    /// The picture of a body that never moved (no flip, no state history).
    func referenceShell() -> [SIMD3<Float>] {
        _ = OnePieceInvariantTests.configured
        let n = MotionRig(game: true, settle: 0.5)
        Self.keep.append(n)
        n.renderSamples = false; n.brain.shoesWorn = true; n.skinner.legBlendShoes = true
        n.run(0.2); n.render()
        return pictureShell(n)
    }

    func check(amount wanted: ClosedRange<Float>, label: String) {
        let ref = referenceShell()
        func scenario(picture: Bool) -> (before: [Float], after: [Float], pic: [SIMD3<Float>], s0: Snap?, s1: Snap?) {
            let r = makeRig()
            advance(r) { wanted.contains($0) }
            let before = scales(r)          // (the frame the picture interrupts; the call is at the same sim time: read-only)
            let s0 = snap(r.brain)
            var pic: [SIMD3<Float>] = []
            if picture { pic = pictureShell(r) }
            let s1 = snap(r.brain)
            let after = liveFrame(r)
            return (before, after, pic, s0, s1)
        }
        let withPic = scenario(picture: true), control = scenario(picture: false)
        XCTAssertEqual(withPic.pic.count, ref.count, "\(label): same shell topology")
        // (compared about each shoe's own centre: the two bodies stand at different spots and the rest stand's foot spacing follows the live body's bean fit, which is not the tuck's business;
        //  a tucked shoe is a point (scale 0.02), so the picture's own foot pose still differs by up to ~3.5 cm (measured) from a never-moved body's because the live brain's bean fit state leaks into it, which this change does not touch; 5 cm separates it clearly from a tucked shoe, which is off by the shoe's whole size)
        func centred(_ v: [SIMD3<Float>]) -> [SIMD3<Float>] {
            let h = v.count / 2
            return [v[0..<h], v[h...]].flatMap { half -> [SIMD3<Float>] in let c = half.reduce(.zero, +) / Float(max(half.count, 1)); return half.map { $0 - c } }
        }
        var worst: Float = 0
        for (a, b) in zip(centred(withPic.pic), centred(ref)) { worst = max(worst, simd_distance(a, b)) }
        func box(_ v: [SIMD3<Float>]) -> SIMD3<Float> { (v.reduce(SIMD3<Float>(repeating: -1e9)) { simd_max($0, $1) }) - (v.reduce(SIMD3<Float>(repeating: 1e9)) { simd_min($0, $1) }) }
        print("SHOETUCKSTILL \(label): shell extent picture \(box(withPic.pic)) reference \(box(ref)); worst vertex distance about the centre \(worst)")
        XCTAssertLessThan(worst, 0.05, "\(label): the picture's shoes are whole (equal to a never-moved body's), off by \(worst)")
        XCTAssertEqual(withPic.s0, withPic.s1, "\(label): amount / down / scale / time are bit-equal before and after the picture")
        let jump = abs(withPic.after[0] - withPic.before[0]), controlJump = abs(control.after[0] - control.before[0])
        print("SHOETUCKSTILL \(label): scale before \(withPic.before[0]) next frame \(withPic.after[0]) (jump \(jump)); without the picture next \(control.after[0]) (jump \(controlJump))")
        XCTAssertEqual(withPic.after[0], control.after[0], accuracy: 0.005, "\(label): the live frame after the picture equals the same frame of a run with no picture")
        XCTAssertLessThanOrEqual(jump, controlJump + 0.02, "\(label): the next live frame carries on the ramp (no jump back to 1): jump \(jump), the same frame without a picture \(controlJump)")
    }

    func testPictureMidFlipWithTheShoesFullyTuckedDoesNotUndoTheTuck() { check(amount: 0.999...1, label: "amount 1") }
    func testPictureMidFlipWhileTheRampIsHalfwayDoesNotRestartIt() { check(amount: 0.45...0.58, label: "amount 0.5") }

    func testBackwardsClockAndASecondSimFallBackToTheAngleAndNeverHideADownwardLeg() {
        let r = makeRig()
        liveFrame(r)
        XCTAssertTrue(r.brain.gait.isSpinMove)
        func legs(down: Float) -> [[SIMD3<Float>]] {          // sole `down` below the hip (cosine = down)
            (0..<2).map { _ in var v = [SIMD3<Float>](repeating: .zero, count: FootBean.vertexCount)
                v[FootBean.vertexCount - 1] = SIMD3(0, 1, 0); v[0] = SIMD3(0, 1 - down, sqrtf(max(0, 1 - down * down))); return v }
        }
        let up = legs(down: -0.8), straight = legs(down: 1), sideways = legs(down: 0.1)
        _ = GameCare.shoeTuckScale(straight, brain: r.brain, time: 50)          // (a state at t = 50)
        // the clock goes backwards: no history, the angle alone decides
        XCTAssertEqual(GameCare.shoeTuckScale(straight, brain: r.brain, time: 3), [1, 1], "backwards clock, leg down: whole shoe")
        XCTAssertEqual(GameCare.shoeTuckScale(up, brain: r.brain, time: 2).map { $0 < 0.05 }, [true, true], "backwards clock, sole up in a spin: hidden by the angle rule")
        XCTAssertEqual(GameCare.shoeTuckScale(straight, brain: r.brain, time: 1), [1, 1], "backwards again, leg down: a shoe hidden a moment ago is whole")
        // a long gap (a second sim of the same brain starts at its own clock, or the stage was paused)
        _ = GameCare.shoeTuckScale(up, brain: r.brain, time: 1.1)
        XCTAssertEqual(GameCare.shoeTuckScale(straight, brain: r.brain, time: 9), [1, 1], "dt > 0.3, leg down: whole shoe")
        XCTAssertEqual(GameCare.shoeTuckScale(sideways, brain: r.brain, time: 20).map { $0 < 0.05 }, [true, true], "dt > 0.3, sole sideways in a spin: the angle rule (cosine 0.1 < 0.25) hides it")
        // the same time again is read-only: a leg that points down is whole whatever the state says, and the state does not change
        let before = snap(r.brain)
        XCTAssertEqual(GameCare.shoeTuckScale(straight, brain: r.brain, time: 20), [1, 1])
        XCTAssertEqual(GameCare.shoeTuckScale(sideways, brain: r.brain, time: 20).map { $0 < 0.05 }, [true, true], "the stored scale for a sideways leg")
        XCTAssertEqual(snap(r.brain), before, "same-time calls never write the state")
    }
}
