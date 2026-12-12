//
//  GameCamera.swift
//  Fixed Nintendogs-style camera for the game screen: low (~18 deg), looking straight at the back wall.
//  Also the visible-floor bounds Bob (and the brain) must stay within.
//

import simd
import QuartzCore
import Foundation

enum GameCamera {
    /// The roaming camera. One Jelly keeps `baseEye` / `baseTarget` exactly; 2-3 Jellies get a wider pose (`configureRoom`), set once when the stage starts.
    nonisolated(unsafe) static var eye = baseEye                 // the pose in use: `roomEye` pulled back by the portrait-wide factor (see `camera(aspect:)`)
    nonisolated(unsafe) static var target = baseTarget
    nonisolated(unsafe) static var roomEye = baseEye             // the pose chosen by `configureRoom`, before the portrait widening
    /// Portrait widening for 2-3 Jellies (`-RoomWide 0|1|2`, default 2): horizontal coverage x1.35 (W1) or x1.6 (W2) over the room pose (A), by distance only
    /// (same angle, same fov, so the look and every close-up stay put). 0 = off. Landscape (aspect >= 1) is untouched.
    static var wideLaunch: Int { UserDefaults.standard.object(forKey: "RoomWide") == nil ? 2 : min(max(UserDefaults.standard.integer(forKey: "RoomWide"), 0), 2) }
    static func wideScale(_ w: Int) -> Float { w == 1 ? 1.35 : (w == 2 ? 1.6 : 1) }
    nonisolated(unsafe) static var roomWideScale: Float = 1
    nonisolated(unsafe) static var roomTarget = baseTarget
    /// W2 only: the camera rises this much (same angle) in portrait, so the room sits lower on screen and the empty foreground floor shrinks.
    static func wideLift(_ w: Int) -> Float { w == 2 ? 1.5 : 0 }
    nonisolated(unsafe) static var roomWideLift: Float = 0
    /// 1 up to a square window (aspect <= 1.0: every phone portrait, a tablet portrait), 0 from 1.2 up (a phone on its side, a tablet landscape), eased between:
    /// the same band as `framingAspect` and the close-ups, so the Spa street, the beach court and the close-ups switch together and a resizable window never jumps.
    /// (Phone aspects 0.46...0.56 and ~2.17 are exactly 1 and 0, as before.)
    static func portraitAmount(_ aspect: Float) -> Float { 1 - poseBlend(aspect) }
    /// Landscape measure for the close-up poses: 0 up to a square window (1.0), 1 from 1.2. Identity below 1.0 keeps every phone aspect and the widget's square exactly as before.
    static func poseBlend(_ aspect: Float) -> Float { landscapeBlend(aspect, from: 1.0, to: 1.2) }
    /// 1 on a tablet's portrait-ish windows (0.7...0.85), 0 on every phone portrait (<= 0.56 -> 0 below 0.6...0.7) and from square up (0 by 1.0), so a close-up can be made
    /// a little smaller there without touching a phone or the widget's square.
    static func tabletPortraitAmount(_ aspect: Float) -> Float { landscapeBlend(aspect, from: 0.6, to: 0.7) * (1 - landscapeBlend(aspect, from: 0.85, to: 0.95)) }
    /// 1 for the tablet aspects only (portrait 3:4 up to landscape 4:3 and a bit wider, 0.7 ... 1.6); 0 for every phone (<= 0.56, >= 2.0).
    static func tabletBand(_ aspect: Float) -> Float { landscapeBlend(aspect, from: 0.6, to: 0.7) * (1 - landscapeBlend(aspect, from: 1.7, to: 2.0)) }
    /// The room's portrait widening for 2-3 Jellies: 1 for every phone portrait (aspect <= 0.6), eased to 0 by 0.8, so a tablet (3:4 = 0.75, squarer windows) is not pulled
    /// far back (its width already shows ~1.6x what a phone's does). iPhone aspects (<= 0.56) are exactly 1, as before.
    static func roomWideAmount(_ aspect: Float) -> Float { 1 - landscapeBlend(aspect, from: 0.6, to: 0.8) }
    /// 0 up to `from`, 1 from `to`, smooth between: one continuous "how landscape" measure, so a resizable window never meets a hard switch.
    static func landscapeBlend(_ aspect: Float, from: Float = 0.8, to: Float = 1.2) -> Float { let t = min(max((aspect - from) / (to - from), 0), 1); return t * t * (3 - 2 * t) }
    static let baseEye = SIMD3<Float>(0, 7.2, 14)
    static let baseTarget = SIMD3<Float>(0, 0.0, -0.3)

    /// Roaming camera choices for 2-3 Jellies (`-RoomCam A|B`, default A). `current` is the one-Jelly pose.
    enum RoomCam: String { case current, A, B
        static var launch: RoomCam { RoomCam(rawValue: (UserDefaults.standard.string(forKey: "RoomCam") ?? "A").uppercased().replacingOccurrences(of: "CURRENT", with: "current")) ?? .A }
    }
    /// A: about 20% further out, same angle. B: about 15% further out and 9 degrees higher (more top-down). Both look at a point nearer the camera,
    /// so the rug and the play area sit nearer the screen centre.
    static let roomLookZ: Float = -1.0
    static func roomPose(_ o: RoomCam) -> (eye: SIMD3<Float>, target: SIMD3<Float>) {
        let v = baseEye - baseTarget, L = simd_length(v), e0 = atan2f(v.y, v.z)
        switch o {
        case .current: return (baseEye, baseTarget)
        case .A:
            let t = SIMD3<Float>(0, 0, roomLookZ)
            return (t + v * 1.2, t)
        case .B:
            let t = SIMD3<Float>(0, 0, roomLookZ), e = e0 + 9 * .pi / 180
            return (t + SIMD3(0, sinf(e), cosf(e)) * (L * 1.15), t)
        }
    }
    /// Sets the roaming camera and the floor the Jellies use for `count` Jellies. Call before the brains are made (`forGame` reads `roamRect`).
    static func configureRoom(count: Int, option: RoomCam = RoomCam.launch, wide: Int = wideLaunch) {
        roamFloor = nil; RoomLayout.setFront(z: RoomLayout.maxZ)          // (a new set-up: the old fixed floor until `refreshRoam`)
        playFrame = false; playFrameView = nil          // (and no Play frame left over from an earlier play: PlayToss sets it again with its own `begin`)
        // (2026-11-11: the wide room view is the home view at ANY Jelbie count; `count` no longer picks the pose. Only the explicit `-RoomCam current` keeps the old close pose.)
        if option == .current {
            eye = baseEye; target = baseTarget; roomEye = baseEye; roomTarget = baseTarget; roomWideScale = 1; roomWideLift = 0
            walkMaxZ = 3.0; arenaCenter = SIMD2(0, 0.5); arenaRadius = 3.3; roamRect = (SIMD2(-2.2, -2.3), SIMD2(2.2, 3.1)); roamRectWide = (SIMD2(-3.2, -2.6), SIMD2(3.2, 3.1))
            return
        }
        let p = roomPose(option)
        eye = p.eye; target = p.target; roomEye = p.eye; roomTarget = p.target; roomWideScale = wideScale(wide); roomWideLift = wideLift(wide)
        walkMaxZ = 3.6; arenaCenter = SIMD2(0, 0.8); arenaRadius = 3.9      // the foreground floor is used too
        roamRect = (SIMD2(-2.2, -2.3), SIMD2(2.2, 3.5)); roamRectWide = (SIMD2(-3.2, -2.6), SIMD2(3.2, 3.5))
    }
    nonisolated(unsafe) static var roamRect: (min: SIMD2<Float>, max: SIMD2<Float>) = (SIMD2(-2.2, -2.3), SIMD2(2.2, 3.1))
    /// The wander pick's box (2026-10-18): wider than the frame; goals the frame clamp would drag in are rejected, so the whole visible floor is used.
    nonisolated(unsafe) static var roamRectWide: (min: SIMD2<Float>, max: SIMD2<Float>) = (SIMD2(-3.2, -2.6), SIMD2(3.2, 3.1))

    nonisolated(unsafe) static var lastFocusLog = SIMD3<Float>(repeating: .nan)
    static let fovY: Float = 34 * .pi / 180
    /// The aspect the close-up poses (focus, bath, race) are SIZED for. A phone on its side (aspect >= 1.2) keeps the portrait framing's height, so the Jelly / track is
    /// the same size on the screen's short side and the extra width shows more room, not a face-filling zoom. Below that nothing changes (portrait, the widget's square).
    static let landscapeFramingAspect: Float = 0.56
    /// Continuous: identity up to 1.0 (every phone portrait, a tablet portrait, the widget's square), eased to the landscape height by 1.2 (a phone on its side, a tablet landscape).
    static func framingAspect(_ a: Float) -> Float { let l = poseBlend(a); return a + (landscapeFramingAspect - a) * l }
    /// The Waddle Sprint's framing aspect: `framingAspect`, and on a tablet's landscape the track gets its own width (0.96) instead of the phone's 0.56, so it is not a narrow
    /// corridor in the middle of a 4:3 screen. Phones (>= 2.0) and every aspect <= 1.0 are `framingAspect` exactly.
    static func raceFramingAspect(_ a: Float) -> Float { framingAspect(a) + 0.4 * poseBlend(a) * tabletBand(a) }
    /// Camera elevation of the straight track: 19 deg on a phone; 3 deg higher on a tablet so the finish gantry's banner (3.9 u up, between the eye and the starting
    /// racers) passes above their feet, not across them.
    static func raceElevation(aspect a: Float) -> Float { raceElevation + 3 * .pi / 180 * tabletBand(a) }
    // MARK: Bath close-up

    /// Close-up of Bob in the washtub: one source of truth, `BathSet.closeUpPose`.
    static func bathPose(aspect: Float) -> (eye: SIMD3<Float>, target: SIMD3<Float>) { BathSet.closeUpPose(aspect: aspect) }

    /// Key light for the room (toward the light): front, upper left. Fixed, since the camera is.
    static let keyDir = simd_normalize(SIMD3<Float>(-0.5, 0.8, 0.55))
    /// Default portrait aspect (iPhone 17 Pro Max); the stage updates this from its real size.
    /// Guarded: a value that is not finite or not above 0 (a zero-height layout pass) is refused and the old value kept, so no writer can leave inf / NaN / 0 behind. Every real aspect (0.46 ... 2.17) passes untouched.
    nonisolated(unsafe) static var aspect: Float = 440.0 / 956.0 { didSet { if !(aspect.isFinite && aspect > 0) { aspect = oldValue } } }

    /// `focus` 0 = the normal low room camera; 1 = the focus-mode close-up on the front spot (see `focusPose`); in between the two poses are blended.
    /// `gamePose` true = the pose the GAME shows: Photo mode's / the species picker's orbit (PhotoCam) and the contact capture pose (ContactDemo.pose) are left out.
    /// The roaming floor is built with it (`refreshRoam`), so a rebuild while one of them is on still gives the floor of the room the player comes back to.
    static func camera(aspect: Float, focus: Float = 0, bath: Float = 0, race: Float = 0, drillAt: SIMD3<Float>? = nil, raceFollow: RaceFollowPose? = nil,
                       show: Float = 0, showFrame: ShowFrame? = nil, gamePose: Bool = false) -> CameraState {
        self.aspect = aspect
        if groomOn { let p = groomPose(aspect: aspect); eye = p.eye; target = p.target; roomEye = p.eye; roomTarget = p.target; roomWideScale = 1 }          // the Jelly Spa street (Groomer/GroomRoom.swift)
        if beachOn { let p = beachPose(aspect: aspect); eye = p.eye; target = p.target; roomEye = p.eye; roomTarget = p.target; roomWideScale = 1 }          // the volleyball beach (Volley/VolleyScene.swift)
        if roomWideScale != 1 {
            let pa = roomWideAmount(aspect), lift = SIMD3<Float>(0, roomWideLift * pa, 0)
            target = roomTarget + lift
            eye = roomTarget + (roomEye - roomTarget) * (1 + (roomWideScale - 1) * pa) + lift
        }
        if parkRoamMaxZ != nil {
            if campCap != nil, campZoomOut != 0 { eye = target + (eye - target) * (1 + campZoomOut * (1 - poseBlend(aspect))) }          // (the bigger Camp yard in portrait: Park/CampScenery.swift)
            let (pull, lower) = parkLandscapeFrame(aspect: aspect)          // the park on a phone's side: closer and a little lower (Park/ParkRoom.swift); (0, 0) in portrait, so that pose is untouched
            if pull != 0 || lower != 0 { eye = parkLandscapeEye(eye: eye, target: target, pull: pull, lower: lower) }
            let d = parkPan(aspect: aspect) + campCardPan(aspect: aspect); eye += d; target += d
        }          // the park only: pan so the roam floor's front edge sits low on the screen (Park/ParkRoom.swift)
        var e = eye, t = target, up = SIMD3<Float>(0, 1, 0)
        if focus != 0 {
            let p = focusSpots.isEmpty ? focusPose(aspect: aspect) : focusPose(aspect: aspect, spots: focusFramed.count == focusSpots.count ? focusFramed : focusSpots)
            e += (p.eye - e) * focus
            t += (p.target - t) * focus
            if DevArgs.enabled, focus == 1, p.eye != lastFocusLog { lastFocusLog = p.eye; NSLog("[cuddle] aspect %.4f focus eye %.5f %.5f %.5f target %.5f %.5f %.5f", aspect, p.eye.x, p.eye.y, p.eye.z, p.target.x, p.target.y, p.target.z) }
        }
        if playBlend != 0 {                                 // Play mode (Play/PlayToss.swift): a lower, nearer view facing the Jelbies, the front of the floor left free for the ball's return
            let p = playPose(eye: e, target: t, aspect: aspect)
            let k = playBlend * (parkRoamMaxZ == nil ? PlayTuning.camZoom : 1)          // (`PlayTuning.camZoom`: 0 = the room's own camera ... 1 = the old play view; the park keeps the old view)
            e += (p.eye - e) * k
            t += (p.target - t) * k
        }
        if wallEditBlend != 0 {                             // the wall picture editor (Room/GameCamera+Wall.swift): on a phone on its side the view rises to show the whole band above the windows; 0 = nothing here runs
            let p = wallEditPose(eye: e, target: t, aspect: aspect)
            e += (p.eye - e) * wallEditBlend
            t += (p.target - t) * wallEditBlend
        }
        if trophyBlend != 0 {                               // looking at one trophy on the wall (Trophies/TrophyCase.swift): 0 = nothing here runs
            let p = trophyPose(aspect: aspect)
            e += (p.eye - e) * trophyBlend
            t += (p.target - t) * trophyBlend
        }
        if bath != 0 {                                      // the clean-up close-up: snapped under the white fade (0 or 1), never blended on screen
            let p = bathPose(aspect: aspect)
            e += (p.eye - e) * bath
            t += (p.target - t) * bath
        }
        if race != 0 {                                      // the Waddle Sprint track: a fixed wide frame, snapped under the white fade (0 or 1)
            if let f = raceFollow, drillAt == nil {          // a curved course: the follow camera (Race/RaceCamera.swift), banking into the bends
                let p = f.camera(aspect: aspect)
                e += (p.eye - e) * race; t += (p.target - t) * race; up = p.up
            } else {
                let p = drillAt.map { drillPose(aspect: aspect, at: $0) } ?? racePose(aspect: aspect)      // the practice drill follows its Jelly closer
                e += (p.eye - e) * race
                t += (p.target - t) * race
            }
        }
        if show != 0 {                                      // the Jelly Show's stage: the focus close-up's maths on the stage spots, snapped under the white fade
            let p = showPose(aspect: aspect, frame: showFrame ?? .look)
            e += (p.eye - e) * show
            t += (p.target - t) * show
        }
        if roomFrameW > 0.0005, focus == 0, playBlend == 0 { (e, t) = { let p = roomFramePose(aspect: aspect, e: e, t: t); return (p.eye, p.target) }() }
        if PhotoCam.active, !gamePose { (e, t) = PhotoCam.apply(eye: e, target: t) }
        if !gamePose, (RoomSwipe.yaw != 0 || RoomSwipe.pitch != 0) { e = RoomSwipe.apply(eye: e, target: t) }          // the room swipe (Room/RoomSwipe.swift): a little yaw about the room's centre
        if !gamePose, let p = ContactDemo.pose { e = p.eye; t = p.target }          // capture aid (-ContactCam perp|top): a pose tracked on the cast, Melon/ContactDemo.swift          // Photo mode: orbit / zoom / pan over the game pose
        var c = CameraState()
        c.view = M4.lookAt(eye: e, at: t, up: up)
        c.viewProj = M4.mul(M4.perspective(fovy: fovY, aspect: aspect, near: 0.3, far: race != 0 ? 260 : 60), c.view)      // the track's far hills and sky wall are ~100 u away
        c.invViewProj = M4.invert(c.viewProj)
        c.pos = e
        c.fwd = simd_normalize(t - e)
        return c
    }

    // MARK: Play mode

    /// 0 = the room camera, 1 = the play view (eased by `PlayToss`; global like `focusSpots`, so the hearts and the floor<->screen maths follow it).
    nonisolated(unsafe) static var playBlend: Float = 0
    /// The play view from the room pose: the target moves forward and a touch up, the eye comes in and down, so the Jelbies stand in the upper-middle of the
    /// screen and the near floor (where the ball comes back) fills the lower third. A phone on its side keeps the portrait framing height.
    static func playPose(eye e: SIMD3<Float>, target t: SIMD3<Float>, aspect: Float) -> (eye: SIMD3<Float>, target: SIMD3<Float>) {
        let w = poseBlend(aspect)       // landscape (continuous; 0 or 1 on every phone and the same 1.0...1.2 band as the close-ups)
        let elev: Float = (35 - 5 * w) * .pi / 180
        var dist: Float = 13.5 - 5.0 * w
        var tt = SIMD3<Float>(0, 0.6, 1.1 + 0.1 * w)
        if parkRoamMaxZ != nil { dist *= 1.7; tt = SIMD3(0, 0.3, parkLookZ - 0.5 + 0.1 * w) }          // the park (ParkRoom.swift): the same low view from a little further back, centred on the lawn (its back edge is z -3.4, the room's -2.4)
        return (tt + SIMD3<Float>(0, sinf(elev), cosf(elev)) * dist, tt)
    }

    // MARK: Screen <-> floor (arrange mode, tests)

    /// The floor point (x, z) under a screen point of a view of `size` (the room camera), or nil when the ray misses the floor. The inverse of `screenPoint`.
    /// `gamePose` true: read through the game's own pose (see `camera`), whatever Photo mode, the species picker or the contact capture pose are doing.
    static func floorPoint(screen: CGPoint, size: CGSize, gamePose: Bool = false) -> SIMD2<Float>? {
        guard size.width > 1, size.height > 1 else { return nil }
        let cam = camera(aspect: Float(size.width / size.height), gamePose: gamePose)
        let ndc = SIMD2<Float>(Float(screen.x / size.width) * 2 - 1, 1 - Float(screen.y / size.height) * 2)
        let ray = unproject(ndc: ndc, invViewProj: cam.invViewProj)
        guard abs(ray.d.y) > 1e-4 else { return nil }
        let t = -ray.o.y / ray.d.y
        guard t > 0 else { return nil }
        let p = ray.o + ray.d * t
        return SIMD2(p.x, p.z)
    }

    /// Where a floor point (x, z; at height `y`) lands on the screen of a view of `size`; nil when it is behind the camera.
    static func screenPoint(floor: SIMD2<Float>, y: Float = 0, size: CGSize) -> CGPoint? {
        guard size.width > 1, size.height > 1 else { return nil }
        let cam = camera(aspect: Float(size.width / size.height))
        let c = cam.viewProj * SIMD4<Float>(floor.x, y, floor.y, 1)
        guard c.w > 1e-4 else { return nil }
        return CGPoint(x: CGFloat((c.x / c.w * 0.5 + 0.5)) * size.width, y: CGFloat((1 - (c.y / c.w * 0.5 + 0.5))) * size.height)
    }

    // MARK: Race track (Jelly Circuit)

    /// Camera elevation over the track (rad) and the z the view is centred on (a third of the way up the track).
    static let raceElevation: Float = 19 * .pi / 180
    static let raceTargetZ: Float = RaceTuning.startZ + RaceTuning.length * 0.40
    /// Half the width (world units) the frame must hold at the finish line, which is the nearest thing: three lanes, a body either side and the gantry;
    /// it fills `raceFill` of the screen's half width there.
    static let raceHalfWidth: Float = 3.5, raceFill: Float = 0.94
    /// One static frame for the whole sprint: behind the finish line, looking back down the track (the Jellies run toward the camera, faces to the viewer).
    /// Portrait phones are tall and narrow, so the track runs along the screen's height; the distance is set by the width it must hold at the finish line.
    static func racePose(aspect: Float) -> (eye: SIMD3<Float>, target: SIMD3<Float>) {
        let th = tanf(fovY / 2)
        let toFinish = raceHalfWidth / (raceFill * th * max(raceFramingAspect(aspect), 0.2))                    // depth of the finish line along the view axis
        let el = raceElevation(aspect: aspect)
        let dist = toFinish + (RaceTuning.finishZ - raceTargetZ) * cosf(el)
        let t = SIMD3<Float>(0, 0.4, raceTargetZ)
        return (t + SIMD3(0, sinf(el), cosf(el)) * dist, t)
    }

    // MARK: Drill follow camera (Rhythm Steps)

    /// Distance from the followed Jelly to the eye. The race frame is ~33 u from the middle of the track; this is ~2.1x closer (2.5x at the start line), so the Jelly is that much bigger.
    static let drillDistance: Float = 16
    /// Where the Jelly sits on screen, measured from the top (0...1): above the prompt strip and the foot buttons, below the stat card.
    static let drillScreenY: Float = 0.40
    /// The race's elevation, the Jelly framed at `drillScreenY`. `at` is the Jelly's centroid on the track. The race camera is untouched.
    static func drillPose(aspect: Float, at: SIMD3<Float>) -> (eye: SIMD3<Float>, target: SIMD3<Float>) {
        let th = tanf(fovY / 2)
        let drop = (0.5 - drillScreenY) * 2 * th * drillDistance             // the target sits below the Jelly by this much, so he rides high
        let dir = SIMD3<Float>(0, sinf(raceElevation), cosf(raceElevation))
        let up = SIMD3<Float>(0, cosf(raceElevation), -sinf(raceElevation))
        let t = SIMD3<Float>(at.x, 0.45, at.z) - up * drop
        return (t + dir * drillDistance + up * drop, t)
    }

    // MARK: Focus close-up

    /// Share of the screen width Bob's body (2R wide) fills in the close-up. A portrait phone is about as tall as Bob is wide, so the
    /// width, not the height, limits the zoom: ~36% of the screen height at 0.86 of the width.
    static let focusWidthFill: Float = 0.86
    /// Where Bob's middle sits on screen (0 top ... 1 bottom): a little above centre, the actions dock takes the bottom.
    static let focusBodyScreenY: Float = 0.44
    /// A tour card over the close-up (Melon/MelonStage.swift sets both, GameCare+CardKeepOut.swift computes them): the card's frame grown by 12 pt, as fractions of the window, and a weight 0...1 that eases in / out
    /// (0 = no card: the pose is EXACTLY the plain close-up). The close-up body (head + ears / antenna / hat allowance, hands and arms to each side) is moved and, when needed, made smaller so it lies in the largest
    /// free part of the screen (above, below, left or right of the card), and his feet stay above the bottom controls.
    nonisolated(unsafe) static var focusAvoid: CGRect = .zero
    nonisolated(unsafe) static var focusAvoidW: Float = 0
    /// `focusHeadNow`: the room kept above the head (world units): 0.02 for a plain head, 0.36 for Matcha's antennas (species 2: stalk 0.30 + ball 0.08 above the head surface). Set by GameCare while a tour card is up.
    nonisolated(unsafe) static var focusHeadNow: Float = 0.02
    static let focusHeadAllowance: Float = 0.3, focusArmReach: Float = 0.15, focusFeetLimit: Float = 0.80, focusEdge: Float = 0.02, focusMinScale: Float = 0.55
    // MARK: The room framed in the free part of the screen (a tour card with no free floor)

    /// A tour card so big that no standing Jelmiko clears it (the phone-sideways intro, the SE finale): the room camera pulls back and slides so the rug's Jelmiko (whole body and his ring) and the front of the floor lie in
    /// this rectangle (window fractions; GameCare+CardKeepOut.swift sets it), eased by `roomFrameW` (0 = the plain pose, EXACTLY; the stage eases it over ~0.4 s). `roomFrameRing` is the ring's radius as window fractions.
    nonisolated(unsafe) static var roomFrame: CGRect = .zero
    nonisolated(unsafe) static var roomFrameW: Float = 0
    nonisolated(unsafe) static var roomFrameRing: CGSize = .zero
    nonisolated(unsafe) static var roomFrameHeadFree = false          // the free band is too short for a whole Jelmiko and his ring: his feet and the middle of his body must lie in it, his head may pass behind the card
    static let roomFrameMinScale: Float = 0.8          // (never pulled back further: slide first; beyond the room only a sliver of wall-coloured clear shows)

    /// Window-fraction box of what must fit: the rug Jelmiko's body and ring, and the feet at the front middle of the floor.
    static func roomFrameEnvelope(aspect: Float, e: SIMD3<Float>, t: SIMD3<Float>) -> CGRect? {
        let vp = M4.mul(M4.perspective(fovy: fovY, aspect: aspect, near: 0.3, far: 60), M4.lookAt(eye: e, at: t, up: SIMD3(0, 1, 0)))
        let b = roamRectWide, cx = (b.min.x + b.max.x) / 2, cz = b.min.y + (b.max.y - b.min.y) * 0.45
        var lo = CGPoint(x: 9, y: 9), hi = CGPoint(x: -9, y: -9)
        func add(_ p: SIMD3<Float>, padX: CGFloat = 0, padY: CGFloat = 0) -> Bool {
            let c = vp * SIMD4<Float>(p.x, p.y, p.z, 1)
            guard c.w > 1e-4 else { return false }
            let fx = CGFloat(c.x / c.w * 0.5 + 0.5), fy = CGFloat(0.5 - c.y / c.w * 0.5)
            lo.x = min(lo.x, fx - padX); lo.y = min(lo.y, fy - padY); hi.x = max(hi.x, fx + padX); hi.y = max(hi.y, fy + padY)
            return true
        }
        for dx in [-(BobShape.R + focusArmReach), BobShape.R + focusArmReach] { for y in (roomFrameHeadFree ? [Float(0), BobShape.H * 0.5] : [Float(0), BobShape.H + 0.1]) { if !add(SIMD3(cx + dx, y, cz)) { return nil } } }
        if !roomFrameHeadFree, !add(SIMD3(cx, BobShape.H * 0.5, cz), padX: roomFrameRing.width, padY: roomFrameRing.height) { return nil }
        return CGRect(x: lo.x, y: lo.y, width: hi.x - lo.x, height: hi.y - lo.y)
    }

    /// The pose that puts `roomFrameEnvelope` inside `roomFrame`: pull back (never under `roomFrameMinScale`), then slide along the camera's own up / right. Weight 0 returns the plain pose.
    static func roomFramePose(aspect: Float, e e0: SIMD3<Float>, t t0: SIMD3<Float>) -> (eye: SIMD3<Float>, target: SIMD3<Float>) {
        let w = min(max(roomFrameW, 0), 1), F = roomFrame
        guard w > 0.0005, F.width > 0.05, F.height > 0.05 else { return (e0, t0) }
        var e = e0, t = t0, off = e0 - t0
        for _ in 0..<6 {
            guard let E = roomFrameEnvelope(aspect: aspect, e: e, t: t) else { break }
            let k = min(1, Float(F.width / max(E.width, 0.001)), Float(F.height / max(E.height, 0.001)))
            if k < 0.995 { off *= 1 / max(k, 0.85); e = t + off; if simd_length(off) > simd_length(e0 - t0) / roomFrameMinScale { off = simd_normalize(off) * simd_length(e0 - t0) / roomFrameMinScale; e = t + off } }
            guard let E2 = roomFrameEnvelope(aspect: aspect, e: e, t: t) else { break }
            var dx: CGFloat = 0, dy: CGFloat = 0
            if E2.minX < F.minX { dx = F.minX - E2.minX } else if E2.maxX > F.maxX { dx = F.maxX - E2.maxX }
            if E2.maxY > F.maxY { dy = F.maxY - E2.maxY } else if E2.minY < F.minY { dy = F.minY - E2.minY }
            if abs(dx) < 0.002, abs(dy) < 0.002, k >= 0.995 { break }
            let fwd = simd_normalize(t - e), right = simd_normalize(simd_cross(fwd, SIMD3<Float>(0, 1, 0))), up = simd_cross(right, fwd)
            let visH = 2 * simd_length(t - e) * tanf(fovY / 2)
            let d = up * (Float(dy) * visH) - right * (Float(dx) * visH * aspect)          // (content down = camera up; content right = camera left)
            e += d; t += d
        }
        return (e0 + (e - e0) * w, t0 + (t - t0) * w)
    }

    /// Camera elevation in the close-up (rad): low, like the room camera, so the room stays softly visible behind him.
    static let focusElevation: Float = 0.17

    /// Eye / target of the close-up: centred on the front spot, facing him.
    static func focusPose(aspect: Float, spot: SIMD2<Float> = callSpot, closeUp: Bool = true) -> (eye: SIMD3<Float>, target: SIMD3<Float>) {
        let visW = 2 * BobShape.R / (focusWidthFill - 0.16 * tabletPortraitAmount(aspect))          // a tablet's portrait: a little looser (he would be ~62% of the screen height)
        var visH = visW / max(framingAspect(aspect), 0.2)
        if closeUp { let k = cuddleLandK(aspect); if k != 0 { visH += (cuddleLandVisH(aspect: aspect, span: 0) - visH) * k } }          // a phone on its side: closer (2026-11-22); portrait k = 0, untouched
        let dist = visH / (2 * tanf(fovY / 2))
        let mid = 0.5 * BobShape.H
        let ty = mid - (0.5 - focusBodyScreenY) * visH           // below his middle -> he sits above the screen centre
        let t0 = SIMD3<Float>(spot.x, ty, spot.y)
        let e = t0 + SIMD3<Float>(0, sinf(focusElevation), cosf(focusElevation)) * dist
        let t = t0
        if closeUp, focusAvoidW > 0.0005, focusAvoid.width > 0, focusAvoid.height > 0 {
            let full = focusAvoidPose(aspect: aspect, spot: spot, e: e, t: t, visH: visH)
            let w = min(focusAvoidW, 1)
            return (e + (full.eye - e) * w, t + (full.target - t) * w)
        }
        return (e, t)
    }

    /// The close-up pose that keeps the body 12 pt clear of the tour card (see `focusAvoid`): shrink to fit the biggest free part of the screen, then slide only as far as needed.
    static func focusAvoidPose(aspect: Float, spot: SIMD2<Float>, e e0: SIMD3<Float>, t t0: SIMD3<Float>, visH visH0: Float) -> (eye: SIMD3<Float>, target: SIMD3<Float>) {
        let a = focusAvoid, m = CGFloat(focusEdge)
        // the free parts of the screen (fractions): above, below (feet above the dock), left, right of the card; the biggest one wins
        let cands: [CGRect] = [
            CGRect(x: m, y: m, width: 1 - 2 * m, height: a.minY - m),
            CGRect(x: m, y: a.maxY, width: 1 - 2 * m, height: CGFloat(focusFeetLimit) - a.maxY),
            CGRect(x: m, y: m, width: a.minX - m, height: CGFloat(focusFeetLimit) - m),
            CGRect(x: a.maxX, y: m, width: 1 - m - a.maxX, height: CGFloat(focusFeetLimit) - m)]
        guard let F = cands.filter({ $0.width > 0.05 && $0.height > 0.05 }).max(by: { $0.width * $0.height * 1.0 < $1.width * $1.height }) else { return (e0, t0) }
        var e = e0, t = t0, visH = visH0
        var off = e0 - t0                       // eye offset from the target (length = distance)
        func env() -> CGRect? {
            let vp = M4.mul(M4.perspective(fovy: fovY, aspect: aspect, near: 0.3, far: 60), M4.lookAt(eye: e, at: t, up: SIMD3(0, 1, 0)))
            var lo = CGPoint(x: 9, y: 9), hi = CGPoint(x: -9, y: -9)
            for dx in [-(BobShape.R + focusArmReach), BobShape.R + focusArmReach] { for y in [Float(0), BobShape.H + focusHeadNow] {
                let c = vp * SIMD4<Float>(spot.x + dx, y, spot.y, 1)
                guard c.w > 1e-4 else { return nil }
                let fx = CGFloat(c.x / c.w * 0.5 + 0.5), fy = CGFloat(0.5 - c.y / c.w * 0.5)
                lo.x = min(lo.x, fx); lo.y = min(lo.y, fy); hi.x = max(hi.x, fx); hi.y = max(hi.y, fy)
            } }
            return CGRect(x: lo.x, y: lo.y, width: hi.x - lo.x, height: hi.y - lo.y)
        }
        for _ in 0..<4 {
            guard let E = env() else { break }
            let k = min(1, Float(F.width / max(E.width, 0.001)), Float(F.height / max(E.height, 0.001)))
            if k < 0.999 { let kk = max(k, focusMinScale); off = off * (1 / kk); e = t + off; visH /= kk }          // (farther away = smaller; never under `focusMinScale` of the plain size)
            guard let E2 = env() else { break }
            var dx: CGFloat = 0, dy: CGFloat = 0
            if E2.minX < F.minX { dx = F.minX - E2.minX } else if E2.maxX > F.maxX { dx = F.maxX - E2.maxX }
            if E2.minY < F.minY { dy = F.minY - E2.minY } else if E2.maxY > F.maxY { dy = F.maxY - E2.maxY }
            if abs(dx) < 0.002, abs(dy) < 0.002, k >= 0.999 { break }
            t.x -= Float(dx) * visH * aspect; e.x -= Float(dx) * visH * aspect
            t.y += Float(dy) * visH; e.y += Float(dy) * visH          // (the body must go DOWN the screen: the camera goes up)
        }
        return (e, t)
    }

    // MARK: Cuddle close-up on a phone on its side (2026-11-22: "the cuddle in horizontal is too far")
    /// `-CuddleLandOld 1` (dev builds) puts the old landscape framing back, for before / after captures.
    static let cuddleLandOld: Bool = DevArgs.enabled && UserDefaults.standard.integer(forKey: "CuddleLandOld") > 0
    /// 0 in portrait, a square window and every tablet aspect (the old maths stays exactly); 1 on a phone on its side.
    static func cuddleLandK(_ aspect: Float) -> Float { cuddleLandOld ? 0 : poseBlend(aspect) * (1 - tabletBand(aspect)) }
    /// The row (outer centres `span` apart plus one body) fills this share of the screen width, and no body is taller than `cuddleLandMaxBodyH` of the screen height.
    static let cuddleLandRowFill: Float = 0.6, cuddleLandMaxBodyH: Float = 0.6
    /// Visible world height (at the focus depth) of the landscape cuddle: the row's width target, but never closer than the height cap (one Jelly alone).
    static func cuddleLandVisH(aspect: Float, span: Float) -> Float {
        let byWidth = (span + 2 * BobShape.R) / (cuddleLandRowFill * max(aspect, 0.2))
        return max(byWidth, BobShape.H / cuddleLandMaxBodyH)
    }

    // MARK: Focus close-up of several Jellies ("Everyone, come here")

    /// The spots (x, z) of every focused Jelly while the close-up frames more than one; empty = the one-Jelly close-up on `callSpot`.
    /// Set by GameCare when the focus begins and cleared when the camera is home (the hearts / bubbles project through `camera`, so it is global like `aspect`).
    nonisolated(unsafe) static var focusSpots: [SIMD2<Float>] = []
    /// Where the focused Jellies REALLY stand while the group close-up is on (GameCare eases it toward their floor positions): the camera frames these, not the line-up slots,
    /// so a body that stopped off its slot (or was pushed apart by the skin wall) is still inside the picture. Same count as `focusSpots`, or empty = frame the slots.
    nonisolated(unsafe) static var focusFramed: [SIMD2<Float>] = []
    /// Share of the screen width the row of Jellies fills in the wide close-up (a little looser than the single one), and how many body widths (2R) the outermost
    /// centres get as room each side (a wide body: ears, limbs, a necklace, a hat) so the whole body is inside with a margin.
    static let focusRowTabletWiden: Float = 0.4
    static let focusRowFill: Float = 0.88, focusRowBodyRoom: Float = 1.2
    /// Where the row's middle sits on screen (0 top ... 1 bottom): lower than the single close-up so the pulled-back camera does not see past the room's near edge.
    static let focusRowScreenY: Float = 0.46
    /// Distance between neighbouring Jellies' centres in the "everyone" row (body width 2R plus a gap).
    static let focusRowSpacing: Float = 1.15
    /// How far behind the front Jelly the two side ones stand (a shallow group-photo arc), and the hard gap between Jellies while the group is on.
    static let focusRowBack: Float = 0.35, focusRowGap: Float = 1.0

    /// Where each of `ids` stands in the "everyone" row: abreast on the front line, in id order, centred on the call spot.
    /// Index 0 is the front Jelly (centre, on the call spot); the rest alternate left, right, a little behind.
    static func focusRowSpots(count n: Int, anchor: SIMD2<Float> = callSpot, spacing: Float = focusRowSpacing) -> [SIMD2<Float>] {
        (0..<max(n, 0)).map { k in
            if k == 0 { return anchor }
            let side: Float = k % 2 == 1 ? -1 : 1, rank = Float((k + 1) / 2)
            return SIMD2(anchor.x + side * rank * spacing, anchor.y - focusRowBack)
        }
    }

    /// The exact row a preview group is born on and `FocusGroup.begin` lines up on (one place, so they cannot drift). One spot = the old single close-up spot.
    static func previewRowSpots(count n: Int, spacing: Float = focusRowSpacing) -> [SIMD2<Float>] {
        guard n > 1 else { return [FreeFloor.nearest(to: callSpot)] }
        let offs = focusRowSpots(count: n, anchor: .zero, spacing: spacing)
        return focusRowSpots(count: n, anchor: FreeFloor.nearest(to: callSpot, all: offs), spacing: spacing)
    }
    /// The pick page's row (the Adoption Center only): wider apart than the game's "everyone" row (a body is 2R = 1.4 wide) so the three never overlap, wings and tails included.
    static let pickRowSpacing: Float = 1.5
    static func pickRowSpots(count n: Int) -> [SIMD2<Float>] { previewRowSpots(count: n, spacing: pickRowSpacing) }

    /// Where one body of a group close-up appears on the stage view (all 0...1 of the view, y down): feet, middle, top, and the body's width.
    struct RowProjection: Equatable { var foot: SIMD2<Float>; var mid: SIMD2<Float>; var top: SIMD2<Float>; var bodyW: Float }

    /// Projects the standing spots of a group close-up (the picker's stage; `PhotoCam` applied when it is on) into the stage view, so SwiftUI can draw tap bands, chips,
    /// a ring and a pedestal exactly where the Metal view draws the bodies. Pure: no ray casts into the renderer.
    static func projectRow(spots: [SIMD2<Float>], aspect: Float = 1) -> [RowProjection] {
        let p = spots.count > 1 ? focusPose(aspect: aspect, spots: spots, closeUp: false) : focusPose(aspect: aspect, spot: spots.first ?? callSpot, closeUp: false)
        let (e, t) = PhotoCam.active ? PhotoCam.apply(eye: p.eye, target: p.target) : p
        let vp = M4.mul(M4.perspective(fovy: fovY, aspect: aspect, near: 0.3, far: 60), M4.lookAt(eye: e, at: t, up: SIMD3(0, 1, 0)))
        let fwd = simd_normalize(t - e), right = simd_normalize(simd_cross(fwd, SIMD3(0, 1, 0)))
        func scr(_ w: SIMD3<Float>) -> SIMD2<Float> { let c = vp * SIMD4<Float>(w.x, w.y, w.z, 1); return SIMD2(c.x / c.w * 0.5 + 0.5, 0.5 - c.y / c.w * 0.5) }
        return spots.map { s in
            let b = SIMD3<Float>(s.x, 0, s.y)
            return RowProjection(foot: scr(b), mid: scr(b + SIMD3(0, 0.5 * BobShape.H, 0)), top: scr(b + SIMD3(0, BobShape.H, 0)),
                                 bodyW: abs(scr(b + right * BobShape.R).x - scr(b - right * BobShape.R).x))
        }
    }

    /// Eye / target framing every spot: the row's width (plus a body) fills the screen; a single spot is exactly `focusPose(spot:)`.
    static func focusPose(aspect: Float, spots: [SIMD2<Float>], closeUp: Bool = true) -> (eye: SIMD3<Float>, target: SIMD3<Float>) {
        guard spots.count > 1 else { return focusPose(aspect: aspect, spot: spots.first ?? callSpot, closeUp: closeUp) }
        var lo = spots[0], hi = spots[0]
        for s in spots { lo = simd_min(lo, s); hi = simd_max(hi, s) }
        let mid = (lo + hi) * 0.5
        let visW = (hi.x - lo.x + 2 * BobShape.R * focusRowBodyRoom) / focusRowFill
        // a tablet's landscape (~1.33): the row gets its own width (framing 0.96, not the phone's 0.56) so the trio fills ~64% of the screen, not ~37%. tabletBand is 0 for phones / 1.0.
        var visH = visW / max(framingAspect(aspect) + focusRowTabletWiden * poseBlend(aspect) * tabletBand(aspect), 0.2)
        if closeUp { let k = cuddleLandK(aspect); if k != 0 { visH += (cuddleLandVisH(aspect: aspect, span: hi.x - lo.x) - visH) * k } }
        let dist = visH / (2 * tanf(fovY / 2))
        let ty = 0.5 * BobShape.H - (0.5 - focusRowScreenY) * visH
        let t = SIMD3<Float>(mid.x, ty, hi.y)
        let e = t + SIMD3<Float>(0, sinf(focusElevation), cosf(focusElevation)) * dist
        return (e, t)
    }

    // MARK: The Jelly Show's stage

    /// Eye / target framing the show's spots: the row's width (plus a body) fills `frame.fill` of the screen width, the bodies' middle sits at
    /// `frame.screenY`; the camera stays as low as the close-up so the backdrop fills the picture. A phone on its side keeps the portrait height.
    static func showPose(aspect: Float, frame: ShowFrame) -> (eye: SIMD3<Float>, target: SIMD3<Float>) {
        let spots = frame.spots.isEmpty ? [ShowStage.playerSpot] : frame.spots
        var lo = spots[0], hi = spots[0]
        for s in spots { lo = simd_min(lo, s); hi = simd_max(hi, s) }
        let mid = (lo + hi) * 0.5
        // a phone on its side: the bodies are drawn bigger (the screen is short), the solo rounds put him on the left third so the cards have the right
        let lw = poseBlend(aspect)
        let fill = frame.fill + (frame.landFill - frame.fill) * lw
        let screenY = frame.screenY + (frame.landScreenY - frame.screenY) * lw
        let visW = (hi.x - lo.x + 2 * BobShape.R) / max(fill, 0.2)
        let visH = visW / max(framingAspect(aspect), 0.2)
        let dist = visH / (2 * tanf(fovY / 2))
        let ty = 0.5 * BobShape.H - (0.5 - screenY) * visH
        let tx = mid.x + (frame.landLeft ? frame.landShift * visH * aspect * lw : 0)
        let t = SIMD3<Float>(tx, ty, hi.y)
        let el = frame.elevation + ((frame.landElevation ?? frame.elevation) - frame.elevation) * lw
        let e = t + SIMD3<Float>(0, sinf(el), cosf(el)) * dist
        return (e, t)
    }

    /// Key light + shadow / height maps centred on Bob (same extents the studio uses).
    /// Direction used only to build the shadow map: steeper than the shading key, so the cast shadow stays short.
    static let shadowDir = simd_normalize(SIMD3<Float>(-0.18, 1.0, 0.22))

    static func light(centroid c: SIMD3<Float>) -> LightState { light(centre: c, half: 2.2, topHalf: 2.4) }

    /// Several Jellies: the shadow / height boxes are centred on the middle of their bounding box and grown to cover all of them (at least the
    /// single-body size, so one Jelly is exactly `light(centroid:)`).
    static func light(centroids cs: [SIMD3<Float>]) -> LightState {
        guard cs.count > 1 else { return light(centroid: cs.first ?? SIMD3(0, 0, 0)) }
        var lo = cs[0], hi = cs[0]
        for c in cs { lo = simd_min(lo, c); hi = simd_max(hi, c) }
        let mid = (lo + hi) * 0.5
        let half = max(2.2, 0.5 * max(hi.x - lo.x, hi.z - lo.z) + shadowReach)
        return light(centre: mid, half: half, topHalf: half + 0.2)
    }
    /// How far past a Jelly's centre the shadow box must reach (body half width + the cast shadow's offset + the soft edge).
    static let shadowReach: Float = 1.8

    static func light(centre c: SIMD3<Float>, half: Float, topHalf: Float) -> LightState {
        let k = keyDir
        let at = SIMD3<Float>(c.x, 0.4 * BobShape.H, c.z)
        var l = LightState()
        l.dir = k
        l.intensity = 2.3
        l.lightVP = M4.mul(M4.ortho(l: -half, r: half, b: -half, t: half, n: 0.1, f: 14),
                           M4.lookAt(eye: at + shadowDir * 7, at: at, up: SIMD3<Float>(0, 0, 1)))
        l.topVP = M4.mul(M4.ortho(l: -topHalf, r: topHalf, b: -topHalf, t: topHalf, n: 0, f: 5),
                         M4.lookAt(eye: SIMD3<Float>(at.x, -1, at.z), at: SIMD3<Float>(at.x, 1, at.z), up: SIMD3<Float>(0, 0, -1)))
        return l
    }

    // MARK: Visible floor

    /// Walkable depth range (z) and the circular safety arena used by the sim.
    nonisolated(unsafe) static var walkMinZ: Float = -2.6          // (the Jelly Spa street lowers it to the shop door; `endGroom` restores it)
    nonisolated(unsafe) static var walkMaxZ: Float = 3.0
    nonisolated(unsafe) static var arenaCenter = SIMD2<Float>(0, 0.5), arenaRadius: Float = 3.3
    /// Bob's half width (rest) ~0.8.
    static let bobRadius: Float = 0.8

    /// Half width of the visible floor strip at depth z (world units, camera looks down -z).
    static func visibleHalfWidth(z: Float, aspect: Float = GameCamera.aspect) -> Float {
        let v = M4.lookAt(eye: eye, at: target, up: SIMD3(0, 1, 0))
        let p = v * SIMD4<Float>(0, 0, z, 1)
        return -p.z * tanf(fovY / 2) * aspect
    }

    /// Half width of the screen at the height of Bob's widest part (y 0.65), a little nearer than his centre.
    static func visibleHalfWidthAtBody(z: Float, aspect: Float = GameCamera.aspect) -> Float {
        let v = M4.lookAt(eye: eye, at: target, up: SIMD3(0, 1, 0))
        let p = v * SIMD4<Float>(0, 0.65, z + 0.3, 1)
        return -p.z * tanf(fovY / 2) * aspect
    }
    /// Projected half extent Bob needs sideways (body + sway + jiggle) and the fraction of the screen half width he may use.
    static let bodyHalfExtent: Float = 0.8, screenFill: Float = 0.9

    /// Clamps a floor position (centroid) so a body of `radius` stays on the visible floor, off the sofa and props.
    static func constrain(_ p: SIMD3<Float>, radius: Float = GameCamera.bobRadius, lowPropScale: Float = 1, openSides: Bool = false, ignoreDecor: Int? = nil) -> SIMD3<Float> {
        var q = RoomLayout.resolve(position: p, radius: radius, lowPropScale: lowPropScale, ignoreDecor: ignoreDecor)
        q.z = min(max(q.z, roamMinZ), roamMaxZ)          // (the roaming polygon's back and front when the room camera set one: RoamFloor.swift)
        if openSides { return q }                    // the wide close-up row: the camera is pulled back, the sides are on screen there
        // the roaming polygon's width when the room camera built one (RoamFloor.swift; it already holds the body extent), else the one-Jelly rule
        let hw = roamFloor.map { max($0.halfWidth(at: q.z) + bodyHalfExtent - max(bodyHalfExtent, radius * 0.9), 0) }
            ?? max(visibleHalfWidthAtBody(z: q.z) * screenFill - max(bodyHalfExtent, radius * 0.9), 0)
        q.x = min(max(q.x, -hw), hw)
        if let rf = roamFloor, !rf.railFree.isEmpty, let g = rf.zs.first, !rf.zs.isEmpty {          // no body stands under a HUD button, whatever pushed it there (RoamFloor.railFree)
            let i = min(max(Int(floorf((q.z - g) / RoamFloor.step)), 0), rf.zs.count - 1)
            for r in [i, min(i + 1, rf.zs.count - 1)] where r < rf.railFree.count {
                let spans = rf.railFree[r]
                if spans.isEmpty || spans.contains(where: { $0.contains(q.x) }) { continue }
                if rf.free.isEmpty || r >= rf.free.count { continue }
                if let nearest = spans.map({ min(max(q.x, $0.lowerBound), $0.upperBound) }).min(by: { abs($0 - q.x) < abs($1 - q.x) }) { q.x = nearest }
            }
        }
        return q
    }

    /// Good spots (x, z) on the visible floor, in room coordinates.
    static let centre = SIMD2<Float>(0, 0)
    /// Front-centre "come here" spot, close to the camera.
    static let callSpot = SIMD2<Float>(0, 2.4)
    /// Bowl spots (the bowls sit beside the call spot, near the front; just inside the screen).
    static let foodBowlSpot = SIMD2<Float>(-0.9, 1.9)
    static let waterBowlSpot = SIMD2<Float>(0.9, 1.9)
}
