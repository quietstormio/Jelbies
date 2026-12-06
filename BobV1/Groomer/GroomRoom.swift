//
//  GroomRoom.swift
//  The Jelly Spa seen from the street, a real 3D scene built like the park's: a RoomDef applied under the white fade (nothing is saved), its camera, and the
//  scenery in code: a calm boutique in warm white plaster, sage, light wood, charcoal lettering and a touch of brass, a solid sage awning, a big round frosted
//  window, a wall-mounted "Jelly Spa" plate (letters are geometry) with a droplet mark, olive trees in stone pots, stone pavement. The animated bits (the door,
//  the window glow, subtle bubbles, dryer steam, sparkles) are one small mesh rebuilt every frame (`GroomScenery.fx`), drawn
//  as the room's "animating decor". The Jelbies are inside, so none are drawn until the door opens (GameCare+Groom.swift).
//
//  World: y up, floor = xz, +z toward the camera. The shop front face is at z = frontZ.
//

import simd
import Foundation

extension RoomCatalog {
    static let groom = RoomDef(
        id: .groom, title: "Jelly Spa", blurb: "The shop on the street.",
        theme: RoomTheme(tint: SIMD3(0.92, 0.88, 0.84), chromaScale: 0.8, lightnessShift: 0.03),
        couch: .init(centre: SIMD3(0, 0.45, -40), halfExtents: SIMD3(1.35, 0.45, 0.35), radius: 0.15), boxes: [],
        cylinders: [],
        lampTable: .init(centre: SIMD2(30, -40), radius: 1.0, height: 0.3), lamp: SIMD3(0, 1.5, -40),
        windows: RoomWindows(xs: [], halfW: 0, y0: 0, y1: 14, proceduralFrames: false),
        floor: .chevron, wall: .plain, rug: .rings, art: nil)
}

extension GameCamera {
    nonisolated(unsafe) static var groomOn = false
    static let groomElevation: Float = 17 * .pi / 180

    /// Looks at the shop front straight on from a little above: the whole facade (and the pavement the Jelbies stand on) fits the width of a portrait phone and the
    /// height of a landscape one.
    static func groomPose(aspect: Float) -> (eye: SIMD3<Float>, target: SIMD3<Float>) {
        let th = tanf(fovY / 2)
        let portrait = portraitAmount(aspect)
        let needW: Float = 9.2, needH: Float = 8.6 - 0.8 * portrait + 3.8 * (1 - portrait)          // landscape reaches past the curb to the road
        let dist = max(needW / (2 * th * max(aspect, 0.2)), needH / (2 * th))
        let ty: Float = 1.6 + 0.9 * portrait
        let t = SIMD3<Float>(0, ty, -3.2 + 0.9 * (1 - portrait))
        let dir = SIMD3<Float>(0, sinf(groomElevation), cosf(groomElevation))
        return (t + dir * dist, t)
    }

    static func configureGroom() {
        roamFloor = nil; RoomLayout.setFront(z: RoomLayout.maxZ)
        roomWideScale = 1; roomWideLift = 0
        walkMinZ = GroomScenery.frontZ - 3.0; walkMaxZ = GroomScenery.curbZ - 0.8; arenaCenter = SIMD2(0, 0); arenaRadius = 80
        roamRect = (SIMD2(-4.0, GroomScenery.frontZ - 3.0), SIMD2(4.0, GroomScenery.curbZ - 0.8)); roamRectWide = roamRect
        RoomLayout.backOverride = GroomScenery.frontZ - 4.0; RoomLayout.setFront(z: RoomLayout.maxZ)          // (the home room's back wall is at z -5: the ones who start INSIDE the shop would stand against it, 0.3 behind the doorway; here the shop's inside is open floor)
        groomOn = true
    }
    static func endGroom(count: Int) {
        groomOn = false; walkMinZ = -2.6; RoomLayout.backOverride = nil
        configureRoom(count: count)
    }
}

enum GroomScenery {
    typealias PP = RoomMeshBuilder.ProfilePoint
    typealias V3 = SIMD3<Float>
    static func c(_ r: Float, _ g: Float, _ b: Float) -> V3 { ParkShapes.srgb(r, g, b) }

    static let frontZ: Float = -4.7
    static let curbZ: Float = 2.4
    static let doorX: Float = 1.7, doorW: Float = 0.78, doorH: Float = 1.05, doorY: Float = 1.2
    static let windowC = V3(-1.55, 1.3, frontZ + 0.03), windowR: Float = 0.72
    /// Where the Jelbies step out (just in front of the door) and the line-up in front of the shop.
    /// Round door: where each one STARTS: inside the shop, 1.1 behind the shop front, so the whole body is hidden by the wall; and where he walks to first: out through the doorway's centre line to the pavement.
    static let insideSpot = SIMD2<Float>(doorX, frontZ - 1.1)
    static let laneOut = SIMD2<Float>(doorX, frontZ + 2.9)
    static let doorStep = insideSpot          // (the release distance is measured from here)
    /// The doorway: opening half width `doorW` (0.78: 1.56 wide for a 1.17 belly; arms are tucked forward inside the frame), the frame ring 0.10 beyond.
    /// The open door leaf as a floor obstacle (a thin wall from the hinge out toward the street), for the walk resolver while the door stands open.
    static let doorLeafBox = RoomLayout.FlatBox(centre: SIMD2(doorX - doorW - 0.1, frontZ + 0.85), half: SIMD2(0.2, 0.85), height: 2.0, radius: 0.04)
    /// The doorway lane as two invisible walls (inside the shop and through the frame, z up to 0.2 past the shop front): the floor rules keep a walker's centre within 0.19 of the lane's centre line
    /// (opening half width 0.78, belly 0.585, floor-rule radius 0.28 for a low box): however the walk is planned or steered, he goes through the doorway, not into the frame or along the wall.
    static var laneWalls: [RoomLayout.FlatBox] {
        let edge: Float = (doorW - 0.585) + 0.28          // (the walls' inner faces stand this far from the lane's centre line: free strip for a centre +-0.195)
        let zc = frontZ - 1.65, hz: Float = 1.85
        return [RoomLayout.FlatBox(centre: SIMD2(doorX - edge - 0.6, zc), half: SIMD2(0.6, hz), height: 2.0, radius: 0.04),
                RoomLayout.FlatBox(centre: SIMD2(doorX + edge + 0.6, zc), half: SIMD2(0.6, hz), height: 2.0, radius: 0.04)]
    }
    static func lineUp(index k: Int, of n: Int) -> SIMD2<Float> {
        SIMD2((Float(k) - Float(n - 1) / 2) * GroomTuning.streetSpacing, -1.2)
    }

    // palette: warm white plaster, sage, light wood, charcoal, a touch of brass (and stone for the ground)
    static let plaster = c(0.96, 0.94, 0.89), sage = c(0.60, 0.70, 0.60), sageDeep = c(0.50, 0.61, 0.52), wood = c(0.80, 0.65, 0.46)
    /// The sign's lettering: a soft jelly teal with a pale sage shadow (fun but calm, fits the spa palette).
    static let signInk = c(0.22, 0.50, 0.54), signShadow = c(0.74, 0.82, 0.74)
    static let charcoal = c(0.20, 0.22, 0.23), brass = c(0.80, 0.65, 0.30), stone = c(0.80, 0.78, 0.73), stoneDark = c(0.70, 0.68, 0.63)
    static let white = c(1.0, 0.99, 0.97), warm = c(1.0, 0.86, 0.60)

    // MARK: helpers

    /// Surface of revolution about an axis parallel to z through `ctr`: `profile` = (radius, dz, normal radial, normal z).
    static func latheZ(_ b: RoomMeshBuilder, _ ctr: V3, _ profile: [(r: Float, dz: Float, nr: Float, nz: Float)], segments N: Int = 36, color: V3, ao: Float = 1) {
        var rows: [[UInt32]] = []
        for p in profile {
            var row: [UInt32] = []
            for j in 0...N {
                let t = Float(j) / Float(N) * 2 * .pi, ct = cosf(t), st = sinf(t)
                row.append(b.vertex(V3(ctr.x + p.r * ct, ctr.y + p.r * st, ctr.z + p.dz), simd_normalize(V3(p.nr * ct, p.nr * st, p.nz)), ao: ao, color: color))
            }
            rows.append(row)
        }
        for i in 0..<(rows.count - 1) { for j in 0..<N { b.quad(rows[i][j], rows[i][j + 1], rows[i + 1][j + 1], rows[i + 1][j]) } }
    }
    static func discZ(_ b: RoomMeshBuilder, _ ctr: V3, _ r: Float, color: V3, segments: Int = 32) {
        latheZ(b, ctr, [(0, 0, 0, 1), (r, 0, 0, 1)], segments: segments, color: color)
    }
    /// A round tube ring (front half) of mid radius `rm` and tube radius `s`.
    static func ringZ(_ b: RoomMeshBuilder, _ ctr: V3, rm: Float, s: Float, color: V3, segments: Int = 40) {
        var prof: [(r: Float, dz: Float, nr: Float, nz: Float)] = []
        for k in 0...6 { let a = Float.pi - Float.pi * Float(k) / 6; prof.append((rm + s * cosf(a), s * sinf(a), cosf(a), sinf(a))) }
        latheZ(b, ctr, prof, segments: segments, color: color)
    }
    /// Rotates the vertices added since `from` about the axis through `pivot` (right-handed).
    static func rotate(_ b: RoomMeshBuilder, from: Int, pivot: V3, axis: V3, angle: Float) {
        let q = simd_quatf(angle: angle, axis: simd_normalize(axis))
        for i in from..<b.mesh.vertices.count {
            let p = b.mesh.vertices[i].pos, n = b.mesh.vertices[i].normal
            let np = q.act(V3(p.x, p.y, p.z) - pivot) + pivot, nn = q.act(V3(n.x, n.y, n.z))
            b.mesh.vertices[i].pos = SIMD4(np, p.w); b.mesh.vertices[i].normal = SIMD4(nn, n.w)
        }
    }
    static func box(_ b: RoomMeshBuilder, _ ctr: V3, _ h: V3, r: Float, color: V3, seg: Int = 3) {
        b.roundedBox(centre: ctr, half: h, radius: r, segments: seg, aoFloor: false, color: color)
    }

    // MARK: letters (stroked geometry on the plaque)

    /// Stroke fonts in a unit cell (x 0...~0.8, baseline 0, cap 1, x-height 0.6, descender -0.35). Each glyph = polylines + its advance.
    static let glyphs: [Character: (strokes: [[SIMD2<Float>]], advance: Float)] = [
        "J": ([[P(0.72, 1), P(0.72, 0.3), P(0.6, 0.08), P(0.38, 0), P(0.14, 0.1)]], 0.85),
        "e": ([[P(0.1, 0.32), P(0.7, 0.32), P(0.68, 0.46), P(0.56, 0.58), P(0.4, 0.62), P(0.22, 0.56), P(0.1, 0.4), P(0.08, 0.22), P(0.18, 0.06), P(0.38, 0), P(0.56, 0.04), P(0.68, 0.14)]], 0.82),
        "l": ([[P(0.22, 1), P(0.22, 0.06)]], 0.5),
        "y": ([[P(0.08, 0.6), P(0.4, 0.06)], [P(0.72, 0.6), P(0.3, -0.35)]], 0.85),
        "S": ([[P(0.7, 0.86), P(0.54, 1), P(0.3, 1), P(0.12, 0.88), P(0.12, 0.7), P(0.3, 0.55), P(0.52, 0.45), P(0.7, 0.3), P(0.7, 0.12), P(0.54, 0), P(0.3, 0), P(0.1, 0.12)]], 0.85),
        "p": ([[P(0.18, 0.6), P(0.18, -0.35)], [P(0.18, 0.5), P(0.4, 0.6), P(0.6, 0.5), P(0.7, 0.3), P(0.6, 0.1), P(0.4, 0), P(0.18, 0.1)]], 0.85),
        "a": ([[P(0.68, 0.4), P(0.52, 0.58), P(0.3, 0.62), P(0.12, 0.46), P(0.1, 0.22), P(0.24, 0.04), P(0.46, 0.02), P(0.68, 0.18)], [P(0.68, 0.62), P(0.68, 0)]], 0.85),
        " ": ([], 0.5)
    ]
    private static func P(_ x: Float, _ y: Float) -> SIMD2<Float> { SIMD2(x, y) }

    /// "Jelly Spa" centred on x = `cx`, baseline `y`, glyph cap height `h`, at depth `z`.
    /// A playful sign style: `weight` = stroke width (× h); each letter bobs on a gentle wave (`bounce` × h) and leans a little (`tilt` rad), and an
    /// optional `shadow` colour lays a soft offset copy behind the letters (a puffy, sticker-like read). Defaults = the plain stroke font.
    static func text(_ b: RoomMeshBuilder, _ s: String, cx: Float, baseline y: Float, height h: Float, z: Float, color: V3,
                     weight: Float = 0.13, bounce: Float = 0, tilt: Float = 0, shadow: V3? = nil) {
        if let sh = shadow {
            text(b, s, cx: cx + h * 0.045, baseline: y - h * 0.06, height: h, z: z - 0.025, color: sh, weight: weight * 1.25, bounce: bounce, tilt: tilt, shadow: nil)
        }
        let width = s.reduce(Float(0)) { $0 + (glyphs[$1]?.advance ?? 0.8) } * h
        var x0 = cx - width / 2
        let w = h * weight
        for (i, ch) in s.enumerated() {
            guard let g = glyphs[ch] else { continue }
            let fi = Float(i)
            let dy = bounce * h * sin(fi * 1.35 + 0.4)
            let ang = tilt * sin(fi * 2.2 + 1.1)
            let ca = cos(ang), sa = sin(ang)
            let pivot = SIMD2<Float>(g.advance * 0.45, 0.45)
            func at(_ q: SIMD2<Float>) -> V3 {
                let d = q - pivot
                let r = SIMD2<Float>(d.x * ca - d.y * sa, d.x * sa + d.y * ca) + pivot
                return V3(x0 + r.x * h, y + dy + r.y * h, z)
            }
            for st in g.strokes {
                for k in 0..<(st.count - 1) {
                    let a = at(st[k]), d = at(st[k + 1])
                    let dir = simd_normalize(d - a), perp = V3(-dir.y, dir.x, 0) * (w / 2)
                    b.flatQuad(a - perp, a + perp, d + perp, d - perp, normal: V3(0, 0, 1), colors: Array(repeating: color, count: 4))
                }
                for p in st { discZ(b, at(p), w / 2, color: color, segments: 12) }
            }
            x0 += g.advance * h
        }
    }

    /// A four-point sparkle (two diamonds) facing the camera.
    static func star(_ b: RoomMeshBuilder, _ p: V3, _ r: Float, color: V3) {
        let n = V3(0, 0, 1), k = r * 0.28
        b.flatQuad(p + V3(0, r, 0), p + V3(-k, 0, 0), p + V3(0, -r, 0), p + V3(k, 0, 0), normal: n, colors: Array(repeating: color, count: 4))
        b.flatQuad(p + V3(r, 0, 0), p + V3(0, k, 0), p + V3(-r, 0, 0), p + V3(0, -k, 0), normal: n, colors: Array(repeating: color, count: 4))
    }

    // MARK: the static street

    /// The street is AUTHORED with its pavement flags at y 0.102 (a 0.1 high slab and a 0.002 flag layer), but the Jelbies' floor (the soft body's `floorY`, the foot beans, the shoe soles, the contact
    /// shadow) is y 0 here as in every room: they stood 10.2 cm INSIDE the pavement, feet and shoes half buried (owner 2026-12-06, "they're being sunk in the ground"). The whole scene, the animated
    /// part with it, is drawn this much lower so the flags are at y 0, where the Jelbies' soles are. (Everything below is still written in the authored heights.)
    static let pavementTop: Float = 0.102
    static func lowered(_ m: RoomMesh) -> RoomMesh {
        var m = m
        for i in m.vertices.indices { m.vertices[i].pos.y -= pavementTop }
        return m
    }

    static func build(theme: RoomTheme) -> RoomMesh { lowered(buildAuthored(theme: theme)) }

    private static func buildAuthored(theme: RoomTheme) -> RoomMesh {
        let b = RoomMeshBuilder()
        var rng = ParkRandom(0x59A5)
        let Z = frontZ

        // sky: a calm gradient from pale warm haze to a soft sage-blue (the dawn / dusk / night colours come from the room's daylight)
        b.material = .glow
        let lo = c(0.93, 0.92, 0.86), hi = c(0.52, 0.68, 0.74)
        b.flatQuad(V3(-80, 0, -14), V3(80, 0, -14), V3(80, 26, -14), V3(-80, 26, -14), normal: V3(0, 0, 1), colors: [lo, lo, hi, hi])

        b.material = .plain
        street(b, rng: &rng)

        // backdrop: soft sage hills, a muted terrace either side, olive-ish trees
        ParkScenery.blob(b, V3(-13, -0.5, -12), rx: 14, ry: 3.0, rz: 2.5, color: c(0.66, 0.74, 0.64), segments: 28, rings: 10)
        ParkScenery.blob(b, V3(14, -0.5, -12), rx: 15, ry: 3.5, rz: 2.5, color: c(0.62, 0.71, 0.62), segments: 28, rings: 10)
        let leaf = c(0.55, 0.66, 0.55), leaf2 = c(0.60, 0.70, 0.58)
        var tx: Float = -16
        var kk = 0
        while tx <= 16 {
            if abs(tx) > 5 { ParkScenery.roundTree(b, x: tx, z: -12.5, trunk: 0.8, radius: 1.8 + 0.25 * Float(kk % 3), canopy: kk % 2 == 0 ? leaf : leaf2, rng: &rng) }
            tx += 3.6; kk += 1
        }
        ParkScenery.roundTree(b, x: -5.6, z: -9.6, trunk: 1.1, radius: 1.5, canopy: leaf2, rng: &rng)
        ParkScenery.roundTree(b, x: 5.4, z: -9.8, trunk: 1.0, radius: 1.4, canopy: leaf, rng: &rng)

        // a few quiet clouds
        for (x, y, s) in [(-9 as Float, 12 as Float, 0.8 as Float), (9, 11, 1.0)] {
            for k in 0..<3 {
                ParkScenery.blob(b, V3(x + Float(k - 1) * 1.6 * s, y + (k == 1 ? 0.5 : 0), -12.6), rx: 1.8 * s, ry: 0.6 * s, rz: 0.5, color: c(0.97, 0.97, 0.96), segments: 14, rings: 6)
            }
        }

        // the shop: a clean plaster block, a low flat roof with a slim wood-and-sage cap, a stone plinth
        // (spa-door-r1: the block is cut at the doorway so the shop has an inside: a lintel band over the full width, a block either side of the opening that reaches below the street so the
        //  rounded bottom edges never show on the door jambs, plaster fills over the rounded jamb edges, and the plinth split at the door)
        let jambL = doorX - doorW, jambR = doorX + doorW, lintelY = doorY + doorH
        box(b, V3(0, (lintelY + 4.4) / 2, -6.5), V3(3.1, (4.4 - lintelY) / 2, 1.8), r: 0.3, color: plaster)
        box(b, V3((-3.1 + jambL) / 2, (-0.5 + 3.0) / 2, -6.5), V3((jambL + 3.1) / 2, 1.75, 1.8), r: 0.3, color: plaster)
        box(b, V3((jambR + 3.1) / 2, (-0.5 + 3.0) / 2, -6.5), V3((3.1 - jambR) / 2, 1.75, 1.8), r: 0.3, color: plaster)
        box(b, V3(jambL - 0.15, 1.3, Z - 0.15), V3(0.15, 1.3 + 0.1, 0.15), r: 0.02, color: plaster, seg: 1)
        box(b, V3(jambR + 0.16, 1.3, Z - 0.15), V3(0.16, 1.3 + 0.1, 0.15), r: 0.02, color: plaster, seg: 1)
        box(b, V3(doorX, lintelY + 0.15, Z - 0.15), V3(doorW, 0.15, 0.15), r: 0.02, color: plaster, seg: 1)
        box(b, V3((-3.2 + jambL) / 2, 0.12, -6.4), V3((jambL + 3.2) / 2, 0.12, 1.9), r: 0.08, color: stone)
        box(b, V3((jambR + 3.2) / 2, 0.12, -6.4), V3((3.2 - jambR) / 2, 0.12, 1.9), r: 0.08, color: stone)
        box(b, V3(0, 4.5, -6.4), V3(3.3, 0.2, 2.0), r: 0.16, color: sageDeep)
        box(b, V3(0, 4.76, -6.3), V3(3.0, 0.08, 1.8), r: 0.06, color: plaster)
        ParkShapes.cylinder(b, x: 2.1, z: -6.0, r: 0.3, y0: 4.8, y1: 5.5, color: plaster)
        box(b, V3(2.1, 5.55, -6.0), V3(0.38, 0.06, 0.38), r: 0.05, color: sageDeep)
        ParkShapes.cylinder(b, x: -2.0, z: -6.0, r: 0.24, y0: 4.8, y1: 5.2, color: plaster)
        box(b, V3(-2.0, 5.24, -6.0), V3(0.31, 0.05, 0.31), r: 0.04, color: sageDeep)

        // the sign: a slim charcoal-lettered plate on the wall, a tiny brass droplet mark to the left of the name
        box(b, V3(0, 3.6, Z + 0.1), V3(1.9, 0.5, 0.05), r: 0.06, color: wood)
        box(b, V3(0, 3.6, Z + 0.16), V3(1.82, 0.42, 0.04), r: 0.05, color: plaster)
        text(b, "Jelly Spa", cx: 0.22, baseline: 3.44, height: 0.46, z: Z + 0.3, color: signInk, weight: 0.19, shadow: signShadow)          // (user 11-04: no per-letter bob or lean: the word must sit level)
        droplet(b, V3(-1.52, 3.6, Z + 0.3), 0.15, color: brass)

        // the solid sage awning (a clean sloping canopy over the window and door, plain front lip)
        let from = b.mesh.vertices.count
        box(b, V3(0, 2.8, Z + 0.55), V3(2.95, 0.05, 0.52), r: 0.04, color: sage, seg: 2)
        rotate(b, from: from, pivot: V3(0, 2.8, Z + 0.55), axis: V3(1, 0, 0), angle: 0.5)
        box(b, V3(0, 2.52, Z + 1.0), V3(2.95, 0.09, 0.07), r: 0.06, color: sageDeep, seg: 2)

        // the big round window: a wood frame, frosted warm glass (the animated glow draws over it), no relief
        let wc = windowC
        ringZ(b, wc + V3(0, 0, -0.02), rm: windowR + 0.08, s: 0.1, color: wood)
        b.material = .glow
        discZ(b, wc + V3(0, 0, 0.0), windowR, color: warm)
        b.material = .plain
        box(b, V3(wc.x, wc.y, wc.z + 0.04), V3(windowR, 0.02, 0.02), r: 0.015, color: wood, seg: 1)            // a slim mullion
        box(b, V3(wc.x, 0.2, Z + 0.1), V3(windowR + 0.3, 0.1, 0.12), r: 0.06, color: stone)                      // a stone sill

        // the door: a light wood frame round an OPEN doorway (the door itself swings in the animated mesh), the lit shop behind it, a stone threshold
        box(b, V3(jambL - 0.05, doorY, Z - 0.02), V3(0.05, doorH + 0.08, 0.08), r: 0.04, color: wood)
        box(b, V3(jambR + 0.05, doorY, Z - 0.02), V3(0.05, doorH + 0.08, 0.08), r: 0.04, color: wood)
        box(b, V3(doorX, lintelY + 0.04, Z - 0.02), V3(doorW + 0.1, 0.04, 0.08), r: 0.035, color: wood)
        shopInside(b)
        box(b, V3(doorX, 0.09, Z - 0.02), V3(doorW, 0.015, 0.2), r: 0.012, color: stoneDark, seg: 1)          // (the sill the walk-out steps over; its top is the pavement's)

        // a wall lamp (brass) beside the door
        box(b, V3(2.75, 1.85, Z + 0.1), V3(0.03, 0.14, 0.03), r: 0.02, color: brass, seg: 1)
        ParkShapes.ball(b, V3(2.75, 1.7, Z + 0.17), 0.1, c(1.0, 0.93, 0.72), segments: 12, rings: 6)
        ParkShapes.cylinder(b, x: 2.75, z: Z + 0.1, r: 0.045, y0: 1.8, y1: 1.98, color: brass)

        // two olive trees in stone pots either side
        planter(b, x: -3.3, z: Z + 0.8, rng: &rng)
        planter(b, x: 3.5, z: Z + 0.8, rng: &rng)

        // the street around the shop: neighbours, a florist stand, lamps, a bench, a sandwich board, a flower box, a bike
        neighbour(b, side: -1, height: 3.9, wall: c(0.80, 0.84, 0.80), awning: c(0.76, 0.50, 0.40), awningDeep: c(0.66, 0.42, 0.34), door: c(0.42, 0.53, 0.46))
        neighbour(b, side: 1, height: 4.1, wall: c(0.95, 0.91, 0.82), awning: c(0.45, 0.55, 0.66), awningDeep: c(0.37, 0.46, 0.57), door: charcoal)
        floristStand(b, x: 5.3, z: Z + 0.75)
        lampPost(b, x: -3.6, z: 2.1)
        lampPost(b, x: 3.6, z: 2.1)
        bench(b, x: -4.55, z: Z + 0.4)
        sandwichBoard(b, x: 0.3, z: Z + 0.65)
        flowerBox(b, x: windowC.x, z: Z + 0.5)
        bicycle(b, x: -2.4, z: 1.95)
        return b.mesh
    }



    // MARK: the shop's inside (seen through the open door)

    /// A short lit room behind the doorway: warm tiled floor, cream walls over a sage wainscot, a ceiling light, a reception counter with towels, a plant and a round mirror.
    /// Glow material throughout (flat baked colours, brighter near the lamp), so it reads as lit at any hour; nothing here stands where a Jelmiko walks (the lane is x = doorX +- 0.2, from the inside spot out).
    static func shopInside(_ b: RoomMeshBuilder) {
        let Z = frontZ, x0 = doorX - doorW, x1 = doorX + doorW, yF: Float = 0.102, yT = doorY + doorH - 0.01, zB = Z - 2.75
        let n = V3(0, 0, 1)
        func c(_ r: Float, _ g: Float, _ bl: Float) -> V3 { GroomScenery.c(r, g, bl) * 0.95 }          // (slightly dimmed: the room is lit by its own emissive weight below)
        b.material = .plain          // (NOT .glow: at dusk the glow material is replaced by the sky gradient, which made the whole inside a flat peach panel)
        let from = b.mesh.vertices.count
        func lit(_ col: V3, _ k: Float) -> V3 { col * k }
        // floor: soft cream and sage tiles, 0.52 square, a warm pool of light on the middle
        let tile: Float = 0.52, cols = Int(ceilf((x1 - x0) / tile)), rows = Int(ceilf((Z - zB) / tile))
        for i in 0..<cols { for j in 0..<rows {
            let xa = x0 + Float(i) * tile, xb = min(xa + tile, x1), za = Z - Float(j) * tile, zb = max(za - tile, zB)
            let base = (i + j) % 2 == 0 ? c(0.80, 0.73, 0.60) : c(0.68, 0.73, 0.62)
            let pool = { (x: Float, z: Float) -> Float in 0.62 + 0.38 * expf(-((x - doorX) * (x - doorX) * 0.5 + (z - (Z - 1.2)) * (z - (Z - 1.2)) * 0.12)) }
            b.flatQuad(V3(xa, yF, za), V3(xb, yF, za), V3(xb, yF, zb), V3(xa, yF, zb), normal: V3(0, 1, 0),
                       colors: [lit(base, pool(xa, za)), lit(base, pool(xb, za)), lit(base, pool(xb, zb)), lit(base, pool(xa, zb))])
        } }
        // walls: sage wainscot to 0.75, warm cream above it, darker toward the corners and the floor
        let wain: Float = 0.75
        let cream = c(0.96, 0.85, 0.68), sageW = c(0.66, 0.76, 0.66)
        func wall(_ pA: V3, _ pB: V3, normal nn: V3, k: Float) {          // pA -> pB along the wall's run, floor to ceiling
            let up = V3(0, 1, 0)
            func at(_ p: V3, _ y: Float) -> V3 { V3(p.x, y, p.z) }
            b.flatQuad(at(pA, yF), at(pB, yF), at(pB, yF + wain), at(pA, yF + wain), normal: nn, colors: [lit(sageW, 0.7 * k), lit(sageW, 0.7 * k), lit(sageW, 0.85 * k), lit(sageW, 0.85 * k)])
            b.flatQuad(at(pA, yF + wain), at(pB, yF + wain), at(pB, yT), at(pA, yT), normal: nn, colors: [lit(cream, 0.9 * k), lit(cream, 0.9 * k), lit(cream, 1.0 * k), lit(cream, 1.0 * k)])
            _ = up
            // a slim wood rail where they meet
            b.flatQuad(at(pA, yF + wain - 0.03), at(pB, yF + wain - 0.03), at(pB, yF + wain + 0.03), at(pA, yF + wain + 0.03), normal: nn, colors: Array(repeating: lit(wood, 0.95 * k), count: 4))
        }
        wall(V3(x1, 0, zB), V3(x0, 0, zB), normal: n, k: 1.0)                                          // the back wall
        wall(V3(x0 + 0.003, 0, Z), V3(x0 + 0.003, 0, zB), normal: V3(1, 0, 0), k: 0.92)                // the left wall
        wall(V3(x1 - 0.003, 0, zB), V3(x1 - 0.003, 0, Z), normal: V3(-1, 0, 0), k: 0.92)               // the right wall
        // ceiling with a warm light panel
        b.flatQuad(V3(x0, yT, Z), V3(x1, yT, Z), V3(x1, yT, zB), V3(x0, yT, zB), normal: V3(0, -1, 0), colors: Array(repeating: c(0.90, 0.82, 0.68) * 0.8, count: 4))
        b.flatQuad(V3(doorX - 0.45, yT - 0.004, Z - 1.4), V3(doorX + 0.45, yT - 0.004, Z - 1.4), V3(doorX + 0.45, yT - 0.004, Z - 2.2), V3(doorX - 0.45, yT - 0.004, Z - 2.2), normal: V3(0, -1, 0), colors: Array(repeating: c(1.0, 0.92, 0.72) * 1.1, count: 4))
        // a round mirror on the back wall (the window's round motif): wood ring, pale glass
        let mc = V3(doorX + 0.1, 1.45, zB + 0.01)
        ringZ(b, mc, rm: 0.4, s: 0.04, color: lit(wood, 0.95))
        discZ(b, mc + V3(0, 0, 0.002), 0.4, color: c(0.84, 0.90, 0.88) * 0.9)
        // the reception counter along the back wall: wood top, sage front, a pair of towels and a bowl of pebbles on it
        func gbox(_ ctr: V3, _ h: V3, top: V3, front: V3, side: V3) {
            let (cx, cy, cz) = (ctr.x, ctr.y, ctr.z)
            b.flatQuad(V3(cx - h.x, cy + h.y, cz + h.z), V3(cx + h.x, cy + h.y, cz + h.z), V3(cx + h.x, cy + h.y, cz - h.z), V3(cx - h.x, cy + h.y, cz - h.z), normal: V3(0, 1, 0), colors: Array(repeating: top, count: 4))
            b.flatQuad(V3(cx - h.x, cy - h.y, cz + h.z), V3(cx + h.x, cy - h.y, cz + h.z), V3(cx + h.x, cy + h.y, cz + h.z), V3(cx - h.x, cy + h.y, cz + h.z), normal: n, colors: Array(repeating: front, count: 4))
            for sx in [Float(-1), 1] {
                b.flatQuad(V3(cx + sx * h.x, cy - h.y, cz + h.z), V3(cx + sx * h.x, cy - h.y, cz - h.z), V3(cx + sx * h.x, cy + h.y, cz - h.z), V3(cx + sx * h.x, cy + h.y, cz + h.z), normal: V3(sx, 0, 0), colors: Array(repeating: side, count: 4))
            }
        }
        let cz = zB + 0.4
        gbox(V3(doorX - 0.2, yF + 0.36, cz), V3(0.62, 0.36, 0.3), top: c(0.84, 0.70, 0.48), front: c(0.55, 0.67, 0.56), side: c(0.46, 0.57, 0.48))
        gbox(V3(doorX - 0.55, yF + 0.78 + 0.07, cz), V3(0.2, 0.07, 0.14), top: c(1.0, 0.98, 0.94), front: c(0.90, 0.88, 0.84), side: c(0.82, 0.80, 0.76))
        gbox(V3(doorX - 0.55, yF + 0.78 + 0.21, cz), V3(0.18, 0.07, 0.13), top: c(0.82, 0.76, 0.92), front: c(0.70, 0.64, 0.82), side: c(0.62, 0.56, 0.74))
        ParkScenery.blob(b, V3(doorX + 0.25, yF + 0.78 + 0.08, cz), rx: 0.16, ry: 0.07, rz: 0.12, color: c(0.80, 0.84, 0.82), segments: 10, rings: 4)
        // a potted plant in the right front corner of the room
        let px = x1 - 0.2, pz = Z - 2.0
        gbox(V3(px, yF + 0.2, pz), V3(0.16, 0.2, 0.16), top: c(0.55, 0.40, 0.30), front: c(0.84, 0.74, 0.62), side: c(0.72, 0.62, 0.52))
        for (dx, dy, r) in [(Float(0), Float(0.75), Float(0.3)), (-0.12, 0.5, 0.2), (0.1, 0.55, 0.2)] {
            ParkScenery.blob(b, V3(px + dx, yF + dy, pz), rx: r, ry: r * 0.85, rz: r, color: dy > 0.7 ? c(0.46, 0.62, 0.45) : c(0.40, 0.56, 0.40), segments: 12, rings: 5)
        }
        // self-lit: baked AO above 1 is an emissive weight (RoomShaders.metal), so the inside stays a softly lit warm room at any hour
        for i in from..<b.mesh.vertices.count { b.mesh.vertices[i].normal.w = 1.35 }
        b.material = .plain
    }

    // MARK: the street

    static let flag = c(0.85, 0.82, 0.76), flagJoint = c(0.72, 0.70, 0.65), flagBorder = c(0.77, 0.74, 0.68)
    static let granite = c(0.85, 0.84, 0.80), roadC = c(0.64, 0.62, 0.58), paint = c(0.93, 0.91, 0.85)
    static let farCurbZ: Float = 7.9
    static let lampC = c(0.30, 0.35, 0.34)
    static let bloomWhite = c(0.97, 0.96, 0.93), bloomLav = c(0.78, 0.72, 0.88), bloomButter = c(0.95, 0.88, 0.64), bloomBlush = c(0.93, 0.80, 0.80)
    static let foliage = c(0.50, 0.62, 0.50)

    /// A flat horizontal quad (corners x0..x1, z0..z1) at height `y`, facing up.
    static func floorQuad(_ b: RoomMeshBuilder, _ x0: Float, _ x1: Float, _ z0: Float, _ z1: Float, y: Float, color: V3) {
        b.flatQuad(V3(x0, y, z0), V3(x1, y, z0), V3(x1, y, z1), V3(x0, y, z1), normal: V3(0, 1, 0), colors: Array(repeating: color, count: 4))
    }

    /// Sidewalk (running-bond flags, a darker border course, a sage doormat), curb, a road band with gutter, centre line and zebra crossing, and the far curb and sidewalk.
    static func street(_ b: RoomMeshBuilder, rng: inout ParkRandom) {
        let X: Float = 13.2, top: Float = 0.1, far = farCurbZ
        // ground behind the pavement, the asphalt band, and the stone beyond the far sidewalk
        floorQuad(b, -80, 80, -14, curbZ, y: 0, color: c(0.78, 0.76, 0.71))
        floorQuad(b, -80, 80, curbZ, far, y: 0, color: roadC)
        floorQuad(b, -80, 80, far, 45, y: 0, color: c(0.78, 0.76, 0.71))
        // the near sidewalk slab: joint colour showing through the gaps, plain stone beyond the flags
        box(b, V3(0, top / 2, (frontZ + curbZ) / 2), V3(X, top / 2, (curbZ - frontZ) / 2), r: 0.03, color: flagJoint, seg: 1)
        for sx in [Float(-1), 1] { box(b, V3(sx * (X + 13), top / 2, (frontZ + curbZ) / 2), V3(13, top / 2, (curbZ - frontZ) / 2), r: 0.03, color: flag, seg: 1) }
        let y = top + 0.002
        // border course along the building line
        floorQuad(b, -X, X, frontZ, frontZ + 0.35, y: y, color: flagBorder)
        floorQuad(b, -X, X, frontZ + 0.35 - 0.02, frontZ + 0.35, y: y, color: flagJoint)
        // flags in a running bond: rows ~0.56 deep, slabs 1.1 long, every other row offset by half a slab
        func flags(_ zStart: Float, _ zEnd: Float, rows: Int) {
            let rowH = (zEnd - zStart) / Float(rows), g: Float = 0.014
            for r in 0..<rows {
                let za = zStart + Float(r) * rowH + g, zb = zStart + Float(r + 1) * rowH - g
                var xa = -X - (r % 2 == 1 ? 0.55 : 0)
                while xa < X {
                    let x0 = max(xa + g, -X), x1 = min(xa + 1.1 - g, X)
                    if x1 > x0 {
                        let t = 1 + (rng.unit() - 0.5) * 0.08, w = (rng.unit() - 0.5) * 0.02
                        floorQuad(b, x0, x1, za, zb, y: y, color: V3(flag.x * t * (1 + w), flag.y * t, flag.z * t * (1 - w)))
                    }
                    xa += 1.1
                }
            }
        }
        flags(frontZ + 0.35, curbZ, rows: 12)
        // a rounded sage doormat in front of the door
        let mat = V3(doorX, y + 0.004, frontZ + 1.7)
        ParkShapes.disc(b, cx: mat.x - 0.25, cz: mat.z, radius: 0.4, y: mat.y, color: sageDeep, segments: 14)
        ParkShapes.disc(b, cx: mat.x + 0.25, cz: mat.z, radius: 0.4, y: mat.y, color: sageDeep, segments: 14)
        floorQuad(b, mat.x - 0.25, mat.x + 0.25, mat.z - 0.4, mat.z + 0.4, y: mat.y, color: sageDeep)
        ParkShapes.disc(b, cx: mat.x - 0.25, cz: mat.z, radius: 0.31, y: mat.y + 0.002, color: sage, segments: 14)
        ParkShapes.disc(b, cx: mat.x + 0.25, cz: mat.z, radius: 0.31, y: mat.y + 0.002, color: sage, segments: 14)
        floorQuad(b, mat.x - 0.25, mat.x + 0.25, mat.z - 0.31, mat.z + 0.31, y: mat.y + 0.002, color: sage)

        // the road's large-scale tone: a coarse grid of nodes (+-3%, mostly lengthwise wear bands), Gouraud-blended
        let gz0 = curbZ + 0.3, gz1 = far - 0.0, rowsN = 6, colsN = 9
        let dz = (gz1 - gz0) / Float(rowsN), dx = 2 * X / Float(colsN)
        var node: [[Float]] = []
        for r in 0...rowsN {
            let band = (rng.unit() - 0.5) * 0.05
            node.append((0...colsN).map { _ in 1 + band + (rng.unit() - 0.5) * 0.016 })
        }
        for r in 0..<rowsN {
            for k in 0..<colsN {
                let xa = -X + Float(k) * dx, xb = xa + dx, za = gz0 + Float(r) * dz, zb = za + dz
                let cs = [node[r][k], node[r][k + 1], node[r + 1][k + 1], node[r + 1][k]].map { roadC * $0 }
                b.flatQuad(V3(xa, 0.001, za), V3(xb, 0.001, za), V3(xb, 0.001, zb), V3(xa, 0.001, zb), normal: V3(0, 1, 0), colors: cs)
            }
        }

        // near curb: a light granite strip, 0.12 above the road; a visible darker gutter and a thin shadow line on the road side
        box(b, V3(0, 0.05, curbZ + 0.11), V3(40, 0.07, 0.11), r: 0.03, color: granite, seg: 1)
        floorQuad(b, -40, 40, curbZ + 0.22, curbZ + 0.55, y: 0.002, color: roadC * 0.82)
        floorQuad(b, -40, 40, curbZ + 0.22, curbZ + 0.3, y: 0.003, color: roadC * 0.68)

        // far curb and the start of the far sidewalk (the same flags)
        box(b, V3(0, 0.05, far + 0.11), V3(40, 0.07, 0.11), r: 0.03, color: granite, seg: 1)
        box(b, V3(0, top / 2, far + 3.1), V3(X, top / 2, 3.0), r: 0.03, color: flagJoint, seg: 1)
        for sx in [Float(-1), 1] { box(b, V3(sx * (X + 13), top / 2, far + 3.1), V3(13, top / 2, 3.0), r: 0.03, color: flag, seg: 1) }
        flags(far + 0.22, far + 6.1, rows: 10)

        // paint (lifted off the asphalt): warm cream, centre dashes 1.0 long with 0.6 gaps, a seven-stripe crossing that spans the road
        let py: Float = 0.006, mid = (curbZ + 0.22 + far) / 2
        var x: Float = -13
        while x < 13 {
            if !(x + 1.0 > -2.7 && x < -0.9) { floorQuad(b, x, x + 1.0, mid - 0.05, mid + 0.05, y: py, color: paint) }
            x += 1.6
        }
        let z0 = (curbZ + 0.22 + far) / 2 - (7 * 0.72 - 0.36) / 2
        for i in 0..<7 {
            let za = z0 + Float(i) * 0.72
            floorQuad(b, -2.6, -1.0, za, za + 0.36, y: py, color: paint)
        }
    }

    /// A neighbouring shopfront flush with the spa's frontage, `side` -1 (left) or +1 (right), with a small alley between.
    static func neighbour(_ b: RoomMeshBuilder, side s: Float, height h: Float, wall: V3, awning: V3, awningDeep: V3, door: V3) {
        let Z = frontZ, cx = s * 5.9
        box(b, V3(cx, h / 2, -6.5), V3(2.2, h / 2, 1.8), r: 0.25, color: wall)
        box(b, V3(cx, 0.12, -6.4), V3(2.25, 0.12, 1.9), r: 0.08, color: stone, seg: 2)
        box(b, V3(cx, h + 0.08, -6.4), V3(2.3, 0.1, 1.9), r: 0.08, color: sageDeep, seg: 2)
        // window: wood frame, softly glowing glass, slim mullions, a stone sill
        let wx = s * 4.55, wy: Float = 1.7
        box(b, V3(wx, wy, Z), V3(0.5, 0.62, 0.04), r: 0.03, color: wood, seg: 1)
        b.material = .glow
        box(b, V3(wx, wy, Z + 0.03), V3(0.42, 0.54, 0.02), r: 0.015, color: warm * 0.85, seg: 1)
        b.material = .plain
        box(b, V3(wx, wy, Z + 0.058), V3(0.42, 0.014, 0.008), r: 0.005, color: wood, seg: 1)
        box(b, V3(wx, wy, Z + 0.058), V3(0.014, 0.54, 0.008), r: 0.005, color: wood, seg: 1)
        box(b, V3(wx, 1.06, Z + 0.1), V3(0.56, 0.04, 0.1), r: 0.03, color: stone, seg: 1)
        // door
        let dx = s * 6.2
        box(b, V3(dx, 1.25, Z), V3(0.5, 1.02, 0.04), r: 0.03, color: wood, seg: 1)
        box(b, V3(dx, 1.22, Z + 0.035), V3(0.42, 0.95, 0.02), r: 0.03, color: door, seg: 1)
        b.material = .glow
        box(b, V3(dx, 1.8, Z + 0.058), V3(0.24, 0.26, 0.012), r: 0.01, color: warm * 0.8, seg: 1)
        b.material = .plain
        ParkShapes.ball(b, V3(dx + s * -0.3, 1.15, Z + 0.08), 0.035, brass, segments: 6, rings: 3)
        box(b, V3(dx, 0.2, Z + 0.35), V3(0.6, 0.06, 0.3), r: 0.04, color: stoneDark, seg: 1)
        // a small fabric awning over both, sloping like the spa's
        let ax = s * 5.55, from = b.mesh.vertices.count
        box(b, V3(ax, 2.78, Z + 0.45), V3(1.7, 0.04, 0.42), r: 0.03, color: awning, seg: 1)
        rotate(b, from: from, pivot: V3(ax, 2.78, Z + 0.45), axis: V3(1, 0, 0), angle: 0.45)
        box(b, V3(ax, 2.58, Z + 0.84), V3(1.7, 0.07, 0.05), r: 0.04, color: awningDeep, seg: 1)
    }

    static func floristStand(_ b: RoomMeshBuilder, x: Float, z: Float) {
        box(b, V3(x, 0.46, z), V3(0.85, 0.03, 0.27), r: 0.02, color: wood, seg: 1)
        for (dx, dz) in [(-0.75 as Float, -0.2 as Float), (0.75, -0.2), (-0.75, 0.2), (0.75, 0.2)] {
            box(b, V3(x + dx, 0.28, z + dz), V3(0.025, 0.18, 0.025), r: 0.01, color: wood, seg: 1)
        }
        let tubs = [charcoal, stone, sageDeep], blooms: [[V3]] = [[bloomWhite, bloomLav], [bloomBlush, bloomWhite], [bloomButter, bloomLav]]
        for k in 0..<3 {
            let bx = x + (Float(k) - 1) * 0.55
            ParkShapes.cylinder(b, x: bx, z: z, r: 0.19, y0: 0.49, y1: 0.8, color: tubs[k], segments: 10)
            ParkScenery.blob(b, V3(bx, 0.86, z), rx: 0.2, ry: 0.1, rz: 0.2, color: foliage, segments: 8, rings: 3)
            for j in 0..<5 {
                let a = Float(j) / 5 * 2 * .pi + Float(k)
                ParkShapes.ball(b, V3(bx + 0.11 * cosf(a), 0.93 + 0.04 * Float(j % 2), z + 0.11 * sinf(a)), 0.07, blooms[k][j % 2], segments: 6, rings: 3)
            }
            ParkShapes.ball(b, V3(bx, 1.0, z), 0.07, blooms[k][1], segments: 6, rings: 3)
        }
    }

    static func lampPost(_ b: RoomMeshBuilder, x: Float, z: Float) {
        // a rounded plinth, a sturdier dark-sage post with a brass collar, a framed lantern with a small cap
        ParkShapes.cylinder(b, x: x, z: z, r: 0.17, y0: 0.1, y1: 0.26, color: lampC, segments: 12)
        ParkScenery.blob(b, V3(x, 0.26, z), rx: 0.15, ry: 0.12, rz: 0.15, color: lampC, segments: 12, rings: 3)
        ParkShapes.cylinder(b, x: x, z: z, r: 0.065, y0: 0.3, y1: 2.55, color: lampC, segments: 10)
        ParkShapes.cylinder(b, x: x, z: z, r: 0.095, y0: 1.9, y1: 2.0, color: brass, segments: 10)
        ParkShapes.cylinder(b, x: x, z: z, r: 0.17, y0: 2.55, y1: 2.61, color: lampC, segments: 10)
        b.material = .glow
        ParkShapes.cylinder(b, x: x, z: z, r: 0.13, y0: 2.61, y1: 2.98, color: warm, segments: 10)
        b.material = .plain
        for k in 0..<4 {
            let a = Float(k) / 4 * 2 * .pi + .pi / 4
            ParkShapes.cylinder(b, x: x + 0.14 * cosf(a), z: z + 0.14 * sinf(a), r: 0.02, y0: 2.6, y1: 3.0, color: lampC, segments: 5)
        }
        ParkShapes.cylinder(b, x: x, z: z, r: 0.17, y0: 2.98, y1: 3.04, color: lampC, segments: 10)
        ParkScenery.blob(b, V3(x, 3.04, z), rx: 0.22, ry: 0.13, rz: 0.22, color: lampC, segments: 10, rings: 3)
        ParkShapes.ball(b, V3(x, 3.2, z), 0.045, brass, segments: 6, rings: 3)
    }

    static func bench(_ b: RoomMeshBuilder, x: Float, z: Float) {
        for k in 0..<3 { box(b, V3(x, 0.5, z + (Float(k) - 1) * 0.14), V3(0.65, 0.02, 0.06), r: 0.01, color: wood, seg: 1) }
        for k in 0..<2 { box(b, V3(x, 0.78 + Float(k) * 0.15, z - 0.22), V3(0.65, 0.05, 0.015), r: 0.01, color: wood, seg: 1) }
        for sx in [Float(-1), 1] {
            box(b, V3(x + sx * 0.55, 0.3, z + 0.1), V3(0.025, 0.2, 0.025), r: 0.01, color: charcoal, seg: 1)
            box(b, V3(x + sx * 0.55, 0.3, z - 0.1), V3(0.025, 0.2, 0.025), r: 0.01, color: charcoal, seg: 1)
            box(b, V3(x + sx * 0.55, 0.62, z - 0.22), V3(0.025, 0.3, 0.02), r: 0.01, color: charcoal, seg: 1)
        }
    }

    static func sandwichBoard(_ b: RoomMeshBuilder, x: Float, z: Float) {
        let pivot = V3(x, 1.0, z)
        var from = b.mesh.vertices.count
        box(b, V3(x, 0.58, z), V3(0.3, 0.42, 0.025), r: 0.015, color: wood, seg: 1)
        box(b, V3(x, 0.58, z + 0.03), V3(0.25, 0.36, 0.012), r: 0.01, color: charcoal, seg: 1)
        droplet(b, V3(x, 0.6, z + 0.045), 0.085, color: brass)
        rotate(b, from: from, pivot: pivot, axis: V3(1, 0, 0), angle: -0.2)
        from = b.mesh.vertices.count
        box(b, V3(x, 0.58, z), V3(0.28, 0.42, 0.02), r: 0.015, color: wood, seg: 1)
        rotate(b, from: from, pivot: pivot, axis: V3(1, 0, 0), angle: 0.2)
    }

    static func flowerBox(_ b: RoomMeshBuilder, x: Float, z: Float) {
        box(b, V3(x, 0.26, z), V3(0.85, 0.16, 0.14), r: 0.04, color: sage, seg: 1)
        for k in 0..<4 { ParkScenery.blob(b, V3(x + (Float(k) - 1.5) * 0.4, 0.46, z), rx: 0.22, ry: 0.1, rz: 0.12, color: foliage, segments: 8, rings: 3) }
        let cols = [bloomWhite, bloomLav]
        for k in 0..<10 { ParkShapes.ball(b, V3(x - 0.72 + Float(k) * 0.16, 0.55 + 0.03 * Float(k % 2), z + 0.03 * Float(k % 3 - 1)), 0.05, cols[k % 2], segments: 6, rings: 3) }
    }

    /// A chunky rounded tube between two points in the xy plane at depth `z`.
    private static func tube(_ b: RoomMeshBuilder, _ a: SIMD2<Float>, _ c2: SIMD2<Float>, z: Float, color: V3, t: Float = 0.04) {
        let mid = (a + c2) / 2, d = c2 - a, len = simd_length(d)
        let from = b.mesh.vertices.count
        box(b, V3(mid.x, mid.y, z), V3(len / 2 + t * 0.6, t, t), r: t * 0.95, color: color, seg: 1)
        rotate(b, from: from, pivot: V3(mid.x, mid.y, z), axis: V3(0, 0, 1), angle: atan2f(d.y, d.x))
    }

    /// A toy bicycle in the scene's soft style: sage frame, thick charcoal tyres on cream wheels, a wicker basket. Side view, wheels in the xy plane.
    static func bicycle(_ b: RoomMeshBuilder, x: Float, z: Float) {
        let rad: Float = 0.3, hubY = 0.1 + rad + 0.06
        let R = SIMD2<Float>(x - 0.5, hubY), F = SIMD2<Float>(x + 0.5, hubY)
        let B = SIMD2<Float>(x - 0.04, hubY - 0.02), S = SIMD2<Float>(x - 0.2, hubY + 0.5), H = SIMD2<Float>(x + 0.36, hubY + 0.5)
        let cream = c(0.92, 0.90, 0.84), wicker = c(0.78, 0.62, 0.40)
        for hub in [R, F] {
            ringZ(b, V3(hub.x, hub.y, z - 0.03), rm: rad, s: 0.06, color: charcoal, segments: 18)
            discZ(b, V3(hub.x, hub.y, z + 0.03), rad - 0.02, color: cream, segments: 18)
            ParkShapes.ball(b, V3(hub.x, hub.y, z + 0.05), 0.045, brass, segments: 6, rings: 3)
        }
        for (p, q) in [(R, B), (B, S), (R, S), (S, H), (B, H), (H, F)] { tube(b, p, q, z: z, color: sageDeep) }
        box(b, V3(S.x - 0.04, S.y + 0.07, z), V3(0.13, 0.035, 0.07), r: 0.03, color: charcoal, seg: 1)
        box(b, V3(H.x - 0.02, H.y + 0.1, z), V3(0.04, 0.04, 0.17), r: 0.035, color: charcoal, seg: 1)
        box(b, V3(F.x + 0.12, H.y - 0.12, z), V3(0.17, 0.12, 0.2), r: 0.05, color: wicker, seg: 2)
        box(b, V3(F.x + 0.12, H.y - 0.02, z), V3(0.18, 0.025, 0.21), r: 0.02, color: c(0.68, 0.53, 0.33), seg: 1)
    }

    /// A small droplet (a ball with a pointed top) facing the camera.
    static func droplet(_ b: RoomMeshBuilder, _ p: V3, _ r: Float, color: V3) {
        discZ(b, p + V3(0, -r * 0.25, 0), r * 0.75, color: color, segments: 20)
        b.flatQuad(p + V3(0, r * 1.25, 0), p + V3(-r * 0.7, -r * 0.05, 0), p + V3(0, -r * 0.1, 0), p + V3(r * 0.7, -r * 0.05, 0), normal: V3(0, 0, 1), colors: Array(repeating: color, count: 4))
    }

    private static func planter(_ b: RoomMeshBuilder, x: Float, z: Float, rng: inout ParkRandom) {
        ParkShapes.cylinder(b, x: x, z: z, r: 0.42, y0: 0.1, y1: 0.72, color: stone)
        ParkShapes.cylinder(b, x: x, z: z, r: 0.47, y0: 0.64, y1: 0.8, color: c(0.86, 0.84, 0.79))
        ParkShapes.cylinder(b, x: x, z: z, r: 0.035, y0: 0.8, y1: 1.6, color: c(0.45, 0.38, 0.30))
        let leaf = c(0.52, 0.63, 0.52), leaf2 = c(0.58, 0.69, 0.57)
        for (dx, dy, rx, ry) in [(0 as Float, 1.75 as Float, 0.5 as Float, 0.4 as Float), (-0.3, 1.45, 0.34, 0.26), (0.3, 1.5, 0.34, 0.26), (0.05, 2.1, 0.3, 0.24)] {
            ParkScenery.blob(b, V3(x + dx, dy, z), rx: rx, ry: ry, rz: rx, color: dy > 1.6 ? leaf : leaf2, segments: 14, rings: 6)
        }
    }

    // MARK: the animated bits

    struct FxState {
        var time: Float = 0            // wall clock seconds
        var shopT: Float = 0
        var phase: GroomTrip.Phase = .shop
        var doorOpen: Float = 0        // 0...1
        var cheerT: Float = 0
        var dryerOn = false
        var reduce = false
    }

    /// Window glow envelope: a bump on the bell, a gentle beat with the washing, a flicker with the dryer, bright when the door opens. 0...~1.
    static func pulse(_ s: FxState) -> Float {
        if s.reduce { return 0.2 }
        var p: Float = 0
        if s.phase == .arriveIn || s.phase == .shop {
            p += 0.9 * expf(-s.shopT * 3.0) * max(0, cosf(s.shopT * 9))                       // the bell
            p += 0.22 + 0.2 * sinf(s.time * 5.2) * (s.shopT > 0.8 ? 1 : 0)                  // the splashing
            if s.dryerOn { p += 0.12 * sinf(s.time * 23) }
        } else { p = 0.9 }
        return min(max(p, 0), 1.2)
    }

    static func fx(_ s: FxState) -> RoomMesh { lowered(fxAuthored(s)) }

    private static func fxAuthored(_ s: FxState) -> RoomMesh {
        let b = RoomMeshBuilder()
        let Z = frontZ
        let t = s.reduce ? 0 : s.time
        // the window glow
        b.material = .glow
        let p = pulse(s)
        discZ(b, windowC + V3(0, 0, 0.012), windowR, color: warm * (0.92 + 0.28 * p))
        discZ(b, windowC + V3(0, 0, 0.016), windowR * 0.55, color: c(1.0, 0.93, 0.74) * (0.9 + 0.5 * p))
        // the door (swings open on its left hinge toward the camera)
        b.material = .plain
        let nudge: Float = (s.phase == .shop || s.phase == .arriveIn) && !s.reduce ? 0.12 * expf(-s.shopT * 2.4) * max(0, sinf(s.shopT * 8)) : 0
        let open = s.reduce ? (s.doorOpen > 0.5 ? 1.75 : 0) : s.doorOpen * s.doorOpen * (3 - 2 * s.doorOpen) * 1.75 + nudge
        let hinge = V3(doorX - doorW, doorY, Z + 0.07)
        let from = b.mesh.vertices.count
        box(b, V3(doorX, doorY, Z + 0.07), V3(doorW - 0.02, doorH - 0.02, 0.06), r: 0.52, color: wood, seg: 4)
        box(b, V3(doorX, doorY + 0.35, Z + 0.135), V3(doorW - 0.2, doorH * 0.5, 0.012), r: 0.38, color: c(0.86, 0.74, 0.57), seg: 3)
        ParkShapes.ball(b, V3(doorX + 0.42, doorY - 0.05, Z + 0.15), 0.055, brass, segments: 8, rings: 4)
        rotate(b, from: from, pivot: hinge, axis: V3(0, 1, 0), angle: -open)

        // bubbles: a stream from the roof vent and a puff out of the door, all pure functions of time
        b.material = .glow
        let bub = c(0.97, 0.99, 1.0)
        func bubbles(_ n: Int, src: V3, rise: Float, spread: Float, size: Float, speed: Float) {
            for i in 0..<n {
                let f = Float(i)
                let ph = s.reduce ? (f + 1) / Float(n + 1) : fmodf(t * (speed + 0.012 * Float((i * 7) % 5)) + f * 0.37, 1)
                let x = src.x + sinf(t * 1.3 + f * 1.9) * spread * (s.reduce ? 0 : 1) + Float((i * 5) % 7 - 3) * spread * 0.25 + ph * spread * 0.8
                let y = src.y + ph * rise
                let sc = sinf(ph * .pi)
                let r = size * (0.55 + 0.1 * Float((i * 3) % 5)) * (0.25 + 0.75 * sc)
                ParkShapes.ball(b, V3(x, y, src.z + 0.04 * f), r, bub, segments: 8, rings: 4)
            }
        }
        bubbles(5, src: V3(2.1, 5.7, -5.9), rise: 3.0, spread: 0.4, size: 0.16, speed: 0.07)
        if s.phase == .shop || s.phase == .arriveIn || s.phase == .reveal {
            bubbles(4, src: V3(doorX, 0.7, Z + 0.55), rise: 1.7, spread: 0.5, size: 0.12, speed: 0.09)
        }
        // dryer steam from the left vent
        if s.dryerOn {
            let white = c(0.95, 0.96, 0.96)
            for i in 0..<5 {
                let ph = s.reduce ? Float(i) / 6 : fmodf(t * 0.22 + Float(i) * 0.2, 1)
                let r = 0.14 + 0.38 * ph
                ParkShapes.ball(b, V3(-2.0 - 0.5 * ph + sinf(t * 2 + Float(i)) * 0.06, 5.55 + 2.8 * ph, -5.9), r * (1 - 0.6 * ph * ph), white, segments: 8, rings: 4)
            }
        }
        // sparkles round the door once it opens
        if s.phase == .reveal || s.phase == .leaveOut {
            let k = s.phase == .leaveOut ? 1 : min(s.cheerT / 1.6, 1)
            for i in 0..<18 {
                let f = Float(i)
                let a = f * 2.399 + 0.4, ph = s.reduce ? 0.6 : fmodf(t * 0.7 + f * 0.173, 1)
                let rr = (0.5 + 1.6 * fmodf(f * 0.618, 1)) * (0.6 + 0.6 * ph)
                let pos = V3(doorX + cosf(a) * rr * 1.1, doorY + 0.6 + sinf(a) * rr * 0.9, Z + 1.0 + 0.04 * f)
                let sz = 0.2 * sinf(ph * .pi) * k * (i % 3 == 0 ? 1.3 : 0.8)
                if sz > 0.01 { star(b, pos, sz, color: i % 2 == 0 ? c(0.98, 0.92, 0.72) : white) }
            }
        }
        return b.mesh
    }
}
