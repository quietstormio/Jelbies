//
//  VolleyScene.swift
//  The beach court as a visiting room (like the park's): a RoomDef applied under the white fade WITHOUT moving in, a camera that looks along the net line from a
//  little to the side and above (so the net reads as a band and the Jelbies show their faces three-quarters), the scenery built in code (soft sand, a lighter
//  court with lines, the net, a sea and a sky, a few props), and the ball (a beach ball with a soft shadow on the sand) rebuilt every frame as the "animating decor".
//

import simd
import Foundation

extension RoomCatalog {
    static let beach = RoomDef(
        id: .beach, title: "Beach", blurb: "A sandy court with a net and the sea behind.",
        theme: RoomTheme(tint: SIMD3(0.90, 0.80, 0.60), chromaScale: 0.7, lightnessShift: 0.03),
        couch: .init(centre: SIMD3(0, 0.45, -40), halfExtents: SIMD3(1.35, 0.45, 0.35), radius: 0.15), boxes: [],
        cylinders: [],
        lampTable: .init(centre: SIMD2(30, -40), radius: 1.0, height: 0.3), lamp: SIMD3(0, 1.5, -40),
        windows: RoomWindows(xs: [], halfW: 0, y0: 0, y1: 14, proceduralFrames: false),
        floor: .chevron, wall: .plain, rug: .rings, art: nil)
}

extension GameCamera {
    nonisolated(unsafe) static var beachOn = false
    /// A gentle sideways drift of the view toward the action (world x, a few centimetres; zero with Reduce Motion).
    nonisolated(unsafe) static var beachNudge: Float = 0
    /// RALLY FRAMING STUDY (off unless `-VolleyCam e` (closer) or `f` (-35) is given, simulator only): 0 = the serve framing (the court AND both serve spots), 1 = the court alone, which is closer.
    /// The glue calls `beachRallyStep` once per step; the weight eases over `beachRallySeconds` in and out. Never moves under Reduce Motion (the glue passes false). Weight 0 = exactly the serve pose.
    nonisolated(unsafe) static var beachRallyW: Float = 0
    static let beachRallySeconds: Float = 0.6
    static var beachRallyOn: Bool { beachStudy == "e" || beachStudy == "f" }
    static func beachRallyStep(inPlay: Bool, dt: Float) {
        guard beachRallyOn else { return }
        let d = dt / beachRallySeconds
        beachRallyW = inPlay ? min(1, beachRallyW + d) : max(0, beachRallyW - d)
    }
    static let beachAzimuth: Float = 13 * .pi / 180, beachElevation: Float = 16 * .pi / 180

    /// THE SWITCH (one line): the portrait view the game ships. "b1" = azimuth -35 (the court runs across the screen), "d" = the closer view (azimuth about -60, the court runs up the screen).
    static let beachDefaultView = "d"
    /// Simulator-only comparison aid: `-VolleyCam a|b1|b2|c|d` (never read on a device, which always uses `beachDefaultView`); `-VolleyAz` / `-VolleyEl` (degrees) retune "d".
    static var beachStudy: String {
        #if targetEnvironment(simulator)
        return VolleyDev.string(forKey: "VolleyCam") ?? beachDefaultView
        #else
        return beachDefaultView
        #endif
    }
    /// The closer view's angles (radians): phone and tablet portrait.
    static func beachCloserAngles(aspect: Float) -> (az: Float, el: Float) {
        let d = Float.pi / 180
        var az: Float = (aspect > 0.6 ? -58 : -66) * d, el: Float = (aspect > 0.6 ? 22 : 23) * d
        #if targetEnvironment(simulator)
        if UserDefaults.standard.object(forKey: "VolleyAz") != nil { az = -abs(Float(UserDefaults.standard.double(forKey: "VolleyAz"))) * d }          // (give the magnitude: a leading "-" would read as another launch flag)
        if UserDefaults.standard.object(forKey: "VolleyEl") != nil { el = Float(UserDefaults.standard.double(forKey: "VolleyEl")) * d }
        #endif
        return (az, el)
    }

    /// True for a portrait phone / tablet: the diagonal view from the player's side. A phone or tablet held sideways keeps the side-on view (the two blend across aspect 1.0 ... 1.2, like every other pose).
    static func beachDiagonal(aspect: Float) -> Bool { portraitAmount(aspect) > 0.5 }

    /// The portrait (diagonal) view's own angles for this window shape: the chosen view, then turned toward the court's end for very narrow windows (a Slide Over column), where
    /// the court's length would otherwise need an eye so far back that the sky and the far court pass the far plane.
    static func beachDiagAngles(aspect: Float) -> (az: Float, el: Float) {
        let d = Float.pi / 180
        var a: (az: Float, el: Float)
        switch beachStudy {
        case "a": a = (13 * d, 16 * d)
        case "b2": a = (-45 * d, 22 * d)
        case "c": a = (-65 * d, 25 * d)
        case "d", "dpad", "e": a = beachCloserAngles(aspect: aspect)
        default: a = (-35 * d, 22 * d)
        }
        let narrow = min(max((0.46 - aspect) / (0.46 - 0.28), 0), 1)
        a.az += (-80 * d - a.az) * narrow * narrow * (3 - 2 * narrow)
        return a
    }
    /// The camera's azimuth / elevation (radians), blended between the side view and the diagonal one with the shape of the window. Azimuth 0 = the eye straight out on +z (side-on to the net), NEGATIVE = the eye moved toward -x, the player's team side.
    static func beachAngles(aspect: Float) -> (az: Float, el: Float) {
        let p = portraitAmount(aspect)
        if p <= 0.0001 { return (beachAzimuth, beachElevation) }
        let a = beachDiagAngles(aspect: aspect)
        return (beachAzimuth + (a.az - beachAzimuth) * p, beachElevation + (a.el - beachElevation) * p)
    }
    /// READ-ONLY for other files: the camera azimuth in use for the current screen shape, in radians; 0 when not on the beach.
    /// Convention: the eye sits at target + (sin az, ., cos az) * distance, so 0 = looking straight along -z (the net seen side-on, the player's team at screen left),
    /// negative = the eye is toward -x (the player's own side) and looks toward +x / -z (the net crosses the middle, the player's team is nearest).
    static var beachViewAzimuth: Float { beachOn ? beachAngles(aspect: aspect).az : 0 }
    /// READ-ONLY: the camera elevation (radians) in use, pi / 2 when not on the beach (the stick / aim mapping then keeps its plain rotation).
    static var beachViewElevation: Float { beachOn ? beachAngles(aspect: aspect).el : .pi / 2 }

    /// Fits the court (its corners, the players' heads and the ball's highest points) into the screen band [yBottom, yTop] (NDC, up positive) at the width `xHalf`: the camera
    /// direction is given, the distance is the smallest that fits and the target is moved so the fitted block's bottom sits on `yBottom` and it is centred sideways.
    static func fitPose(aspect: Float, az: Float, el: Float, xHalf: Float, yBottom: Float, yTop: Float, courtOnly: Bool = false, pan: Float = 0) -> (eye: SIMD3<Float>, target: SIMD3<Float>) {
        let th = tanf(fovY / 2)
        let dir = SIMD3<Float>(sinf(az) * cosf(el), sinf(el), cosf(az) * cosf(el))
        let f = -dir
        let right = simd_normalize(simd_cross(f, SIMD3(0, 1, 0)))
        let upv = simd_cross(right, f)
        var pts: [SIMD3<Float>] = []
        for sx: Float in [-1, 1] { for sz: Float in [-1, 1] {
            pts.append(SIMD3(sx * 3.4, 0, sz * 1.9)); pts.append(SIMD3(sx * 3.3, 1.9, sz * 1.5)); pts.append(SIMD3(sx * 2.7, 3.8, sz * 0.3)); pts.append(SIMD3(0, 5.2, sz * 0.3)); if !courtOnly { pts.append(SIMD3(sx * 4.2, 0, sz * 0.4)); pts.append(SIMD3(sx * 4.2, 0, sz * 1.2)) }          // (the last two: the server behind his base line (x 3.2, up to 3.4) with the ring round his feet, at any depth, so it never meets the edge)
        } }
        func box(_ dist: Float, _ t: SIMD3<Float>) -> (x0: Float, x1: Float, y0: Float, y1: Float) {
            let eye = t + dir * dist
            var b = (x0: Float.infinity, x1: -Float.infinity, y0: Float.infinity, y1: -Float.infinity)
            for p in pts {
                let v = p - eye, z = simd_dot(v, f)
                let x = simd_dot(v, right) / (z * th * aspect), y = simd_dot(v, upv) / (z * th)
                b = (min(b.x0, x), max(b.x1, x), min(b.y0, y), max(b.y1, y))
            }
            return b
        }
        var t = SIMD3<Float>(0, 1, 0)
        var lo: Float = 6, hi: Float = 60
        for _ in 0..<24 {
            let mid = (lo + hi) / 2
            let b = box(mid, t)
            if b.x1 - b.x0 <= 2 * xHalf && b.y1 - b.y0 <= yTop - yBottom { hi = mid } else { lo = mid }
        }
        let dist = hi
        for _ in 0..<8 {
            let b = box(dist, t)
            let dx = (b.x0 + b.x1) / 2, dy = b.y0 - yBottom
            t += right * (dx * dist * th * aspect) + upv * (dy * dist * th)
        }
        t -= right * (pan * dist * th * aspect)          // (pan > 0 slides the picture to the right by that much of the half width)
        return (t + dir * dist, t)
    }

    /// The pose depends on the window shape only (the nudge is added after), so it is worked out once per aspect: `camera()` and `screenPoint()` ask for it many times a frame.
    nonisolated(unsafe) static var beachPoseCache: (aspect: Float, study: String, eye: SIMD3<Float>, target: SIMD3<Float>)? = nil
    nonisolated(unsafe) static var beachRallyCache: (aspect: Float, study: String, eye: SIMD3<Float>, target: SIMD3<Float>)? = nil
    /// The study's rally pose (the court only), blended in by the weight; the serve pose is returned unchanged at weight 0.
    static func beachWithRally(aspect: Float, eye: SIMD3<Float>, target: SIMD3<Float>) -> (eye: SIMD3<Float>, target: SIMD3<Float>) {
        guard beachRallyOn, beachRallyW > 0.0001, portraitAmount(aspect) > 0.9999 else { return (eye, target) }
        if beachRallyCache == nil || beachRallyCache!.aspect != aspect || beachRallyCache!.study != beachStudy {
            let a = beachDiagAngles(aspect: aspect), tablet = aspect > 0.6
            let f = fitPose(aspect: aspect, az: a.az, el: a.el, xHalf: tablet ? 0.95 : 0.90, yBottom: tablet ? -0.84 : -0.58, yTop: 0.70, courtOnly: true)
            beachRallyCache = (aspect, beachStudy, f.eye, f.target)
        }
        let c = beachRallyCache!, w = beachRallyW * beachRallyW * (3 - 2 * beachRallyW)
        return (eye + (c.eye - eye) * w, target + (c.target - target) * w)
    }

    /// How much closer the phone portrait default sits (1.08 = the Jelmiko about 8 percent taller; more would clip the server's ring, the width is already full). Simulator-only study: `-VolleyZoom <factor>`.
    static var phoneZoom: Float {
        #if targetEnvironment(simulator)
        if UserDefaults.standard.object(forKey: "VolleyZoom") != nil { return Float(UserDefaults.standard.double(forKey: "VolleyZoom")) }
        #endif
        return 1.08
    }
    /// The phone zoom's sideways slide (NDC, positive = picture moves right) that keeps the server's ring clear of the left edge. Simulator-only study: `-VolleyPan <ndc>`.
    static var phonePan: Float {
        #if targetEnvironment(simulator)
        if UserDefaults.standard.object(forKey: "VolleyPan") != nil { return Float(UserDefaults.standard.double(forKey: "VolleyPan")) }
        #endif
        return 0.08
    }
    // MARK: the serve frame (2026-12-18: the server, his ring and his tossed ball stay inside the picture)

    /// The highest the serve toss goes (a hat raises it) and the margin the server keeps from the side edges, as a share of the width (the ask is at least 0.04; this leaves a tenth of a percent over, so the pan, and the far court corner it costs, are as small as the ask allows).
    static let serveApex: Float = 3.8, serveMargin: Float = 0.041, serveRingR: Float = 0.78
    /// How far off the middle line a COMPUTER server stands (his wish is z 0, VolleySim): the static Reduce Motion fit holds him at this depth, the human server at any depth up to `zLimit`.
    static let rivalServeZ: Float = 0.3
    /// How far out a server's body really is: his wish is at most `standLimit`, and the soft body drifts about 0.25 past it (measured: x -4.10 with serveX 3.65).
    static var serveReachX: Float { VolleyTuning.standLimit + 0.3 }
    /// Everything about a server that must stay on the screen: his body (+-0.55 wide, a hat's height), the selection ring round his feet and the tossed ball at its highest.
    static func beachServerPoints(x: Float, z: Float) -> [SIMD3<Float>] {
        var pts = beachBodyPoints(x: x, z: z, ring: x < 0)          // (the control ring `controlMark` draws is round the player's own Jelmiko only (x < 0))
        let r = VolleyTuning.ballR
        for dx: Float in [-r, r] { for y: Float in [serveApex - r, serveApex + r] { pts.append(SIMD3(x + dx, y, z)) } }
        return pts
    }
    /// One body that must stay on the screen: +-0.55 wide, a hat's height, and (the player's own) the selection ring round his feet (outer radius 0.74 plus its 0.04 pulse).
    static func beachBodyPoints(x: Float, z: Float, ring: Bool) -> [SIMD3<Float>] {
        var pts: [SIMD3<Float>] = []
        if ring { for k in 0..<12 { let a = Float(k) * .pi / 6; pts.append(SIMD3(x + serveRingR * sinf(a), 0.045, z + serveRingR * cosf(a))) } }
        for dx: Float in [-0.55, 0.55] { for dz: Float in [-0.55, 0.55] { for y: Float in [0, 1.95] { pts.append(SIMD3(x + dx, y, z + dz)) } } }
        return pts
    }
    /// The serve pan now: how far the camera has slid sideways (world units, along its own sideways axis; positive = the picture moves right), driven every frame by `GameCare+Volley`; 0 in a rally and under Reduce Motion (which has its own static fit).
    nonisolated(unsafe) static var beachServePan: Float = 0
    /// The same for the vertical: how far the camera has slid down its own up axis (world units; positive = the picture moves up), for a server whose ring would otherwise sink past the bottom edge (a tablet held upright, the server in the front of the court).
    nonisolated(unsafe) static var beachServeLift: Float = 0
    /// The camera's sideways axis for a pose.
    private static func beachRight(eye: SIMD3<Float>, target: SIMD3<Float>) -> SIMD3<Float> { simd_normalize(simd_cross(simd_normalize(target - eye), SIMD3(0, 1, 0))) }
    /// A body that must stay inside the picture besides the server's: where it stands and whether it wears the control ring.
    typealias BodySpot = (x: Float, z: Float, ring: Bool)
    /// The slide (world units, positive = picture right) that puts the server at (x, z) `serveMargin` of the width inside both side edges, together with every body in `keep` (the player's own pair during the rival's serve); 0 when all are inside already. Judged on the pose WITHOUT the slide.
    /// A sideways slide does not change depth, so each point's shift is exact: pan / (depth times tan(fov / 2) times the aspect) in NDC. Every point gives one allowed range of slides; the nearest slide to 0 inside the common range wins, and when no slide holds them all (never on a real court) the middle of the gap.
    static func beachServePanTarget(aspect: Float, x: Float, z: Float, keep: [BodySpot] = []) -> Float {
        let b = beachPoseBase(aspect: aspect)
        let f = simd_normalize(b.target - b.eye), right = beachRight(eye: b.eye, target: b.target)
        let th = tanf(fovY / 2)
        var lo = -Float.infinity, hi = Float.infinity
        var pts = beachServerPoints(x: x, z: z)
        for k in keep { pts += beachBodyPoints(x: k.x, z: k.z, ring: k.ring) }
        for p in pts {
            let v = p - b.eye, d = simd_dot(v, f)
            guard d > 0.1 else { continue }
            let nx = simd_dot(v, right) / (d * th * aspect), k = 1 / (d * th * aspect)
            lo = max(lo, (-1 + 2 * serveMargin - nx) / k); hi = min(hi, (1 - 2 * serveMargin - nx) / k)
        }
        guard lo.isFinite, hi.isFinite else { return 0 }
        let pan = lo <= hi ? min(max(0, lo), hi) : (lo + hi) / 2
        return max(-1.6, min(1.6, pan))
    }
    /// Reduce Motion: the one fixed slide for a serve (a cut in and a cut out, no easing and no tracking): the one that holds the server at his furthest spot on his side, and for the rival's serve the player's pair at theirs, whatever the server's own spot.
    static func beachServePanFixed(aspect: Float, playerServes: Bool) -> Float {
        let reach = serveReachX, zl = VolleyTuning.zLimit
        if playerServes { return max(beachServePanTarget(aspect: aspect, x: -reach, z: -zl), beachServePanTarget(aspect: aspect, x: -reach, z: zl)) }
        let back = VolleyTuning.halfCourt + 0.2
        return beachServePanTarget(aspect: aspect, x: reach, z: rivalServeZ, keep: [(-back, -zl, true), (-back, zl, true)])
    }
    /// The lift (world units, positive = picture up) that puts the server at (x, z) `serveMargin` of the width above the bottom edge; 0 when he is already inside. Judged on the pose without the slide.
    static func beachServeLiftTarget(aspect: Float, x: Float, z: Float) -> Float {
        let b = beachPoseBase(aspect: aspect)
        let f = simd_normalize(b.target - b.eye), right = beachRight(eye: b.eye, target: b.target), upv = simd_cross(right, f)
        let th = tanf(fovY / 2)
        var worst: Float = 0
        for p in beachServerPoints(x: x, z: z) {
            let v = p - b.eye, d = simd_dot(v, f)
            guard d > 0.1 else { continue }
            let ny = simd_dot(v, upv) / (d * th)
            let need = (-1 + 2 * serveMargin * aspect) - ny          // (NDC the point must rise by)
            if need > 0 { worst = max(worst, need * d * th) }
        }
        return min(1.6, worst)
    }
    static func beachServeLiftWant(sim s: VolleySim, aspect: Float, still: Bool = false) -> Float {
        guard s.lastHit < 0, s.phase == .intro || s.phase == .serveWait || s.phase == .rally, s.players.indices.contains(s.servingPlayer) else { return 0 }
        let sp = s.players[s.servingPlayer]
        if still {          // (Reduce Motion: the fixed one for his side, his furthest spots)
            let zl = VolleyTuning.zLimit, x = sp.team == 0 ? -serveReachX : serveReachX
            return sp.team == 0 ? max(beachServeLiftTarget(aspect: aspect, x: x, z: -zl), beachServeLiftTarget(aspect: aspect, x: x, z: zl)) : beachServeLiftTarget(aspect: aspect, x: x, z: rivalServeZ)
        }
        return beachServeLiftTarget(aspect: aspect, x: sp.x, z: sp.z)
    }
    /// The pan the camera should be heading for right now: toward the server while the serve is not yet struck (nothing is struck in the intro, the serve wait and the tossed ball's flight until a body touches it), 0 otherwise.
    /// During the rival's serve it also keeps the player's own two Jelmiko inside. `still` (Reduce Motion): the fixed slide, which the caller applies as a cut.
    static func beachServePanWant(sim s: VolleySim, aspect: Float, still: Bool = false) -> Float {
        guard s.lastHit < 0, s.phase == .intro || s.phase == .serveWait || s.phase == .rally, s.players.indices.contains(s.servingPlayer) else { return 0 }
        let sp = s.players[s.servingPlayer]
        if still { return beachServePanFixed(aspect: aspect, playerServes: sp.team == 0) }
        let keep: [BodySpot] = sp.team == 0 ? [] : s.players.indices.filter { s.players[$0].team == 0 }.map { (s.players[$0].x, s.players[$0].z, $0 == s.controlled) }
        return beachServePanTarget(aspect: aspect, x: sp.x, z: sp.z, keep: keep)
    }
    /// One frame of the pan's (or lift's) motion toward its want: a critically damped spring, so it starts and ends with no speed (no lurch at the strike): in over about two thirds of a second, out over about half a second (the
    /// served ball needs longer than that to reach the net). Exactly 0 again at the end, so the rally picture is the approved one.
    static func beachServePanSpring(_ pan: inout Float, vel: inout Float, want: Float, dt: Float) {
        let w: Float = want == 0 ? serveOutRate : serveInRate
        let h = min(dt, 1 / 30)
        vel += (w * w * (want - pan) - 2 * w * vel) * h
        pan += vel * h
        if want == 0, abs(pan) < 0.0005, abs(vel) < 0.01 { pan = 0; vel = 0 }
    }
    /// The far back corners of the court on the side x (+-3.0, z +-1.9): the smaller of their side margins (fractions of the width; negative = cut off).
    static func beachCornerMargin(aspect: Float, x: Float) -> Float {
        let cam = camera(aspect: aspect)
        var m: Float = 9
        for z: Float in [-1.9, 1.9] { let c = cam.viewProj * SIMD4<Float>(x, 0, z, 1); m = min(m, (c.x / c.w + 1) / 2, (1 - c.x / c.w) / 2) }
        return m
    }
    /// What `GameCare+Volley` does with the want every frame: the spring, or under Reduce Motion a CUT (the value is the want in that very frame, in and out, no slide; the system's own advice is a cut or a fade).
    static func beachServeApply(_ v: inout Float, vel: inout Float, want: Float, dt: Float, cut: Bool) {
        if cut { v = want; vel = 0 } else { beachServePanSpring(&v, vel: &vel, want: want, dt: dt) }
    }
    static let serveInRate: Float = 7, serveOutRate: Float = 10
    /// Margins (fractions of the width, left and right) of a set of body spots through the camera as it is now.
    static func beachSideMargins(_ spots: [BodySpot], aspect: Float) -> (left: Float, right: Float) {
        let cam = camera(aspect: aspect)
        var m: (left: Float, right: Float) = (9, 9)
        for q in spots { for p in beachBodyPoints(x: q.x, z: q.z, ring: q.ring) {
            let c = cam.viewProj * SIMD4<Float>(p.x, p.y, p.z, 1)
            m.left = min(m.left, (c.x / c.w + 1) / 2); m.right = min(m.right, (1 - c.x / c.w) / 2)
        } }
        return m
    }
    /// The pose with the serve pan applied (the camera slides along its own sideways axis; eye and target together, so the angles stay exactly as they are).
    static func beachPose(aspect: Float) -> (eye: SIMD3<Float>, target: SIMD3<Float>) {
        let b = beachPoseBase(aspect: aspect)
        let pan = beachServePan, lift = beachServeLift
        guard pan != 0 || lift != 0, beachOn else { return b }
        let r = beachRight(eye: b.eye, target: b.target), f = simd_normalize(b.target - b.eye)
        let s = r * pan + simd_cross(r, f) * lift
        return (b.eye - s, b.target - s)
    }
    /// The pose cache's key. (Reduce Motion has the same rally picture as everyone: its serve frame is a cut to the fixed slide, not a different pose.)
    static var beachPoseKey: String { beachStudy }

    /// Eye / target for the court: the whole court (and the sky the ball climbs into) fits the width of a portrait phone, the height of a landscape one, and the two blend across the 1.0 ... 1.2 band.
    static func beachPoseBase(aspect: Float) -> (eye: SIMD3<Float>, target: SIMD3<Float>) {
        let shift = SIMD3<Float>(beachNudge, 0, 0)
        let key = beachPoseKey
        if let c = beachPoseCache, c.aspect == aspect, c.study == key { let r = beachWithRally(aspect: aspect, eye: c.eye, target: c.target); return (r.eye + shift, r.target + shift) }
        let p = portraitAmount(aspect)
        var eye = SIMD3<Float>.zero, target = SIMD3<Float>.zero
        if p > 0.0001 {
            let a = beachDiagAngles(aspect: aspect), tablet = aspect > 0.6
            // a tablet's controls leave the bottom free, so its block may sit lower and wider (the iPad fills the display)
            let z: Float = tablet ? 1 : phoneZoom, cy: Float = 0.06          // (phone: the same block scaled about a point near its middle, so the angle and the framing centre stay)
            let f = fitPose(aspect: aspect, az: a.az, el: a.el, xHalf: (tablet ? 0.95 : 0.90) * z, yBottom: tablet ? -0.84 : cy - (cy + 0.58) * z, yTop: tablet ? 0.70 : cy + (0.70 - cy) * z, pan: tablet ? 0 : phonePan)
            eye = f.eye; target = f.target
        }
        if p < 0.9999 {
            let th = tanf(fovY / 2)
            let needW: Float = 9.0 + 1.6 * GameCamera.landscapeBlend(aspect, from: 0.6, to: 0.7), needH: Float = 5.6 + 2.8 * (1 - p)          // (7.4 wide in a portrait phone too, 9.0 from a tablet's 3:4 up, where the left rail and the dive reach need it)
            let distW = needW / (2 * th * max(aspect, 0.2)), distH = needH / (2 * th)
            let dist = max(distW, distH)
            let visH = 2 * dist * th
            let g: Float = 0.68 - 0.06 * p          // where the sand's front edge sits on the screen (0 top ... 1 bottom)
            let tyLand = (g - 0.5) * visH * 0.97 - 0.1
            let ty = tyLand + (0.55 - tyLand) * p          // portrait: the court sits in the middle band, the sky above and the controls below stay clear
            let t = SIMD3<Float>(0, ty, 0)
            let dir = SIMD3<Float>(sinf(beachAzimuth) * cosf(beachElevation), sinf(beachElevation), cosf(beachAzimuth) * cosf(beachElevation))
            let sideEye = t + dir * dist
            if p <= 0.0001 { eye = sideEye; target = t } else { eye = sideEye + (eye - sideEye) * p; target = t + (target - t) * p }
        }
        beachPoseCache = (aspect, key, eye, target)
        let r = beachWithRally(aspect: aspect, eye: eye, target: target)
        return (r.eye + shift, r.target + shift)
    }

    static func configureBeach() {
        beachRallyW = 0; beachServePan = 0; beachServeLift = 0
        roamFloor = nil; RoomLayout.setFront(z: RoomLayout.maxZ)
        roomWideScale = 1; roomWideLift = 0
        walkMaxZ = 4.5; arenaCenter = SIMD2(0, 0); arenaRadius = 80
        beachOn = true
    }
    static func endBeach(count: Int) {
        beachOn = false
        configureRoom(count: count)
    }
}

enum BeachScenery {
    typealias PP = RoomMeshBuilder.ProfilePoint
    typealias V3 = SIMD3<Float>
    static func c(_ r: Float, _ g: Float, _ b: Float) -> V3 { ParkShapes.srgb(r, g, b) }
    static func sstep(_ a: Float, _ b: Float, _ x: Float) -> Float { let t = min(1, max(0, (x - a) / (b - a))); return t * t * (3 - 2 * t) }
    static func mix(_ a: V3, _ b: V3, _ t: Float) -> V3 { simd_mix(a, b, V3(repeating: t)) }
    static func vn(_ x: Float, _ z: Float, _ s: Float = 0) -> Float { ParkScenery.vnoise(x, z, s) }

    /// The waterline's z at x (gently wavy; the sand and the sea both follow it).
    static func shoreZ(_ x: Float) -> Float { -9.4 + 0.42 * sinf(x * 0.33 + 0.8) + 0.2 * sinf(x * 0.91 + 2.1) }

    // the court
    /// The game's time of day, read once when the beach is built (the room is static): night 0...1 and the warm dusk / dawn 0...1, both continuous, so evening and morning blend and never switch.
    nonisolated(unsafe) static var nightN: Float = 0
    nonisolated(unsafe) static var warmN: Float = 0
    /// The closer portrait view looks along the beach, so its sand ends in a small cove (sea beyond the far end) and the props are placed by where they land on the screen. Set per build.
    nonisolated(unsafe) static var cove = false
    /// The cove's far end. On the near side (z > 0) it opens out to x ~ 11.4 so the sand runs past the frame of a phone / tablet turned sideways (the side view's near corners reach x ~ 7 at z ~ 4): no sea or foam in a bottom corner.
    static func endX(_ z: Float) -> Float { 9.0 - 0.57 * min(z, 0) + 0.4 * sinf(z * 0.7 + 1.0) + 2.4 * sstep(0, 3, z) }
    /// Every lit colour of the scene toned for the hour: cooler and darker at night (the room's key light is already blue), a little rosy and dimmer at dusk / dawn.
    static func tone(_ col: V3) -> V3 {
        var o = mix(col, col * V3(0.56, 0.64, 0.95), nightN)
        o = mix(o, o * V3(1.0, 0.95, 0.94) * 0.97, warmN)          // (dusk / dawn: a light warm cast only; sand stays sand-coloured)
        return o
    }
    /// The court keeps a warm tint at night (a touch more orange, so the blue light leaves it clearly warm sand against the cooler beach).
    static var courtColor: V3 { mix(ParkShapes.srgb(0.93, 0.76, 0.51), ParkShapes.srgb(1.0, 0.84, 0.64), nightN) }
    static let courtHX: Float = 3.4, courtHZ: Float = 1.9

    /// The sand's colour at (x, z): dry sand with broad sunlit dunes and warmer hollows, faint ripple lines, fine grain, and a soft wet band darkening toward the waterline.
    static func sandColor(_ x: Float, _ z: Float) -> V3 {
        var col = c(0.91, 0.75, 0.49)
        col = mix(col, c(0.98, 0.86, 0.62), 0.75 * sstep(0.42, 0.75, vn(x * 0.12, z * 0.14, 4)))
        col = mix(col, c(0.82, 0.62, 0.38), 0.7 * sstep(0.45, 0.8, vn(x * 0.10, z * 0.11, 9)))
        col *= 1 - 0.05 * sstep(0.6, 0.9, vn(x * 0.35, z * 0.4, 17))
        col *= 1 - 0.07 * sstep(0, 7, z)
        let rip = 0.5 + 0.5 * sinf(z * 2.3 + 3.0 * vn(x * 0.17, z * 0.27, 2) + x * 0.12)
        col *= 1 + 0.045 * (2 * rip - 1) * sstep(1.5, 4, z - shoreZ(x))
        col *= 1 + 0.035 * (2 * vn(x * 0.5, z * 0.5, 7) - 1)
        let dist = cove ? min(z - shoreZ(x), endX(z) - x) : z - shoreZ(x)
        col = mix(col, c(0.74, 0.60, 0.40), 0.85 * (1 - sstep(0.0, 2.8, dist)))
        col = mix(col, c(0.64, 0.52, 0.36), 0.5 * (1 - sstep(0.0, 0.6, dist)))
        if nightN > 0.001 {          // moonlit sand: a cool blue-beige that keeps the same light / dark patches
            let lum = (col.x + col.y + col.z) / (0.91 + 0.75 + 0.49)
            col = mix(col, c(0.84, 0.78, 0.66) * lum, nightN)
        }
        return col
    }

    /// The backdrop is a ring around the court (radius `ringR`): it does not depend on which way the screen is held (the scene is built once and the phone can be turned), the haze
    /// fades the sea into the sky's horizon colour over the last stretch so the join is a soft gradient, and no point of it is further than ~56 u from either camera (far plane 60).
    static let ringR: Float = 26
    static let haze = ParkShapes.srgb(0.90, 0.95, 0.97), deepSea = ParkShapes.srgb(0.13, 0.48, 0.70)
    static func hazeAmount(_ x: Float, _ z: Float) -> Float { 0.82 * sstep(11, ringR, hypotf(x, z)) }

    /// The sea's colour: pale shallows at the waterline, then turquoise, mid blue, deep; hazed with depth.
    static func seaColor(_ x: Float, _ z: Float) -> V3 {
        var o = max(0, shoreZ(x) - z)
        if cove { o = max(o, x - endX(z)) }
        var col = c(0.52, 0.87, 0.82)
        col = mix(col, c(0.27, 0.76, 0.80), sstep(0.5, 2.2, o))
        col = mix(col, c(0.17, 0.60, 0.77), sstep(2.2, 6.5, o))
        col = mix(col, deepSea, sstep(6.5, 13, o))
        col *= 1 + 0.04 * (2 * vn(x * 0.35, z * 0.5, 13) - 1)
        col = mix(col, c(0.88, 0.80, 0.62), 0.3 * (1 - sstep(0, 0.7, o)))          // sand showing through the shallows
        var day = mix(col, haze, hazeAmount(x, z))
        day = mix(day, day * V3(1.03, 0.92, 0.92) * 0.95, warmN)
        if nightN < 0.001 { return day }
        // night: deep navy, a touch lighter in the shallows, fading into the sky's own horizon colour
        var nt = mix(c(0.075, 0.16, 0.30), c(0.025, 0.065, 0.18), sstep(0.6, 8, o))
        nt = mix(nt, c(0.07, 0.10, 0.26), hazeAmount(x, z))
        return mix(day, nt, nightN)
    }
    static func seaFar(_ r: Float) -> V3 {
        let day = mix(deepSea, haze, hazeAmount(r, 0))
        return mix(mix(day, day * V3(1.03, 0.92, 0.92) * 0.95, warmN), mix(c(0.025, 0.065, 0.18), c(0.07, 0.10, 0.26), hazeAmount(r, 0)), nightN)
    }

    static func axis(_ pre: [Float], _ lo: Float, _ hi: Float, _ step: Float, _ post: [Float]) -> [Float] {
        var out = pre; var v = lo
        while v < hi - 0.001 { out.append(v); v += step }
        out.append(hi); return out + post
    }

    static func build(theme: RoomTheme) -> RoomMesh {
        let bl = DayClock.shared.blend
        nightN = Float(bl.night); warmN = Float(bl.evening + bl.morning)
        cove = GameCamera.beachDiagonal(aspect: GameCamera.aspect) && (GameCamera.beachStudy == "d" || GameCamera.beachStudy == "dpad" || GameCamera.beachStudy == "e")
        let b = RoomMeshBuilder()
        var rng = ParkRandom(0xBEAC)
        let up = V3(0, 1, 0)

        // ---- backdrop: a sky cylinder around the court, starting below the sea (no gap for the clear colour), and a far sea disc under everything out to its foot ----
        func rotY(_ first: Int, _ ctr: V3, _ th: Float) { rotYB(b, first, ctr, th) }
        func W(_ deg: Float, _ r: Float, _ y: Float = 0) -> V3 { let a = deg * .pi / 180; return V3(r * sinf(a), y, -r * cosf(a)) }          // (a spot at bearing `deg` from straight out to sea toward +x, radius r)
        let R = ringR * max(0.55, min(1, (GameCamera.aspect - 0.2) / 0.26)), nSeg = 48          // (a narrow window puts the eye further back: a smaller ring keeps the sky inside the far plane; every phone is 0.46 or wider and keeps the full ring)
        func skyAt(_ y: Float) -> V3 {
            let mid = c(0.50, 0.74, 0.94), top = c(0.20, 0.46, 0.86)
            return mix(mix(haze, mid, sstep(0.0, 9, y)), top, sstep(6, 40, y))
        }
        func gain(_ y: Float) -> Float { 1.25 + 0.625 * sstep(0, 14, y) }          // (the glow pane is drawn at albedo x 1.25 ... 1.875 by height up to y 14, like the park's)
        b.material = .glow
        let skyYs: [Float] = [-4, 0, 1.5, 4, 8, 14, 24, 44]
        for i in 0..<nSeg {
            let a0 = Float(i) / Float(nSeg) * 2 * .pi, a1 = Float(i + 1) / Float(nSeg) * 2 * .pi
            // Each wall segment faces INWARD (toward the court). It used to carry the fixed normal (0, 0, 1), and `RoomMeshBuilder.triangle` winds a face to agree with its normal: the whole
            // +z half of the ring (angles 0 ... 180) then faced outward and was culled from inside, which left black wherever an end-on / steep view looked toward +z (and is why that half had
            // to be left out for a wide eye). With inward faces the ring is whole, and an eye outside it simply sees the back of its near wall, which is culled.
            let inward = V3(-cosf((a0 + a1) / 2), 0, -sinf((a0 + a1) / 2))
            for k in 0..<(skyYs.count - 1) {
                let y0 = skyYs[k], y1 = skyYs[k + 1]
                let c0 = skyAt(max(0, y0)) / gain(y0), c1 = skyAt(y1) / gain(y1)
                b.flatQuad(V3(R * cosf(a0), y0, R * sinf(a0)), V3(R * cosf(a1), y0, R * sinf(a1)), V3(R * cosf(a1), y1, R * sinf(a1)), V3(R * cosf(a0), y1, R * sinf(a0)), normal: inward, colors: [c0, c0, c1, c1])
            }
        }
        b.material = .plain
        let seaFirst = b.mesh.vertices.count
        let radii: [Float] = [0, 8, 13, 18, 22, R]
        for i in 0..<nSeg {
            let a0 = Float(i) / Float(nSeg) * 2 * .pi, a1 = Float(i + 1) / Float(nSeg) * 2 * .pi
            for k in 0..<(radii.count - 1) {
                let r0 = radii[k], r1 = radii[k + 1]
                let c0 = seaFar(r0), c1 = seaFar(r1)
                b.flatQuad(V3(r1 * cosf(a0), -0.03, r1 * sinf(a0)), V3(r1 * cosf(a1), -0.03, r1 * sinf(a1)), V3(r0 * cosf(a1), -0.03, r0 * sinf(a1)), V3(r0 * cosf(a0), -0.03, r0 * sinf(a0)), normal: up, colors: [c1, c1, c0, c0])
            }
        }
        // ---- the near sea: a grid with colour bands from the pale shallows to the deep, following the wavy waterline ----
        let sxs = axis([-160, -60, -30], -20, 26, 1.0, [40, 80, 160])
        let szs = axis([-27, -22, -18, -15.5], -13.5, -7.6, 0.5, []) + (cove ? axis([], -6.6, 9.0, 1.0, []) : [])
        var sid: [[UInt32]] = []
        for z in szs { sid.append(sxs.map { x in b.vertex(V3(x, 0, z), up, color: seaColor(x, z)) }) }
        for j in 0..<(szs.count - 1) { for i in 0..<(sxs.count - 1) { b.quad(sid[j][i], sid[j][i + 1], sid[j + 1][i + 1], sid[j + 1][i]) } }
        // long pale glints on the water
        func glint(_ cx: Float, _ cz: Float, _ len: Float, _ wid: Float) {
            let base = seaColor(cx, cz), hi = mix(base, mix(c(0.93, 0.99, 0.98), c(0.55, 0.68, 0.95), nightN), (0.42 - 0.2 * nightN) * (1 - hazeAmount(cx, cz)))
            let l = b.vertex(V3(cx - len, 0.004, cz), up, color: base), r = b.vertex(V3(cx + len, 0.004, cz), up, color: base)
            let m0 = b.vertex(V3(cx - len * 0.35, 0.004, cz - wid), up, color: hi), m1 = b.vertex(V3(cx + len * 0.35, 0.004, cz - wid), up, color: hi)
            let n0 = b.vertex(V3(cx - len * 0.35, 0.004, cz + wid), up, color: hi), n1 = b.vertex(V3(cx + len * 0.35, 0.004, cz + wid), up, color: hi)
            b.quad(l, m0, m1, r); b.quad(l, r, n1, n0)
        }
        for k in 0..<18 {
            let x = -14 + Float(k) * 2.1 + rng.unit() * 1.4, o = 3.0 + rng.unit() * 13
            glint(x, shoreZ(x) - o, 0.9 + rng.unit() * 1.6, 0.05 + 0.04 * rng.unit())
        }
        // a glitter path toward the low sun / moon: a column of long glints that thin out with distance (a sun path by day, a moon path at night)
        for k in 0..<9 {
            let t = Float(k) / 8, r = 12.5 + 9.5 * t, a = (36 + 2.2 * sinf(Float(k) * 2.3)) * .pi / 180
            let x = r * sinf(a), z = -r * cosf(a)
            let base = seaColor(x, z), hi = mix(base, mix(c(0.96, 0.99, 0.97), c(0.70, 0.82, 1.0), nightN), (0.55 + 0.2 * nightN) * (1 - hazeAmount(x, z)))
            let len: Float = (1.5 - 0.7 * t) * (1 + 0.6 * nightN), wid: Float = (0.07 - 0.03 * t) * (1 + 0.8 * nightN)
            let l = b.vertex(V3(x - len, 0.005, z), up, color: base), rr = b.vertex(V3(x + len, 0.005, z), up, color: base)
            let m0 = b.vertex(V3(x - len * 0.3, 0.005, z - wid), up, color: hi), m1 = b.vertex(V3(x + len * 0.3, 0.005, z - wid), up, color: hi)
            let n0 = b.vertex(V3(x - len * 0.3, 0.005, z + wid), up, color: hi), n1 = b.vertex(V3(x + len * 0.3, 0.005, z + wid), up, color: hi)
            b.quad(l, m0, m1, rr); b.quad(l, rr, n1, n0)
        }
        // foam: three soft lines along the waterline (the last two broken into runs)
        func foamLine(_ off: Float, _ halfW: Float, _ gap: Float, _ strength: Float) {
            var x: Float = -16
            while x < 22 {
                let x1 = x + 0.5
                let ok = gap <= 0 || vn(x * 0.45, off * 3, 21) > gap
                if ok {
                    var ids: [[UInt32]] = []
                    for xx in [x, x1] {
                        let z = shoreZ(xx) - off - 0.06 * sinf(xx * 1.7 + off)
                        let sea = seaColor(xx, z)
                        let f = mix(sea, mix(c(0.97, 0.99, 0.99), c(0.42, 0.52, 0.72), nightN), strength)
                        ids.append([b.vertex(V3(xx, 0.006, z - halfW), up, color: sea), b.vertex(V3(xx, 0.006, z), up, color: f), b.vertex(V3(xx, 0.006, z + halfW), up, color: sea)])
                    }
                    for k in 0..<2 { b.quad(ids[0][k], ids[0][k + 1], ids[1][k + 1], ids[1][k]) }
                }
                x = x1
            }
        }
        foamLine(0.12, 0.13, 0, 0.82); foamLine(0.95, 0.09, 0.28, 0.62); foamLine(2.1, 0.07, 0.45, 0.46)
        if cove {          // the same foam along the cove's far end
            for (off, halfW, gap, strength) in [(0.12 as Float, 0.13 as Float, 0 as Float, 0.82 as Float), (0.95, 0.09, 0.28, 0.62)] {
                var z: Float = -9.4
                while z < 9.0 {
                    let z1 = z + 0.5
                    if gap <= 0 || vn(z * 0.45, off * 3, 33) > gap {
                        var ids: [[UInt32]] = []
                        for zz in [z, z1] {
                            let x = endX(zz) + off + 0.06 * sinf(zz * 1.7 + off)
                            let sea = seaColor(x, zz)
                            let f = mix(sea, mix(c(0.97, 0.99, 0.99), c(0.42, 0.52, 0.72), nightN), strength)
                            ids.append([b.vertex(V3(x - halfW, 0.006, zz), up, color: sea), b.vertex(V3(x, 0.006, zz), up, color: f), b.vertex(V3(x + halfW, 0.006, zz), up, color: sea)])
                        }
                        for k in 0..<2 { b.quad(ids[0][k], ids[0][k + 1], ids[1][k + 1], ids[1][k]) }
                    }
                    z = z1
                }
            }
        }

        let seaLast = b.mesh.vertices.count
        // ---- the sand: one tessellated grid (soft noise shading, dunes, the wet band) dipping under the sea at the waterline ----
        let xs = axis([-160, -70, -36, -22], -16, 20, 0.55, [28, 40, 80, 160])
        let zs = axis([], -11.6, 7.5, 0.55, [11, 16, 24, 40])
        var ids: [[UInt32]] = []
        for z in zs {
            ids.append(xs.map { x in
                let dist = cove ? min(z - shoreZ(x), endX(z) - x) : z - shoreZ(x)
                return b.vertex(V3(x, 0.002 + 0.04 * min(0, dist), z), up, color: sandColor(x, z))
            })
        }
        for j in 0..<(zs.count - 1) { for i in 0..<(xs.count - 1) { b.quad(ids[j][i], ids[j][i + 1], ids[j + 1][i + 1], ids[j + 1][i]) } }

        // ---- the court: a firmer, paler sand with a soft rim and clean white lines, each layer on its own height step ----
        let hx = courtHX, hz = courtHZ
        let rimO: [V3] = [V3(-hx - 0.16, 0.005, -hz - 0.16), V3(hx + 0.16, 0.005, -hz - 0.16), V3(hx + 0.16, 0.005, hz + 0.16), V3(-hx - 0.16, 0.005, hz + 0.16)]
        let rimI: [V3] = [V3(-hx, 0.008, -hz), V3(hx, 0.008, -hz), V3(hx, 0.008, hz), V3(-hx, 0.008, hz)]
        let oi = rimO.map { b.vertex($0, up, color: sandColor($0.x, $0.z)) }, ii = rimI.map { b.vertex($0, up, color: courtColor) }
        for k in 0..<4 { let k1 = (k + 1) % 4; b.quad(oi[k], oi[k1], ii[k1], ii[k]) }
        b.flatQuad(V3(-hx, 0.008, -hz), V3(hx, 0.008, -hz), V3(hx, 0.008, hz), V3(-hx, 0.008, hz), normal: up, colors: [courtColor, courtColor, courtColor, courtColor])
        let line = c(1.0, 0.995, 0.97)
        func strip(_ x0: Float, _ z0: Float, _ x1: Float, _ z1: Float) {
            b.flatQuad(V3(x0, 0.012, z0), V3(x1, 0.012, z0), V3(x1, 0.012, z1), V3(x0, 0.012, z1), normal: up, colors: [line, line, line, line])
        }
        let lx: Float = VolleyTuning.drawnLine, lz: Float = 1.55, w: Float = 0.04
        strip(-lx - w, -lz - w, lx + w, -lz + w); strip(-lx - w, lz - w, lx + w, lz + w)
        strip(-lx - w, -lz - w, -lx + w, lz + w); strip(lx - w, -lz - w, lx + w, lz + w)
        strip(-w, -lz, w, lz)

        // ---- the net: round-based posts with caps, a tape with thickness and a slight sag, a light open weave, antenna strips ----
        let pole = c(0.96, 0.95, 0.91), tape = c(0.99, 0.99, 0.99), stripe = c(0.95, 0.42, 0.40), mesh = c(0.90, 0.93, 0.96), ant1 = c(0.93, 0.30, 0.30), ant2 = c(0.99, 0.98, 0.95)
        let nd = VolleyTuning.netDepth, top = VolleyTuning.netTop
        for s: Float in [-1, 1] {
            b.lathe(cx: 0, cz: s * (nd + 0.05), profile: [PP(r: 0.0, y: 0.0, nr: 0, ny: -1), PP(r: 0.19, y: 0.0, nr: 1, ny: 0), PP(r: 0.20, y: 0.04, nr: 1, ny: 0.3), PP(r: 0.17, y: 0.075, nr: 0.4, ny: 1),
                                                         PP(r: 0.085, y: 0.10, nr: 0.3, ny: 1), PP(r: 0.07, y: 0.16, nr: 1, ny: 0, ao: 0.8), PP(r: 0.055, y: 0.5, nr: 1, ny: 0), PP(r: 0.05, y: top + 0.05, nr: 1, ny: 0),
                                                         PP(r: 0.068, y: top + 0.09, nr: 1, ny: 0.3), PP(r: 0.06, y: top + 0.14, nr: 0.6, ny: 0.8), PP(r: 0.0, y: top + 0.17, nr: 0, ny: 1)], segments: 16, color: pole)
            // the antenna strip just inside the post: red and white bands, standing 0.55 above the tape
            for k in 0..<(s > 0 ? 2 : 7) {
                let y0 = top - 0.05 + Float(k) * 0.14
                b.roundedBox(centre: V3(0, y0 + 0.07, s * (nd - 0.03)), half: V3(0.014, 0.07, 0.014), radius: 0.008, segments: 1, aoFloor: false, color: k % 2 == 0 ? ant1 : ant2)
            }
        }
        // the tape: a rounded section lofted along z with a slight sag
        func sagY(_ z: Float) -> Float { top - 0.035 * (1 - (z / nd) * (z / nd)) }
        let N = 14
        var rows: [[UInt32]] = []
        for k in 0...N {
            let z = -nd + 2 * nd * Float(k) / Float(N)
            var row: [UInt32] = []
            for j in 0...8 {
                let a = Float(j) / 8 * 2 * .pi
                let ny = sinf(a), nx = cosf(a)
                row.append(b.vertex(V3(0.03 * nx, sagY(z) + 0.05 * ny, z), simd_normalize(V3(nx, ny, 0)), color: tape))
            }
            rows.append(row)
        }
        for k in 0..<N { for j in 0..<8 { b.quad(rows[k][j], rows[k][j + 1], rows[k + 1][j + 1], rows[k + 1][j]) } }
        for k in 0..<5 { let z = -nd + 0.15 + Float(k) * (2 * nd - 0.3) / 4; b.roundedBox(centre: V3(0.0, sagY(z), z), half: V3(0.034, 0.048, 0.07), radius: 0.02, segments: 1, aoFloor: false, color: stripe) }
        b.roundedBox(centre: V3(0, 0.80, 0), half: V3(0.014, 0.014, nd), radius: 0.008, segments: 1, aoFloor: false, color: tape)          // the foot cord
        for k in 0..<4 { b.roundedBox(centre: V3(0, 0.92 + Float(k) * 0.15, 0), half: V3(0.0035, 0.0035, nd), radius: 0.003, segments: 1, aoFloor: false, color: mesh) }          // (finer and lighter: a face reads through the net)
        var zz = -nd + 0.12
        while zz < nd - 0.05 { let y1 = sagY(zz) - 0.04; b.roundedBox(centre: V3(0, (0.80 + y1) / 2, zz), half: V3(0.0035, (y1 - 0.80) / 2, 0.0035), radius: 0.003, segments: 1, aoFloor: false, color: mesh); zz += 0.24 }

        // ---- props, all outside the play area (the court and the strips behind both base lines) ----
        // where a point of the screen lands on the sand (the closer view places its props by screen position, phone and tablet alike)
        func gp(_ sx: Float, _ sy: Float) -> V3 {
            let a = GameCamera.aspect, pose = GameCamera.beachPose(aspect: a), th = tanf(GameCamera.fovY / 2)
            let f = simd_normalize(pose.target - pose.eye), right = simd_normalize(simd_cross(f, V3(0, 1, 0))), upv = simd_cross(right, f)
            let dir = f + right * ((2 * sx - 1) * th * a) + upv * ((1 - 2 * sy) * th)
            return pose.eye + dir * (-pose.eye.y / dir.y)
        }
        var coveRocks: [(Float, Float, Float)] = []
        let tablet = GameCamera.aspect > 0.6          // (a tablet's picture is closer: its palm is lower and further out, clear of the score pill)
        // (the mesh is built once, at the aspect the match starts in, so the palm is low enough for the sideways view too: its crown stays inside the top edge there)
        if cove {
            // BAKED world spots (2026-12-18), found by projecting every prop's footprint and the six serve / rest spots (body + ball height) through the real camera poses of the phone and the tablet,
            // portrait and sideways: no prop stands behind a serve or rest spot, none is cut by a screen edge in the portrait view, and no two silhouettes touch. The narrow portrait view only
            // has room for the umbrella; the rest stands outside it and shows on the sideways view.
            let pad = HUDLayout.isPad
            let um = pad ? V3(9, 0, 2) : V3(7, 0, -6), cs = pad ? V3(7, 0, -6.5) : V3(9.5, 0, 1.5), tw = pad ? V3(-7, 0, 1.5) : V3(-4.6, 0, 0.9), rk = pad ? V3(-8, 0, -1.5) : V3(-8, 0, -1.5), pm = pad ? V3(-12.5, 0, -7.5) : V3(-14.5, 0, -8)
            palm(b, x: pm.x, z: pm.z, height: tablet ? 3.1 : 2.7, lean: 0.15, rng: &rng)
            umbrella(b, x: um.x, z: um.z)
            var twx = tw.x, twz = tw.z
            #if targetEnvironment(simulator)
            if let t = VolleyDev.string(forKey: "VolleyTowel") { let f = t.replacingOccurrences(of: "m", with: "-").split(separator: ",").compactMap { Float($0) }; if f.count == 2 { twx = f[0]; twz = f[1] } }          // study: `-VolleyTowel x,z` (a minus is written m: m4.6,0.9)
            #endif
            towel(b, x: twx, z: twz, yaw: 0.9)
            sandcastle(b, x: cs.x, z: cs.z)
            bucket(b, x: cs.x - 0.7, z: cs.z + 1.05)
            coveRocks = [(rk.x - 0.5, rk.z - 0.2, 0.3), (rk.x + 0.2, rk.z + 0.25, 0.4), (rk.x + 0.7, rk.z - 0.1, 0.22)]
        } else {
        palm(b, x: tablet ? 9.2 : 8.0, z: -6.2, height: 3.3, lean: tablet ? -0.15 : -0.3, rng: &rng)
        let ux: Float = 0.8, uz: Float = -6.2
        umbrella(b, x: ux, z: uz)
        towel(b, x: 2.0, z: -6.4, yaw: 0.5)
        sandcastle(b, x: 6.0, z: -8.2)
        bucket(b, x: 4.9, z: -6.9)
        }
        // shells and a few stones on the sand (small, soft, away from the court)
        for (x, z) in [(3.1 as Float, -4.9 as Float), (7.4, -3.6)] {
            let first = b.mesh.vertices.count
            ParkScenery.lit(b, V3(x, 0.03, z), rx: 0.11, ry: 0.06, rz: 0.09, color: c(0.99, 0.80 - 0.18 * rng.unit(), 0.76), segments: 10, rings: 5)
            rotY(first, V3(x, 0, z), rng.unit() * 6)
        }
        var rockSpots: [(Float, Float, Float)] = [(-1.6, -8.0, 0.3), (2.4, -8.2, 0.4), (3.2, -7.7, 0.22)]
        if cove { rockSpots = coveRocks }
        for (x, z, s) in rockSpots {
            ParkScenery.lit(b, V3(x, s * 0.35, z), rx: s, ry: s * 0.62, rz: s * 0.85, color: c(0.58, 0.54, 0.50), segments: 12, rings: 6, soft: 0.9)
        }
        // the near corners of the phone picture (the strip under the court, beside the buttons): a starfish, two shells, a soft trail of footprints and a dune's shadow. All low and flat, none near the Serve button or the hint pill.
        func softPatch(_ cx: Float, _ cz: Float, _ rx: Float, _ rz: Float, yaw: Float, shade: Float) {
            let g = sandColor(cx, cz), dark = g * V3(1 - shade, 1 - shade * 0.95, 1 - shade * 0.85)
            let ctr = b.vertex(V3(cx, 0.006, cz), up, color: dark)
            var rim: [UInt32] = []
            for k in 0..<14 {
                let t = Float(k) / 14 * 2 * .pi, ux = cosf(t) * rx, uz = sinf(t) * rz
                rim.append(b.vertex(V3(cx + ux * cosf(yaw) - uz * sinf(yaw), 0.006, cz + ux * sinf(yaw) + uz * cosf(yaw)), up, color: g))
            }
            for k in 0..<14 { b.triangle(ctr, rim[k], rim[(k + 1) % 14]) }
        }
        if GameCamera.aspect < 0.6 {          // (the phone's portrait picture only: elsewhere these would meet the hint pill)
        let dA = cove ? gp(0.06, 0.885) : V3(-6.7, 0, 3.6), dB = cove ? gp(0.34, 0.90) : V3(-6.2, 0, 5.9)
        softPatch(dA.x, dA.z, 2.2, 0.75, yaw: -0.25, shade: 0.13)          // a dune's shadow, soft-edged, at the left edge
        softPatch(dB.x, dB.z, 1.5, 0.5, yaw: 0.2, shade: 0.09)
        for k in 0..<7 {          // footprints: left, right, left ... walking down the sand toward the viewer
            let t = Float(k), side: Float = k % 2 == 0 ? -1 : 1
            var x = -3.7 + 0.36 * t + side * 0.12, z = 3.9 + 0.45 * t - side * 0.05
            if cove { let g = gp(0.20 + 0.026 * t, 0.842 + 0.005 * t); x = g.x + side * 0.1; z = g.z - side * 0.06 }
            softPatch(x, z, 0.085, 0.17, yaw: cove ? 0.5 : 1.05, shade: 0.17)
        }
        do {          // a starfish
            let sp = cove ? gp(0.42, 0.865) : V3(-5.5, 0, 3.5), sx = sp.x, sz = sp.z, col = c(0.95, 0.56, 0.42), tip = c(0.98, 0.66, 0.50)
            let ctr = b.vertex(V3(sx, 0.045, sz), up, color: tip)
            var ring: [UInt32] = []
            for k in 0..<10 {
                let t = Float(k) / 10 * 2 * .pi + 0.4, r: Float = k % 2 == 0 ? 0.27 : 0.10
                ring.append(b.vertex(V3(sx + cosf(t) * r, k % 2 == 0 ? 0.012 : 0.026, sz + sinf(t) * r), up, color: k % 2 == 0 ? col : tip))
            }
            for k in 0..<10 { b.triangle(ctr, ring[k], ring[(k + 1) % 10]) }
        }
        }
        // far away: islands on the horizon haze and two sailboats (all at bearings every screen shape sees: 20 ... 48 degrees)
        func hill(_ ctr: V3, _ rx: Float, _ ry: Float, _ rz: Float, top: V3, base: V3) {
            let first = b.mesh.vertices.count
            ParkScenery.blob(b, ctr, rx: rx, ry: ry, rz: rz, color: top, segments: 18, rings: 7)
            for i in first..<b.mesh.vertices.count {
                let p = b.mesh.vertices[i].pos, n = b.mesh.vertices[i].normal
                let t = sstep(-0.05, 0.85, (p.y - (ctr.y - ry * 0.3)) / (ry * 1.3))
                let sun = max(0, simd_dot(simd_normalize(V3(n.x, n.y, n.z)), simd_normalize(V3(-0.5, 0.8, 0.55))))
                b.mesh.vertices[i].color = SIMD4(mix(base, top, t) * (0.80 + 0.32 * sun), 1)
            }
        }
        let islands: [(Float, Float, Float, Float)] = cove ? [(46, 23, 2.0, 1.1), (57, 23.5, 2.4, 1.3), (67, 23.5, 1.7, 0.9), (78, 23, 2.2, 1.1)] : [(29, 22.5, 1.9, 1.1), (42, 23.5, 2.4, 1.4), (49, 24, 1.4, 0.8), (14, 23, 2.1, 1.1)]
        for (deg, r, rx, ry) in islands {
            let ctr = W(deg, r, -0.2), tan = V3(cosf(deg * .pi / 180), 0, sinf(deg * .pi / 180))
            let top = c(0.27, 0.48, 0.38), base = mix(c(0.42, 0.62, 0.58), haze, 0.35)          // (the night darkening is done once, by the tone pass at the end)
            hill(ctr, rx, ry, rx * 0.7, top: top, base: base)
            hill(ctr - tan * (rx * 0.7) + V3(0, -0.05, 0.3), rx * 0.62, ry * 0.7, rx * 0.5, top: top, base: base)
            hill(ctr + tan * (rx * 0.75) + V3(0, -0.1, 0.4), rx * 0.5, ry * 0.55, rx * 0.4, top: top, base: base)
        }
        let bt1: V3 = cove ? W(HUDLayout.isPad ? 39 : 66, 20, 0) : W(30, 16.5, 0), bt2: V3 = cove ? W(75 + (HUDLayout.isPad ? 0 : 3), 19, 0) : W(34, 21.5, 0)          // (cove: bearings clear of the umbrella and of the screen edges, phone and tablet)
        sailboat(b, at: bt1, yaw: cove ? -1.35 : 0.5, scale: 0.8, sail: c(0.84, 0.82, 0.78), trim: c(0.80, 0.36, 0.34))
        sailboat(b, at: bt2, yaw: cove ? -1.6 : -0.2, scale: 0.8, sail: c(0.82, 0.80, 0.75), trim: c(0.26, 0.52, 0.80))

        // ---- the sideways view looks toward bearing -13 (every spot above is for the portrait views, which look toward +35 ... +66): a second set of islands, boats, a palm and rocks at
        //      negative bearings / x, off to the left of every portrait frame, so a phone or tablet turned on its side has a composed beach too (the mesh is built once)
        for (deg, r, rx, ry) in [(-52 as Float, 23.5 as Float, 2.2 as Float, 1.2 as Float), (-37, 23, 1.9, 1.0), (-23, 23.5, 2.5, 1.3), (-8, 23, 1.7, 0.9), (4, 23.5, 2.0, 1.1)] as [(Float, Float, Float, Float)] {
            let ctr = W(deg, r, -0.2), tan = V3(cosf(deg * .pi / 180), 0, sinf(deg * .pi / 180))
            let top = c(0.27, 0.48, 0.38), base = mix(c(0.42, 0.62, 0.58), haze, 0.35)
            hill(ctr, rx, ry, rx * 0.7, top: top, base: base)
            hill(ctr - tan * (rx * 0.7) + V3(0, -0.05, 0.3), rx * 0.62, ry * 0.7, rx * 0.5, top: top, base: base)
            hill(ctr + tan * (rx * 0.75) + V3(0, -0.1, 0.4), rx * 0.5, ry * 0.55, rx * 0.4, top: top, base: base)
        }
        sailboat(b, at: W(-31, 17.5, 0), yaw: -0.5, scale: 0.8, sail: c(0.84, 0.82, 0.78), trim: c(0.80, 0.36, 0.34))
        sailboat(b, at: W(-11, 20.5, 0), yaw: 0.3, scale: 0.8, sail: c(0.82, 0.80, 0.75), trim: c(0.26, 0.52, 0.80))
        if !cove { palm(b, x: -7.6, z: -6.4, height: 3.3, lean: 0.25, rng: &rng) }
        for (x, z, s0) in (cove ? [] : [(-4.6 as Float, -8.0 as Float, 0.3 as Float), (-3.7, -8.3, 0.22)]) { ParkScenery.lit(b, V3(x, s0 * 0.35, z), rx: s0, ry: s0 * 0.62, rz: s0 * 0.85, color: c(0.58, 0.54, 0.50), segments: 12, rings: 6, soft: 0.9) }
        // ---- clouds: round cumulus like the park's (baked white tops fading to a pale blue-grey underside), on the sky ring ----
        let top0 = mix(c(0.96, 0.97, 1.0), c(0.56, 0.57, 0.62), nightN), under0 = mix(c(0.68, 0.76, 0.88), c(0.42, 0.45, 0.56), nightN)
        func puff(_ ctr: V3, _ rx: Float, _ ry: Float) {
            let first = b.mesh.vertices.count
            ParkScenery.blob(b, ctr, rx: rx, ry: ry, rz: rx * 0.9, color: top0, segments: 14, rings: 7)
            for i in first..<b.mesh.vertices.count {
                let t = (b.mesh.vertices[i].pos.y - (ctr.y - ry)) / (2 * ry)
                b.mesh.vertices[i].color = SIMD4(mix(under0, top0, sstep(0.05, 0.62, t)), 1)
            }
        }
        let cloudSpots: [(Float, Float, Float)] = cove ? [(50, 0.6, 1.2), (62, 0.8, 1.5), (73, 0.5, 1.1), (84, 0.7, 1.3)] : [(25, 2.5, 1.4), (36, 1.9, 1.6), (45, 2.0, 1.2), (16, 2.6, 1.1)]
        for (deg, y, s0) in cloudSpots + [(-46, 2.4, 1.3), (-30, 2.0, 1.5), (-16, 2.7, 1.2), (-2, 2.2, 1.4)] {
            let s = s0 * 0.2, base = W(deg, 24, y * (GameCamera.aspect > 0.6 ? 0.38 : 1)), tan = V3(cosf(deg * .pi / 180), 0, sinf(deg * .pi / 180))
            puff(base, 2.6 * s, 2.0 * s)
            puff(base - tan * (2.3 * s) + V3(0, -0.3 * s, 0), 1.9 * s, 1.5 * s)
            puff(base + tan * (2.4 * s) + V3(0, -0.25 * s, 0), 2.0 * s, 1.6 * s)
            puff(base + V3(0, 1.1 * s, 0), 1.7 * s, 1.5 * s)
        }
        // ---- the hour: tone every lit vertex (the sea has its own night colours; the sky is the room's glow pane and follows the game's sky by itself)
        if nightN > 0.001 || warmN > 0.001 {
            for i in 0..<b.mesh.vertices.count where b.mesh.vertices[i].pos.w < 3.5 && !(i >= seaFirst && i < seaLast) {
                let col = b.mesh.vertices[i].color
                let p = b.mesh.vertices[i].pos
                let dim: Float = p.y > 0.25 && !(abs(p.x) < 4.6 && abs(p.z) < 2.2) ? 1 - 0.38 * nightN : 1          // (props standing up, the palm and the umbrella first, are dimmed with the rest; the net and its posts stay readable)
                b.mesh.vertices[i].color = SIMD4(tone(V3(col.x, col.y, col.z)) * dim, col.w)
            }
        }
        return b.mesh
    }

    static func sailboat(_ b: RoomMeshBuilder, at p: V3, yaw: Float, scale s: Float, sail: V3, trim: V3) {
        let first = b.mesh.vertices.count
        ParkScenery.lit(b, p + V3(0, 0.1 * s, 0), rx: 1.3 * s, ry: 0.6 * s, rz: 0.46 * s, color: c(0.80, 0.79, 0.76), segments: 14, rings: 6)
        b.roundedBox(centre: p + V3(0.05 * s, 1.5 * s, 0), half: V3(0.03 * s, 1.2 * s, 0.03 * s), radius: 0.02 * s, segments: 1, aoFloor: false, color: c(0.80, 0.74, 0.64))
        for (x0, x1, h, col) in [(0.1 as Float, 1.0 as Float, 2.2 as Float, sail), (-0.15, -1.1, 1.6, trim)] {
            // a slightly bellied triangular sail: 4 rows
            var r: [[UInt32]] = []
            for k in 0...4 {
                let t = Float(k) / 4, y = 0.55 * s + h * s * t, xr = (x0 + (x1 - x0) * (1 - t)) * s, xl = x0 * s
                let belly = 0.16 * s * sinf(.pi * t) * (1 - t * 0.4)
                r.append([b.vertex(p + V3(xl, y, belly), V3(0, 0, 1), color: col), b.vertex(p + V3((xl + xr) / 2, y, belly * 1.3), V3(0, 0, 1), color: col), b.vertex(p + V3(xr, y, belly), V3(0, 0, 1), color: col)])
            }
            for k in 0..<4 { for i in 0..<2 { b.quad(r[k][i], r[k][i + 1], r[k + 1][i + 1], r[k + 1][i]) } }
        }
        rotYB(b, first, p, yaw)
    }

    // (rotates the vertices from `first` on around the vertical axis through ctr)
    static func rotYB(_ b: RoomMeshBuilder, _ first: Int, _ ctr: V3, _ th: Float) {
        let cs = cosf(th), sn = sinf(th)
        for i in first..<b.mesh.vertices.count {
            let p = b.mesh.vertices[i].pos, n = b.mesh.vertices[i].normal
            let dx = p.x - ctr.x, dz = p.z - ctr.z
            b.mesh.vertices[i].pos.x = ctr.x + dx * cs + dz * sn; b.mesh.vertices[i].pos.z = ctr.z - dx * sn + dz * cs
            b.mesh.vertices[i].normal.x = n.x * cs + n.z * sn; b.mesh.vertices[i].normal.z = -n.x * sn + n.z * cs
        }
    }

    /// A curved frond with a folded midrib and a feathered (zig-zag) edge, shaded dark at the base to bright at the tip, two-sided.
    static func frond(_ b: RoomMeshBuilder, base: V3, azimuth: Float, length L: Float, width W: Float, rise: Float, droop: Float, cBase: V3, cTip: V3) {
        let K = 14
        let out = V3(cosf(azimuth), 0, sinf(azimuth)), side = V3(-sinf(azimuth), 0, cosf(azimuth))
        var spine: [V3] = [base], tans: [V3] = []
        for k in 0..<K {
            let t = Float(k) / Float(K)
            let ang = rise + (droop - rise) * powf(t, 1.5)
            let dir = V3(0, cosf(ang), 0) + out * sinf(ang)
            tans.append(dir); spine.append(spine[k] + dir * (L / Float(K)))
        }
        tans.append(tans[K - 1])
        for face: Float in [1, -1] {
            var rows: [[UInt32]] = []
            for k in 0...K {
                let t = Float(k) / Float(K)
                var w = W * 0.5 * powf(sinf(.pi * (0.10 + 0.88 * t)), 0.75)
                if k % 2 == 1 { w *= 0.78 }
                let nb = simd_normalize(simd_cross(tans[k], side)) * face
                let col = mix(cBase, cTip, t) * (face > 0 ? 1.0 : 0.82)
                let ao = 0.55 + 0.45 * t
                let p = spine[k]
                var row: [UInt32] = []
                for s: Float in [-1, -0.5, 0, 0.5, 1] {
                    let fold = 0.22 * (abs(s) - 0.0) * w          // the edges lift: a V section
                    let nn = simd_normalize(nb - side * (0.5 * s) * face)
                    row.append(b.vertex(p + side * (s * w) + V3(0, fold, 0), nn, ao: ao, color: col))
                }
                rows.append(row)
            }
            for k in 0..<K { for i in 0..<4 { b.quad(rows[k][i], rows[k][i + 1], rows[k + 1][i + 1], rows[k + 1][i]) } }
        }
    }

    static func palm(_ b: RoomMeshBuilder, x: Float, z: Float, height: Float, lean: Float, rng: inout ParkRandom) {
        let n = 20
        func spineAt(_ t: Float) -> V3 { V3(x + lean * t * t * height * 0.5, t * height, z + 0.12 * sinf(t * 2.2) * height * 0.2) }
        var rows: [[UInt32]] = []
        for k in 0...n {
            let t = Float(k) / Float(n), p = spineAt(t)
            let r = 0.17 - 0.065 * t + 0.14 * expf(-t * 16) + 0.012 * sinf(t * height * 11)
            let band = 0.5 + 0.5 * sinf(t * height * 11)
            let col = mix(c(0.50, 0.36, 0.23), c(0.66, 0.50, 0.33), 0.55 * band + 0.25 * t)
            var row: [UInt32] = []
            for j in 0...12 {
                let a = Float(j) / 12 * 2 * .pi
                row.append(b.vertex(p + V3(cosf(a) * r, 0, sinf(a) * r), simd_normalize(V3(cosf(a), 0.12, sinf(a))), ao: 0.75 + 0.25 * t, color: col))
            }
            rows.append(row)
        }
        for k in 0..<n { for j in 0..<12 { b.quad(rows[k][j], rows[k][j + 1], rows[k + 1][j + 1], rows[k + 1][j]) } }
        let crown = spineAt(1)
        let nf = 10
        for k in 0..<nf {
            let az = Float(k) / Float(nf) * 2 * .pi + rng.unit() * 0.25
            let droop: Float = k % 2 == 0 ? 2.05 : 1.45
            frond(b, base: crown, azimuth: az, length: 1.75 + rng.unit() * 0.3, width: 0.8, rise: 0.35, droop: droop + rng.unit() * 0.2, cBase: c(0.12, 0.38, 0.17), cTip: c(0.44, 0.76, 0.30))
        }
        for (dx, dz) in [(0.13 as Float, 0.05 as Float), (-0.1, 0.1), (0.0, -0.13)] {
            ParkScenery.lit(b, crown + V3(dx, -0.2, dz), rx: 0.14, ry: 0.14, rz: 0.14, color: c(0.42, 0.28, 0.17), segments: 10, rings: 5)
        }
    }

    static func umbrella(_ b: RoomMeshBuilder, x: Float, z: Float) {
        let wood = c(0.90, 0.84, 0.72)
        b.lathe(cx: x, cz: z, profile: [PP(r: 0.0, y: 0, nr: 0, ny: -1), PP(r: 0.045, y: 0, nr: 1, ny: 0), PP(r: 0.035, y: 2.5, nr: 1, ny: 0), PP(r: 0.0, y: 2.55, nr: 0, ny: 1)], segments: 10, color: wood)
        let R: Float = 1.2, H: Float = 0.62, yRim: Float = 2.02
        let panels = 8, per = 3, rings = 7
        let red = c(0.95, 0.40, 0.44), white = c(0.99, 0.97, 0.93)
        func hAt(_ t: Float) -> Float { H * powf(max(0, 1 - t * t), 0.62) }
        func dome(_ face: Float) {
            for pnl in 0..<panels {
                let col = (pnl % 2 == 0 ? red : white) * (face > 0 ? 1.0 : 0.78)
                var rows: [[UInt32]] = []
                for i in 0...rings {
                    let t = Float(i) / Float(rings)
                    var row: [UInt32] = []
                    for j in 0...per {
                        let a = (Float(pnl) + Float(j) / Float(per)) / Float(panels) * 2 * .pi
                        let r = R * t * (1 + 0.035 * sinf((Float(j) / Float(per) - 0.5) * .pi) * 0 )
                        let y = yRim + hAt(t)
                        let dydr = -H * 0.62 * powf(max(0.0001, 1 - t * t), -0.38) * 2 * t / R
                        let nn = simd_normalize(V3(-dydr * cosf(a), 1, -dydr * sinf(a))) * face
                        // a baked highlight toward the key light and shade on the far side
                        let lit = max(0, simd_dot(simd_normalize(V3(-dydr * cosf(a), 1, -dydr * sinf(a))), simd_normalize(V3(-0.5, 0.8, 0.55))))
                        row.append(b.vertex(V3(x + r * cosf(a), y, z + r * sinf(a)), nn, ao: 0.8 + 0.2 * t, color: col * (0.86 + 0.2 * lit)))
                    }
                    rows.append(row)
                }
                for i in 0..<rings { for j in 0..<per { b.quad(rows[i][j], rows[i][j + 1], rows[i + 1][j + 1], rows[i + 1][j]) } }
            }
        }
        dome(1); dome(-1)
        ParkScenery.lit(b, V3(x, yRim + H + 0.02, z), rx: 0.07, ry: 0.07, rz: 0.07, color: wood, segments: 10, rings: 5)
    }

    static func towel(_ b: RoomMeshBuilder, x: Float, z: Float, yaw: Float) {
        let first = b.mesh.vertices.count
        let w: Float = 0.5, l: Float = 0.85
        let cols = [c(0.96, 0.52, 0.55), c(0.99, 0.94, 0.82), c(0.35, 0.68, 0.90)]
        for k in 0..<3 {
            let z0 = -l + Float(k) * 2 * l / 3, z1 = z0 + 2 * l / 3 - 0.03
            b.roundedBox(centre: V3(x + 0, 0.022, z + (z0 + z1) / 2), half: V3(w, 0.014, (z1 - z0) / 2), radius: 0.012, segments: 1, aoFloor: false, color: cols[k])
        }
        rotYB(b, first, V3(x, 0, z), yaw)
    }

    static func bucket(_ b: RoomMeshBuilder, x: Float, z: Float) {
        let blue = c(0.35, 0.66, 0.92)
        b.lathe(cx: x, cz: z, profile: [PP(r: 0.0, y: 0.0, nr: 0, ny: -1), PP(r: 0.17, y: 0.0, nr: 1, ny: -0.2), PP(r: 0.20, y: 0.04, nr: 1, ny: 0), PP(r: 0.235, y: 0.30, nr: 1, ny: 0.1), PP(r: 0.25, y: 0.32, nr: 0.6, ny: 0.8),
                                        PP(r: 0.225, y: 0.325, nr: 0, ny: 1), PP(r: 0.215, y: 0.29, nr: -1, ny: 0.2), PP(r: 0.0, y: 0.22, nr: 0, ny: 1)], segments: 18, color: blue)
        for k in 0...8 {
            let a = Float(k) / 8 * .pi
            b.roundedBox(centre: V3(x + 0.24 * cosf(a), 0.32 + 0.20 * sinf(a), z), half: V3(0.012, 0.012, 0.012), radius: 0.01, segments: 1, aoFloor: false, color: c(0.92, 0.92, 0.9))
        }
        // a small spade
        b.roundedBox(centre: V3(x + 0.55, 0.03, z + 0.15), half: V3(0.025, 0.02, 0.2), radius: 0.015, segments: 1, aoFloor: false, color: c(0.95, 0.80, 0.30))
        b.roundedBox(centre: V3(x + 0.55, 0.03, z + 0.45), half: V3(0.09, 0.014, 0.1), radius: 0.02, segments: 1, aoFloor: false, color: c(0.95, 0.80, 0.30))
    }

    static func sandcastle(_ b: RoomMeshBuilder, x: Float, z: Float) {
        let sand = c(0.90, 0.75, 0.50), dark = c(0.84, 0.68, 0.44)
        b.roundedBox(centre: V3(x, 0.20, z), half: V3(0.62, 0.20, 0.44), radius: 0.12, segments: 3, aoFloor: false, color: sand)
        for (dx, dz) in [(-0.5 as Float, -0.34 as Float), (0.5, -0.34), (-0.5, 0.34), (0.5, 0.34)] {
            b.lathe(cx: x + dx, cz: z + dz, profile: [PP(r: 0.20, y: 0.25, nr: 1, ny: 0, ao: 0.8), PP(r: 0.17, y: 0.62, nr: 1, ny: 0), PP(r: 0.2, y: 0.68, nr: 1, ny: 0.4), PP(r: 0.19, y: 0.74, nr: 0.3, ny: 1),
                                                       PP(r: 0.07, y: 0.9, nr: 0.7, ny: 1), PP(r: 0.0, y: 0.96, nr: 0.2, ny: 1)], segments: 14, color: dark)
        }
        b.roundedBox(centre: V3(x, 0.55, z), half: V3(0.3, 0.2, 0.22), radius: 0.09, segments: 3, aoFloor: false, color: sand)
        b.roundedBox(centre: V3(x, 0.95, z), half: V3(0.012, 0.15, 0.012), radius: 0.008, segments: 1, aoFloor: false, color: c(0.9, 0.9, 0.85))
        b.flatQuad(V3(x, 1.08, z), V3(x + 0.22, 1.01, z), V3(x + 0.22, 0.93, z), V3(x, 0.98, z), normal: V3(0, 0, 1), colors: [c(0.96, 0.4, 0.4), c(0.96, 0.4, 0.4), c(0.96, 0.4, 0.4), c(0.96, 0.4, 0.4)])
    }
}

/// The beach ball and its shadow, rebuilt every frame.
enum VolleyBallMesh {
    typealias V3 = SIMD3<Float>
    typealias PP = RoomMeshBuilder.ProfilePoint
    static let white = ParkShapes.srgb(0.99, 0.98, 0.95)
    static let panels: [V3] = [ParkShapes.srgb(0.96, 0.40, 0.42), white, ParkShapes.srgb(0.28, 0.62, 0.95), white, ParkShapes.srgb(1.00, 0.82, 0.28), white]

    /// 16 rings x 30 segments: six panels run pole to pole (five segments each) with their own vertices at every seam, so the stripe edges are crisp, and the white pole caps
    /// have their own rings at the cap edge. Baked light: a soft highlight toward the room's key light and a cool shade underneath. `squash` scales the body (the normals stay round).
    static func build(centre: V3, spin: Float, squash: V3 = V3(1, 1, 1)) -> RoomMesh {
        let b = RoomMeshBuilder()
        b.material = .plain
        let R = VolleyTuning.ballR
        let cs = cosf(spin), sn = sinf(spin)
        let capLat: Float = 1.30
        // latitude rows: cap (2 rings) | capEdge duplicated | 12 panel rings | capEdge duplicated | cap (2 rings)
        let key = simd_normalize(V3(-0.5, 0.8, 0.55))
        func shade(_ n: V3, _ base: V3) -> V3 {
            let d = simd_dot(n, key)
            let diffuse = 0.84 + 0.16 * max(-0.3, d)
            var col = base * diffuse
            if n.y < 0 { col *= simd_mix(V3(1, 1, 1), V3(0.80, 0.84, 0.95), V3(repeating: min(1, -n.y * 1.3))) }          // a cool shade underneath
            let hl = powf(max(0, d), 22) * 0.42 + powf(max(0, d), 5) * 0.06
            return col + V3(repeating: hl)
        }
        func vtx(_ lat: Float, _ lon: Float, _ base: V3) -> UInt32 {
            let d = V3(cosf(lat) * cosf(lon), sinf(lat), cosf(lat) * sinf(lon))
            let n = V3(d.x * cs - d.y * sn, d.x * sn + d.y * cs, d.z)
            let p = centre + V3(n.x * squash.x, n.y * squash.y, n.z * squash.z) * R
            return b.vertex(p, n, ao: 1, color: shade(n, base))
        }
        let panelSegs = 5
        // (latitude, is the row for the cap above / below the seam?) as bands of rows
        let bands: [(lat0: Float, lat1: Float, rows: Int, cap: Bool)] = [(-.pi / 2, -capLat, 2, true), (-capLat, capLat, 12, false), (capLat, .pi / 2, 2, true)]
        for band in bands {
            if band.cap {
                var rows: [[UInt32]] = []
                for i in 0...band.rows {
                    let lat = band.lat0 + (band.lat1 - band.lat0) * Float(i) / Float(band.rows)
                    var row: [UInt32] = []
                    for j in 0...(6 * panelSegs) { row.append(vtx(lat, Float(j) / Float(6 * panelSegs) * 2 * .pi, white)) }
                    rows.append(row)
                }
                for i in 0..<band.rows { for j in 0..<(6 * panelSegs) { b.quad(rows[i][j], rows[i][j + 1], rows[i + 1][j + 1], rows[i + 1][j]) } }
            } else {
                for pnl in 0..<6 {
                    var rows: [[UInt32]] = []
                    for i in 0...band.rows {
                        let lat = band.lat0 + (band.lat1 - band.lat0) * Float(i) / Float(band.rows)
                        var row: [UInt32] = []
                        for j in 0...panelSegs { row.append(vtx(lat, (Float(pnl) * Float(panelSegs) + Float(j)) / Float(6 * panelSegs) * 2 * .pi, panels[pnl])) }
                        rows.append(row)
                    }
                    for i in 0..<band.rows { for j in 0..<panelSegs { b.quad(rows[i][j], rows[i][j + 1], rows[i + 1][j + 1], rows[i + 1][j]) } }
                }
            }
        }
        return b.mesh
    }

    /// A soft dark disc on the sand under the ball: smaller and darker the closer the ball is. Tinted from the sand's own colour (or the court's) so it always matches.
    static func shadow(x: Float, z: Float = VolleyTuning.ballZ, height: Float, into b: RoomMeshBuilder) {
        b.material = .plain
        let k = min(1, max(0, height / 4))
        let r = VolleyTuning.ballR * (1.25 - 0.45 * k)
        let onCourt = abs(x) < BeachScenery.courtHX && abs(z) < BeachScenery.courtHZ
        let ground = BeachScenery.tone(onCourt ? BeachScenery.courtColor : BeachScenery.sandColor(x, z))
        let dark = simd_mix(ground * V3(0.62, 0.58, 0.64), ground * V3(0.84, 0.82, 0.86), V3(repeating: k))
        ParkShapes.disc(b, cx: x, cz: z, radius: r * 1.7, y: 0.02, color: simd_mix(dark, ground, V3(repeating: 0.72)), segments: 20)
        ParkShapes.disc(b, cx: x, cz: z, radius: r * 1.3, y: 0.022, color: simd_mix(dark, ground, V3(repeating: 0.42)), segments: 20)
        ParkShapes.disc(b, cx: x, cz: z, radius: r, y: 0.024, color: dark, segments: 20)
    }

    /// A flat ring on the sand (an annulus of quads).
    static func annulus(_ b: RoomMeshBuilder, cx: Float, cz: Float, r0: Float, r1: Float, y: Float, color: V3, segs: Int = 28) {
        b.material = .plain
        for k in 0..<segs {
            let a0 = Float(k) / Float(segs) * 2 * .pi, a1 = Float(k + 1) / Float(segs) * 2 * .pi
            let p0 = V3(cx + r0 * cosf(a0), y, cz + r0 * sinf(a0)), p1 = V3(cx + r1 * cosf(a0), y, cz + r1 * sinf(a0))
            let p2 = V3(cx + r1 * cosf(a1), y, cz + r1 * sinf(a1)), p3 = V3(cx + r0 * cosf(a1), y, cz + r0 * sinf(a1))
            b.flatQuad(p0, p1, p2, p3, normal: V3(0, 1, 0), colors: [color, color, color, color])
        }
    }

    /// Where the ball will land, and the ring that shrinks onto it as the ball falls: tap when the ring meets the marker. Gold in the Perfect window.
    static func timingRing(_ r: VolleyRing, time: Float, into b: RoomMeshBuilder) {
        let e = r.tau - r.lead
        let inPerfect = abs(e) <= r.perfect, inGood = abs(e) <= r.good
        let late = e < -r.good
        ParkScenery.disc(b, cx: r.x, cz: r.z, radius: 0.30, y: 0.03, color: ParkShapes.srgb(0.50, 0.66, 0.78))   // your side's marker is cool blue
        annulus(b, cx: r.x, cz: r.z, r0: 0.27, r1: 0.31, y: 0.034, color: ParkShapes.srgb(1.0, 0.99, 0.95))
        let k = min(1, max(0, e / 1.1))
        let rad = 0.31 + 0.95 * k          // the ring's inner edge meets the marker's rim exactly at the ideal moment
        let col: V3 = inPerfect ? ParkShapes.srgb(1.0, 0.80, 0.18) : late ? ParkShapes.srgb(0.95, 0.48, 0.44) : inGood ? ParkShapes.srgb(0.99, 0.96, 0.78) : ParkShapes.srgb(1.0, 1.0, 1.0)
        let w: Float = inPerfect ? 0.085 : 0.05
        annulus(b, cx: r.x, cz: r.z, r0: rad, r1: rad + w, y: 0.038, color: col, segs: 36)
    }

    /// A fading string of small balls behind a fast ball.
    static func trail(_ pts: [SIMD3<Float>], into b: RoomMeshBuilder) {
        b.material = .plain
        for (k, p) in pts.enumerated() {
            let f = Float(k + 1) / Float(pts.count + 1)
            b.roundedBox(centre: p, half: SIMD3(repeating: VolleyTuning.ballR * (0.25 + 0.5 * f)), radius: VolleyTuning.ballR * 0.2, segments: 2, aoFloor: false,
                         color: simd_mix(ParkShapes.srgb(0.62, 0.80, 0.96), ParkShapes.srgb(1, 1, 1), SIMD3(repeating: f)))
        }
    }

    /// A puff of sand: a few soft discs that widen and sink as it ages (0...1).
    static func puff(x: Float, z: Float, age: Float, size: Float, into b: RoomMeshBuilder) {
        b.material = .plain
        let a = min(1, max(0, age))
        let col = simd_mix(ParkShapes.srgb(0.98, 0.90, 0.70), ParkShapes.srgb(0.90, 0.78, 0.55), SIMD3(repeating: a))
        for k in 0..<4 {
            let ang = Float(k) * 1.57 + size * 3
            let r = size * (0.15 + 0.5 * a)
            ParkScenery.disc(b, cx: x + cosf(ang) * r, cz: z + sinf(ang) * r * 0.7, radius: size * 0.22 * (1 - 0.6 * a), y: 0.04 + 0.28 * size * (1 - a) * (1 - a) * 0.0 + 0.10 * size * (1 - a), color: col)
        }
    }

    /// The ring at the feet of the Jelbie you steer, and a bobbing arrow over his head.
    static func controlMark(x: Float, z: Float, top: Float, time: Float, pop: Float = 0, into b: RoomMeshBuilder) {
        let col = ParkShapes.srgb(0.28, 0.78, 0.96)
        let pulse = 0.04 * sinf(time * 5) + 0.28 * pop * pop
        annulus(b, cx: x, cz: z, r0: 0.66 + pulse, r1: 0.74 + pulse, y: 0.045, color: col)
        b.material = .plain
        let first = b.mesh.vertices.count
        b.lathe(cx: 0, cz: 0, profile: [PP(r: 0.0, y: 0.0, nr: 0, ny: -1), PP(r: 0.13, y: 0.24, nr: 1, ny: 0.3), PP(r: 0.0, y: 0.24, nr: 0, ny: 1)], segments: 10, color: col)
        let dy = top + 0.42 + 0.06 * sinf(time * 5) + 0.3 * pop
        for i in first..<b.mesh.vertices.count { b.mesh.vertices[i].pos.x += x; b.mesh.vertices[i].pos.y += dy; b.mesh.vertices[i].pos.z += z }
    }

    static func frame(ball: VolleyBall) -> RoomMesh {
        let sb = RoomMeshBuilder()
        shadow(x: ball.pos.x, z: ball.z, height: ball.pos.y, into: sb)
        var m = build(centre: V3(ball.pos.x, ball.pos.y, ball.z), spin: ball.spin)
        let off = UInt32(sb.mesh.vertices.count)
        sb.mesh.vertices.append(contentsOf: m.vertices)
        sb.mesh.indices.append(contentsOf: m.indices.map { $0 + off })
        m = RoomMesh()
        return sb.mesh
    }
}
