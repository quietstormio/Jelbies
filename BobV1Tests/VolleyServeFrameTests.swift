//
//  VolleyServeFrameTests.swift
//  2026-12-18: the server's whole body, his selection ring and the tossed ball sit inside the frame with a margin of at least 4 percent of the width on every edge, on every device shape and both ways up,
//  for the player's serve and the rival's, at every spot a server may stand (behind his back line, anywhere in the court's depth). Projected through the REAL beach camera, with the serve's own
//  sideways pan (GameCamera.beachServePan) and the steady camera nudge toward the ball. Reduce Motion has no pan: its static fit must hold the same. And the rally picture (no pan) is the one the owner approved.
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

    func testServerFitsInsideTheFrameUnderReduceMotionWithNoPan() {
        defer { reset() }
        var worst: [String: Float] = [:]
        for (name, size) in Self.devices { for land in [false, true] {
            let s = land ? CGSize(width: size.height, height: size.width) : size
            for (x, z) in allSpots() where x < 0 || abs(z) <= GameCamera.rivalServeZ + 0.001 {          // (a computer server stands on the middle line, z 0; the human one anywhere in the depth)
                prepare(s, nudge: 0, reduce: true)
                XCTAssertEqual(GameCamera.beachServePan, 0)
                let m = Self.margins(s, x: x, z: z)
                let lo = min(m.left, m.right, m.top, m.bottom)
                let key = "\(name) \(land ? "L" : "P") \(x < 0 ? "player" : "rival ")"
                worst[key] = min(worst[key] ?? 9, lo)
                XCTAssertGreaterThanOrEqual(lo, Self.minMargin, "reduce motion \(key) at x \(x) z \(z): margins L \(m.left) R \(m.right) T \(m.top) B \(m.bottom)")
            }
        } }
        for k in worst.keys.sorted() { print(String(format: "SERVEFRAME still %@ worst margin %.1f%%", k, worst[k]! * 100)) }
    }

    /// The far court corner on the other side of the net, with the pan at its largest: how much of it the pan pushes off the edge (printed; the court is not part of the server's margin).
    func testPrintTheCornerTheSlideCosts() {
        defer { reset() }
        for (name, size) in Self.devices {
            let a = Float(size.width / size.height)
            prepare(size, nudge: -0.2, reduce: false)
            let pan = GameCamera.beachServePanTarget(aspect: a, x: -T.standLimit, z: -T.zLimit)
            GameCamera.beachServePan = pan
            let cam = GameCamera.camera(aspect: a)
            var right: Float = 9
            for p in [SIMD3<Float>(3.0, 0, -1.9), SIMD3(3.0, 0, 1.9)] { let c = cam.viewProj * SIMD4<Float>(p.x, p.y, p.z, 1); right = min(right, (1 - c.x / c.w) / 2) }
            print(String(format: "SERVEFRAME corner %@ pan %.2f u: far court corner is %.1f%% of the width inside the right edge", name, pan, right * 100))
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

    /// The rally picture: no pan, so the pose is the one the owner approved (zoom 1.08, pan 0.08 on a phone; 1 / 0 on a tablet), to the last digit. Reduce Motion's static fit differs by this scale, printed.
    func testRallyPictureIsUnchangedAndReduceMotionScaleIsReported() {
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
            let d0 = simd_length(base.eye - base.target)
            prepare(size, nudge: 0, reduce: true)
            let still = GameCamera.beachPose(aspect: a)
            let d1 = simd_length(still.eye - still.target)
            print(String(format: "SERVEFRAME rallyscale %@ reduce-motion picture is %.1f%% of today's size (distance %.2f -> %.2f)", name, d0 / d1 * 100, d0, d1))
        }
    }

    /// The release: from the biggest pan the serve ever asks for, the real easing has taken all but 5 percent of it away half a second after the strike (a served ball needs longer than that to reach the net: 3.5 u at a smash's 7 u/s), and the way in is done in a second.
    func testPanEasesInWithinASecondAndIsReleasedBeforeTheBallIsOverTheNet() {
        var pan: Float = 0
        for _ in 0..<60 { pan = GameCamera.beachServePanStep(current: pan, want: 1.0, dt: 1.0 / 60) }
        XCTAssertGreaterThan(pan, 0.9, "eased in within a second")
        for _ in 0..<30 { pan = GameCamera.beachServePanStep(current: pan, want: 0, dt: 1.0 / 60) }
        XCTAssertLessThan(abs(pan), 0.05, "released within half a second of the strike")
        for _ in 0..<60 { pan = GameCamera.beachServePanStep(current: pan, want: 0, dt: 1.0 / 60) }
        XCTAssertEqual(pan, 0, "and exactly 0 after, so the rally picture is the approved one")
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
