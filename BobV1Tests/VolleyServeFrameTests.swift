//
//  VolleyServeFrameTests.swift
//  2026-12-18: the server's whole body, his selection ring and the tossed ball sit inside the frame with a margin of at least 4 percent of the width on every edge, on every device shape and both ways up,
//  for the player's serve and the rival's, at every spot a server may stand (behind his back line, anywhere in the court's depth). Projected through the REAL beach camera, with the serve's own
//  sideways pan (GameCamera.beachServePan) and the steady camera nudge toward the ball. Reduce Motion has the same frame as a cut to a fixed slide (no easing). The player's own pair stays inside during the rival's serve. And the rally picture (no pan), with or without Reduce Motion, is the one the owner approved.
//

import XCTest
import simd
@testable import BobV1

@MainActor
final class VolleyServeFrameTests: XCTestCase {
    typealias T = VolleyTuning
    static let devices: [(String, CGSize)] = [
        ("iPhone 17", CGSize(width: 402, height: 874)), ("iPhone 17 Pro Max", CGSize(width: 440, height: 956)),
        ("iPad mini", CGSize(width: 744, height: 1133)), ("iPad Pro 13", CGSize(width: 1032, height: 1376)),
    ]
    static let minMargin: Float = 0.04

    /// Margins (fractions of the WIDTH) of every server point to the four edges, through the camera as it is now.
    static func margins(_ size: CGSize, x: Float, z: Float) -> (left: Float, right: Float, top: Float, bottom: Float) {
        let a = Float(size.width / size.height)
        let cam = GameCamera.camera(aspect: a)
        var m: (left: Float, right: Float, top: Float, bottom: Float) = (9, 9, 9, 9)
        for p in GameCamera.beachServerPoints(x: x, z: z) {
            let c = cam.viewProj * SIMD4<Float>(p.x, p.y, p.z, 1)
            let nx = c.x / c.w, ny = c.y / c.w
            m.left = min(m.left, (nx + 1) / 2); m.right = min(m.right, (1 - nx) / 2)
            m.top = min(m.top, (1 - ny) / 2 * a.reciprocal); m.bottom = min(m.bottom, (ny + 1) / 2 * a.reciprocal)          // (a share of the height, times height / width)
        }
        return m
    }

    private func prepare(_ size: CGSize, nudge: Float, reduce: Bool) {
        A11ySettings.shared.systemReduceMotion = reduce
        GameCamera.beachPoseCache = nil
        GameCamera.configureBeach()
        _ = GameCamera.screenPoint(floor: .zero, size: size)          // (sets the aspect)
        GameCamera.beachNudge = reduce ? 0 : nudge
    }
    private func reset() {
        A11ySettings.shared.systemReduceMotion = false
        GameCamera.beachNudge = 0; GameCamera.beachServePan = 0; GameCamera.beachServeLift = 0; GameCamera.beachPoseCache = nil
    }

    private func allSpots(overshoot: Bool = true) -> [(Float, Float)] {
        var r: [(Float, Float)] = []
        for sign: Float in [-1, 1] { for x in [T.serveBehind, T.serveX, T.standLimit] + (overshoot ? [T.standLimit + 0.3] : []) { for z in stride(from: -T.zLimit, through: T.zLimit, by: 0.2875) { r.append((sign * x, z)) } } }          // (+0.3: a soft body drifts past his wish)
        return r
    }

    func testServerFitsInsideTheFrameWithAMarginWithThePan() {
        defer { reset() }
        var worst: [String: Float] = [:]
        for (name, size) in Self.devices { for land in [false, true] {
            let s = land ? CGSize(width: size.height, height: size.width) : size
            let a = Float(s.width / s.height)
            for (x, z) in allSpots() { for nudge: Float in [-0.2, 0, 0.2] {          // (the camera's own drift toward the ball: whichever way it is, early or late)
                prepare(s, nudge: nudge, reduce: false)
                GameCamera.beachServePan = GameCamera.beachServePanTarget(aspect: a, x: x, z: z)
                GameCamera.beachServeLift = GameCamera.beachServeLiftTarget(aspect: a, x: x, z: z)
                let m = Self.margins(s, x: x, z: z)
                let lo = min(m.left, m.right, m.top, m.bottom)
                let key = "\(name) \(land ? "L" : "P") \(x < 0 ? "player" : "rival ")"
                worst[key] = min(worst[key] ?? 9, lo)
                XCTAssertGreaterThanOrEqual(lo, Self.minMargin, "\(key) at x \(x) z \(z) nudge \(nudge): margins L \(m.left) R \(m.right) T \(m.top) B \(m.bottom), pan \(GameCamera.beachServePan)")
            } }
        } }
        for k in worst.keys.sorted() { print(String(format: "SERVEFRAME pan   %@ worst margin %.1f%%", k, worst[k]! * 100)) }
    }

    func testServerFitsInsideTheFrameUnderReduceMotionWithTheFixedCut() {
        defer { reset() }
        var worst: [String: Float] = [:]
        for (name, size) in Self.devices { for land in [false, true] {
            let s = land ? CGSize(width: size.height, height: size.width) : size
            let a = Float(s.width / s.height)
            prepare(s, nudge: 0, reduce: true)
            let panP = GameCamera.beachServePanFixed(aspect: a, playerServes: true), panR = GameCamera.beachServePanFixed(aspect: a, playerServes: false)
            for (x, z) in allSpots() where x < 0 || abs(z) <= GameCamera.rivalServeZ + 0.001 {          // (a computer server stands on the middle line, z 0; the human one anywhere in the depth)
                prepare(s, nudge: 0, reduce: true)
                GameCamera.beachServePan = x < 0 ? panP : panR
                GameCamera.beachServeLift = GameCamera.beachServeLiftTarget(aspect: a, x: x, z: z)
                let m = Self.margins(s, x: x, z: z)
                let lo = min(m.left, m.right, m.top, m.bottom)
                let key = "\(name) \(land ? "L" : "P") \(x < 0 ? "player" : "rival ")"
                worst[key] = min(worst[key] ?? 9, lo)
                XCTAssertGreaterThanOrEqual(lo, Self.minMargin, "reduce motion \(key) at x \(x) z \(z): margins L \(m.left) R \(m.right) T \(m.top) B \(m.bottom)")
            }
            // the rival's serve under Reduce Motion: our pair inside too
            prepare(s, nudge: 0, reduce: true)
            GameCamera.beachServePan = panR
            for spots in [[GameCamera.BodySpot(-2.9, -T.zLimit, true), (-2.9, T.zLimit, false)], [(-2.9, T.zLimit, true), (-2.9, -T.zLimit, false)], [(-2.5, 0.7, true), (-1.1, -0.9, false)]] {
                let m = GameCamera.beachSideMargins(spots, aspect: a)
                XCTAssertGreaterThanOrEqual(min(m.left, m.right), Self.minMargin - 0.002, "reduce motion \(name) \(land ? "L" : "P") our pair \(spots): L \(m.left) R \(m.right)")
            }
        } }
        for k in worst.keys.sorted() { print(String(format: "SERVEFRAME still %@ worst margin %.1f%%", k, worst[k]! * 100)) }
    }

    /// The rival's serve: both of our Jelmiko stay inside with a margin, where before only the server was held (printed before / after: the worst margin of our pair, % of the width).
    func testOurPairStaysInsideDuringTheRivalsServe() {
        defer { reset() }
        typealias B = GameCamera.BodySpot
        let pairs: [[B]] = [[(-2.5, -0.7, true), (-1.1, 0.9, false)], [(-2.9, 1.15, true), (-2.9, -1.15, false)], [(-2.9, -1.15, true), (-2.9, 1.15, false)], [(-2.7, 0.3, true), (-1.0, -1.1, false)], [(-1.1, 0.9, true), (-2.5, -0.7, false)], [(-2.5, 1.0, true), (-0.9, 1.15, false)]]
        let rivalX = T.standLimit + 0.3
        for (name, size) in Self.devices { for land in [false, true] {
            let s = land ? CGSize(width: size.height, height: size.width) : size
            let a = Float(s.width / s.height)
            var before: Float = 9, after: Float = 9, srv: Float = 9
            for pair in pairs { for z in [-GameCamera.rivalServeZ, 0, GameCamera.rivalServeZ] { for nudge: Float in [-0.2, 0, 0.2] {          // (the rival is a computer: he serves from the middle line, z 0 to 0.3 either way)
                prepare(s, nudge: nudge, reduce: false)
                GameCamera.beachServePan = GameCamera.beachServePanTarget(aspect: a, x: rivalX, z: z)
                let m0 = GameCamera.beachSideMargins(pair, aspect: a); before = min(before, m0.left, m0.right)
                GameCamera.beachServePan = GameCamera.beachServePanTarget(aspect: a, x: rivalX, z: z, keep: pair)
                GameCamera.beachServeLift = GameCamera.beachServeLiftTarget(aspect: a, x: rivalX, z: z)
                let m = GameCamera.beachSideMargins(pair, aspect: a); after = min(after, m.left, m.right)
                let ms = Self.margins(s, x: rivalX, z: z); srv = min(srv, ms.left, ms.right)
                XCTAssertGreaterThanOrEqual(min(m.left, m.right), Self.minMargin, "\(name) \(land ? "L" : "P") our pair \(pair) rival z \(z) nudge \(nudge)")
                XCTAssertGreaterThanOrEqual(min(ms.left, ms.right), Self.minMargin, "\(name) \(land ? "L" : "P") rival server z \(z) with the pair kept: L \(ms.left) R \(ms.right)")
            } } }
            print(String(format: "SERVEFRAME pair %@ %@ rival serves: our pair's worst side margin before %.1f%% after %.1f%%; the rival server's after %.1f%%", name, land ? "L" : "P", before * 100, after * 100, srv * 100))
        } }
    }

    /// Reduce Motion is a CUT: the camera has the want in the very frame it changes (in and out), and the serve's slide is exactly 0 again for the rally.
    func testReduceMotionCutsInAndOutInOneFrame() {
        var pan: Float = 0, vel: Float = 0
        GameCamera.beachServeApply(&pan, vel: &vel, want: 0.6, dt: 1.0 / 60, cut: true)
        XCTAssertEqual(pan, 0.6, "cut in: the want in one frame")
        GameCamera.beachServeApply(&pan, vel: &vel, want: 0, dt: 1.0 / 60, cut: true)
        XCTAssertEqual(pan, 0, "cut out: exactly 0 in one frame")
        GameCamera.beachServeApply(&pan, vel: &vel, want: 0.6, dt: 1.0 / 60, cut: false)
        XCTAssertLessThan(pan, 0.01, "without Reduce Motion it eases")
    }

    /// The far court corner on the other side of the net, with the pan at its largest: how much of it the pan pushes off the edge (printed; the court is not part of the server's margin). Also with no pan, and with the earlier 4.5 percent margin.
    func testPrintTheCornerTheSlideCosts() {
        defer { reset() }
        for (name, size) in Self.devices {
            let a = Float(size.width / size.height)
            prepare(size, nudge: -0.2, reduce: false)
            let pan = GameCamera.beachServePanTarget(aspect: a, x: -T.standLimit, z: -T.zLimit)
            let c0 = GameCamera.beachCornerMargin(aspect: a, x: 3.0)
            GameCamera.beachServePan = pan
            let c1 = GameCamera.beachCornerMargin(aspect: a, x: 3.0)
            let b = GameCamera.beachPoseBase(aspect: a), f = simd_normalize(b.target - b.eye)
            let d = simd_dot(SIMD3<Float>(3.0, 0, 0) - b.eye, f), extra = 2 * (0.045 - GameCamera.serveMargin) * d * tanf(GameCamera.fovY / 2) * a          // (what the earlier 0.045 margin added)
            GameCamera.beachServePan = pan + extra
            let c2 = GameCamera.beachCornerMargin(aspect: a, x: 3.0)
            print(String(format: "SERVEFRAME corner %@: no pan %.1f%%, pan %.3f u now %.1f%%, with the earlier 4.5%% margin (pan %.3f) %.1f%% (negative = cut off the right edge)", name, c0 * 100, pan, c1 * 100, pan + extra, c2 * 100))
        }
    }

    /// The slide-back against the ball's flight: from the biggest pan a player's serve asks for, the receiving pair (back line at x 2.9 and front at 1.1, either depth) is fully inside the frame within `inBy` seconds of the strike, and the pan is exactly 0 within `goneBy`;
    /// the measured fastest served ball (log SERVEFRAME net, 10+ serves) needs 1.28 s from the strike to the net. Printed: the camera's peak speed.
    func testReceiversAreInFrameAndThePanIsGoneBeforeTheBallIsOverTheNet() {
        defer { reset() }
        let inBy: Float = 1.28, goneBy: Float = 1.28          // (the measured fastest strike-to-net time)
        for (name, size) in Self.devices {
            let a = Float(size.width / size.height)
            prepare(size, nudge: 0.2, reduce: false)
            let pan0 = GameCamera.beachServePanTarget(aspect: a, x: -T.standLimit, z: -T.zLimit)
            let recv: [GameCamera.BodySpot] = [(2.9, -T.zLimit, false), (2.9, T.zLimit, false), (1.1, -T.zLimit, false), (1.1, T.zLimit, false)]
            var pan = pan0, vel: Float = 0, t: Float = 0, inAt: Float = -1, goneAt: Float = -1, peak: Float = 0
            while t < 3 {
                GameCamera.beachServePan = pan
                let m = GameCamera.beachSideMargins(recv, aspect: a)
                if inAt < 0, min(m.left, m.right) >= 0 { inAt = t }
                if goneAt < 0, pan == 0 { goneAt = t }
                let before = pan
                GameCamera.beachServePanSpring(&pan, vel: &vel, want: 0, dt: 1.0 / 60)
                peak = max(peak, abs(pan - before) * 60); t += 1.0 / 60
            }
            print(String(format: "SERVEFRAME slideback %@: pan %.3f u, receivers fully in at %.2f s, pan exactly 0 at %.2f s, peak camera speed %.2f u/s", name, pan0, inAt, goneAt, peak))
            XCTAssertGreaterThanOrEqual(inAt, 0, name); XCTAssertLessThanOrEqual(inAt, inBy, "\(name) receivers in by \(inBy) s")
            XCTAssertGreaterThanOrEqual(goneAt, 0, name); XCTAssertLessThanOrEqual(goneAt, goneBy, "\(name) gone by \(goneBy) s")
        }
    }

    /// Before this change, for the record: the same worst margins with no pan at all (printed, not asserted).
    func testPrintTheMarginsWithNoPan() {
        defer { reset() }
        for (name, size) in Self.devices { for land in [false, true] {
            let s = land ? CGSize(width: size.height, height: size.width) : size
            var worst: [String: Float] = [:]
            for (x, z) in allSpots() where x < 0 || abs(z) <= GameCamera.rivalServeZ + 0.001 { let nudge = max(-0.2, min(0.2, x * 0.05))          // (reachable spots only: a computer server stands on the middle line)
                prepare(s, nudge: nudge, reduce: false)
                let m = Self.margins(s, x: x, z: z)
                let key = x < 0 ? "player" : "rival "
                worst[key] = min(worst[key] ?? 9, m.left, m.right, m.top, m.bottom)
            }
            for k in worst.keys.sorted() { print(String(format: "SERVEFRAME before %@ %@ %@ worst margin %.1f%%", name, land ? "L" : "P", k, worst[k]! * 100)) }
        } }
    }

    /// The rally picture: no pan, so the pose is the one the owner approved (zoom 1.08, pan 0.08 on a phone; 1 / 0 on a tablet), to the last digit. Reduce Motion's rally picture is the same.
    func testRallyPictureIsUnchangedAndReduceMotionHasTheSameOne() {
        defer { reset() }
        for (name, size) in Self.devices {
            let a = Float(size.width / size.height), tablet = a > 0.6
            prepare(size, nudge: 0, reduce: false)
            let base = GameCamera.beachPose(aspect: a)
            let ang = GameCamera.beachDiagAngles(aspect: a)
            let z: Float = tablet ? 1 : 1.08, cy: Float = 0.06
            let want = GameCamera.fitPose(aspect: a, az: ang.az, el: ang.el, xHalf: (tablet ? 0.95 : 0.90) * z, yBottom: tablet ? -0.84 : cy - (cy + 0.58) * z, yTop: tablet ? 0.70 : cy + (0.70 - cy) * z, pan: tablet ? 0 : 0.08)
            XCTAssertEqual(simd_length(base.eye - want.eye), 0, accuracy: 1e-4, name)
            XCTAssertEqual(simd_length(base.target - want.target), 0, accuracy: 1e-4, name)
            prepare(size, nudge: 0, reduce: true)
            let still = GameCamera.beachPose(aspect: a)
            XCTAssertEqual(simd_length(still.eye - base.eye), 0, accuracy: 1e-6, "\(name): Reduce Motion rally picture equals the normal one")
            XCTAssertEqual(simd_length(still.target - base.target), 0, accuracy: 1e-6, name)
        }
    }

    /// The release: from the biggest pan the serve ever asks for, the real spring has taken all but 5 percent of it away half a second after the strike (a served ball needs longer than that to reach the net), and the way in is done in a second. It starts and ends at rest.
    func testPanEasesInWithinASecondAndIsReleasedBeforeTheBallIsOverTheNet() {
        var pan: Float = 0, vel: Float = 0, peak: Float = 0
        for _ in 0..<60 { GameCamera.beachServePanSpring(&pan, vel: &vel, want: 1.0, dt: 1.0 / 60); peak = max(peak, vel) }
        XCTAssertGreaterThan(pan, 0.9, "eased in within a second")
        for _ in 0..<30 { GameCamera.beachServePanSpring(&pan, vel: &vel, want: 0, dt: 1.0 / 60); peak = max(peak, abs(vel)) }
        XCTAssertLessThan(abs(pan), 0.05, "released within half a second of the strike")
        for _ in 0..<60 { GameCamera.beachServePanSpring(&pan, vel: &vel, want: 0, dt: 1.0 / 60) }
        XCTAssertEqual(pan, 0, "and exactly 0 after, so the rally picture is the approved one")
        print("SERVEFRAME spring peak camera speed \(peak) u/s per unit of pan")
    }

    /// Nothing is wanted once the serve is struck, in a rally or a pause.
    func testNoPanIsWantedOnceTheServeIsStruck() {
        defer { reset() }
        prepare(Self.devices[0].1, nudge: 0, reduce: false)
        var s = VolleySim(mode: .match(.sandcastle), mine: [VolleyStats(), VolleyStats()], seed: 1, firstServe: 0)
        var k = 0
        while s.phase != .serveWait, k < 900 {
            for i in 0..<4 { s.setBody(i, x: s.players[i].x, z: s.players[i].z, lift: 0, top: 1.35, grounded: true); s.setCrown(i, SIMD3(s.players[i].x, 1.35, s.players[i].z)) }
            s.tick(dt: 1.0 / 60); _ = s.takeEvents(); k += 1
        }
        s.setBody(0, x: -(T.standLimit + 0.1), z: -1.1, lift: 0, top: 1.35, grounded: true)
        let a = Float(Self.devices[0].1.width / Self.devices[0].1.height)
        XCTAssertGreaterThan(GameCamera.beachServePanWant(sim: s, aspect: a), 0.04, "he waits at the line: the pan is wanted")
        s.debugRally(possession: 1, touches: 1); s.debugTouches([0, 1], last: 2)
        XCTAssertEqual(GameCamera.beachServePanWant(sim: s, aspect: a), 0, "a rally under way: no pan")
        XCTAssertEqual(GameCamera.beachServeLiftWant(sim: s, aspect: a), 0, "a rally under way: no lift")
    }

    /// The toss apex the frame is built for: the real sim's tossed ball, with a hat-high crown, never goes above `serveApex`.
    func testTossApexIsInsideTheFramedHeight() {
        var s = VolleySim(mode: .match(.sandcastle), mine: [VolleyStats(), VolleyStats()], seed: 1, firstServe: 0)
        var k = 0
        while s.phase != .serveWait, k < 900 {
            for i in 0..<4 { s.setBody(i, x: s.players[i].x, z: s.players[i].z, lift: 0, top: 1.95, grounded: true); s.setCrown(i, SIMD3(s.players[i].x, 1.95, s.players[i].z)) }
            s.tick(dt: 1.0 / 60); _ = s.takeEvents(); k += 1
        }
        s.setBody(0, x: -T.serveX, z: 0, lift: 0, top: 1.95, grounded: true); s.setCrown(0, SIMD3(-T.serveX, 1.95, 0))
        s.tap()
        XCTAssertEqual(s.phase, .rally)
        var top: Float = 0
        k = 0
        while s.phase == .rally, s.lastHit < 0, k < 400 {
            s.setBody(0, x: -T.serveX, z: 0, lift: 0, top: 1.95, grounded: true); s.setCrown(0, SIMD3(-T.serveX, 1.95, 0))
            s.tick(dt: 1.0 / 60); _ = s.takeEvents(); top = max(top, s.ball.pos.y); k += 1
        }
        print("SERVEFRAME toss apex (ball centre, hat-high crown) \(top), framed for \(GameCamera.serveApex)")
        XCTAssertLessThanOrEqual(top, GameCamera.serveApex)
        XCTAssertGreaterThan(top, 2.5)
    }
}

private extension Float { var reciprocal: Float { 1 / self } }
