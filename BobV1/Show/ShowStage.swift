//
//  ShowStage.swift
//  The Jelly Show's stage set as a RoomMesh (the room renderer draws it instead of the living room while `showVisible`, like the race track):
//  a dark plum hall, a round lilac platform with a cream rim and a pale spotlight pool, two rose curtains and a valance, a deep backdrop with
//  star lights. Plus where the Jelbies stand on it and how the camera frames them (the focus close-up's maths, pulled back for the row).
//  Colours are the approved mockups' (#3B2E4F hall, #4E3D68 backdrop, #6B5487 platform, #C25A78 curtains, #FFF3C9 lights), linear.
//

import simd
import Foundation

nonisolated enum ShowModels {
    static func srgb(_ hex: UInt32, _ mul: Float = 1) -> SIMD3<Float> {
        OKLab.srgbToLinear(SIMD3(Float((hex >> 16) & 255), Float((hex >> 8) & 255), Float(hex & 255)) / 255 * mul)
    }
    static let hall = srgb(0x3B2E4F), backdrop = srgb(0x4E3D68), platform = srgb(0x6B5487), platformDeep = srgb(0x4E3D68)
    static let curtain = srgb(0xC25A78), curtainDeep = srgb(0x9E3F5D), rim = srgb(0xFFF3C9, 0.8), light = srgb(0xFFF3C9), pool = srgb(0xFFF3C9, 0.55)
    static let gold = srgb(0xFFE07A)
    /// The room shader's swatches on the stage: ground bounce (plum), haze (deep plum), sky light (a warm cream from the spotlights).
    static let swatch2 = srgb(0x3B2E4F), swatch3 = srgb(0x2A2038), swatch4 = srgb(0xFFF3C9, 0.9)
    /// Fog: start, end, max (a soft dark fall-off behind the backdrop).
    static let fog = SIMD3<Float>(16, 40, 0.35)

    /// The platform: centre (x, z) and radius; the Jelbies stand on it (its top is `platformY`).
    static let centre = SIMD2<Float>(0, 2.0)
    static let radius: Float = 3.0
    static let platformY: Float = 0.0           // the platform is a rim around floor level so the feet keep the room's floor height
    static let backdropZ: Float = -2.6
    static let curtainX: Float = 3.6

    static func build() -> RoomMesh {
        let b = RoomMeshBuilder()
        let up = SIMD3<Float>(0, 1, 0)
        b.material = .plain
        // the hall floor, dark, everywhere
        b.color = hall
        b.flatQuad(SIMD3(-40, -0.01, -40), SIMD3(-40, -0.01, 40), SIMD3(40, -0.01, 40), SIMD3(40, -0.01, -40), normal: up)
        // the platform: a shallow lilac disc with a cream rim, flush with the floor so the bodies stand on it as on the room floor
        var prof: [RoomMeshBuilder.ProfilePoint] = []
        prof.append(.init(r: 0, y: 0.0, nr: 0, ny: 1))
        prof.append(.init(r: radius - 0.22, y: 0.0, nr: 0, ny: 1))
        prof.append(.init(r: radius - 0.10, y: 0.0, nr: 0.3, ny: 1))
        prof.append(.init(r: radius, y: -0.01, nr: 1, ny: 0.2))
        b.lathe(cx: centre.x, cz: centre.y, profile: prof, segments: 64, color: platform)
        // the cream rim ring and a pale spotlight pool in the middle
        func ring(_ r0: Float, _ r1: Float, _ y: Float, _ col: SIMD3<Float>, _ N: Int = 64) {
            b.color = col
            for j in 0..<N {
                let a0 = Float(j) / Float(N) * 2 * .pi, a1 = Float(j + 1) / Float(N) * 2 * .pi
                let c0 = SIMD2(cosf(a0), sinf(a0)), c1 = SIMD2(cosf(a1), sinf(a1))
                b.flatQuad(SIMD3(centre.x + c0.x * r0, y, centre.y + c0.y * r0), SIMD3(centre.x + c1.x * r0, y, centre.y + c1.y * r0),
                           SIMD3(centre.x + c1.x * r1, y, centre.y + c1.y * r1), SIMD3(centre.x + c0.x * r1, y, centre.y + c0.y * r1), normal: up)
            }
        }
        ring(radius - 0.22, radius - 0.08, 0.004, rim)
        b.material = .glow
        ring(0, 1.55, 0.003, pool)
        ring(1.55, 1.9, 0.003, srgb(0xFFF3C9, 0.42))
        ring(1.9, 2.3, 0.003, srgb(0x8E74AA))
        b.material = .plain
        // the backdrop wall and the wings (deep plum), tall enough for every camera
        b.color = backdrop
        b.flatQuad(SIMD3(-30, -0.5, backdropZ), SIMD3(30, -0.5, backdropZ), SIMD3(30, 14, backdropZ), SIMD3(-30, 14, backdropZ), normal: SIMD3(0, 0, 1))
        b.flatQuad(SIMD3(-9, -0.5, backdropZ), SIMD3(-9, -0.5, 12), SIMD3(-9, 14, 12), SIMD3(-9, 14, backdropZ), normal: SIMD3(1, 0, 0))
        b.flatQuad(SIMD3(9, -0.5, 12), SIMD3(9, -0.5, backdropZ), SIMD3(9, 14, backdropZ), SIMD3(9, 14, 12), normal: SIMD3(-1, 0, 0))
        // star lights on the backdrop (small emissive beads), a seeded scatter that keeps the middle clear for the Jelbies
        b.material = .glow
        var rng = RaceRNG(seed: 0x5107)
        for _ in 0..<42 {
            let x = rng.range(-8.5, 8.5), y = rng.range(1.2, 9.5)
            if abs(x) < 2.6 && y < 4.2 { continue }
            let s = rng.range(0.035, 0.07)
            b.roundedBox(centre: SIMD3(x, y, backdropZ + 0.05), half: SIMD3(s, s, 0.03), radius: s * 0.9, segments: 2, aoFloor: false, color: rng.next() < 0.3 ? gold : light)
        }
        b.material = .plain
        // a soft spotlight halo on the backdrop behind the stage middle (plain, a little lighter than the wall: the glow material paints the sky)
        // each ring on its own depth step: three coplanar discs z-fought into blocks
        for (layer, (r, hex)) in ([(3.0, 0x5A4878), (2.1, 0x66548A), (1.3, 0x72609A)] as [(Float, UInt32)]).enumerated() {
            let lz = backdropZ + 0.02 + Float(layer) * 0.03
            b.color = srgb(hex)
            let N = 40
            for j in 0..<N {
                let a0 = Float(j) / Float(N) * 2 * .pi, a1 = Float(j + 1) / Float(N) * 2 * .pi
                let cy: Float = 2.6
                b.flatQuad(SIMD3(0, cy, lz), SIMD3(cosf(a0) * r, cy + sinf(a0) * r * 0.8, lz), SIMD3(cosf(a1) * r, cy + sinf(a1) * r * 0.8, lz), SIMD3(0, cy, lz), normal: SIMD3(0, 0, 1))
            }
        }
        // (show-line-r1 pass 2, the owner: "remove that beam thing": the two red side curtains and the valance are gone; the waiting row stands whole in front of the backdrop)
        return b.mesh
    }
}

/// Where the Jelbies stand on the stage and how the camera frames them.
nonisolated enum ShowStage {
    /// The player's spot (the front middle of the platform); the rival bodies stand either side, a little behind.
    static let playerSpot = SIMD2<Float>(0, 2.3)
    static func spots(bodies n: Int) -> [SIMD2<Float>] {
        (0..<max(n, 1)).map { k in
            if k == 0 { return playerSpot }
            let side: Float = k % 2 == 1 ? -1 : 1, rank = Float((k + 1) / 2)
            return SIMD2(playerSpot.x + side * rank * 1.35, playerSpot.y - 0.45)
        }
    }
    /// The Trick round's waiting seats are ONE straight row (`lineSeat`, below); the performer is on the middle. `sideways` (a phone / tablet on its side): the same row, the chrome column is on the right.
    /// show-line-r2 (2026-12-12, the owner: "Make them line up in straight line for show they keep bumping into each other when it's their turn"): the four who wait (three entrants + his Jelmiko) stand in ONE straight row
    /// along the back of the stage, evenly `lineStep` apart, all facing the camera, and every walk to the middle goes straight forward out of the row (no back row, no gate, no body between a seat and the middle).
    /// Left to right: entrant 2, entrant 1, entrant 0, his Jelmiko (the walk-on below is laid out for this order).
    /// A compact-height phone in portrait (the iPhone SE class, aspect 0.52...1): the screen is short, so the row stands 0.6 nearer the camera and sits below the coach card.
    nonisolated(unsafe) static var compactRowY: Float = -0.6          // (the compact phone's row depth; the tests sweep it)
    nonisolated(unsafe) static var sideShift: Float = 0.4          // (a phone on its side: how far left of the middle the row sits)
    static var compact: Bool { !PadLayout.isPad && GameCamera.aspect > 0.52 && GameCamera.aspect < 1 }
    static func lineSeat(_ i: Int, sideways: Bool) -> SIMD2<Float> {
        let step: Float = sideways ? 1.65 : 1.7, y: Float = sideways ? -1.65 : (compact ? compactRowY : -1.8)
        return SIMD2((Float(i) - 1.5) * step - (sideways ? sideShift : 0), y)          // (on its side the row sits 0.4 left: the chrome column takes the right of the picture)
    }
    static func playerAside(sideways: Bool = false) -> SIMD2<Float> { lineSeat(3, sideways: sideways) }
    static let gate = SIMD2<Float>(0, 0.4)
    static func rivalRest(_ k: Int, sideways: Bool = false) -> SIMD2<Float> {
        switch k {
        case 0: return lineSeat(2, sideways: sideways)
        case 1: return lineSeat(1, sideways: sideways)
        case 2: return lineSeat(0, sideways: sideways)
        default: return SIMD2(1.3 + Float(k - 2) * 1.2, 0.6)
        }
    }
    /// Where entrant k waits in the wing before she walks on to her seat: 0 from the right on a diagonal, 1 from the left along the row (to the seat next to the middle), 2 from the front left a moment later (`ShowStage.lateEntrant`)
    /// to the far end of the row: the three paths never cross a seat or each other (checked at random speeds and set-off times in ShowLineSeatsTests).
    static func wingSpot(_ k: Int, sideways: Bool, wide: Bool = false) -> SIMD2<Float> {
        let p: SIMD2<Float>
        if sideways { p = [SIMD2<Float>(6.2, 0.9), SIMD2(-5.0, 0.4), SIMD2(-5.8, 2.0)][min(k, 2)] }
        else if wide { p = [SIMD2<Float>(6.5, 0.5), SIMD2(-5.7, -1.0), SIMD2(-6.5, 2.5)][min(k, 2)] }          // (iPad portrait: the wide shot is wider, 0.80 fill instead of 0.88)
        else { p = [SIMD2<Float>(5.8, 0.5), SIMD2(-5.0, -1.8), SIMD2(-5.8, 1.5)][min(k, 2)] }
        return p
    }
    /// The entrant who sets off from the wing a couple of seconds after the other two (her path goes in front of the row's far end; the others are seated by then).
    static let lateEntrant = 2
    static let lateEntrantDelay: Float = 3.0
    /// A parked Jelly (a home Jelmiko the show does not need) waits far off to the LEFT, out of every camera: the borrowed rival bodies wait far to the right
    /// (`GameCare.showFarSpot`, x 40...; the visitor spawn row is x 40..., z 0), so no two bodies ever share a spot (z stays inside the room floor's depth range).
    static func parkSpot(_ id: Int) -> SIMD2<Float> { SIMD2(-40 - Float(id) * 4, 2) }
}

/// How the stage camera frames the show this frame (the glue sets it per round; the stage reads it with the show's camera blend).
nonisolated struct ShowFrame: Equatable, Sendable {
    /// The spots framed (one: the solo rounds; several: the dance row).
    var spots: [SIMD2<Float>]
    /// Where the bodies' middle sits on screen (0 top ... 1 bottom): high, the chrome takes the bottom.
    var screenY: Float
    /// Share of the screen width the bodies fill (looser than the close-up: the stage set stays visible).
    var fill: Float
    /// A phone on its side: where the bodies sit and how big (the cards take the right / the middle); `landLeft`: a solo body goes to the left third.
    var landScreenY: Float = 0.5
    var landFill: Float = 0.8
    var landLeft = true
    /// With `landLeft`: how far (share of the visible width) the camera target moves off the body, i.e. the body sits at 0.5 - landShift of the width.
    var landShift: Float = 0.22
    /// The camera's elevation above level (rad); the close-up's 0.17 unless a frame says otherwise (the Trick round looks down a little more so the back row shows over the performer).
    var elevation: Float = GameCamera.focusElevation
    /// A phone on its side: its own elevation (nil = `elevation`). show-zoom-r2: the portrait Trick frame looks down more so the depth of the seats shows up the screen.
    var landElevation: Float? = nil
    /// The Look round (trimmed screen: the creature 1.45x bigger and centred in the space the judge line left); `lookPad` keeps the tablet's old numbers.
    static let look = ShowFrame(spots: [ShowStage.playerSpot], screenY: 0.39, fill: 0.67)
    static let lookPad = ShowFrame(spots: [ShowStage.playerSpot], screenY: 0.30, fill: 0.46)
    static func look(pad: Bool) -> ShowFrame { pad ? lookPad : look }
    /// A frame part of the way (`t` 0...1) from `a` to `b` (the curtain's pull-back): every number eased between the two, the rest from `b`.
    static func mix(_ a: ShowFrame, _ b: ShowFrame, _ t: Float) -> ShowFrame {
        func m(_ x: Float, _ y: Float) -> Float { x + (y - x) * t }
        var f = b
        f.screenY = m(a.screenY, b.screenY); f.fill = m(a.fill, b.fill)
        f.landScreenY = m(a.landScreenY, b.landScreenY); f.landFill = m(a.landFill, b.landFill); f.landShift = m(a.landShift, b.landShift)
        f.elevation = m(a.elevation, b.elevation); f.landElevation = m(a.landElevation ?? a.elevation, b.landElevation ?? b.elevation)
        return f
    }
    /// The Trick round (2026-11-17, "zoom in or something to them"): ONE frame for the whole round (his pick, his trick, every entrant's turn), so the camera never jumps. It is on the performer
    /// alone (the middle), as big as lets the whole back row (`ShowStage.playerAside`, `rivalRest`) stay in the picture: ~34% of a phone portrait's width, 15% of its height (iPad 19%).
    /// The body's middle sits at 0.41: its feet are above the trick menu, and the result toast sits in the floor below it. A phone on its side puts the performer in the left half.
    static func trick(pad: Bool) -> ShowFrame {
        func dev(_ key: String, _ v: Float) -> Float { DevArgs.enabled && UserDefaults.standard.object(forKey: key) != nil ? Float(UserDefaults.standard.double(forKey: key)) : v }
        return ShowFrame(spots: [ShowStage.playerSpot],
                         screenY: dev("ShowTrickSY", pad ? 0.47 : (ShowStage.compact ? 0.475 : 0.44)), fill: dev("ShowTrickFill", pad ? 0.2 : 0.19),          // (show-line-r2: 10% wider so the row of four, 1.7 apart, is whole in the picture: the end bodies were cut by the screen edge at 0.26 / 0.245)
                         landScreenY: dev("ShowTrickLandSY", 0.58), landFill: dev("ShowTrickLandFill", pad ? 0.31 : 0.40), landLeft: true, landShift: dev("ShowTrickLandShift", pad ? 0.27 : 0.25),
                         elevation: dev("ShowTrickEl", 0.5), landElevation: dev("ShowTrickLandEl", 0.45))
    }
    static var trick: ShowFrame { trick(pad: false) }
    static var trickPad: ShowFrame { trick(pad: true) }
    /// `pad` (iPad idiom only): the row of four fills less of a tablet portrait's width, so the end Jelbies (nearer the camera) are not cropped; false = the phone's numbers.
    /// One dancer (the trimmed Dance screen): the phone portrait fills 0.55 of the width with the body's middle at 0.34 (was 0.46 / 0.30); on its side the body sits left of the
    /// middle (x 0.41) at screenY 0.42 with nothing over it (the cheer strip is top right, the lane between the foot buttons).
    static func dance(bodies n: Int, pad: Bool = false) -> ShowFrame {
        if n <= 1 && !pad { return ShowFrame(spots: ShowStage.spots(bodies: 1), screenY: 0.34, fill: 0.55, landScreenY: 0.38, landFill: 0.9, landLeft: true, landShift: 0.09) }
        return ShowFrame(spots: ShowStage.spots(bodies: n), screenY: pad ? 0.38 : 0.30, fill: n > 1 ? (pad ? 0.66 : 0.84) : 0.46, landScreenY: 0.28, landFill: n > 1 ? 1.15 : 0.6, landLeft: false)
    }
    /// Results: she stands above every card (portrait) / in the left half with the cards in a right column (a phone on its side).
    static let results = ShowFrame(spots: [ShowStage.playerSpot], screenY: 0.25, fill: 0.42, landScreenY: 0.42, landFill: 0.55, landLeft: true)
    static let resultsPad = ShowFrame(spots: [ShowStage.playerSpot], screenY: 0.27, fill: 0.44, landScreenY: 0.22, landFill: 0.5, landLeft: false)
    static func results(pad: Bool) -> ShowFrame { pad ? resultsPad : results }
    static let practice = ShowFrame(spots: [ShowStage.playerSpot], screenY: 0.34, fill: 0.5, landScreenY: 0.3, landFill: 0.6, landLeft: false)
}
