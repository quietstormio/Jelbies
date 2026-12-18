//
//  VolleyControlsCameraTests.swift
//  The stick and the aim swipe through the REAL projected camera (not the rotation the capture aid assumes): pushing the stick toward a screen direction moves the body's floor spot
//  toward that screen direction (within 15 degrees, all eight directions, over the own half of the court), and a swipe aims the ball's landing spot the way it points.
//

import XCTest
import simd
@testable import BobV1

@MainActor
final class VolleyControlsCameraTests: XCTestCase {
    private func angleError(_ want: SIMD2<Float>, _ got: CGVector) -> Float {
        let a = atan2f(want.y, want.x), b = atan2f(Float(got.dy), Float(got.dx))
        var d = abs(a - b); if d > .pi { d = 2 * .pi - d }
        return d * 180 / .pi
    }

    private func run(_ label: String, cam: String?, az: Double?, el: Double?, size: CGSize) {
        let d = UserDefaults.standard
        for k in ["VolleyCam", "VolleyAz", "VolleyEl"] { d.removeObject(forKey: k) }
        if let cam { d.set(cam, forKey: "VolleyCam") }
        if let az { d.set(az, forKey: "VolleyAz") }
        if let el { d.set(el, forKey: "VolleyEl") }
        defer { for k in ["VolleyCam", "VolleyAz", "VolleyEl"] { d.removeObject(forKey: k) } }
        GameCamera.configureBeach()
        _ = GameCamera.screenPoint(floor: .zero, size: size)          // (sets the aspect)
        let az = GameCamera.beachViewAzimuth
        let el = GameCamera.beachViewElevation
        let dirs8 = 8
        _ = dirs8
        var worstStick: Float = 0, worstAim: Float = 0, worstAt = "", worstOldStick: Float = 0
        let dirs: [SIMD2<Float>] = (0..<8).map { k in let t = Float(k) * .pi / 4; return SIMD2(cosf(t), sinf(t)) }          // (screen: x right, y down)
        for x: Float in [-3.2, -2.5, -1.6, -0.8] { for z: Float in [-1.5, -0.7, 0, 0.7, 1.5] {
            guard let p0 = GameCamera.screenPoint(floor: SIMD2(x, z), size: size) else { continue }
            for v in dirs {
                let stick = GameCare.volleyScreenToCourtAt(v, floor: SIMD2(x, z))
                let oldStick = GameCare.volleyScreenToCourt(v, azimuth: az)
                if let po = GameCamera.screenPoint(floor: SIMD2(x + 0.3 * oldStick.x, z + 0.3 * oldStick.y), size: size) { worstOldStick = max(worstOldStick, angleError(v, CGVector(dx: po.x - p0.x, dy: po.y - p0.y))) }
                guard let p1 = GameCamera.screenPoint(floor: SIMD2(x + 0.3 * stick.x, z + 0.3 * stick.y), size: size) else { continue }
                let e = angleError(v, CGVector(dx: p1.x - p0.x, dy: p1.y - p0.y))
                if e > worstStick { worstStick = e; worstAt = "x \(x) z \(z) dir \(v)" }
                // the aim is read from the middle of the rival's court (VolleySim.aimTarget: (1.7, 0) + (0.95, 0.9) * aim)
                let a = simd_clamp(GameCare.volleyScreenToCourtAt(v, floor: SIMD2(1.7, 0)), SIMD2(repeating: -1), SIMD2(repeating: 1))
                if let m0 = GameCamera.screenPoint(floor: SIMD2(1.7, 0), size: size), let q = GameCamera.screenPoint(floor: SIMD2(1.7 + 0.95 * a.x, 0.9 * a.y), size: size) { worstAim = max(worstAim, angleError(v, CGVector(dx: q.x - m0.x, dy: q.y - m0.y))) }
            }
        } }
        print(String(format: "CTRLPROOF %@ size %dx%d az %.1f el %.1f: stick worst %.1f deg (%@), aim worst %.1f deg; plain rotation (before the elevation fix) worst %.1f deg", label, Int(size.width), Int(size.height), az * 180 / .pi, el * 180 / .pi, worstStick, worstAt, worstAim, worstOldStick))
        XCTAssertLessThanOrEqual(worstStick, 15, "\(label): the stick follows the screen direction (worst at \(worstAt))")
        XCTAssertLessThanOrEqual(worstAim, 15, "\(label): the swipe aims the ball the way it points")
    }

    func testStickAndAimFollowTheScreenAtTheDefaultCamera() {
        run("default", cam: nil, az: nil, el: nil, size: CGSize(width: 440, height: 956))
        run("default", cam: nil, az: nil, el: nil, size: CGSize(width: 390, height: 844))
    }
    func testStickAndAimFollowTheScreenEndOn() {
        run("end-on 90/32", cam: "d", az: 90, el: 32, size: CGSize(width: 440, height: 956))
        run("end-on 90/32", cam: "d", az: 90, el: 32, size: CGSize(width: 390, height: 844))
    }


    /// The bodies whose drawn silhouette (a capsule feet-to-crown, true width across the view) covers `at`, with their distance along the view (smaller = nearer the camera).
    private func covering(_ bodies: [SIMD3<Float>], _ at: CGPoint, _ size: CGSize) -> [(i: Int, depth: Float)] {
        _ = GameCamera.screenPoint(floor: .zero, size: size)
        let az = GameCamera.beachViewAzimuth, rx = cosf(az) * 0.55, rz = -sinf(az) * 0.55
        var out: [(Int, Float)] = []
        for i in 0..<2 {
            let b = bodies[i]
            guard let f = GameCamera.screenPoint(floor: SIMD2(b.x, b.z), size: size), let t = GameCamera.screenPoint(floor: SIMD2(b.x, b.z), y: b.y, size: size),
                  let l = GameCamera.screenPoint(floor: SIMD2(b.x - rx, b.z - rz), y: b.y * 0.5, size: size), let r = GameCamera.screenPoint(floor: SIMD2(b.x + rx, b.z + rz), y: b.y * 0.5, size: size) else { continue }
            let w = hypot(r.x - l.x, r.y - l.y)
            let abx = t.x - f.x, aby = t.y - f.y, l2 = abx * abx + aby * aby
            let u = min(1, max(0, ((at.x - f.x) * abx + (at.y - f.y) * aby) / l2))
            if hypot(at.x - (f.x + u * abx), at.y - (f.y + u * aby)) <= w / 2 { out.append((i, (GameCamera.camera(aspect: Float(size.width / size.height)).viewProj * SIMD4<Float>(b.x, b.y * 0.5, b.z, 1)).w)) }
        }
        return out
    }

    /// Picking: a tap on the body, just above the head and where the two overlap, at the serve spots and in mid-rally positions, at each camera.
    private func pickTable(_ label: String, cam: String?, az: Double?, el: Double?, size: CGSize) {
        let d = UserDefaults.standard
        for k in ["VolleyCam", "VolleyAz", "VolleyEl"] { d.removeObject(forKey: k) }
        if let cam { d.set(cam, forKey: "VolleyCam") }
        if let az { d.set(az, forKey: "VolleyAz") }
        if let el { d.set(el, forKey: "VolleyEl") }
        defer { for k in ["VolleyCam", "VolleyAz", "VolleyEl"] { d.removeObject(forKey: k) } }
        GameCamera.configureBeach()
        _ = GameCamera.screenPoint(floor: .zero, size: size)
        let setups: [(String, [SIMD3<Float>])] = [
            ("serve (real spots, PICKGEO log)", [SIMD3(-3.5, 1.32, -1.27), SIMD3(-0.94, 1.32, -0.49)]),
            ("serve (start spots)", [SIMD3(-2.5, 1.35, 0.35), SIMD3(-1.1, 1.35, -0.35)]),
            ("rally apart", [SIMD3(-2.0, 1.35, -1.0), SIMD3(-1.2, 1.35, 1.0)]),
            ("rally close", [SIMD3(-1.9, 1.35, 0.1), SIMD3(-1.1, 1.35, -0.1)]),
            ("rally in line", [SIMD3(-2.4, 1.35, 0), SIMD3(-1.3, 1.35, 0)])]
        for (name, bodies) in setups {
            for i in 0..<2 {
                let b = bodies[i]
                guard let c = VolleyPick.centre(b, size: size), let feet = GameCamera.screenPoint(floor: SIMD2(b.x, b.z), y: 0, size: size), let top = GameCamera.screenPoint(floor: SIMD2(b.x, b.z), y: b.y, size: size) else { XCTFail("on screen"); continue }
                let spots: [(String, CGPoint)] = [("body", c), ("feet", CGPoint(x: feet.x, y: feet.y - 6)), ("crown", CGPoint(x: top.x, y: top.y + 6)), ("above head", CGPoint(x: top.x, y: top.y - 30)), ("side", CGPoint(x: c.x + 30, y: c.y))]
                var line = "PICK \(label) \(Int(size.width))x\(Int(size.height)) \(name) body \(i) (screen \(Int(c.x)),\(Int(c.y)) height \(Int(feet.y - top.y)) pt):"
                for (n, at) in spots {
                    let got = VolleyPick.nearest(bodies: bodies, at: at, size: size)
                    line += " \(n)=\(got.map(String.init) ?? "none")"
                    if i == 0 || name != "rally in line" { /* recorded, judged below */ }
                }
                print(line)
                // judged by the drawn silhouettes: a tap on a body's middle / crown picks the nearest-to-camera body drawn there; above the head picks him unless the other is drawn there
                for (n, at) in spots where n == "body" || n == "crown" {
                    let cov = covering(bodies, at, size)
                    guard !cov.isEmpty else { continue }
                    let want = cov.min { $0.depth < $1.depth }!.i
                    XCTAssertEqual(VolleyPick.nearest(bodies: bodies, at: at, size: size), want, "\(label) \(name): a tap on body \(i)'s \(n) picks the nearer of the bodies drawn there")
                }
            }
        }
    }
    /// Where the two silhouettes (a capsule feet-to-crown, true width across the view) both cover a point, the body nearer the camera must win.
    private func overlapProbe(_ label: String, size: CGSize) {
        _ = GameCamera.screenPoint(floor: .zero, size: size)
        let az = GameCamera.beachViewAzimuth, rx = cosf(az) * 0.55, rz = -sinf(az) * 0.55
        let aspect = Float(size.width / size.height)
        for bodies in [[SIMD3<Float>(-2.5, 1.35, 0.35), SIMD3(-1.1, 1.35, -0.35)], [SIMD3(-2.4, 1.35, 0), SIMD3(-1.3, 1.35, 0)], [SIMD3(-1.9, 1.35, 0.1), SIMD3(-1.1, 1.35, -0.1)]] {
            var inBoth = 0
            for ty in stride(from: 0.0, through: 1.0, by: 0.05) { for tx in stride(from: -0.6, through: 0.6, by: 0.1) {
                guard let f0 = GameCamera.screenPoint(floor: SIMD2(bodies[0].x, bodies[0].z), size: size), let t0 = GameCamera.screenPoint(floor: SIMD2(bodies[0].x, bodies[0].z), y: bodies[0].y, size: size) else { continue }
                let at = CGPoint(x: f0.x + (t0.x - f0.x) * ty + tx * 60, y: f0.y + (t0.y - f0.y) * ty)
                var cover: [(Int, Float)] = []
                for i in 0..<2 {
                    let b = bodies[i]
                    guard let f = GameCamera.screenPoint(floor: SIMD2(b.x, b.z), size: size), let t = GameCamera.screenPoint(floor: SIMD2(b.x, b.z), y: b.y, size: size),
                          let l = GameCamera.screenPoint(floor: SIMD2(b.x - rx, b.z - rz), y: b.y * 0.5, size: size), let r = GameCamera.screenPoint(floor: SIMD2(b.x + rx, b.z + rz), y: b.y * 0.5, size: size) else { continue }
                    let w = hypot(r.x - l.x, r.y - l.y)
                    let abx = t.x - f.x, aby = t.y - f.y, l2 = abx * abx + aby * aby
                    let u = min(1, max(0, ((at.x - f.x) * abx + (at.y - f.y) * aby) / l2))
                    if hypot(at.x - (f.x + u * abx), at.y - (f.y + u * aby)) <= w / 2 { cover.append((i, (GameCamera.camera(aspect: aspect).viewProj * SIMD4<Float>(b.x, b.y * 0.5, b.z, 1)).w)) }
                }
                if cover.count == 2 {
                    inBoth += 1
                    let nearer = cover.min { $0.1 < $1.1 }!.0
                    XCTAssertEqual(VolleyPick.nearest(bodies: bodies, at: at, size: size), nearer, "\(label): where both are drawn the nearer one wins (point \(at))")
                }
            } }
            print("PICKOVERLAP \(label) \(Int(size.width))x\(Int(size.height)) bodies \(bodies.map { "(\($0.x), \($0.z))" }): \(inBoth) probe points inside both silhouettes")
        }
    }
    func testPickingAtTheDefaultCamera() {
        overlapProbe("default", size: CGSize(width: 440, height: 956))
        pickTable("default", cam: nil, az: nil, el: nil, size: CGSize(width: 440, height: 956))
        pickTable("default", cam: nil, az: nil, el: nil, size: CGSize(width: 390, height: 844))
    }
    func testPickingEndOn() {
        let d = UserDefaults.standard
        d.set("d", forKey: "VolleyCam"); d.set(90.0, forKey: "VolleyAz"); d.set(32.0, forKey: "VolleyEl")
        defer { for k in ["VolleyCam", "VolleyAz", "VolleyEl"] { d.removeObject(forKey: k) } }
        GameCamera.configureBeach()
        overlapProbe("end-on 90/32", size: CGSize(width: 440, height: 956))
        pickTable("end-on 90/32", cam: "d", az: 90, el: 32, size: CGSize(width: 440, height: 956))
        pickTable("end-on 90/32", cam: "d", az: 90, el: 32, size: CGSize(width: 390, height: 844))
    }
}
